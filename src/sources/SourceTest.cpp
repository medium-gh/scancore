#include "SourceTest.h"

#include "core/Http.h"
#include "core/ImageCache.h"
#include "extensions/AnimeSource.h"
#include "sources/addons/Addon.h"
#include "sources/anime/Registry.h"
#include "sources/comics/Registry.h"
#include "sources/novels/Registry.h"
#include "sources/servers/Servers.h"

#include <QElapsedTimer>
#include <QObject>
#include <QRegularExpression>
#include <QStringList>

namespace sc::sourcetest {

namespace {

// How many titles are tried until one has chapters: some have none.
constexpr int kTitles = 3;

class Steps {
public:
    Steps(const QStringList &names, const Told &told) : m_told(told) {
        for (const auto &name : names)
            m_rows.append(QVariantMap{{"step", name}, {"state", QStringLiteral("left")}});
    }

    // Does one and keeps how it went; `work` says how much came. Whether
    // anything did.
    bool operator()(const char *name, const std::function<int()> &work) {
        const auto at = std::find_if(m_rows.begin(), m_rows.end(), [&](const QVariant &row) { return row.toMap().value("step").toString() == QLatin1String(name); });
        if (at == m_rows.end())
            return false;
        auto row = at->toMap();
        const auto say = [&](const char *state) {
            row.insert("state", QLatin1String(state));
            *at = row;
            if (m_told)
                m_told(m_rows);
        };
        say("busy");
        QElapsedTimer clock;
        clock.start();
        const char *state = "failed";
        try {
            const int count = work();
            row.insert("count", count);
            state = count > 0 ? "ok" : "none";
        } catch (const Error &e) {
            if (e.status() == 499)
                throw;
            row.insert("error", e.message());
            row.insert("verifyUrl", e.verifyUrl());
        } catch (const std::exception &e) {
            row.insert("error", QString::fromUtf8(e.what()));
        }
        if (CancelScope::cancelled())
            throw Error(QStringLiteral("Cancelled"), 499);
        row.insert("ms", clock.elapsed());
        say(state);
        return qstrcmp(state, "ok") == 0;
    }

    QVariantList rows() const { return m_rows; }

private:
    QVariantList m_rows;
    Told m_told;
};

// The first of the titles that gives a list, the last one's failure when none
// does.
template <typename T, typename Item>
QList<T> firstList(const QList<Item> &titles, const std::function<QList<T>(const Item &)> &ask) {
    for (qsizetype i = 0; i < titles.size() && i < kTitles; ++i)
        try {
            if (const auto list = ask(titles[i]); !list.isEmpty())
                return list;
        } catch (const Error &e) {
            if (e.status() == 499 || i + 1 >= std::min<qsizetype>(titles.size(), kTitles))
                throw;
        }
    return {};
}

} // namespace

QString words(const QString &title) {
    static const QRegularExpression marks(QStringLiteral(R"(^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$)"));
    QStringList out;
    for (auto word : title.simplified().split(QLatin1Char(' '))) {
        word.remove(marks);
        if (!word.isEmpty() && out.size() < 2)
            out.append(word);
    }
    return out.isEmpty() ? QStringLiteral("a") : out.join(QLatin1Char(' '));
}

QVariantList run(comics::Source &source, const Told &told) {
    Steps step({"popular", "search", "details", "chapters", "pages", "picture"}, told);
    QList<comics::Summary> found;
    step("popular", [&] {
        found = source.browse(QStringLiteral("popular"), 1).items;
        return int(found.size());
    });
    step("search", [&] {
        const auto hits = source.search(words(found.isEmpty() ? QString() : found.first().title));
        if (found.isEmpty())
            found = hits;
        return int(hits.size());
    });
    if (found.isEmpty())
        return step.rows();
    step("details", [&] {
        const auto d = source.details(found.first().url);
        return d && (!d->title.isEmpty() || !d->description.isEmpty() || !d->cover.isEmpty()) ? 1 : 0;
    });
    QList<comics::Chapter> chapters;
    if (!step("chapters", [&] {
            chapters = firstList<comics::Chapter, comics::Summary>(found, [&](const comics::Summary &s) { return source.chapters(s.url); });
            return int(chapters.size());
        }))
        return step.rows();
    // (The newest one may be locked, the oldest one taken down.)
    QList<comics::Panel> pages;
    if (!step("pages", [&] {
            const QList<comics::Chapter> ends = chapters.size() > 1 ? QList{chapters.first(), chapters.last()} : QList{chapters.first()};
            pages = firstList<comics::Panel, comics::Chapter>(ends, [&](const comics::Chapter &c) { return source.panels(c.url, c.title); });
            return int(pages.size());
        }))
        return step.rows();
    step("picture", [&] { return ImageCache::fetch(pages.first().url, source.imageReferer()).isEmpty() ? 0 : 1; });
    return step.rows();
}

QVariantList run(novels::Source &source, const Told &told) {
    Steps step({"popular", "search", "chapters", "text"}, told);
    QList<novels::Book> found;
    step("popular", [&] {
        if (source.canBrowse())
            found = source.browse(QStringLiteral("popular"), 1, {}, {}).items;
        else
            for (const auto &shelf : source.discover())
                found += shelf.books;
        return int(found.size());
    });
    step("search", [&] {
        const auto hits = source.search(words(found.isEmpty() ? QString() : found.first().title));
        if (found.isEmpty())
            found = hits;
        return int(hits.size());
    });
    if (found.isEmpty())
        return step.rows();
    QList<novels::ChapterRef> chapters;
    if (!step("chapters", [&] {
            chapters = firstList<novels::ChapterRef, novels::Book>(found, [&](const novels::Book &b) {
                QList<novels::ChapterRef> list;
                source.book(b.url, list);
                return list;
            });
            return int(chapters.size());
        }))
        return step.rows();
    step("text", [&] {
        QString title;
        return int(source.chapter(chapters.first().url, title).size());
    });
    return step.rows();
}

// `known`: something to ask it about when it lists nothing itself.
static bool shows(ext::AnimeSource &source, Steps &step, const QString &known = {}) {
    QList<ext::AnimeItem> found;
    step("popular", [&] {
        found = source.browse(QStringLiteral("popular"), 1).items;
        return int(found.size());
    });
    step("search", [&] {
        const auto hits = source.search(words(found.isEmpty() ? QString() : found.first().title));
        if (found.isEmpty())
            found = hits;
        return int(hits.size());
    });
    if (found.isEmpty() && !known.isEmpty()) {
        ext::AnimeItem item;
        item.url = known;
        found.append(item);
    }
    if (found.isEmpty())
        return false;
    step("details", [&] { return source.details(found.first().url, found.first().title, found.first().seasons).isEmpty() ? 0 : 1; });
    QList<QJsonObject> episodes;
    if (!step("episodes", [&] {
            episodes = firstList<QJsonObject, ext::AnimeItem>(found, [&](const ext::AnimeItem &item) {
                auto of = item;
                if (item.seasons)
                    if (const auto seasons = source.seasons(item.url, item.title); !seasons.isEmpty())
                        of = seasons.first();
                QList<QJsonObject> list;
                for (const auto &v : source.episodes(of.url, of.title))
                    list.append(v.toObject());
                return list;
            });
            return int(episodes.size());
        }))
        return false;
    return step("videos", [&] {
        const auto first = episodes.first();
        int videos = 0, asked = 0;
        const auto hosters = source.hosters(first.value(QStringLiteral("url")).toString(), first.value(QStringLiteral("name")).toString());
        for (const auto &v : hosters)
            videos += int(v.toObject().value(QStringLiteral("videos")).toArray().size());
        for (const auto &v : hosters) {
            const auto hoster = v.toObject();
            if (videos > 0 || asked >= kTitles)
                break;
            if (!hoster.value(QStringLiteral("lazy")).toBool())
                continue;
            ++asked;
            try {
                videos += int(source.hosterVideos(hoster.value(QStringLiteral("id")).toString()).size());
            } catch (const Error &e) {
                if (e.status() == 499 || asked >= kTitles)
                    throw;
            }
        }
        return videos;
    });
}

QVariantList run(ext::AnimeSource &source, const Told &told) {
    Steps step({"popular", "search", "details", "episodes", "videos"}, told);
    shows(source, step);
    return step.rows();
}

// Only what an add-on offers is asked of it, about a film everybody knows
// when it has no catalogue.
static QVariantList runAddon(const servers::Server &server, ext::AnimeSource &source, const Told &told) {
    const auto about = addons::about(server, addons::manifest(server, true));
    if (about.value("needsSetup").toBool())
        throw Error(QObject::tr("Set this add-on up first, then paste the address it gives you."), 428);
    if (!about.value("usable").toBool())
        throw Error(about.value("peerToPeer").toBool() ? QObject::tr("This add-on only offers peer-to-peer streams, which SCANCORE does not play.")
                                                       : QObject::tr("This add-on has nothing SCANCORE can use."), 422);
    const auto film = QStringLiteral("tt0111161");
    bool lists = false, searches = false;
    for (const auto &v : about.value("catalogues").toList()) {
        const auto c = v.toMap();
        lists = lists || c.value("on").toBool();
        searches = searches || (c.value("on").toBool() && c.value("searches").toBool());
    }
    const bool streams = about.value("streams").toBool(), subtitles = about.value("subtitles").toBool();
    QStringList names;
    if (lists)
        names << QStringLiteral("popular");
    if (searches)
        names << QStringLiteral("search");
    if (lists)
        names << QStringLiteral("details");
    if (streams)
        names << QStringLiteral("episodes") << QStringLiteral("videos");
    if (subtitles)
        names << QStringLiteral("subtitles");
    Steps step(names, told);
    if (lists || streams)
        shows(source, step, streams ? source.byIds({{"imdb", film}}, QStringLiteral("movie"), 0) : QString());
    if (subtitles)
        step("subtitles", [&] { return addons::subtitlesOf(server, QStringLiteral("movie"), film); });
    return step.rows();
}

QVariantList run(const QString &key, const Told &told) {
    if (const auto source = comics::Registry::byKey(key))
        return run(*source, told);
    if (const auto source = novels::Registry::byKey(key))
        return run(*source, told);
    if (const auto source = anime::Registry::byKey(key)) {
        if (const auto server = key.startsWith(QLatin1String("aniyomi:server-")) ? servers::byId(key.mid(15)) : std::nullopt;
            server && server->kind == QLatin1String("addon"))
            return runAddon(*server, *source, told);
        return run(*source, told);
    }
    throw Error(QObject::tr("That source is switched off."), 404);
}

} // namespace sc::sourcetest
