#include "Moved.h"

#include "Ebooks.h"
#include "Local.h"
#include "LocalVideos.h"

#include "core/Database.h"
#include "core/Migration.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QHash>
#include <QMutex>
#include <QSet>
#include <QUrl>

#ifdef Q_OS_ANDROID
#include <QCoreApplication>
#include <QJniObject>
#endif

#include <algorithm>

namespace sc::local {

namespace {

const auto kPrints = QStringLiteral("local.prints");
// More than this is somebody's whole disk: nothing is guessed there.
constexpr int kMostLooked = 6000;

QString suffixOf(const QString &name) { return name.section(QLatin1Char('.'), -1).toLower(); }
bool isContent(const QString &path) { return path.startsWith(QLatin1String("content:")); }
QString enc(const QString &s) { return QString::fromLatin1(QUrl::toPercentEncoding(s)); }
QString addressOf(const QString &path) { return isContent(path) ? path : QUrl::fromLocalFile(path).toString(); }

bool exists(const QString &path) {
#ifdef Q_OS_ANDROID
    if (isContent(path)) {
        const auto name = QJniObject::callStaticObjectMethod("com/mediumdev/scancore/Folders", "name",
                                                             "(Landroid/content/Context;Ljava/lang/String;)Ljava/lang/String;",
                                                             QNativeInterface::QAndroidApplication::context().object(),
                                                             QJniObject::fromString(path).object<jstring>());
        return name.isValid() && !name.toString().isEmpty();
    }
#endif
    return QFileInfo::exists(path);
}

// Names and sizes of what a folder holds; of chapters that are folders
// themselves, what the first three hold. Empty when nothing in it has a size:
// "Chapter 1" to "Chapter 9" alone could be anybody's.
QString insideOf(const QString &dir) {
    QStringList lines;
    bool sized = false;
    int deep = 0;
    auto list = entries(dir);
    std::sort(list.begin(), list.end(), [](const Entry &a, const Entry &b) { return a.name < b.name; });
    const auto put = [&](const Entry &e, const QString &before) {
        lines.append(before + e.name + QLatin1Char('\t') + (e.dir ? QStringLiteral("-") : QString::number(e.size)));
        sized = sized || (!e.dir && e.size > 0);
    };
    for (const auto &e : std::as_const(list)) {
        put(e, {});
        if (!e.dir || ++deep > 3)
            continue;
        auto more = entries(e.path);
        std::sort(more.begin(), more.end(), [](const Entry &a, const Entry &b) { return a.name < b.name; });
        for (const auto &m : std::as_const(more))
            put(m, e.name + QLatin1Char('/'));
    }
    if (!sized)
        return {};
    return QString::fromLatin1(QCryptographicHash::hash(lines.join(QLatin1Char('\n')).toUtf8(), QCryptographicHash::Sha1).toHex().left(24));
}

bool fits(const Print &gone, const Print &fresh) {
    if (gone.dir != fresh.dir)
        return false;
    if (gone.dir)
        return !gone.inside.isEmpty() && gone.inside == fresh.inside;
    // (A card's clock counts in steps of two seconds.)
    const bool sameTime = gone.modified > 0 && fresh.modified > 0 && qAbs(gone.modified - fresh.modified) <= 2;
    return gone.size > 0 && gone.size == fresh.size && suffixOf(gone.name) == suffixOf(fresh.name) && (sameTime || gone.name == fresh.name);
}

// One of the library's own titles: its row, what it is and where.
struct Own {
    QString id;
    QString media;
    QString title;
    QString path;
    QString address; // as it stands in the row's texts
    QString link;    // a video's: "film/" or "show/"
};

QList<Own> ownTitles() {
    QList<Own> out;
    for (const auto &value : Database::query(QStringLiteral(
             "SELECT s.id, s.media, s.title, s.source_url FROM series s WHERE s.source IN ('local', ?) AND "
             "(EXISTS (SELECT 1 FROM library l WHERE l.series_id = s.id) OR EXISTS (SELECT 1 FROM progress p WHERE p.series_id = s.id))"),
                                             {kVideosKey})) {
        const auto row = value.toMap();
        Own own{row.value(QStringLiteral("id")).toString(), row.value(QStringLiteral("media")).toString(), row.value(QStringLiteral("title")).toString(), {}, {}, {}};
        const auto url = row.value(QStringLiteral("source_url")).toString();
        if (own.media == QLatin1String("anime")) {
            const auto link = url.mid(kVideosKey.size() + 1);
            own.link = link.section(QLatin1Char('/'), 0, 0);
            // (Files side by side that go together by name have no one place.)
            if (own.link != QLatin1String("film") && own.link != QLatin1String("show"))
                continue;
            own.address = link.section(QLatin1Char('/'), 1);
            own.path = QUrl::fromPercentEncoding(own.address.toUtf8());
        } else {
            own.address = url;
            own.path = isContent(url) ? url : QUrl(url).toLocalFile();
        }
        if (!own.path.isEmpty())
            out.append(own);
    }
    return out;
}

// The chosen folder a path is in; nothing for a file opened on its own.
QString rootOf(const QString &path, const QStringList &roots) {
    for (const auto &root : roots) {
        if (isContent(root) && isContent(path)) {
            // (An address inside a chosen folder names that folder first.)
            const auto tree = root.section(QLatin1String("/document/"), 0, 0);
            if (path.startsWith(tree + QLatin1Char('/')))
                return root;
        } else if (path.startsWith(QDir::cleanPath(root) + QLatin1Char('/'))) {
            return root;
        }
    }
    return {};
}

// Everything of its kind a folder offers, as its source lists it.
void offered(const QString &dir, const QString &media, int deeper, QList<Entry> &out, int &looked) {
    for (const auto &e : entries(dir)) {
        if (++looked > kMostLooked)
            return;
        const bool wanted = media == QLatin1String("comic") ? e.dir || isPagesFile(e.name)
                          : media == QLatin1String("novel") ? !e.dir && (isEpub(e.name) || isEbook(e.name))
                                                            : e.dir || isVideo(e.name);
        if (wanted)
            out.append(e);
        if (e.dir && deeper > 0)
            offered(e.path, media, deeper - 1, out, looked);
    }
}

} // namespace

Print printOf(const QString &path, const QString &name, bool dir, qint64 size, qint64 modified) {
    return {path, name, dir, dir ? -1 : size, modified, dir ? insideOf(path) : QString()};
}

QList<QPair<int, int>> samePlaces(const QList<Print> &gone, const QList<Print> &fresh) {
    QHash<int, int> of, times;
    for (int i = 0; i < gone.size(); ++i) {
        int found = -1, n = 0;
        for (int j = 0; j < fresh.size(); ++j)
            if (fits(gone[i], fresh[j])) {
                found = j;
                ++n;
                ++times[j];
            }
        if (n == 1)
            of.insert(i, found);
    }
    QList<QPair<int, int>> out;
    for (int i = 0; i < gone.size(); ++i)
        if (const auto it = of.constFind(i); it != of.cend() && times.value(*it) == 1)
            out.append({i, *it});
    return out;
}

QList<QPair<QString, QString>> followMoves() {
    static QMutex one;
    QMutexLocker lock(&one);
    QList<QPair<QString, QString>> moved;
    const auto pages = folders(), videos = videoFolders();
    if (pages.isEmpty() && videos.isEmpty())
        return moved;
    const auto titles = ownTitles();
    if (titles.isEmpty())
        return moved;
    const auto before = Database::pref(kPrints).toMap();
    QVariantMap prints;
    QSet<QString> known;
    QHash<QString, bool> readable;
    QHash<QString, QList<Own>> gone; // by media
    // Android's folders are slow to list: each once, however many are in it.
    QHash<QString, QHash<QString, Entry>> listed; // by media and folder
    for (const auto &own : titles) {
        const auto root = rootOf(own.path, own.media == QLatin1String("anime") ? videos : pages);
        const auto kept = before.value(own.id).toMap();
        if (exists(own.path)) {
            known.insert(own.path);
            if (root.isEmpty())
                continue;
            // (A folder's is taken again when something in it changed; what
            // Android's folders hold is only looked at once a week.)
            const QFileInfo info(own.path);
            const bool content = isContent(own.path);
            const qint64 now = QDateTime::currentSecsSinceEpoch();
            const qint64 stamp = content ? now / (7 * 86400) : info.lastModified().toSecsSinceEpoch();
            if (kept.value(QStringLiteral("stamp")).toLongLong() == stamp && kept.value(QStringLiteral("path")).toString() == own.path) {
                prints.insert(own.id, kept);
                continue;
            }
            Print print;
            if (content) {
                // Its size and time are in its folder's list alone.
                const auto key = own.media + QLatin1Char('\n') + root;
                if (!listed.contains(key)) {
                    QList<Entry> list;
                    int looked = 0;
                    offered(root, own.media, own.media == QLatin1String("comic") ? 0 : 1, list, looked);
                    QHash<QString, Entry> byPath;
                    for (const auto &e : std::as_const(list))
                        byPath.insert(e.path, e);
                    listed.insert(key, byPath);
                }
                if (const auto e = listed.value(key).value(own.path); !e.path.isEmpty())
                    print = printOf(e.path, e.name, e.dir, e.size, e.modified);
            } else {
                print = printOf(own.path, info.fileName(), info.isDir(), info.size(), info.lastModified().toSecsSinceEpoch());
            }
            if (!print.path.isEmpty())
                prints.insert(own.id, QVariantMap{{"path", own.path}, {"name", print.name}, {"dir", print.dir}, {"size", print.size},
                                                  {"modified", print.modified}, {"inside", print.inside}, {"stamp", stamp}});
            continue;
        }
        if (kept.isEmpty() || root.isEmpty())
            continue;
        // Kept for as long as it is away: it may come back, or turn up.
        prints.insert(own.id, kept);
        if (!readable.contains(root))
            readable.insert(root, !entries(root).isEmpty());
        if (readable.value(root))
            gone[own.media].append(own);
    }
    for (auto it = gone.cbegin(); it != gone.cend(); ++it) {
        const auto &media = it.key();
        QList<Entry> list;
        int looked = 0;
        for (const auto &root : media == QLatin1String("anime") ? videos : pages)
            offered(root, media, media == QLatin1String("comic") ? 0 : media == QLatin1String("novel") ? 1 : 2, list, looked);
        if (looked > kMostLooked)
            continue;
        QList<Print> was, is;
        bool dirs = false;
        for (const auto &own : it.value()) {
            const auto p = prints.value(own.id).toMap();
            was.append({own.path, p.value(QStringLiteral("name")).toString(), p.value(QStringLiteral("dir")).toBool(), p.value(QStringLiteral("size")).toLongLong(),
                        p.value(QStringLiteral("modified")).toLongLong(), p.value(QStringLiteral("inside")).toString()});
            dirs = dirs || was.last().dir;
        }
        for (const auto &e : std::as_const(list))
            if (!known.contains(e.path) && (!e.dir || dirs))
                is.append(printOf(e.path, e.name, e.dir, e.size, e.modified));
        for (const auto &[from, to] : samePlaces(was, is)) {
            const auto &own = it.value()[from];
            const auto &now = is[to];
            const auto address = own.link.isEmpty() ? addressOf(now.path) : enc(now.path);
            auto id = own.id;
            id.replace(own.address, address);
            if (id == own.id || !migration::readdress(own.id, id, own.address, address, own.title == titleFrom(was[from].name) ? titleFrom(now.name) : QString()))
                continue;
            moved.append({own.id, id});
            auto print = prints.take(own.id).toMap();
            print.insert(QStringLiteral("path"), now.path);
            print.insert(QStringLiteral("name"), now.name);
            print.insert(QStringLiteral("stamp"), 0);
            prints.insert(id, print);
        }
    }
    if (prints != before)
        Database::setPref(kPrints, prints);
    return moved;
}

} // namespace sc::local
