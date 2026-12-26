#include "BookFiles.h"

#include "AudioTags.h"
#include "Local.h"
#include "core/Database.h"

#include <QCryptographicHash>
#include <QDir>
#include <QRegularExpression>
#include <QUrl>
#include <QVariant>

#include <algorithm>
#include <cmath>
#include <numeric>

namespace sc::local {

namespace {

constexpr qint64 kWhole = 200LL * 1024 * 1024;
constexpr int kDeepest = 12;

QStringList foldersIn(const QString &setting) {
    QStringList out;
    for (const auto &value : Database::pref(QStringLiteral("setting.") + setting).toList())
        if (!value.toString().isEmpty())
#ifdef Q_OS_IOS
            out.append(underHome(value.toString(), QDir::homePath()));
#else
            out.append(value.toString());
#endif
    return out;
}

bool isWhole(const BookFile &file) { return isBookFile(file.name) || file.size > kWhole; }

BookFolder scan(const QString &path, const QString &name, const QSet<QString> &apart, QSet<QString> &seen, bool wholeOnly, int depth) {
    BookFolder out;
    out.path = path;
    out.name = name;
    if (seen.contains(placeKey(path)))
        return out;
    seen.insert(placeKey(path));
    auto list = entries(path);
    const auto order = naturalOrder();
    std::sort(list.begin(), list.end(), [&](const Entry &a, const Entry &b) { return order.compare(a.name, b.name) < 0; });
    for (const auto &entry : list) {
        // (macOS leaves "._name" beside each file on other disks.)
        if (entry.name.startsWith(QLatin1Char('.')))
            continue;
        if (entry.dir) {
            if (depth >= kDeepest || apart.contains(placeKey(entry.path)))
                continue;
            if (auto inner = scan(entry.path, entry.name, apart, seen, wholeOnly, depth + 1); !inner.empty())
                out.folders.append(std::move(inner));
        } else if (isBookFile(entry.name) || (!wholeOnly && isAudio(entry.name))) {
            out.files.append({entry.path, entry.name, entry.size, entry.modified});
        } else if (out.art.isEmpty() && isFolderArt(entry.name)) {
            out.art = entry.path.startsWith(QLatin1String("content:")) ? entry.path : QUrl::fromLocalFile(entry.path).toString();
        }
    }
    return out;
}

// All of a folder, its folders before its loose files.
void gather(const BookFolder &folder, bool top, QList<BookFile> &files, QString &art) {
    for (const auto &inner : folder.folders)
        gather(inner, false, files, art);
    for (auto file : folder.files) {
        if (!top)
            file.folder = folder.name;
        files.append(file);
    }
    if (art.isEmpty())
        art = folder.art;
}

bool isOneBook(const BookFolder &folder, bool root, const BookChoices &choices) {
    const auto key = placeKey(folder.path);
    const auto said = choices.shape.value(key);
    if (!said.isEmpty())
        return said == QLatin1String("join");
    if (choices.begun.contains(key))
        return true;
    for (const auto &begun : choices.begun)
        if (isWithin(begun, key))
            return false;
    if (!folder.folders.isEmpty()) {
        QStringList names;
        for (const auto &inner : folder.folders)
            names.append(inner.name);
        if (looksLikeDiscs(names))
            return true;
        // What was chosen is a shelf, never an author.
        if (root)
            return false;
    }
    const auto whole = std::count_if(folder.files.begin(), folder.files.end(), isWhole);
    return folder.files.size() - whole > folder.folders.size() + whole;
}

void group(const BookFolder &folder, bool root, const BookChoices &choices, const QString &joins, QList<BookGroup> &out) {
    if (folder.empty())
        return;
    if (isOneBook(folder, root, choices)) {
        BookGroup book{folder.path, folder.name, true, {}, folder.art, joins};
        gather(folder, true, book.files, book.art);
        out.append(std::move(book));
        return;
    }
    // A shelf with folders on it is not offered as one book.
    const bool many = folder.files.size() + folder.folders.size() > 1;
    const auto here = many && (!root || folder.folders.isEmpty()) ? folder.path : QString();
    for (const auto &inner : folder.folders)
        group(inner, false, choices, here, out);
    for (const auto &file : folder.files)
        out.append({file.path, file.name, false, {file}, folder.art, here});
}

} // namespace

QStringList audiobookFolders() { return foldersIn(QStringLiteral("audiobookFolders")); }
QStringList songFolders() { return foldersIn(QStringLiteral("musicFolders")); }

QString placeKey(const QString &path) {
    if (path.startsWith(QLatin1String("content:"))) {
        // content://provider/tree/<chosen>/document/<this one>
        const auto host = path.section(QLatin1Char('/'), 2, 2);
        const auto id = path.section(QLatin1Char('?'), 0, 0).section(QLatin1Char('/'), -1);
        auto key = host + QLatin1Char('/') + QUrl::fromPercentEncoding(id.toUtf8());
        while (key.endsWith(QLatin1Char('/')))
            key.chop(1);
        return key;
    }
    const auto clean = QDir::cleanPath(QDir::fromNativeSeparators(path));
#if defined(Q_OS_WIN) || defined(Q_OS_MACOS)
    return clean.toLower();
#elif defined(Q_OS_IOS)
    return underHome(clean, QStringLiteral("~"));
#else
    return clean;
#endif
}

QString underHome(const QString &path, const QString &home) {
    static const QRegularExpression own(QStringLiteral("^(?:/private)?/var/mobile/Containers/Data/Application/[^/]+(?=/|$)"));
    const auto match = own.match(path);
    return match.hasMatch() ? home + path.mid(match.capturedEnd()) : path;
}

bool isWithin(const QString &key, const QString &folder) {
    if (folder.isEmpty() || !key.startsWith(folder))
        return false;
    return key.size() == folder.size() || folder.endsWith(QLatin1Char('/')) || folder.endsWith(QLatin1Char(':')) ||
           key.at(folder.size()) == QLatin1Char('/');
}

QString folderName(const QString &path) {
    static const QRegularExpression ends(QStringLiteral("[/\\\\:]"));
    auto name = path.startsWith(QLatin1String("content:")) ? QUrl::fromPercentEncoding(path.toUtf8()) : path;
    while (name.size() > 1 && (name.endsWith(QLatin1Char('/')) || name.endsWith(QLatin1Char('\\')) || name.endsWith(QLatin1Char(':'))))
        name.chop(1);
    return name.section(ends, -1);
}

BookFolder scanBooks(const QString &path, const QSet<QString> &apart, QSet<QString> &seen, bool wholeOnly) {
    return scan(path, folderName(path), apart, seen, wholeOnly, 0);
}

bool looksLikeDiscs(const QStringList &names) {
    if (names.isEmpty())
        return false;
    // The word and its number, alone or after the book's name. A disc may
    // have a name of its own behind it; a part with one is a book.
    static const QRegularExpression disc(
        QStringLiteral("^(.*?)[\\s._\\-–(\\[]*\\b(?:cd|dvd|disc|disk|disque|disco|side|seite|tape|диск)[\\s._\\-#]*(\\d{1,3}|[a-d])(?:\\D.*)?$"),
        QRegularExpression::CaseInsensitiveOption | QRegularExpression::UseUnicodePropertiesOption);
    static const QRegularExpression part(
        QStringLiteral("^(.*?)[\\s._\\-–(\\[]*\\b(?:part|parte|partie|teil|часть)[\\s._\\-#]*(\\d{1,3})(?:\\s*(?:of|von|de|di|из|/)\\s*\\d+)?[)\\]]?$"),
        QRegularExpression::CaseInsensitiveOption | QRegularExpression::UseUnicodePropertiesOption);
    static const QRegularExpression number(QStringLiteral("^\\d{1,2}$"));
    QString before;
    bool first = true;
    for (const auto &full : names) {
        const auto name = full.trimmed();
        QString front;
        if (number.match(name).hasMatch()) {
            // (Its front is empty, as that of "CD 1".)
        } else if (const auto a = disc.match(name); a.hasMatch()) {
            front = a.captured(1);
        } else if (const auto b = part.match(name); b.hasMatch()) {
            front = b.captured(1);
        } else {
            return false;
        }
        front = front.simplified().toLower();
        if (!first && front != before)
            return false;
        before = front;
        first = false;
    }
    return true;
}

QList<BookGroup> groupBooks(const BookFolder &root, const BookChoices &choices) {
    QList<BookGroup> out;
    group(root, true, choices, {}, out);
    return out;
}

QString printOf(const QList<BookFile> &files) {
    QCryptographicHash hash(QCryptographicHash::Sha1);
    for (const auto &file : files) {
        if (file.size <= 0)
            return {};
        hash.addData(QStringLiteral("%1|%2\n").arg(file.name).arg(file.size).toUtf8());
    }
    return files.isEmpty() ? QString() : QString::fromLatin1(hash.result().toHex().left(24));
}

QList<BookChapter> cleanChapters(QList<BookChapter> chapters, double length) {
    chapters.removeIf([&](const BookChapter &c) { return !std::isfinite(c.start) || c.start < 0 || (length > 0 && c.start >= length); });
    std::stable_sort(chapters.begin(), chapters.end(), [](const BookChapter &a, const BookChapter &b) { return a.start < b.start; });
    QList<BookChapter> out;
    for (auto &chapter : chapters) {
        chapter.title = chapter.title.simplified();
        if (!out.isEmpty() && chapter.start - out.last().start < 0.05) {
            if (out.last().title.isEmpty())
                out.last().title = chapter.title;
            continue;
        }
        out.append(chapter);
    }
    if (out.isEmpty())
        out.append(BookChapter{});
    out.first().start = 0;
    return out;
}

BookPlace movedBy(const QList<double> &lengths, BookPlace from, double seconds) {
    const double length = lengths.value(from.file), to = from.at + seconds;
    if (seconds >= 0) {
        if (length <= 0 || to < length)
            return {from.file, to};
        if (from.file + 1 < lengths.size())
            return {from.file + 1, 0};
        // A jump never ends the book.
        return {from.file, std::max(from.at, length - 2)};
    }
    if (to >= 0 || from.file == 0)
        return {from.file, std::max(0.0, to)};
    const double before = lengths.value(from.file - 1);
    return before > 0 ? BookPlace{from.file - 1, std::max(0.0, before + to)} : BookPlace{from.file, 0};
}

double partHeard(const QList<double> &lengths, BookPlace at) {
    if (lengths.isEmpty())
        return 0;
    double part = 0;
    if (std::all_of(lengths.begin(), lengths.end(), [](double l) { return l > 0; })) {
        const double all = std::accumulate(lengths.begin(), lengths.end(), 0.0);
        part = (std::accumulate(lengths.begin(), lengths.begin() + std::clamp<qsizetype>(at.file, 0, lengths.size()), 0.0) + at.at) / all;
    } else {
        const double length = lengths.value(at.file);
        part = (at.file + (length > 0 ? std::min(1.0, at.at / length) : 0)) / lengths.size();
    }
    return std::clamp(part, 0.0, 1.0);
}

} // namespace sc::local
