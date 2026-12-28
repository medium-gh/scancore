#include "SourceFilter.h"
#include "Comics.h"
#include "ShelfCache.h"
#include "SourceFeed.h"
#include "sources/servers/Servers.h"
#include "sources/addons/Addon.h"

#include "App.h"
#include "core/QuietSites.h"
#include "core/ChapterMerge.h"
#include "core/Profiles.h"
#include "Downloads.h"
#include "Extensions.h"
#include "Importer.h"
#include "Library.h"
#include "Resolve.h"
#include "core/Database.h"
#include "core/ImageCache.h"
#include "core/Parallel.h"
#include "core/Text.h"
#include "extensions/ExtensionSource.h"
#include "extensions/Host.h"
#include "sources/Manifest.h"
#include "sources/catalogue/Catalogue.h"
#include "extensions/AnimeSource.h"
#include "sources/anime/Registry.h"
#include "sources/comics/Registry.h"
#include "sources/novels/Registry.h"

#include <QObject>
#include <QCache>
#include <optional>
#include <QCryptographicHash>
#include <QDateTime>
#include <QElapsedTimer>
#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkInformation>
#include <QMutex>
#include <QSet>
#include <QUrlQuery>

namespace sc {

using namespace sc::comics;

namespace {

QMutex g_searchMutex;
struct CachedSearch {
    QVariantMap result;
    qint64 created = QDateTime::currentSecsSinceEpoch();
};
QCache<QString, CachedSearch> g_searches(40);

// A source whose extension is not here: its name when a repository lists it.
QString missingName(const QString &key) {
    if (const auto offered = ext::Manager::offered(key))
        return offered->source.name;
    const auto named = Importer::nameOf(key);
    return named.isEmpty() ? key : named;
}

std::shared_ptr<Source> requireSource(const QString &url) {
    auto source = Registry::forUrl(url);
    if (!source) {
        if (const auto wrapped = ext::unwrapUrl(url))
            throw Error(QObject::tr("The comic extension for %1 is missing. Reinstall it in Extensions or migrate this title.").arg(missingName(wrapped->key)), ext::kSourceMissing);
        const QString host = QUrl(url).host();
        if (host.isEmpty())
            throw Error(QObject::tr("Could not identify the comic source for this title. Check installed extensions or open it from its source."));
        throw Error(QObject::tr("Could not identify a unique comic source for %1. Check installed extensions or open this title from its source.").arg(host));
    }
    if (!source->enabled() && source->isExtension())
        throw Error(source->config().disabledReason.isEmpty()
                        ? QStringLiteral("%1 is off. Enable it in Extensions.").arg(source->label())
                        : source->config().disabledReason);
    return source;
}

// Exact title, then prefix, then all words, then the rest, preserving each
// source's own order within a tier.
int relevance(const QString &title, const QString &query) {
    const auto t = normalizedTitle(title);
    const auto q = normalizedTitle(query);
    if (t == q)
        return 0;
    if (t.startsWith(q))
        return 1;
    const auto words = q.split(QLatin1Char(' '), Qt::SkipEmptyParts);
    if (std::all_of(words.begin(), words.end(), [&](const QString &w) { return t.contains(w); }))
        return 2;
    return 3;
}

// Settings → Sources can limit "All sources" to one content language;
// empty (the default) searches every language. Files on this device are
// always searched.
QString searchLanguage() {
    return Database::pref("setting.englishOnlySources").toBool() ? QString() : Database::pref(QStringLiteral("setting.sourceLanguages")).toString();
}

bool inSearchLanguage(const Source &source, const QString &language) {
    // Files on this device and the reader's own servers are in any language.
    return language.isEmpty() || source.key() == QLatin1String("local") || source.language() == QLatin1String("*") ||
           source.language().section(QLatin1Char('-'), 0, 0) == language;
}

QVariantList chaptersToUnits(const QList<Chapter> &chapters) {
    QVariantList units;
    for (const auto &c : chapters) {
        auto map = c.toMap();
        map.insert(QStringLiteral("key"), c.url);
        units.append(map);
    }
    return units;
}

} // namespace

namespace {

QVariantMap sourceRow(const std::shared_ptr<comics::Source> &source) {
    return QVariantMap{{"key", source->key()},
                               {"label", source->label()},
                               {"enabled", source->enabled()},
                               {"disabledReason", source->config().disabledReason},
                               {"nsfw", source->config().nsfw},
                               {"language", source->language()},
                               {"languageName", languageName(source->language())},
                               {"base", source->config().base},
                               {"hasLatest", source->hasLatest()},
                               {"canBrowse", source->canBrowse()},
                               {"browseLatest", source->hasLatestListing()},
                               {"extension", source->key().contains(QLatin1Char(':'))}};
}

} // namespace

QVariantList Comics::sources() const {
    QVariantList out;
    for (const auto &source : Registry::all())
        out.append(sourceRow(source));
    App::pinnedFirst(out);
    return out;
}

QVariantList Comics::builtinSources() const {
    QVariantList out;
    for (const auto &source : Registry::all())
        if (!source->key().contains(QLatin1Char(':')))
            out.append(sourceRow(source));
    App::pinnedFirst(out);
    return out;
}

QStringList Comics::sourceKeys() const {
    QStringList out;
    for (const auto &source : Registry::all())
        out.append(source->key());
    return out;
}

QVariantList Comics::languages() const {
    const SourceFilter filter;
    QVariantList out;
    QSet<QString> seen;
    for (const auto &source : Registry::all())
        if (filter.allows(source->key(), source->language(), source->config().nsfw) && source->enabled() &&
            source->key() != QLatin1String("local") && !seen.contains(source->language())) {
            seen.insert(source->language());
            out.append(QVariantMap{{"value", source->language()}, {"label", languageName(source->language())}});
        }
    return out;
}

QString Comics::sourceLabel(const QString &key) const {
    auto source = Registry::byKey(key);
    return source ? source->label() : missingName(key);
}

QString Comics::sourceForUrl(const QString &url) const {
    auto source = Registry::forUrl(url);
    return source ? source->key() : QString();
}

QString Comics::seriesId(const QString &url) const {
    return Library::idFor(QStringLiteral("comic"), sourceForUrl(url), url);
}

Task *Comics::webUrl(const QString &url) {
    return Task::run([url]() -> QVariant {
        if (url.startsWith(QLatin1String("http")))
            return url;
        if (auto extension = std::dynamic_pointer_cast<ext::ExtensionSource>(Registry::forUrl(url)))
            return extension->webUrl(url);
        throw Error(QStringLiteral("This series has no page on the web."));
    });
}

QString Comics::imageReferer(const QString &url) const {
    auto source = Registry::forUrl(url);
    return source ? source->imageReferer() : QString();
}

bool Comics::pageHere(const QString &url) const {
    if (url.isEmpty())
        return false;
    for (const auto *own : {"file:", "content:", "/", "pdfpage:"})
        if (url.startsWith(QLatin1String(own)))
            return true;
    return !ImageCache::cachedPath(url).isEmpty();
}

void Comics::prefetch(const QVariantList &panels, const QString &referer, int count) {
    const auto *network = QNetworkInformation::instance();
    if (count <= 0 || (network && (network->isMetered() ||
                                   network->transportMedium() == QNetworkInformation::TransportMedium::Cellular)))
        return;
    QStringList urls;
    for (const auto &value : panels.mid(0, count))
        urls.append(value.toMap().value(QStringLiteral("url")).toString());
    runInBackground([urls, referer] {
        for (const auto &url : urls)
            if (!url.startsWith(QLatin1String("file:")) && !url.startsWith(QLatin1String("content:")))
                try {
                    ImageCache::fetch(url, referer);
                } catch (const Error &) {
                }
    });
}

Task *Comics::search(const QString &query, const QString &only) {
    if (only == QLatin1String("local"))
        Library::instance()->followOwnFiles();
    const auto q = query.simplified();
    // "extensions": the installed extensions' sources only (beside a
    // catalogue search, which has none of them).
    const bool extensionsOnly = only == QLatin1String("extensions");
    // "pick:key,key": the sources chosen for a selective search, in any
    // language (they were picked by name).
    const bool picked = only.startsWith(QLatin1String("pick:"));
    const auto pickedList = picked ? only.mid(5).split(QLatin1Char(','), Qt::SkipEmptyParts) : QStringList();
    const QSet<QString> pickedKeys(pickedList.begin(), pickedList.end());
    const auto language = only == QLatin1String("all") || extensionsOnly ? searchLanguage() : QString();
    const SourceFilter filter;
    const auto cacheKey = filter.searchKey(q, only, language, contentLanguage(), Extensions::instance()->revision(), profiles::maturity());
    {
        QMutexLocker lock(&g_searchMutex);
        if (auto *hit = g_searches.object(cacheKey);
            hit && QDateTime::currentSecsSinceEpoch() - hit->created < 180)
            return Task::resolved(hit->result);
    }
    return Task::run([q, only, language, filter, cacheKey, extensionsOnly, picked, pickedKeys]() -> QVariant {
        // Files on this device are listed without a search.
        if (q.isEmpty() && only != QLatin1String("local"))
            return QVariantMap{{"comics", QVariantList()}, {"providers", QVariantList()}};
        QList<std::shared_ptr<Source>> selected;
        for (const auto &source : Registry::all())
            if (filter.allows(source->key(), source->language(), source->config().nsfw) && source->enabled() && (only == QLatin1String("all") ? inSearchLanguage(*source, language)
                                      : extensionsOnly ? source->isExtension() && inSearchLanguage(*source, language)
                                      : picked         ? pickedKeys.contains(source->key())
                                                       : source->key() == only))
                selected.append(source);
        if (selected.isEmpty() && extensionsOnly)
            return QVariantMap{{"comics", QVariantList()}, {"providers", QVariantList()}};
        if (selected.isEmpty() && picked)
            throw Error(QObject::tr("None of the sources you chose is on. Choose others, or switch them on in Extensions."));
        if (selected.isEmpty())
            throw Error(QObject::tr("That source is unavailable."));

        // Many sites at once: a browser check waits for its button (for as
        // long as that source's call runs, past this search's time limit).
        const bool many = selected.size() > 1;
        QList<std::function<QList<Summary>()>> jobs;
        for (const auto &source : selected)
            jobs.append([source, q, many] {
                std::optional<QuietSite> quiet;
                if (many)
                    quiet.emplace(source->config().base);
                return source->search(q);
            });

        struct Ranked {
            int tier;
            bool preferred;
            int order;
            Summary item;
        };
        const auto wantedLanguage = contentLanguage();
        QList<Ranked> ranked;
        QList<QVariantMap> providerAt(selected.size());
        QSet<QString> seen;
        bool anyOk = false;
        // Equally good titles in the content language first.
        const auto snapshot = [&] {
            auto order = ranked;
            std::stable_sort(order.begin(), order.end(), [](const Ranked &a, const Ranked &b) {
                if (a.tier != b.tier)
                    return a.tier < b.tier;
                if (a.preferred != b.preferred)
                    return a.preferred;
                return a.order < b.order;
            });
            QVariantList comics;
            comics.reserve(order.size());
            for (const auto &r : order) {
                auto map = r.item.toMap();
                map.insert(QStringLiteral("id"), Library::idFor(QStringLiteral("comic"), r.item.source, r.item.url));
                map.insert(QStringLiteral("media"), QStringLiteral("comic"));
                map.insert(QStringLiteral("sourceUrl"), r.item.url);
                if (const auto source = Registry::byKey(r.item.source)) {
                    map.insert(QStringLiteral("sourceLabel"), source->label());
                    map.insert(QStringLiteral("referer"), source->imageReferer());
                } else {
                    map.insert(QStringLiteral("sourceLabel"), r.item.source);
                }
                comics.append(map);
            }
            QVariantList providers;
            int pending = 0;
            for (int i = 0; i < selected.size(); ++i) {
                if (providerAt[i].isEmpty()) {
                    ++pending;
                    providers.append(QVariantMap{{"source", selected[i]->key()}, {"label", selected[i]->label()}, {"pending", true}});
                } else {
                    providers.append(providerAt[i]);
                }
            }
            return QVariantMap{{"comics", comics}, {"providers", providers}, {"pending", pending}};
        };
        // Results show source by source as they come in, a few times a
        // second at most so the grid is not rebuilt for every answer.
        QElapsedTimer sinceReport;
        sinceReport.start();
        int answered = 0;
        parallelEach<QList<Summary>>(jobs, 20000, [&](int i, const Outcome<QList<Summary>> &r) {
            ++answered;
            providerAt[i] = QVariantMap{{"source", selected[i]->key()},
                                        {"label", selected[i]->label()},
                                        {"ok", r.ok()},
                                        {"count", r.ok() ? r.value->size() : 0},
                                        {"error", r.error},
                                        {"verifyUrl", r.verifyUrl}};
            if (r.ok()) {
                anyOk = true;
                int order = 0;
                for (const auto &item : *r.value) {
                    if (item.title.isEmpty() || item.url.isEmpty() || seen.contains(item.url))
                        continue;
                    seen.insert(item.url);
                    ranked.append({relevance(item.title, q), baseLanguage(selected[i]->language()) == wantedLanguage, order++, item});
                }
            }
            if (answered < selected.size() && r.ok() && !r.value->isEmpty() && (answered == 1 || sinceReport.elapsed() > 250)) {
                Task::report(snapshot());
                sinceReport.restart();
            }
        });
        // One source: its own reason (a browser check, a site that is down).
        if (!anyOk && selected.size() == 1 && !providerAt[0].value(QStringLiteral("error")).toString().isEmpty())
            throw Error(providerAt[0].value(QStringLiteral("error")).toString(), 0, providerAt[0].value(QStringLiteral("verifyUrl")).toString());
        if (!anyOk)
            throw Error(QObject::tr("Comic sources are unavailable right now. Check your connection and try again."));
        const auto result = snapshot();
        QMutexLocker lock(&g_searchMutex);
        g_searches.insert(cacheKey, new CachedSearch{result});
        return result;
    });
}

namespace {

// (Of a description its first lines are enough: whole ones were a quarter of
// what a page of lists weighs.)
QVariantList entryMaps(const QList<catalogue::Entry> &entries) {
    QVariantList out;
    for (const auto &e : entries) {
        auto map = e.toMap();
        if (e.description.size() > 480)
            map.insert(QStringLiteral("description"), e.description.left(480) + QChar(0x2026));
        out.append(map);
    }
    return out;
}

} // namespace

// Older Comick caches lack the original rating and can contain adult entries.
static QString cacheCatalogueKey(const QString &key) {
    return key == QLatin1String("comick") ? QStringLiteral("comick-v2") : key;
}

QVariantMap Comics::catalogShelves(const QString &media, bool mature, bool refresh) {
    auto catalogue = catalogue::forMedia(catalogue::chosen(media), media);
    if (!catalogue)
        return QVariantMap{{"catalog", QString()}, {"shelves", QVariantList()}};
    const auto cacheKey = QStringLiteral("catalogue3:%1:%2:%3").arg(cacheCatalogueKey(catalogue->key()), media, mature ? "all" : "sfw");
    if (auto cached = cachedShelf(cacheKey, refresh); cached && !cached->toMap().value("shelves").toList().isEmpty())
        return cached->toMap();
    QList<catalogue::Shelf> shelves;
    try {
        shelves = catalogue->shelves(media, mature);
        if (std::none_of(shelves.cbegin(), shelves.cend(), [](const auto &s) { return !s.entries.isEmpty(); }))
            throw Error(tr("%1 returned no titles.").arg(catalogue->label()));
    } catch (const Error &) {
        if (auto stale = Database::cacheGet(cacheKey, true)) {
            const auto result = QJsonDocument::fromJson(*stale).toVariant().toMap();
            if (!result.value("shelves").toList().isEmpty()) return result;
        }
        throw;
    }
    // Shelves that did not answer show their last copy, and the whole is
    // asked for again soon.
    const bool partial = std::any_of(shelves.cbegin(), shelves.cend(), [](const auto &s) { return s.missed; });
    QHash<QString, QVariant> last;
    if (partial)
        if (const auto stale = Database::cacheGet(cacheKey, true))
            for (const auto &shelf : QJsonDocument::fromJson(*stale).toVariant().toMap().value("shelves").toList())
                last.insert(shelf.toMap().value("key").toString(), shelf);
    QVariantList list;
    for (const auto &shelf : shelves) {
        if (!shelf.entries.isEmpty())
            list.append(QVariantMap{{"key", shelf.key}, {"items", entryMaps(shelf.entries)},
                                    {"more", shelf.more}, {"periods", shelf.periods}});
        else if (shelf.missed && last.contains(shelf.key))
            list.append(last.value(shelf.key));
    }
    const QVariantMap result{{"catalog", catalogue->key()}, {"label", catalogue->label()}, {"shelves", list}, {"partial", partial}};
    Database::cachePut(cacheKey, QJsonDocument::fromVariant(result).toJson(QJsonDocument::Compact), partial ? 120 : 1800);
    return result;
}

QVariantMap Comics::catalogListing(const QString &media, const QString &key, int page, bool mature, const QString &period) {
    auto catalogue = catalogue::forMedia(catalogue::chosen(media), media);
    if (!catalogue)
        throw Error(QStringLiteral("No catalogue is chosen. Pick one in Settings → Connections."));
    page = std::max(1, page);
    const auto cacheKey = QStringLiteral("catalogue-list:%1:%2:%3:%4:%5:%6")
                              .arg(cacheCatalogueKey(catalogue->key()), media, key, period, mature ? "all" : "sfw")
                              .arg(page);
    if (auto cached = Database::cacheGet(cacheKey))
        return QJsonDocument::fromJson(*cached).toVariant().toMap();
    const auto found = catalogue->list(media, key, page, mature, period);
    const QVariantMap result{{"items", entryMaps(found.entries)},
                             {"hasNext", found.hasNext},
                             {"catalog", catalogue->key()},
                             {"label", catalogue->label()}};
    Database::cachePut(cacheKey, QJsonDocument::fromVariant(result).toJson(QJsonDocument::Compact), 1800);
    return result;
}

QVariantMap Comics::catalogSearch(const QString &media, const QString &query, bool mature, const QVariantMap &filters,
                                  const QString &catalogKey) {
    auto catalogue = catalogue::forMedia(catalogKey.isEmpty() ? catalogue::chosen(media) : catalogKey, media);
    if (!catalogue)
        throw Error(QStringLiteral("No catalogue is chosen. Pick one in Settings → Connections."));
    const auto cacheKey = QStringLiteral("catalogue|%1|%2|%3|%4|%5")
                              .arg(catalogue->key(), media, query.toLower())
                              .arg(mature)
                              .arg(QString::fromUtf8(QJsonDocument::fromVariant(filters).toJson(QJsonDocument::Compact)));
    {
        QMutexLocker lock(&g_searchMutex);
        if (auto *hit = g_searches.object(cacheKey);
            hit && QDateTime::currentSecsSinceEpoch() - hit->created < 180)
            return hit->result;
    }
    const auto entries = catalogue->search(media, query, mature, filters);
    // Comics and novels pages read the list under their own name.
    QVariantMap result{{media == QLatin1String("novel") ? "books" : "comics", entryMaps(entries)},
                       {"providers", QVariantList()},
                       {"catalog", catalogue->key()},
                       {"label", catalogue->label()}};
    QMutexLocker lock(&g_searchMutex);
    g_searches.insert(cacheKey, new CachedSearch{result});
    return result;
}

QStringList Comics::catalogNames(const QVariantMap &item) {
    const auto entry = catalogue::Entry::fromMap(item);
    QStringList names{entry.title};
    if (auto catalogue = catalogue::byKey(entry.catalog))
        names += catalogue->names(entry);
    else
        names += entry.titles;
    return names;
}

Task *Comics::catalog(const QString &query, const QVariantMap &filters, const QString &catalogKey) {
    const auto q = query.simplified();
    const bool mature = App::instance()->settings().value(QStringLiteral("showNsfwSources")).toBool();
    const auto f = App::plain(filters).toMap();
    return Task::run([q, mature, f, catalogKey]() -> QVariant { return catalogSearch(QStringLiteral("comic"), q, mature, f, catalogKey); });
}

namespace {

// One of Comick's lists, through the cache (a day).
QJsonArray comickList(const QString &path) {
    const auto key = QStringLiteral("comick-list|") + path;
    if (const auto hit = Database::cacheGet(key))
        return QJsonDocument::fromJson(*hit).array();
    const auto response = Http::get(QUrl(QStringLiteral("https://api.comick.dev") + path),
                                    {{"Accept", "application/json"}, {"Referer", "https://comick.dev/"}});
    if (!response.ok()) {
        if (const auto stale = Database::cacheGet(key, true))
            return QJsonDocument::fromJson(*stale).array();
        throw Error(QObject::tr("%1 is unavailable right now (%2).").arg(QStringLiteral("Comick")).arg(response.status), response.status);
    }
    const auto list = response.json().array();
    if (!list.isEmpty())
        Database::cachePut(key, QJsonDocument(list).toJson(QJsonDocument::Compact), 86400);
    return list;
}

} // namespace

Task *Comics::comickGenres() {
    return Task::run([]() -> QVariant {
        QVariantList out;
        for (const auto &value : comickList(QStringLiteral("/genre/"))) {
            const auto g = value.toObject();
            out.append(QVariantMap{{"slug", g.value("slug").toString()},
                                   {"name", g.value("name").toString()},
                                   {"group", g.value("group").toString()},
                                   {"count", g.value("comic_count").toInt()}});
        }
        return out;
    });
}

Task *Comics::comickTags(bool all) {
    return Task::run([all]() -> QVariant {
        QVariantList out;
        for (const auto &value : comickList(all ? QStringLiteral("/category/") : QStringLiteral("/category/popular"))) {
            const auto t = value.toObject();
            const auto slug = t.value("slug").toString();
            if (slug.isEmpty())
                continue;
            out.append(QVariantMap{{"slug", slug}, {"title", t.value("title").toString()}, {"count", t.value("comic_count").toInt()}});
        }
        return out;
    });
}

Task *Comics::about(const QVariantMap &entry) {
    return Task::run([entry]() -> QVariant {
        return QVariantMap{{"series", catalogue::about(catalogue::Entry::fromMap(entry))}, {"chapters", QVariantList()}};
    });
}

namespace {

// A series' number on AniList (0: not known) and the name to ask for it by.
std::pair<int, QString> onAniList(const QVariantMap &series) {
    const auto extra = series.value(QStringLiteral("extra")).toMap();
    int anilistId = extra.value(QStringLiteral("anilist")).toInt();
    if (!anilistId && extra.value(QStringLiteral("catalog")).toString() == QLatin1String("anilist"))
        anilistId = extra.value(QStringLiteral("catalogId")).toInt();
    // (A catalogue's own entry, on no source.)
    if (!anilistId)
        anilistId = series.value(QStringLiteral("ids")).toMap().value(QStringLiteral("anilist")).toInt();
    auto title = extra.value(QStringLiteral("catalogTitle")).toString();
    if (title.isEmpty())
        title = series.value(QStringLiteral("title")).toString();
    return {anilistId, title};
}

} // namespace

Task *Comics::characters(const QVariantMap &series, const QString &media) {
    const auto extra = series.value(QStringLiteral("extra")).toMap();
    const auto there = onAniList(series);
    const int anilistId = there.first;
    const auto title = there.second;
    const bool comic = media == QLatin1String("comic");
    // Its Comick entry: noted with the series, or the catalogue's own.
    auto hid = comic ? extra.value(QStringLiteral("hid")).toString() : QString();
    if (hid.isEmpty() && comic)
        hid = series.value(QStringLiteral("ids")).toMap().value(QStringLiteral("comick")).toString();
    const auto slug = series.value(QStringLiteral("catalog")).toString() == QLatin1String("comick") ? series.value(QStringLiteral("slug")).toString() : QString();
    // Not for a file of one's own: its name is rarely the series'.
    if (series.value(QStringLiteral("source")).toString() == QLatin1String("local") && !anilistId && hid.isEmpty())
        return Task::run([]() -> QVariant { return QVariantList(); });
    return Task::run([media, anilistId, title, hid, slug]() -> QVariant { return catalogue::characters(media, anilistId, title, hid, slug); });
}

Task *Comics::characterAbout(const QString &link) {
    return Task::run([link]() -> QVariant { return catalogue::characterAbout(link); });
}

Task *Comics::findCharacters(const QString &query) {
    const bool mature = App::instance()->settings().value(QStringLiteral("showNsfwSources")).toBool();
    return Task::run([query, mature]() -> QVariant { return catalogue::findCharacters(query, mature); });
}

Task *Comics::related(const QVariantMap &series, const QString &media) {
    const bool mature = App::instance()->settings().value(QStringLiteral("showNsfwSources")).toBool();
    const auto there = onAniList(series);
    const int anilistId = there.first;
    const auto title = there.second;
    // Not for a file of one's own: its name is rarely the series'.
    if (series.value(QStringLiteral("source")).toString() == QLatin1String("local") && !anilistId)
        return Task::run([]() -> QVariant { return QVariantList(); });
    return Task::run([media, anilistId, title, mature]() -> QVariant {
        return entryMaps(catalogue::related(media, anilistId, title, mature));
    });
}

namespace {

QString forYouKey(const QVariantMap &entry) {
    return entry.value(QStringLiteral("catalog")).toString() + QLatin1Char(':') + entry.value(QStringLiteral("catalogId")).toString();
}

} // namespace

Task *Comics::forYou(const QString &media) {
    const bool mature = App::instance()->settings().value(QStringLiteral("showNsfwSources")).toBool();
    return Task::run([media, mature]() -> QVariant {
        // The series read most lately (a handful: each is one AniList
        // request a day at most), and every title already read or kept.
        const auto recent = Database::query(QStringLiteral(R"(
            SELECT s.id, s.title, s.source, s.extra, MAX(p.updated_at) AS at
            FROM series s JOIN progress p ON p.series_id = s.id
            WHERE s.media = ? GROUP BY s.id ORDER BY at DESC LIMIT 5
        )"),
                                            {media});
        QSet<QString> known;
        for (const auto &value : Database::query(QStringLiteral(R"(
                 SELECT title, extra FROM series WHERE media = ?
                 AND (id IN (SELECT series_id FROM library) OR id IN (SELECT series_id FROM progress))
             )"),
                                                 {media})) {
            const auto row = value.toMap();
            known.insert(normalizedTitle(row.value("title").toString()));
            const auto extra = QJsonDocument::fromJson(row.value("extra").toByteArray()).object();
            if (const auto t = extra.value("catalogTitle").toString(); !t.isEmpty())
                known.insert(normalizedTitle(t));
            if (const int id = extra.value("anilist").toVariant().toInt())
                known.insert(QStringLiteral("anilist:%1").arg(id));
        }
        const auto dismissed = Database::pref(QStringLiteral("forYou.dismissed")).toStringList();
        struct Pick {
            QVariantMap entry;
            int score = 0;
        };
        QList<Pick> picks;
        QHash<QString, qsizetype> at;
        for (const auto &value : recent) {
            const auto row = value.toMap();
            if (row.value("source").toString() == QLatin1String("local"))
                continue;
            const auto extra = QJsonDocument::fromJson(row.value("extra").toByteArray()).object();
            int anilistId = extra.value("anilist").toVariant().toInt();
            if (!anilistId && extra.value("catalog").toString() == QLatin1String("anilist"))
                anilistId = extra.value("catalogId").toVariant().toInt();
            auto title = extra.value("catalogTitle").toString();
            if (title.isEmpty())
                title = row.value("title").toString();
            const auto entries = catalogue::related(media, anilistId, title, mature);
            for (qsizetype i = 0; i < entries.size(); ++i) {
                const auto &e = entries[i];
                if (known.contains(QStringLiteral("anilist:") + e.id))
                    continue;
                if (std::any_of(e.titles.begin(), e.titles.end(), [&](const QString &t) { return known.contains(normalizedTitle(t)); })
                    || known.contains(normalizedTitle(e.title)))
                    continue;
                auto map = e.toMap();
                const auto key = forYouKey(map);
                if (dismissed.contains(key))
                    continue;
                // Higher in a list, and in more of them, comes first.
                const int score = int(20 - std::min<qsizetype>(i, 19));
                if (const auto it = at.constFind(key); it != at.cend()) {
                    picks[*it].score += score + 10;
                    continue;
                }
                map.insert(QStringLiteral("because"), row.value("title").toString());
                map.insert(QStringLiteral("forYou"), true);
                at.insert(key, picks.size());
                picks.append({map, score});
            }
        }
        std::stable_sort(picks.begin(), picks.end(), [](const Pick &a, const Pick &b) { return a.score > b.score; });
        QVariantList out;
        for (qsizetype i = 0; i < std::min<qsizetype>(picks.size(), 24); ++i)
            out.append(picks[i].entry);
        return out;
    });
}

void Comics::notInterested(const QVariantMap &entry) {
    auto dismissed = Database::pref(QStringLiteral("forYou.dismissed")).toStringList();
    const auto key = forYouKey(entry);
    if (dismissed.contains(key))
        return;
    dismissed.append(key);
    // The latest few hundred are plenty.
    while (dismissed.size() > 500)
        dismissed.removeFirst();
    Database::setPref(QStringLiteral("forYou.dismissed"), dismissed);
    emit forYouChanged();
}

Task *Comics::catalogFeeds(bool mature, bool refresh) {
    return Task::run([mature, refresh]() -> QVariant { return catalogShelves(QStringLiteral("comic"), mature, refresh); });
}

Task *Comics::catalogList(const QString &key, int page, const QString &period) {
    const bool mature = App::instance()->settings().value(QStringLiteral("showNsfwSources")).toBool();
    return Task::run([key, page, period, mature]() -> QVariant {
        return catalogListing(QStringLiteral("comic"), key, page, mature, period);
    });
}

QVariantList Comics::otherLanguages() const {
    const SourceFilter filter;
    QHash<QString, int> counts;
    const auto own = contentLanguage();
    for (const auto &source : Registry::all()) {
        if (!filter.allows(source->key(), source->language(), source->config().nsfw)) continue;
        const auto language = baseLanguage(source->language());
        if ((source->enabled() || source->config().languageOff) && source->key() != QLatin1String("local") && language != own)
            ++counts[language];
    }
    QVariantList out;
    for (auto it = counts.cbegin(); it != counts.cend(); ++it)
        out.append(QVariantMap{{"value", it.key()}, {"label", languageName(it.key())}, {"count", it.value()}});
    // English first (most series are there), then by how many sources.
    std::sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        const auto x = a.toMap(), y = b.toMap();
        if ((x.value("value") == QLatin1String("en")) != (y.value("value") == QLatin1String("en")))
            return x.value("value") == QLatin1String("en");
        return x.value("count").toInt() > y.value("count").toInt();
    });
    return out;
}

bool Comics::hasExtensions() const {
    const SourceFilter filter;
    for (const auto &source : Registry::all())
        if (filter.allows(source->key(), source->language(), source->config().nsfw) && source->enabled() && source->isExtension())
            return true;
    return false;
}

bool Comics::isExtension(const QString &sourceKey) const {
    const auto source = Registry::byKey(sourceKey);
    return source && source->isExtension();
}

Task *Comics::resolve(const QVariantMap &item, const QString &only, const QString &scope) {
    return Task::run([item, only, scope]() -> QVariant {
        const auto id = item.value("catalogId").toString().isEmpty() ? item.value("hid").toString()
                                                                       : item.value("catalogId").toString();
        const auto language = only.isEmpty() ? searchLanguage() : baseLanguage(only);
        QList<std::shared_ptr<Source>> sources;
        QStringList keys;
        const SourceFilter filter;
        for (const auto &source : Registry::all())
            if (filter.allows(source->key(), source->language(), source->config().nsfw) && resolveAsks(scope, source->key(), source->enabled(), source->isExtension(),
                            (source->enabled() || (!only.isEmpty() && source->config().languageOff)) &&
                                source->key() != QLatin1String("local") && inSearchLanguage(*source, language))) {
                sources.append(source);
                keys.append(source->key());
            }
        if (sources.isEmpty() && !scope.isEmpty() && scope != QLatin1String("extensions") && !scope.startsWith(QLatin1String("with:")))
            throw Error(QObject::tr("That source is unavailable."));
        // Matches depend on the sources switched on (extensions come and go)
        // and the language settings.
        const auto sourcesHash = QCryptographicHash::hash(keys.join(QLatin1Char(',')).toUtf8(), QCryptographicHash::Md5).toHex().left(12);
        const auto cacheKey = QStringLiteral("resolve:comic%7:%1:%2:%3:%4:%5:%6")
                                  .arg(Manifest::version())
                                  .arg(QString::fromLatin1(sourcesHash), language, contentLanguage(), item.value("catalog").toString(), id,
                                       scope.isEmpty() ? QString() : QLatin1Char(':') + scope);
        if (!id.isEmpty())
            if (auto cached = Database::cacheGet(cacheKey))
                return QJsonDocument::fromJson(*cached).toVariant();
        const auto names = catalogNames(item);
        if (std::all_of(names.begin(), names.end(), [](const QString &n) { return normalizedTitle(n).isEmpty(); }))
            throw Error(QStringLiteral("This title has no name SCANCORE's sources could list it under."));
        const auto cover = item.value("cover").toString();
        // The catalogue's cover where a source has none, and the referer
        // covers some sites only send to their own pages (or extensions).
        const auto dress = [&cover](QVariantList matches) {
            for (auto &match : matches) {
                auto map = match.toMap();
                if (map.value("cover").toString().isEmpty())
                    map.insert(QStringLiteral("cover"), cover);
                if (const auto source = Registry::byKey(map.value("source").toString()))
                    map.insert(QStringLiteral("referer"), source->imageReferer());
                match = map;
            }
            return matches;
        };
        const auto matches = dress(resolveAcross<std::shared_ptr<Source>>(
            sources, names, [](const std::shared_ptr<Source> &source, const QString &url) { return source->readable(url); },
            {},
            // Matches show as sources answer, not after the slowest.
            [&](const QVariantList &sofar) {
                Task::report(QVariantMap{{"matches", dress(sofar)}, {"contentLanguage", contentLanguage()}, {"language", language}});
            }));
        const QVariantMap result{{"matches", matches}, {"contentLanguage", contentLanguage()}, {"language", language}};
        if (!id.isEmpty() && !matches.isEmpty())
            Database::cachePut(cacheKey, QJsonDocument::fromVariant(result).toJson(QJsonDocument::Compact), 86400);
        return result;
    });
}

namespace {

// Never replace the primary list. Secondary sites only fill bounded gaps
// or provide another way to open a chapter with the same identity.
QVariantList unifiedUnits(const std::shared_ptr<Source> &primary, const QVariantMap &series,
                          const QVariantList &units, bool cacheOnly, int *matched = nullptr) {
    const auto id = series.value("id").toString();
    const auto settings = Library::instance()->seriesSettings(id);
    const auto language = baseLanguage(primary->language());
    const auto title = series.value("title").toString().trimmed();
    if (!settings.value("unifiedChapters").toBool() || units.isEmpty() || title.isEmpty() ||
        primary->key() == "local" || language.isEmpty() || language == "*")
        return units;

    const SourceFilter filter;
    const auto pins = Database::pref("setting.pinnedSources").toStringList();
    auto candidates = Registry::all();
    std::stable_partition(candidates.begin(), candidates.end(), [&](const auto &s) { return pins.contains(s->key()); });
    QList<std::function<QVariantMap()>> jobs;
    for (const auto &s : candidates) {
        if (s->key() == primary->key() || !s->enabled() || s->key() == "local" ||
            !filter.allows(s->key(), s->language(), s->config().nsfw) || baseLanguage(s->language()) != language)
            continue;
        const auto key = QStringLiteral("unified:1:%1:%2:%3:%4:%5").arg(id, s->key(), title).arg(filter.adult).arg(profiles::maturity());
        jobs.append([s, series, title, key, cacheOnly]() -> QVariantMap {
            if (auto hit = Database::cacheGet(key, cacheOnly))
                return QJsonDocument::fromJson(*hit).object().toVariantMap();
            if (cacheOnly || CancelScope::cancelled())
                return {};
            QuietSite quiet(s->config().base);
            QVariantList results;
            for (const auto &entry : s->search(title))
                results.append(entry.toMap());
            const auto url = chapters::uniqueMatch(series, results);
            if (url.isEmpty() || CancelScope::cancelled() || !s->readable(url))
                return {};
            if (const auto details = s->details(url)) {
                const auto ids = series.value("extra").toMap();
                for (auto it = details->trackerIds.cbegin(); it != details->trackerIds.cend(); ++it)
                    if (ids.contains(it.key()) && ids.value(it.key()).toString() != it.value().toString())
                        return {};
                const QVariantMap check{{"title", details->title.isEmpty() ? title : details->title},
                                        {"author", details->author}, {"url", url}};
                if (chapters::uniqueMatch(series, {check}).isEmpty())
                    return {};
            }
            if (CancelScope::cancelled())
                return {};
            const auto other = chaptersToUnits(s->chapters(url));
            if (other.isEmpty())
                return {};
            const QVariantMap row{{"source", s->key()}, {"label", s->label()}, {"chapters", other}};
            Database::cachePut(key, QJsonDocument::fromVariant(row).toJson(QJsonDocument::Compact), 900);
            return row;
        });
        if (jobs.size() == 6)
            break;
    }
    if (jobs.isEmpty())
        return units;

    // Keep preference order independent of network response time.
    QList<QVariantMap> answered(jobs.size());
    parallelEach<QVariantMap>(jobs, 10000, [&](int i, const Outcome<QVariantMap> &answer) {
        if (answer.ok())
            answered[i] = *answer.value;
    });
    QVariantList lists{QVariantMap{{"chapters", units}}};
    const auto hidden = settings.value("hiddenScanlators").toStringList();
    const auto selected = settings.value("scanlator").toString();
    for (auto row : answered) {
        auto others = row.value("chapters").toList();
        others.removeIf([&](const QVariant &v) {
            const auto group = v.toMap().value("scanlator").toString();
            return hidden.contains(group) || (!selected.isEmpty() && selected != group);
        });
        if (!others.isEmpty()) {
            row.insert("chapters", others);
            lists.append(row);
        }
    }
    const auto merged = chapters::merge(lists);
    if (matched) {
        QSet<QString> used;
        for (const auto &value : merged) {
            const auto unit = value.toMap();
            if (unit.value("supplemental").toBool())
                used.insert(unit.value("source").toString());
            for (const auto &copy : unit.value("alternates").toList())
                used.insert(copy.toMap().value("source").toString());
        }
        *matched = int(used.size());
    }
    return merged;
}

} // namespace

QVariantList Comics::fetchUnits(const QString &url) {
    const auto source = requireSource(url);
    const auto units = chaptersToUnits(source->chapters(url));
    const auto id = Library::idFor(QStringLiteral("comic"), source->key(), url);
    if (!Library::instance()->seriesSettings(id).value("unifiedChapters").toBool())
        return units;
    return unifiedUnits(source, Library::instance()->seriesRow(id), units, true);
}

Task *Comics::series(const QString &url, const QVariantMap &summary) {
    return Task::run([url, summary]() -> QVariant {
        auto source = requireSource(url);
        const auto id = Library::idFor(QStringLiteral("comic"), source->key(), url);
        // A retired provider's chapter keys may be entirely different.
        // Preserve its downloads and progress until the reader chooses a migration.
        const auto previous = summary.value(QStringLiteral("id")).toString();
        if (source->isExtension() && !previous.isEmpty() && previous != id &&
            !ext::unwrapUrl(url) && Library::instance()->seriesRow(previous).value("sourceUrl").toString() == url)
            throw Error(QStringLiteral("This saved comic uses an older source. Choose Move to another source to transfer your progress."));

        QVariantMap series = summary;
        series.insert(QStringLiteral("id"), id);
        series.insert(QStringLiteral("media"), QStringLiteral("comic"));
        series.insert(QStringLiteral("source"), source->key());
        series.insert(QStringLiteral("sourceLabel"), source->label());
        series.insert(QStringLiteral("sourceUrl"), url);
        // Fill gaps from what is already stored (library or history).
        const auto stored = Library::instance()->seriesRow(id);
        for (auto it = stored.begin(); it != stored.end(); ++it)
            if (series.value(it.key()).toString().isEmpty() && !it.value().toString().isEmpty())
                series.insert(it.key(), it.value());
        // What is known of it already, while the site is asked: words that
        // come late would push the chapters down.
        Task::report(QVariantMap{{"series", series}});

        const auto detailsKey = QStringLiteral("comic-details:") + url;
        std::optional<Details> cachedDetails;
        if (auto cached = Database::cacheGet(detailsKey)) {
            const auto o = QJsonDocument::fromJson(*cached).object();
            cachedDetails = Details{o.value("title").toString(),  o.value("cover").toString(),
                                    o.value("description").toString(), o.value("author").toString(),
                                    o.value("status").toString(), o.value("genres").toVariant().toStringList(),
                                    o.value("trackerIds").toObject().toVariantMap()};
        }

        QList<std::function<QVariant()>> jobs;
        jobs.append([source, url]() -> QVariant { return chaptersToUnits(source->chapters(url)); });
        if (!cachedDetails)
            jobs.append([source, url]() -> QVariant {
                const auto d = source->details(url);
                if (!d)
                    return {};
                return QVariantMap{{"title", d->title},   {"cover", d->cover},   {"description", d->description},
                                   {"author", d->author}, {"status", d->status}, {"genres", d->genres},
                                   {"trackerIds", d->trackerIds}};
            });
        const auto fill = [](QVariantMap &into, const QVariantMap &details) {
            for (auto it = details.begin(); it != details.end(); ++it) {
                const bool empty = it.value().typeId() == QMetaType::QStringList ? it.value().toStringList().isEmpty()
                                                                                   : it.value().toString().isEmpty();
                // A source's own cover/title wins over a search thumbnail only
                // when the summary had none.
                if (!empty && it.key() != QLatin1String("trackerIds") &&
                    (into.value(it.key()).toString().isEmpty() || it.key() == QLatin1String("description") ||
                     it.key() == QLatin1String("genres") || it.key() == QLatin1String("status")))
                    into.insert(it.key(), it.value());
            }
        };
        QList<Outcome<QVariant>> results(jobs.size());
        parallelEach<QVariant>(jobs, 10 * 60 * 1000, [&](int i, const Outcome<QVariant> &answer) {
            results[i] = answer;
            // Its details do not wait for a long list of chapters.
            if (i == 1 && answer.ok() && answer.value->isValid()) {
                auto known = series;
                fill(known, answer.value->toMap());
                Task::report(QVariantMap{{"series", known}});
            }
        });

        QVariantMap details;
        if (cachedDetails)
            details = QVariantMap{{"title", cachedDetails->title},       {"cover", cachedDetails->cover},
                                  {"description", cachedDetails->description}, {"author", cachedDetails->author},
                                  {"status", cachedDetails->status},     {"genres", cachedDetails->genres},
                                  {"trackerIds", cachedDetails->trackerIds}};
        else if (results.size() > 1 && results[1].ok() && results[1].value->isValid()) {
            details = results[1].value->toMap();
            Database::cachePut(detailsKey, QJsonDocument::fromVariant(details).toJson(QJsonDocument::Compact), 86400);
        }
        // AniList and MyAnimeList ids the source knows go with the series
        // (series.extra), next to a Comick catalogue entry if it has one;
        // tracking uses them before searching by title.
        if (const auto trackerIds = details.take(QStringLiteral("trackerIds")).toMap(); !trackerIds.isEmpty()) {
            auto extra = series.value(QStringLiteral("extra")).toMap();
            if (extra.isEmpty())
                extra = stored.value(QStringLiteral("extra")).toMap();
            for (auto it = trackerIds.begin(); it != trackerIds.end(); ++it)
                extra.insert(it.key(), it.value());
            series.insert(QStringLiteral("extra"), extra);
        }
        fill(series, details);

        QVariantMap result{{"series", series}};
        if (results[0].ok()) {
            int matched = 0;
            const auto units = unifiedUnits(source, series, results[0].value->toList(), false, &matched);
            result.insert("matchedSources", matched);
            Library::upsertSeries(series);
            result.insert(QStringLiteral("chapters"), Library::storeUnits(id, units));
            if (!units.isEmpty())
                QMetaObject::invokeMethod(Library::instance(), [] { Library::instance()->notifyChanged(); }, Qt::QueuedConnection);
            result.insert(QStringLiteral("offline"), false);
        } else {
            const auto cached = Library::cachedUnits(id);
            if (cached.isEmpty())
                throw Error(results[0].error, results[0].status, results[0].verifyUrl);
            // Reattach cached backup URLs without contacting the other sites
            // or dropping saved copies when the primary is offline.
            result.insert(QStringLiteral("chapters"), unifiedUnits(source, series, cached, true));
            result.insert(QStringLiteral("offline"), true);
            result.insert(QStringLiteral("error"), results[0].error);
        }
        return result;
    });
}

Task *Comics::panels(const QString &chapterUrl, const QString &seriesId, const QString &unitKey, const QString &chapterName, const QVariantList &alternates) {
    return Task::run([chapterUrl, seriesId, unitKey, chapterName, alternates]() -> QVariant {
        // Downloaded chapters are read from disk, online or not.
        if (!seriesId.isEmpty()) {
            const auto local = Downloads::localPanels(seriesId, unitKey.isEmpty() ? chapterUrl : unitKey);
            if (!local.isEmpty())
                return QVariantMap{{"panels", local}, {"referer", QString()}, {"offline", true}};
        }
        QString error, verify;
        int status = 0;
        QSet<QString> attempted;
        QVariantList choices{QVariantMap{{"url", chapterUrl}, {"title", chapterName}}};
        choices.append(alternates);
        const SourceFilter filter;
        for (const auto &v : choices) {
            const auto choice = v.toMap();
            const auto url = choice.value("url").toString();
            if (url.isEmpty() || attempted.contains(url) || attempted.size() >= 7)
                continue;
            attempted.insert(url);
            if (CancelScope::cancelled())
                throw Error(QStringLiteral("Cancelled"), 499);
            try {
                const auto source = requireSource(url);
                if (url != chapterUrl && (!source->enabled() || source->key() != choice.value("source").toString() ||
                    !filter.allows(source->key(), source->language(), source->config().nsfw)))
                    continue;
                const auto panels = source->panels(url, choice.value("title").toString());
                if (panels.isEmpty())
                    throw Error(QObject::tr("This chapter has no readable pages on %1. It may be locked or removed.")
                                    .arg(source->label()));
                QVariantList list;
                for (const auto &p : panels)
                    list.append(QVariantMap{{"url", p.url}, {"width", p.width}, {"height", p.height}});
                return QVariantMap{{"panels", list}, {"referer", source->imageReferer()}, {"offline", false},
                                   {"fallback", url == chapterUrl ? QString() : source->label()}};
            } catch (const Error &e) {
                if (e.status() == 499)
                    throw;
                if (error.isEmpty()) {
                    error = e.message();
                    status = e.status();
                    verify = e.verifyUrl();
                }
            }
        }
        throw Error(error.isEmpty() ? QObject::tr("This chapter is unavailable.") : error, status, verify);
    });
}

static QVariant comicBrowse(const QString &key, const QString &listing, int page, const QString &query, const QVariantList &filters, bool refresh) {
    auto source = Registry::byKey(key);
    if (!source || !source->canBrowse())
        throw Error(QStringLiteral("That source cannot be browsed."));
    if (!source->enabled())
        throw Error(source->config().disabledReason.isEmpty() ? QObject::tr("That source is switched off.")
                                                              : source->config().disabledReason);
    // Popular and latest pages change slowly; a search with filters is
    // asked afresh.
    const bool cached = listing != QLatin1String("search");
    const auto cacheKey = QStringLiteral("browse:Comics:%1:%2:%3").arg(key, listing).arg(page);
    if (cached)
        if (auto hit = cachedShelf(cacheKey, refresh))
            return *hit;
    const auto result = source->browse(listing, page, query, QJsonArray::fromVariantList(filters));
    QVariantList items;
    for (const auto &item : result.items) {
        auto map = item.toMap();
        map.insert(QStringLiteral("id"), Library::idFor(QStringLiteral("comic"), key, item.url));
        map.insert(QStringLiteral("media"), QStringLiteral("comic"));
        map.insert(QStringLiteral("sourceUrl"), item.url);
        map.insert(QStringLiteral("sourceLabel"), source->label());
        map.insert(QStringLiteral("referer"), source->imageReferer());
        items.append(map);
    }
    const QVariantMap out{{"items", items}, {"hasNextPage", result.hasNextPage}};
    if (cached && !items.isEmpty())
        Database::cachePut(cacheKey, QJsonDocument::fromVariant(out).toJson(QJsonDocument::Compact), 900);
    return out;
}

Task *Comics::browse(const QString &key, const QString &listing, int page, const QString &query, const QVariantList &filters, bool refresh) {
    return Task::run([key, listing, page, query, filters, refresh]() -> QVariant {
        return comicBrowse(key, listing, page, query, filters, refresh);
    });
}

Task *Comics::filters(const QString &key) {
    return Task::run([key]() -> QVariant {
        auto source = Registry::byKey(key);
        if (!source)
            throw Error(QObject::tr("That source is not installed."));
        return source->filters().toVariantList();
    });
}

Task *Comics::latest(int limit, bool refresh, const QString &scope, const QString &listing) {
    return Task::run([limit, refresh, scope, listing]() -> QVariant {
        QStringList keys;
        const auto language = searchLanguage();
        const SourceFilter filter;
        for (const auto &source : Registry::all()) {
            if (!filter.allows(source->key(), source->language(), source->config().nsfw) || !source->enabled() || !source->canBrowse()) continue;
            if (scope == "all" && !inSearchLanguage(*source, language)) continue;
            if (listing == "latest" && !source->hasLatestListing()) continue;
            keys.append(source->key());
        }
        auto result = sourceFeed(keys, scope, limit, [listing, refresh](const QString &key, int page) {
            return comicBrowse(key, listing, page, {}, {}, refresh).toMap();
        }, Task::report);
        result.insert("updates", result.value("items"));
        return result;
    });
}

QVariantList Comics::servers() const {
    QVariantList out;
    for (const auto &s : servers::load())
        out.append(QVariantMap{{"id", s.id}, {"kind", s.kind}, {"label", s.label}, {"url", s.url}, {"username", s.username},
                               {"hasPassword", !s.password.isEmpty()}, {"hasKey", !s.apiKey.isEmpty()}, {"events", s.events},
                               {"source", (servers::isVideoServer(s.kind) || s.kind == QLatin1String("addon") ? QStringLiteral("aniyomi:server-")
                                                                                                              : QStringLiteral("server-")) +
                                              s.id}});
    return out;
}

QString Comics::saveServer(const QVariantMap &map) {
    auto list = servers::load();
    servers::Server server;
    server.id = map.value(QStringLiteral("id")).toString();
    if (server.id.isEmpty())
        server.id = QString::number(QDateTime::currentMSecsSinceEpoch(), 36);
    for (const auto &old : std::as_const(list))
        if (old.id == server.id)
            server = old;
    server.kind = map.value(QStringLiteral("kind")).toString();
    server.url = map.value(QStringLiteral("url")).toString().trimmed();
    // An add-on: its address as pasted, kept without "/manifest.json".
    if (server.kind == QLatin1String("addon"))
        server.url = addons::baseUrl(server.url);
    server.url = servers::withScheme(server.url);
    server.label = map.value(QStringLiteral("label")).toString().trimmed();
    if (server.label.isEmpty())
        server.label = QUrl(server.url).host();
    server.username = map.value(QStringLiteral("username")).toString().trimmed();
    if (const auto password = map.value(QStringLiteral("password")).toString(); !password.isEmpty())
        server.password = password;
    if (const auto key = map.value(QStringLiteral("apiKey")).toString().trimmed(); !key.isEmpty())
        server.apiKey = key;
    bool replaced = false;
    for (auto &old : list)
        if (old.id == server.id) {
            old = server;
            replaced = true;
        }
    if (!replaced)
        list.append(server);
    servers::save(list);
    comics::Registry::rebuild();
    novels::Registry::rebuild();
    anime::Registry::rebuild();
    emit App::instance()->manifestChanged();
    return server.id;
}

// Whether a server that cannot be asked over https answers without it.
static bool onlyPlain(const QString &address) {
    QUrl url(address);
    if (url.scheme() != QLatin1String("https"))
        return false;
    url.setScheme(QStringLiteral("http"));
    try {
        return Http::get(url, {}, 8000).status > 0;
    } catch (const Error &) {
        return false;
    }
}

QVariantList Comics::addons() const {
    QVariantList out;
    for (const auto &s : servers::load())
        if (s.kind == QLatin1String("addon"))
            out.append(addons::about(s, addons::keptManifest(s)));
    return out;
}

Task *Comics::askAddon(const QString &idOrAddress) {
    return Task::run([idOrAddress]() -> QVariant {
        if (auto server = servers::byId(idOrAddress)) {
            const auto manifest = addons::manifest(*server, true);
            // Its own name, when it was saved without one.
            const auto name = manifest.value(QStringLiteral("name")).toString();
            if (!name.isEmpty() && server->label == QUrl(server->url).host()) {
                auto list = servers::load();
                for (auto &s : list)
                    if (s.id == server->id)
                        s.label = server->label = name;
                servers::save(list);
                anime::Registry::rebuild();
            }
            return addons::about(*server, manifest);
        }
        servers::Server server;
        server.kind = QStringLiteral("addon");
        server.url = servers::withScheme(addons::baseUrl(idOrAddress));
        server.label = QUrl(server.url).host();
        try {
            return addons::about(server, addons::manifest(server, true));
        } catch (const Error &e) {
            if (e.status() > 0 || CancelScope::cancelled() || !onlyPlain(server.url))
                throw;
            throw Error(tr("This server has no secure connection. To use it anyway, start its address with http://"));
        }
    });
}

void Comics::setAddonCatalogue(const QString &id, const QString &catalogue, bool on) {
    auto list = servers::load();
    for (auto &s : list)
        if (s.id == id) {
            s.hiddenCatalogues.removeAll(catalogue);
            if (!on)
                s.hiddenCatalogues.append(catalogue);
        }
    servers::save(list);
    anime::Registry::rebuild();
    emit App::instance()->manifestChanged();
}

void Comics::moveAddon(const QString &id, int by) {
    auto list = servers::load();
    QList<int> places;
    for (int i = 0; i < list.size(); ++i)
        if (list[i].kind == QLatin1String("addon"))
            places.append(i);
    for (int n = 0; n < places.size(); ++n) {
        if (list[places[n]].id != id)
            continue;
        const int to = std::clamp(n + by, 0, int(places.size()) - 1);
        if (to == n)
            return;
        // (The others close up; servers of other kinds keep their places.)
        const auto moved = list[places[n]];
        for (int k = n; k != to; k += to > n ? 1 : -1)
            list[places[k]] = list[places[k + (to > n ? 1 : -1)]];
        list[places[to]] = moved;
        servers::save(list);
        anime::Registry::rebuild();
        emit App::instance()->manifestChanged();
        return;
    }
}

void Comics::setServerEvents(const QString &id, bool allowed) {
    auto list = servers::load();
    for (auto &s : list)
        if (s.id == id)
            s.events = allowed;
    servers::save(list);
}

void Comics::removeServer(const QString &id) {
    auto list = servers::load();
    list.erase(std::remove_if(list.begin(), list.end(), [&](const servers::Server &s) { return s.id == id; }), list.end());
    servers::save(list);
    comics::Registry::rebuild();
    novels::Registry::rebuild();
    anime::Registry::rebuild();
    emit App::instance()->manifestChanged();
}

Task *Comics::testServer(const QString &id) {
    return Task::run([id]() -> QVariant {
        const auto test = [&]() -> QVariant {
        // Jellyfin: its shows and films.
        if (auto video = anime::Registry::byKey(QStringLiteral("aniyomi:server-") + id)) {
            servers::authHeaders(*servers::byId(id), true);
            const auto page = video->browse(QStringLiteral("latest"), 1);
            return QVariantMap{{"ok", true}, {"count", int(page.items.size())}, {"more", page.hasNextPage}, {"video", true}};
        }
        auto source = comics::Registry::byKey(QStringLiteral("server-") + id);
        if (!source)
            throw Error(tr("That server is not saved."));
        servers::authHeaders(*servers::byId(id), true);
        // Kavita refuses an empty search.
        const auto found = source->search(servers::byId(id)->kind == QLatin1String("kavita") ? QStringLiteral("a") : QString());
        return QVariantMap{{"ok", true}, {"count", int(found.size())}};
        };
        try {
            return test();
        } catch (const Error &e) {
            const auto server = servers::byId(id);
            if (e.status() > 0 || !server || CancelScope::cancelled() || !onlyPlain(server->url))
                throw;
            throw Error(tr("This server has no secure connection. To use it anyway, start its address with http://"));
        }
    });
}

} // namespace sc
