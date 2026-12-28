#include "Audiobooks.h"

#include "App.h"
#include "AudioPlayer.h"
#include "Cast.h"
#include "MediaControls.h"
#include "ReadAloud.h"
#include "SoundFocus.h"
#ifdef Q_OS_IOS
#include "SystemPlayer.h"
#endif
#include "core/Database.h"
#include "core/Task.h"
#include "sources/local/AudioTags.h"
#include "sources/local/Local.h"

#include <QDateTime>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QUrl>

#include <algorithm>
#include <cmath>
#include <numeric>

namespace sc {

namespace {

const QString kPlace = QStringLiteral("audiobook|");
const QString kShapes = QStringLiteral("audiobook.shapes");
const QString kSpeed = QStringLiteral("audiobook.speed");
const QString kSkipSilence = QStringLiteral("audiobook.skipSilence");
const QString kIndex = QStringLiteral("audiobook|index");
const QString kFound = QStringLiteral("audiobook|found");
const QString kHeard = QStringLiteral("audiobook|heard");
constexpr qint64 kYear = 365 * 86400;
// Raised when files are read better than before: known ones are read again.
constexpr int kReading = 1;
constexpr double kFade = 10;

QString baseName(const QString &name) {
    const auto dot = name.lastIndexOf(QLatin1Char('.'));
    auto base = dot > 0 ? name.left(dot) : QString(name);
    return base.replace(QLatin1Char('_'), QLatin1Char(' ')).simplified();
}

// What all of them say, or nothing.
template <typename Said>
QString agreed(const QList<QJsonObject> &files, Said said) {
    const auto first = files.isEmpty() ? QString() : said(files.first());
    for (const auto &file : files)
        if (said(file).compare(first, Qt::CaseInsensitive) != 0)
            return {};
    return first;
}

QJsonObject cachedObject(const QString &key) {
    const auto hit = Database::cacheGet(key, true);
    return hit ? QJsonDocument::fromJson(*hit).object() : QJsonObject();
}

// What a file says of itself, asked once per version of it.
QJsonObject factsOf(const local::BookFile &file, const QJsonObject &before, bool wantArt) {
    const auto stamp = QStringLiteral("%1|%2").arg(file.size).arg(file.modified);
    const auto known = before.value(file.path).toObject();
    if (file.size >= 0 && known.value("stamp").toString() == stamp && known.value("reading").toInt() == kReading) {
        const auto art = known.value("art").toString();
        if (!wantArt || (known.value("looked").toBool() && (art.isEmpty() || QFileInfo::exists(QUrl(art).toLocalFile()))))
            return known;
    }
    const auto tags = local::readAudioTags(file.path, file.name, wantArt);
    return {{"stamp", stamp},
            {"reading", kReading},
            {"title", tags.title.simplified()},
            {"album", tags.album.simplified()},
            {"author", (tags.albumArtist.isEmpty() ? tags.artists.join(QStringLiteral(", ")) : tags.albumArtist).simplified()},
            {"seconds", tags.duration},
            {"looked", wantArt},
            {"art", wantArt ? local::saveArt(file.path, stamp, tags.art) : QString()}};
}

QVariantMap bookOf(const local::BookGroup &group, const QJsonObject &before, QJsonObject &index, const QJsonObject &heard) {
    QList<QJsonObject> facts;
    for (const auto &file : group.files) {
        facts.append(factsOf(file, before, facts.isEmpty()));
        index.insert(file.path, facts.last());
    }
    const auto text = [](const char *key) { return [key](const QJsonObject &f) { return f.value(QLatin1String(key)).toString(); }; };
    const auto album = agreed(facts, text("album"));
    QString title;
    if (facts.size() == 1)
        title = facts.first().value("title").toString();
    if (title.isEmpty())
        title = album;
    if (title.isEmpty())
        title = group.folder ? group.name : baseName(group.name);

    // Its files as chapters: by their titles, when each has its own.
    QStringList names;
    QSet<QString> distinct;
    for (const auto &fact : facts)
        distinct.insert(fact.value("title").toString());
    const bool titled = distinct.size() == facts.size() && !distinct.contains(QString());
    distinct.clear();
    for (qsizetype i = 0; i < facts.size(); ++i) {
        names.append(titled ? facts[i].value("title").toString() : baseName(group.files[i].name));
        distinct.insert(names.last());
    }
    QVariantList files;
    for (qsizetype i = 0; i < facts.size(); ++i) {
        const auto &file = group.files[i];
        const auto stamp = facts[i].value("stamp").toString();
        const auto learned = heard.value(file.path).toObject();
        const double seconds = learned.value("stamp").toString() == stamp ? learned.value("seconds").toDouble() : 0;
        // "01" again and again, one in each folder: with the folder's name.
        const auto name = distinct.size() < names.size() && !file.folder.isEmpty() ? file.folder + QStringLiteral(" · ") + names[i] : names[i];
        files.append(QVariantMap{{"path", file.path},
                                 {"name", file.name},
                                 {"title", name},
                                 {"stamp", stamp},
                                 {"seconds", seconds > 0 ? seconds : facts[i].value("seconds").toDouble()}});
    }
    const auto art = facts.first().value("art").toString();
    return {{"id", local::placeKey(group.path)},
            {"path", group.path},
            {"folder", group.folder},
            {"title", title},
            {"author", agreed(facts, text("author"))},
            {"cover", art.isEmpty() ? group.art : art},
            {"joins", group.joins},
            {"print", local::printOf(group.files)},
            {"files", files}};
}

} // namespace

// ------------------------------------------------------------- what there is

Audiobooks *Audiobooks::instance() {
    static auto *books = [] {
        auto *created = new Audiobooks(QCoreApplication::instance());
        QJSEngine::setObjectOwnership(created, QJSEngine::CppOwnership);
        return created;
    }();
    return books;
}

Audiobooks::Audiobooks(QObject *parent) : QObject(parent) {
    m_saving.setInterval(30000);
    connect(&m_saving, &QTimer::timeout, this, &Audiobooks::save);
    connect(&m_sleep, &SleepTimer::changed, this, &Audiobooks::sleepChanged);
    connect(&m_sleep, &SleepTimer::changed, this, &Audiobooks::placeChanged);
    connect(&m_sleep, &SleepTimer::over, this, [this] {
        // What was hardly heard any more is heard again.
        m_goBack = kFade * m_speed;
        m_stopping = true;
        pause();
        emit slept();
    });
    connect(App::instance(), &App::settingsChanged, this, [this] {
        if (!m_lookedIn.isEmpty() && m_lookedIn != local::audiobookFolders() + QStringList{QString()} + local::songFolders())
            refresh();
    });
}

bool Audiobooks::available() const {
#if defined(SCANCORE_HAVE_MPV) || defined(Q_OS_IOS)
    return true;
#else
    return false;
#endif
}

QString Audiobooks::clock(double seconds) {
    const auto all = qMax<qint64>(0, qint64(seconds));
    const auto two = [](qint64 n) { return QStringLiteral("%1").arg(n, 2, 10, QLatin1Char('0')); };
    const auto hours = all / 3600, minutes = all / 60 % 60;
    return (hours > 0 ? QString::number(hours) + QLatin1Char(':') + two(minutes) : QString::number(minutes)) + QLatin1Char(':') + two(all % 60);
}

void Audiobooks::loadPlaces() {
    if (m_placesRead)
        return;
    m_placesRead = true;
    const auto kept = Database::prefs(kPlace);
    for (auto it = kept.begin(); it != kept.end(); ++it)
        m_places.insert(it.key(), it.value().toMap());
    m_heard = cachedObject(kHeard);
}

void Audiobooks::setPlace(const QString &id, const QVariantMap &place) {
    if (place.isEmpty())
        m_places.remove(id);
    else
        m_places.insert(id, place);
    Database::setPref(kPlace + id, place.isEmpty() ? QVariant() : QVariant(place));
}

void Audiobooks::refresh() {
    if (!available())
        return;
    if (m_task) {
        m_again = true;
        return;
    }
    const auto folders = local::audiobookFolders(), songs = local::songFolders();
    // (An empty one between them: never an empty list once it has looked.)
    m_lookedIn = folders + QStringList{QString()} + songs;
    if (folders.isEmpty() && songs.isEmpty()) {
        if (!m_books.isEmpty()) {
            m_books.clear();
            list();
        }
        return;
    }
    loadPlaces();
    local::BookChoices choices;
    const auto shapes = Database::pref(kShapes).toMap();
    for (auto it = shapes.begin(); it != shapes.end(); ++it)
        choices.shape.insert(it.key(), it.value().toString());
    for (auto it = m_places.begin(); it != m_places.end(); ++it)
        choices.begun.insert(it.key());
    m_task = Task::run([folders, songs, choices, heard = m_heard, first = m_books.isEmpty()] {
        // What was found last time, until this look is over.
        if (first)
            if (const auto known = cachedObject(kFound).value("books").toArray(); !known.isEmpty())
                Task::report(QVariantMap{{"books", known.toVariantList()}});
        return look(folders, songs, choices, heard);
    });
    QQmlEngine::setObjectOwnership(m_task, QQmlEngine::CppOwnership);
    connect(m_task, &Task::progressed, this, [this](const QVariant &some) { adopt(some.toMap().value("books").toList(), {}, false); });
    connect(m_task, &Task::changed, this, [this, task = m_task.data()] {
        if (task->loading() || task != m_task)
            return;
        m_task = nullptr;
        task->deleteLater();
        if (task->ok()) {
            const auto found = task->result().toMap();
            adopt(found.value("books").toList(), found.value("answered").toStringList(), true);
        }
        emit lookingChanged();
        if (std::exchange(m_again, false))
            refresh();
    });
    emit lookingChanged();
}

QVariant Audiobooks::look(const QStringList &folders, const QStringList &songs, const local::BookChoices &choices, const QJsonObject &heard) {
    const auto keysOf = [](const QStringList &paths) {
        QSet<QString> out;
        for (const auto &path : paths)
            out.insert(local::placeKey(path));
        return out;
    };
    const auto books = keysOf(folders), music = keysOf(songs);
    QList<local::BookGroup> groups;
    // The chosen folders something was found in: the others may only be away
    // (a card that is out).
    QStringList answered;
    QSet<QString> seen;
    const auto from = [&](QStringList roots, const QSet<QString> &apart, bool wholeOnly) {
        // One inside another is looked at with it.
        std::sort(roots.begin(), roots.end(), [](const QString &a, const QString &b) { return local::placeKey(a).size() < local::placeKey(b).size(); });
        for (const auto &root : std::as_const(roots)) {
            const auto found = local::groupBooks(local::scanBooks(root, apart, seen, wholeOnly), choices);
            if (!found.isEmpty())
                answered.append(local::placeKey(root));
            groups.append(found);
        }
    };
    from(folders, music - books, false);
    from(songs, books, true);

    const auto before = cachedObject(kIndex);
    QJsonObject index;
    QVariantList out;
    QElapsedTimer since;
    since.start();
    for (const auto &group : std::as_const(groups)) {
        if (CancelScope::cancelled())
            throw Error(QStringLiteral("Cancelled"), 499);
        out.append(bookOf(group, before, index, heard));
        // The first look through a large folder takes a while.
        if (before.isEmpty() && since.elapsed() > 1500) {
            Task::report(QVariantMap{{"books", out}});
            since.restart();
        }
    }
    Database::cachePut(kIndex, QJsonDocument(index).toJson(QJsonDocument::Compact), kYear);
    Database::cachePut(kFound, QJsonDocument(QJsonObject{{"books", QJsonArray::fromVariantList(out)}}).toJson(QJsonDocument::Compact), kYear);
    return QVariantMap{{"books", out}, {"answered", answered}};
}

void Audiobooks::adopt(const QVariantList &found, const QStringList &answered, bool whole) {
    QList<Book> books;
    for (const auto &value : found) {
        const auto map = value.toMap();
        Book book{map.value("id").toString(),    map.value("path").toString(),  map.value("title").toString(), map.value("author").toString(),
                  map.value("cover").toString(), map.value("joins").toString(), map.value("print").toString(), map.value("folder").toBool(),
                  {}};
        for (const auto &entry : map.value("files").toList()) {
            const auto file = entry.toMap();
            book.files.append({file.value("path").toString(), file.value("name").toString(), file.value("title").toString(),
                               file.value("stamp").toString(), file.value("seconds").toDouble()});
        }
        if (!book.id.isEmpty() && !book.files.isEmpty())
            books.append(std::move(book));
    }
    m_books = std::move(books);
    if (whole)
        carryOver(answered);
    list();
}

void Audiobooks::carryOver(const QStringList &answered) {
    if (App::instance()->incognito())
        return;
    QSet<QString> here;
    QHash<QString, QString> bookWith; // a file's place, and the book it is in
    for (const auto &book : m_books) {
        here.insert(book.id);
        for (const auto &file : book.files)
            bookWith.insert(local::placeKey(file.path), book.id);
    }
    // The one heard last goes first.
    QStringList lost;
    for (auto it = m_places.cbegin(); it != m_places.cend(); ++it)
        if (!here.contains(it.key()) && it.key() != m_book.id)
            lost.append(it.key());
    std::sort(lost.begin(), lost.end(), [&](const QString &a, const QString &b) {
        return m_places[a].value("changed").toLongLong() > m_places[b].value("changed").toLongLong();
    });
    for (const auto &id : std::as_const(lost)) {
        auto place = m_places.value(id);
        // Split or joined: its file is in another book now.
        auto to = bookWith.value(local::placeKey(place.value("path").toString()));
        if (to.isEmpty()) {
            // Moved or renamed: one new book of the same files, and the old
            // one is gone while its folder is still there.
            const auto print = place.value("print").toString();
            const auto root = std::find_if(m_lookedIn.begin(), m_lookedIn.end(), [&](const QString &folder) {
                return !folder.isEmpty() && local::isWithin(id, local::placeKey(folder));
            });
            const bool gone = root == m_lookedIn.end() ? !QFile::exists(place.value("path").toString()) : answered.contains(local::placeKey(*root));
            if (print.isEmpty() || !gone)
                continue;
            int same = 0;
            for (const auto &book : std::as_const(m_books))
                if (book.print == print && ++same == 1)
                    to = book.id;
            if (same != 1)
                continue;
            if (const auto *book = find(to))
                place.insert("path", book->files.value(std::clamp<qsizetype>(place.value("file").toInt(), 0, book->files.size() - 1)).path);
        }
        if (m_places.contains(to))
            continue;
        if (const auto *book = find(to)) {
            for (qsizetype i = 0; i < book->files.size(); ++i)
                if (local::placeKey(book->files[i].path) == local::placeKey(place.value("path").toString()))
                    place.insert("file", int(i));
            QList<double> lengths;
            for (const auto &file : book->files)
                lengths.append(file.seconds);
            if (place.value("state") != QLatin1String("finished"))
                place.insert("part", local::partHeard(lengths, {place.value("file").toInt(), place.value("at").toDouble()}));
            place.insert("print", book->print);
            setPlace(to, place);
            setPlace(id, {});
        }
    }
}

const Audiobooks::Book *Audiobooks::find(const QString &id) const {
    const auto it = std::find_if(m_books.begin(), m_books.end(), [&](const Book &b) { return b.id == id; });
    return it == m_books.end() ? nullptr : &*it;
}

void Audiobooks::list() {
    struct Row {
        QVariantMap map;
        int rank;
        qint64 changed;
    };
    QList<Row> rows;
    for (const auto &book : m_books) {
        const auto place = m_places.value(book.id);
        const auto state = place.value("state").toString();
        const bool known = std::all_of(book.files.begin(), book.files.end(), [](const File &f) { return f.seconds > 0; });
        const double seconds = std::accumulate(book.files.begin(), book.files.end(), 0.0, [](double sum, const File &f) { return sum + f.seconds; });
        rows.append({{{"audiobook", true}, // (what a cover's menu goes by)
                      {"id", book.id},
                      {"title", book.title},
                      {"author", book.author},
                      {"cover", book.cover},
                      {"seconds", known ? seconds : 0},
                      {"part", place.value("part").toDouble()},
                      {"state", state},
                      {"canSplit", book.folder && book.files.size() > 1},
                      {"canJoin", !book.joins.isEmpty()}},
                     state == QLatin1String("current") ? 0 : state.isEmpty() ? 1 : 2,
                     place.value("changed").toLongLong()});
    }
    const auto order = local::naturalOrder();
    std::stable_sort(rows.begin(), rows.end(), [&](const Row &a, const Row &b) {
        if (a.rank != b.rank)
            return a.rank < b.rank;
        if (a.rank == 0 && a.changed != b.changed)
            return a.changed > b.changed;
        return order.compare(a.map.value("title").toString(), b.map.value("title").toString()) < 0;
    });
    QVariantList out;
    for (auto &row : rows)
        out.append(std::move(row.map));
    if (out == m_list)
        return;
    m_list = std::move(out);
    emit booksChanged();
}

void Audiobooks::setShape(const QString &folder, const QString &shape) {
    auto shapes = Database::pref(kShapes).toMap();
    shapes.insert(local::placeKey(folder), shape);
    Database::setPref(kShapes, shapes);
    refresh();
}

void Audiobooks::split(const QString &id) {
    const auto *book = find(id);
    if (!book || !book->folder)
        return;
    const auto path = book->path;
    if (id == m_book.id)
        close();
    setShape(path, QStringLiteral("split"));
}

void Audiobooks::join(const QString &id) {
    const auto *book = find(id);
    if (!book || book->joins.isEmpty())
        return;
    const auto folder = book->joins;
    if (local::isWithin(m_book.id, local::placeKey(folder)))
        close();
    setShape(folder, QStringLiteral("join"));
}

void Audiobooks::mark(const QString &id, const QString &state) {
    if (id == m_book.id)
        close();
    const auto *book = find(id);
    if (!book)
        return;
    loadPlaces();
    if (state.isEmpty()) {
        setPlace(id, {});
    } else {
        auto place = m_places.value(id);
        if (!place.contains("path")) {
            place.insert("path", book->files.first().path);
            place.insert("file", 0);
            place.insert("at", 0.0);
        }
        place.insert("print", book->print);
        place.insert("state", state);
        place.insert("part", 1.0);
        place.insert("changed", QDateTime::currentMSecsSinceEpoch());
        setPlace(id, place);
    }
    list();
}

// -------------------------------------------------------------- the one open

BookPlayer *Audiobooks::player() {
    if (m_player)
        return m_player;
    m_player = BookPlayer::forBooks();
    connect(m_player, &BookPlayer::positionChanged, this, &Audiobooks::moved);
    connect(m_player, &BookPlayer::pausedChanged, this, &Audiobooks::playerPaused);
    connect(m_player, &BookPlayer::loadingChanged, this, &Audiobooks::stateChanged);
    connect(m_player, &BookPlayer::durationChanged, this, [this] {
        const double seconds = m_player->duration();
        if (active() && seconds > 0 && std::abs(seconds - m_book.files[m_file].seconds) > 0.5)
            learn({{"seconds", seconds}});
    });
    connect(m_player, &BookPlayer::chaptersFound, this, [this](const QVariantList &found) {
        QJsonArray kept;
        for (const auto &value : found)
            kept.append(QJsonArray{value.toMap().value("time").toDouble(), value.toMap().value("title").toString()});
        if (active() && !kept.isEmpty())
            learn({{"chapters", kept}});
    });
    connect(m_player, &BookPlayer::finished, this, &Audiobooks::fileOver);
    connect(m_player, &BookPlayer::failed, this, [this] {
        // Never on to the next one: the listener would miss a part and not
        // know it.
        if (!active())
            return;
        setError(tr("%1 could not be played.").arg(m_book.files[m_file].name));
        emit failed(m_error);
    });

    // As loud as the songs.
    auto *songs = AudioPlayer::instance();
    const auto level = [this, songs] {
        m_player->setVolume(songs->volume());
        m_player->setMuted(songs->muted());
    };
    connect(songs, &AudioPlayer::volumeChanged, this, level);
    level();
    // A song that starts, or a novel read aloud: the book is put away.
    const auto song = [this, songs] {
        if (active() && !songs->paused() && (!songs->source().isEmpty() || songs->loading()))
            close();
    };
    connect(songs, &AudioPlayer::pausedChanged, this, song);
    connect(songs, &AudioPlayer::sourceChanged, this, song);
    connect(ReadAloud::instance(), &ReadAloud::stateChanged, this, [this] {
        if (active() && ReadAloud::instance()->playing())
            close();
    });

    // The system's buttons, while it is the book they are shown for. Next and
    // previous are what headphones have: a jump, never another file.
    auto *controls = MediaControls::instance();
    const auto on = [this, controls](auto signal, auto then) {
        connect(controls, signal, this, [this, controls, then](auto... args) {
            if (active() && controls->current().kind == QLatin1String("audiobook"))
                then(args...);
        });
    };
    on(&MediaControls::playRequested, [this] { play(); });
    on(&MediaControls::pauseRequested, [this] { pause(); });
    on(&MediaControls::toggleRequested, [this] { toggle(); });
    on(&MediaControls::nextRequested, [this] { jump(20); });
    on(&MediaControls::previousRequested, [this] { jump(-20); });
    on(&MediaControls::stopRequested, [this] { close(); });
    on(&MediaControls::seekRequested, [this](double seconds) { seekInChapter(seconds); });

    // An app that is left may be ended without a word.
    connect(qGuiApp, &QGuiApplication::applicationStateChanged, this, [this](Qt::ApplicationState state) {
        if (state != Qt::ApplicationActive)
            save();
    });
    connect(qGuiApp, &QCoreApplication::aboutToQuit, this, &Audiobooks::save);
    return m_player;
}

bool Audiobooks::loading() const { return active() && m_player && m_player->loading(); }

QList<double> Audiobooks::lengths() const {
    QList<double> out;
    for (const auto &file : m_book.files)
        out.append(file.seconds);
    return out;
}

double Audiobooks::lengthOf(int index) const {
    if (index < 0 || index >= m_chapters.size())
        return 0;
    const auto &chapter = m_chapters[index];
    if (index + 1 < m_chapters.size() && m_chapters[index + 1].file == chapter.file)
        return m_chapters[index + 1].start - chapter.start;
    return std::max(0.0, m_book.files.value(chapter.file).seconds - chapter.start);
}

int Audiobooks::chapterFor(int file, double at) const {
    int found = 0;
    for (int i = 0; i < m_chapters.size(); ++i)
        if (m_chapters[i].file < file || (m_chapters[i].file == file && m_chapters[i].start <= at + 0.05))
            found = i;
    return found;
}

QVariantList Audiobooks::chapters() const {
    QVariantList out;
    for (int i = 0; i < m_chapters.size(); ++i)
        out.append(QVariantMap{{"title", m_chapters[i].title}, {"seconds", lengthOf(i)}});
    return out;
}

QString Audiobooks::chapterTitle() const { return m_chapters.value(m_chapter).title; }

double Audiobooks::chapterAt() const { return active() ? std::max(0.0, m_at - m_chapters.value(m_chapter).start) : 0; }

double Audiobooks::part() const { return !active() ? 0 : m_over ? 1 : local::partHeard(lengths(), {m_file, m_at}); }

double Audiobooks::chapterLeft() const {
    const double length = chapterLength();
    return length > 0 ? std::max(0.0, length - chapterAt()) / m_speed : -1;
}

bool Audiobooks::measured() const {
    return active() && std::all_of(m_book.files.begin(), m_book.files.end(), [](const File &f) { return f.seconds > 0; });
}

double Audiobooks::bookLeft() const {
    if (!measured())
        return -1;
    double left = -m_at;
    for (qsizetype i = m_file; i < m_book.files.size(); ++i)
        left += m_book.files[i].seconds;
    return std::max(0.0, left) / m_speed;
}

void Audiobooks::readChapters() {
    m_chapters.clear();
    if (m_book.files.size() == 1) {
        const auto &file = m_book.files.first();
        const auto known = m_heard.value(file.path).toObject();
        QList<local::BookChapter> said;
        if (known.value("stamp").toString() == file.stamp)
            for (const auto &value : known.value("chapters").toArray())
                said.append({value.toArray().at(0).toDouble(), value.toArray().at(1).toString()});
        for (const auto &chapter : local::cleanChapters(said, file.seconds))
            m_chapters.append({chapter.title, 0, chapter.start});
        for (qsizetype i = 0; m_chapters.size() > 1 && i < m_chapters.size(); ++i)
            if (m_chapters[i].title.isEmpty())
                m_chapters[i].title = QCoreApplication::translate("sc::MpvPlayer", "Chapter %1").arg(i + 1);
    } else {
        for (int i = 0; i < m_book.files.size(); ++i)
            m_chapters.append({m_book.files[i].title, i, 0});
    }
    m_chapter = chapterFor(m_file, m_at);
    emit chaptersChanged();
    emit chapterChanged();
}

// Something only the open file could tell.
void Audiobooks::learn(const QJsonObject &what) {
    auto &file = m_book.files[m_file];
    auto known = m_heard.value(file.path).toObject();
    if (known.value("stamp").toString() != file.stamp)
        known = {{"stamp", file.stamp}};
    for (auto it = what.begin(); it != what.end(); ++it)
        known.insert(it.key(), it.value());
    if (known == m_heard.value(file.path).toObject())
        return;
    m_heard.insert(file.path, known);
    m_heardChanged = true;
    if (what.contains("seconds")) {
        file.seconds = what.value("seconds").toDouble();
        for (auto &book : m_books)
            if (book.id == m_book.id && m_file < book.files.size())
                book.files[m_file].seconds = file.seconds;
    }
    readChapters();
    emit placeChanged();
    tell();
}

void Audiobooks::open(const QString &id) {
    if (id == m_book.id)
        return play();
    const auto *found = find(id);
    if (!found || !available())
        return;
    const Book book = *found;
    loadPlaces();
    close();
    // One thing is listened to at a time.
    AudioPlayer::instance()->pause();
    ReadAloud::instance()->stop();

    m_book = book;
    auto place = m_places.value(id);
    if (place.value("state") == QLatin1String("finished"))
        place = {{"speed", place.value("speed")}};
    m_file = 0;
    m_at = std::max(0.0, place.value("at").toDouble());
    const auto path = place.value("path").toString();
    if (const auto at = std::find_if(book.files.begin(), book.files.end(), [&](const File &f) { return local::placeKey(f.path) == local::placeKey(path); });
        at != book.files.end())
        m_file = int(at - book.files.begin());
    else if (!path.isEmpty())
        m_file = std::clamp<int>(place.value("file").toInt(), 0, int(book.files.size()) - 1);
    m_over = false;
    m_begun = false;
    m_goBack = 2;
    m_error.clear();
    const double speed = place.value("speed").toDouble();
    m_speed = std::clamp(speed > 0 ? speed : Database::pref(kSpeed, 1.0).toDouble(), 0.5, 3.0);
    m_skipSilence = Database::pref(kSkipSilence, false).toBool();
    if (m_at > 0)
        m_at = std::max(0.0, m_at - againAfter((QDateTime::currentMSecsSinceEpoch() - place.value("changed").toLongLong()) / 1000));
    m_left = 0;
    player();
    setSound();
    readChapters();
    emit bookChanged();
    emit speedChanged();
    emit placeChanged();
    go(m_file, m_at, false);
}

void Audiobooks::go(int file, double at, bool paused) {
    auto *sound = player();
    const bool same = file == m_file && sound->source() == m_book.files[file].path && !sound->loading() && !sound->ended() && !sound->stale();
    m_file = file;
    m_at = at;
    m_over = false;
    m_sentTo = at;
    m_sent.start();
    setError({});
    if (same) {
        sound->seek(at);
        if (!paused)
            sound->play();
    } else {
        sound->open(m_book.files[file].path, at, paused);
    }
    follow();
    emit placeChanged();
    tell();
}

void Audiobooks::play() {
    if (!active() || m_playing)
        return;
    if (m_over)
        return go(0, 0, false);
    const double again = m_left > 0 ? againAfter(QDateTime::currentSecsSinceEpoch() - std::exchange(m_left, 0)) : 0;
    if (again > 0)
        return go(m_file, std::max(0.0, m_at - again), false);
    // After a failure, or stopped between two files.
    if (m_player->ended() || m_player->stale() || m_player->source() != m_book.files[m_file].path)
        return go(m_file, m_at, false);
    m_player->play();
}

void Audiobooks::pause() {
    if (active())
        m_player->pause();
}

void Audiobooks::toggle() { m_playing ? pause() : play(); }

void Audiobooks::jump(double seconds) {
    if (!active())
        return;
    const auto to = local::movedBy(lengths(), {m_file, m_at}, seconds);
    go(to.file, to.at, !m_playing);
    save();
}

void Audiobooks::goToChapter(int index) {
    if (!active() || index < 0 || index >= m_chapters.size())
        return;
    go(m_chapters[index].file, m_chapters[index].start, false);
    save();
}

void Audiobooks::seekInChapter(double seconds) {
    if (!active())
        return;
    const auto &chapter = m_chapters[m_chapter];
    const double length = chapterLength();
    go(chapter.file, chapter.start + std::clamp(seconds, 0.0, length > 0 ? std::max(0.0, length - 1) : seconds), !m_playing);
    save();
}

double Audiobooks::againAfter(qint64 away) { return away >= 86400 ? 20 : away >= 3600 ? 10 : away >= 600 ? 5 : 0; }

void Audiobooks::setSound() {
    if (m_player)
        m_player->setSound({{"speed", m_speed}, {"skipSilence", m_skipSilence}});
}

void Audiobooks::setSkipSilence(bool skip) {
    if (skip == m_skipSilence)
        return;
    m_skipSilence = skip;
    Database::setPref(kSkipSilence, skip);
    setSound();
    emit speedChanged();
}

void Audiobooks::setSpeed(double speed) {
    speed = std::clamp(std::round(speed * 20) / 20, 0.5, 3.0);
    if (qFuzzyCompare(speed, m_speed))
        return;
    m_speed = speed;
    setSound();
    if (!App::instance()->incognito())
        Database::setPref(kSpeed, speed);
    emit speedChanged();
    emit placeChanged();
    save();
}

void Audiobooks::setSleep(int minutes) {
    m_sleep.set(minutes);
    if (m_player)
        m_player->setPart(1);
}

void Audiobooks::close() {
    if (!active())
        return;
    save();
    setSleep(0);
    m_sleep.setRunning(false);
    m_stopping = false;
    m_saving.stop();
    m_book = {};
    m_playing = false;
    m_player->stop();
    m_error.clear();
    m_chapters.clear();
    m_chapter = 0;
    SoundFocus::instance()->set(this, SoundFocus::Book, false, [] {}, [] {});
    emit bookChanged();
    emit chaptersChanged();
    emit chapterChanged();
    emit stateChanged();
    emit placeChanged();
    if (MediaControls::instance()->current().kind == QLatin1String("audiobook"))
        MediaControls::instance()->show(NowPlaying{});
    // The song that waited has them back.
    AudioPlayer::instance()->updateControls();
}

void Audiobooks::save() {
    if (m_heardChanged) {
        m_heardChanged = false;
        Database::cachePut(kHeard, QJsonDocument(m_heard).toJson(QJsonDocument::Compact), kYear);
    }
    // One only opened, or one that does not play, is not begun.
    if (!active() || !m_begun || App::instance()->incognito())
        return;
    const QVariantMap place{{"path", m_book.files[m_file].path},
                            {"file", m_file},
                            {"at", std::round(m_at * 100) / 100},
                            {"state", m_over ? QStringLiteral("finished") : QStringLiteral("current")},
                            {"part", part()},
                            {"speed", m_speed},
                            {"changed", QDateTime::currentMSecsSinceEpoch()},
                            {"print", m_book.print}};
    setPlace(m_book.id, place);
    list();
}

// ------------------------------------------------------------- as it plays

void Audiobooks::moved() {
    if (!active() || m_player->source().isEmpty())
        return;
    const double at = m_player->position();
    // Not there yet: it says where it was before the jump.
    if (m_sent.isValid() && m_sent.elapsed() < 1500 && std::abs(at - m_sentTo) > 1.5 + m_sent.elapsed() / 1000.0 * m_speed)
        return;
    m_at = at;
    if (!m_player->loading() && !m_begun) {
        m_begun = true;
        save();
    }
    follow();
    // The end of a chapter inside the file: the sound is gone by then.
    if (m_playing && !m_stopping) {
        const double left = m_sleep.atChapterEnd() ? chapterLeft() : m_sleep.mode() == QLatin1String("minutes") ? sleepLeft() : -1;
        m_player->setPart(left < 0 ? 1 : std::clamp(left / kFade, 0.0, 1.0));
    }
    // A few times a second for the eye, once for nobody.
    const qint64 every = QGuiApplication::applicationState() == Qt::ApplicationActive ? 240 : 1000;
    if (m_told.isValid() && m_told.elapsed() < every)
        return;
    m_told.start();
    emit placeChanged();
    tell();
}

// The chapter it is in now.
void Audiobooks::follow() {
    const int now = chapterFor(m_file, m_at);
    if (now == m_chapter)
        return;
    const bool on = now == m_chapter + 1 && m_playing && !m_player->loading() && m_sentTo < m_chapters[now].start;
    m_chapter = now;
    emit chapterChanged();
    if (!on || !m_sleep.atChapterEnd())
        return;
    // It stops where the next one starts.
    m_sleep.set(0);
    m_goBack = kFade * m_speed;
    m_stopping = true;
    pause();
    emit slept();
}

void Audiobooks::playerPaused() {
    if (!active())
        return;
    const bool playing = !m_player->paused();
    if (playing == m_playing)
        return emit stateChanged();
    m_playing = playing;
    m_stopping = false;
    if (playing) {
        m_player->setPart(1);
        m_saving.start();
    } else {
        m_saving.stop();
        // Whoever paused it (the listener, a call, headphones pulled out):
        // the last words are heard again. Not at a file's end.
        if (!m_player->ended() && !m_player->stale() && !m_player->loading() && !m_player->source().isEmpty() && m_begun) {
            m_at = std::max(0.0, m_at - m_goBack);
            m_sentTo = m_at;
            m_sent.start();
            m_player->seek(m_at);
            follow();
        }
        m_goBack = 2;
        m_left = QDateTime::currentSecsSinceEpoch();
        save();
    }
    m_sleep.setRunning(playing);
    emit stateChanged();
    emit placeChanged();
    tell();
    sound();
}

void Audiobooks::sound() {
    SoundFocus::instance()->set(this, SoundFocus::Book, active() && m_playing, [this] { pause(); }, [this] { play(); });
}

void Audiobooks::fileOver() {
    if (!active())
        return;
    const auto &file = m_book.files[m_file];
    const double told = m_player->duration(), heard = m_player->position();
    if (m_file + 1 < m_book.files.size()) {
        if (!m_sleep.atChapterEnd()) {
            go(m_file + 1, 0, false);
            save();
            return;
        }
        // It stops here: the end, which was hardly heard, comes again.
        m_sleep.set(0);
        m_at = std::max(0.0, heard - kFade * m_speed);
        save();
        emit placeChanged();
        tell();
        emit slept();
        return;
    }
    // An MP4 file says how long it is: one that ends long before that was
    // cut short, and the book is not heard. (Others only guess.)
    const bool says = file.name.endsWith(QLatin1String(".m4b"), Qt::CaseInsensitive) || file.name.endsWith(QLatin1String(".m4a"), Qt::CaseInsensitive);
    if (says && told > 0 && heard < told - std::max(30.0, told * 0.01)) {
        m_at = heard;
        setError(tr("%1 could not be played.").arg(file.name));
        save();
        emit failed(m_error);
        return;
    }
    m_sleep.set(0);
    m_over = true;
    save();
    emit stateChanged();
    emit placeChanged();
    tell();
}

void Audiobooks::setError(const QString &error) {
    if (error == m_error)
        return;
    m_error = error;
    emit stateChanged();
}

void Audiobooks::tell() {
    // An episode on a TV has the controls now.
    if (!active() || (Cast::instance()->active() && !Cast::instance()->music()))
        return;
    NowPlaying now;
    now.active = true;
    now.playing = m_playing;
    now.kind = QStringLiteral("audiobook");
    now.title = m_book.title;
    now.artist = m_chapters.size() > 1 ? chapterTitle() : m_book.author;
    now.album = m_book.author;
    now.cover = m_book.cover;
    now.duration = chapterLength();
    now.position = chapterAt();
    now.seekable = now.duration > 0;
    now.speed = m_speed;
    MediaControls::instance()->show(now);
}

} // namespace sc
