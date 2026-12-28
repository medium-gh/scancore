#include "Catalogue.h"

#include "core/Database.h"
#include "core/Http.h"
#include "core/Html.h"
#include "core/Text.h"
#include <QObject>
#include <QSet>
#include "core/Parallel.h"
#include "core/WatchOrder.h"

#include <algorithm>

#include <QHash>
#include <QJsonDocument>
#include <QMutex>
#include <QUrlQuery>

namespace sc::catalogue {

QVariantMap Entry::toMap() const {
    return {{"catalog", catalog},
            {"catalogId", id},
            // Comick's id under the name the comic pages already use.
            {"hid", ids.value(QStringLiteral("comick")).toString()},
            {"media", media},
            {"title", title},
            {"titles", titles},
            {"cover", cover},
            {"type", type},
            {"status", status},
            {"year", year},
            {"lastChapter", lastChapter},
            {"rating", rating},
            {"author", author},
            {"updatedAt", updatedAt},
            {"description", description},
            {"slug", slug},
            {"catalogUrl", url},
            {"adult", adult},
            {"ids", ids},
            {"genres", QVariantList()}};
}

Entry Entry::fromMap(const QVariantMap &map) {
    Entry e;
    e.catalog = map.value("catalog").toString();
    e.id = map.value("catalogId").toString();
    if (e.id.isEmpty() && e.catalog == QLatin1String("comick"))
        e.id = map.value("hid").toString();
    e.media = map.value("media").toString();
    e.title = map.value("title").toString();
    e.titles = map.value("titles").toStringList();
    if (e.titles.isEmpty() && !e.title.isEmpty())
        e.titles = {e.title};
    e.cover = map.value("cover").toString();
    e.type = map.value("type").toString();
    e.status = map.value("status").toString();
    e.year = map.value("year").toInt();
    e.lastChapter = map.value("lastChapter").toString();
    e.rating = map.value("rating").toString();
    e.author = map.value("author").toString();
    e.updatedAt = map.value("updatedAt").toLongLong();
    e.description = map.value("description").toString();
    e.slug = map.value("slug").toString();
    e.url = map.value("catalogUrl").toString();
    e.adult = map.value("adult").toBool();
    e.ids = map.value("ids").toMap();
    return e;
}

namespace {

QMutex g_malMutex;
QString g_malClientId;

QString rating(double value) { return value > 0 ? QString::number(value, 'f', 1) : QString(); }

QStringList cleanTitles(QStringList titles) {
    titles.removeAll(QString());
    titles.removeDuplicates();
    return titles;
}

// What `known` says of a title and `entry` does not. (Lists cut what a
// title is about: the longer one is kept.)
void complete(Entry &entry, const Entry &known) {
    if (known.description.size() > entry.description.size())
        entry.description = known.description;
    for (const auto field : {&Entry::cover, &Entry::type, &Entry::status, &Entry::lastChapter, &Entry::rating, &Entry::author, &Entry::slug, &Entry::url})
        if ((entry.*field).isEmpty())
            entry.*field = known.*field;
    if (!entry.year)
        entry.year = known.year;
    entry.titles = cleanTitles(entry.titles + known.titles);
    for (auto it = known.ids.begin(); it != known.ids.end(); ++it)
        if (!entry.ids.contains(it.key()))
            entry.ids.insert(it.key(), it.value());
}

// A page of a shelf's whole list ("See all").
constexpr int kListPage = 30;

// ---------------------------------------------------------------- Comick

const Headers kComickHeaders{{"Accept", "application/json"}, {"Referer", "https://comick.dev/"}};

// Comick's shelves in the order they show, and where each one's titles come
// from: a list on its home page (/top, some by period) or a search, which
// goes on page after page.
struct ComickShelf {
    const char *key;
    const char *top;     // the list in /top, or null
    bool periods;        // that list is by period: {"7": [...], "30": [...], "90": [...]}
    const char *search;  // the search, or null
};
const ComickShelf kComickShelves[] = {
    {"trending", "trending", true, nullptr},
    {"ongoing", nullptr, false, "sort=follow&status=1"},
    {"newfollow", "topFollowNewComics", true, nullptr},
    {"popular", nullptr, false, "sort=view"},
    {"top", nullptr, false, "sort=rating"},
    {"newest", "news", false, nullptr},
    // (Rated ones: every upload of the day is mostly unknown titles.)
    {"updated", nullptr, false, "sort=uploaded&minimum_rating=7"},
    {"manhwa", nullptr, false, "sort=follow&country=kr"},
    {"manga", nullptr, false, "sort=follow&country=jp"},
    {"manhua", nullptr, false, "sort=follow&country=cn"},
    {"season", "comicsByCurrentSeason", false, nullptr},
    {"finished", nullptr, false, "sort=follow&status=2"},
    {"completed", "completions", false, nullptr},
};
const char *const kPeriods[] = {"7", "30", "90"};

const ComickShelf *comickShelf(const QString &key) {
    for (const auto &shelf : kComickShelves)
        if (key == QLatin1String(shelf.key))
            return &shelf;
    return nullptr;
}

QByteArray encodeLists(const QHash<QString, QList<Entry>> &lists) {
    QVariantMap map;
    for (auto it = lists.cbegin(); it != lists.cend(); ++it) {
        QVariantList entries;
        for (const auto &e : it.value())
            entries.append(e.toMap());
        map.insert(it.key(), entries);
    }
    return QJsonDocument::fromVariant(map).toJson(QJsonDocument::Compact);
}

QHash<QString, QList<Entry>> decodeLists(const QByteArray &bytes) {
    QHash<QString, QList<Entry>> out;
    const auto map = QJsonDocument::fromJson(bytes).toVariant().toMap();
    for (auto it = map.cbegin(); it != map.cend(); ++it) {
        QList<Entry> entries;
        for (const auto &e : it.value().toList())
            entries.append(Entry::fromMap(e.toMap()));
        out.insert(it.key(), entries);
    }
    return out;
}

class Comick : public Catalogue {
public:
    QString key() const override { return QStringLiteral("comick"); }
    QString label() const override { return QStringLiteral("Comick"); }
    bool supports(const QString &media) const override { return media == QLatin1String("comic"); }

    // /top and the first page of every searched shelf, side by side; a
    // shelf whose search fails is in its place, empty and missed.
    QList<Shelf> shelves(const QString &, bool mature) override {
        using Lists = QHash<QString, QList<Entry>>;
        QList<std::function<Lists()>> jobs{[mature] { return topLists(mature); }};
        const auto keys = comickSearchedKeys();
        for (const auto &key : keys)
            jobs.append([key, mature] { return Lists{{key, searched(key, 1, 24, mature).entries}}; });
        const auto results = parallel(jobs);
        Lists top, found;
        QStringList missed;
        QString error;
        int status = 0;
        for (int i = 0; i < results.size(); ++i) {
            if (!results[i].ok()) {
                error = results[i].error;
                status = results[i].status;
                missed.append(i ? keys[i - 1] : QString());
            } else if (i == 0) {
                top = *results[i].value;
            } else {
                found.insert(*results[i].value);
            }
        }
        if (top.isEmpty() && found.isEmpty())
            throw Error(error, status);
        return comickShelves(top, found, 24, missed);
    }

    ListPage list(const QString &media, const QString &key, int page, bool mature, const QString &period) override {
        const auto *shelf = comickShelf(key);
        if (!shelf)
            return Catalogue::list(media, key, page, mature, period);
        if (shelf->search)
            return searched(key, page, kListPage, mature);
        const auto lists = topLists(mature);
        const auto byPeriod = key + QLatin1Char('|') + period;
        const auto all = lists.value(shelf->periods && lists.contains(byPeriod) ? byPeriod : key);
        ListPage out;
        out.entries = all.mid((page - 1) * kListPage, kListPage);
        out.hasNext = all.size() > page * kListPage;
        return out;
    }

    QList<Entry> search(const QString &, const QString &query, bool mature, const QVariantMap &filters) override {
        QUrl url(QStringLiteral("https://api.comick.dev/v1.0/search/"));
        url.setQuery(comickQuery(query, filters, mature));
        const auto response = Http::get(url, kComickHeaders);
        if (!response.ok())
            throw Error(QObject::tr("%1 is unavailable right now (%2).").arg(QStringLiteral("Comick")).arg(response.status), response.status);
        return comickEntries(response.json().array(), mature);
    }

    QStringList names(const Entry &entry) override {
        if (entry.titles.size() > 1 || entry.id.isEmpty())
            return entry.titles;
        const auto details = Http::get(QUrl(QStringLiteral("https://api.comick.dev/v1.0/comic/%1/").arg(entry.id)), kComickHeaders);
        if (!details.ok())
            return entry.titles;
        const auto comic = details.json().object().value("comic").toObject();
        QStringList titles = entry.titles;
        titles.append(comic.value("title").toString());
        for (const auto &t : comic.value("md_titles").toArray())
            titles.append(t.toObject().value("title").toString());
        return cleanTitles(titles);
    }

    bool fill(Entry &entry, QStringList &genres) override {
        if (entry.id.isEmpty())
            return false;
        const auto response = Http::get(QUrl(QStringLiteral("https://api.comick.dev/v1.0/comic/%1/").arg(entry.id)), kComickHeaders);
        const auto all = response.ok() ? response.json().object() : QJsonObject();
        if (!all.contains(QStringLiteral("comic")))
            return false;
        complete(entry, comickPage(all, genres));
        return true;
    }

private:
    // The lists in /top (3.7 MB of JSON), read at most once each half hour;
    // the last copy when Comick is unreachable.
    static QHash<QString, QList<Entry>> topLists(bool mature) {
        const auto cacheKey = QStringLiteral("comick-top-v2:%1").arg(mature ? "all" : "sfw");
        if (const auto hit = Database::cacheGet(cacheKey))
            return decodeLists(*hit);
        const auto response = Http::get(QUrl(QStringLiteral("https://api.comick.dev/top?accept_mature_content=%1")
                                                 .arg(mature ? "true" : "false")),
                                        kComickHeaders);
        if (!response.ok()) {
            if (const auto stale = Database::cacheGet(cacheKey, true))
                return decodeLists(*stale);
            throw Error(QObject::tr("%1 is unavailable right now (%2).").arg(QStringLiteral("Comick")).arg(response.status), response.status);
        }
        const auto lists = comickTopLists(response.json().object(), mature);
        Database::cachePut(cacheKey, encodeLists(lists), 1800);
        return lists;
    }

    static ListPage searched(const QString &key, int page, int limit, bool mature) {
        QUrl url(QStringLiteral("https://api.comick.dev/v1.0/search/"));
        url.setQuery(comickListQuery(key, page, limit, mature));
        const auto response = Http::get(url, kComickHeaders);
        if (!response.ok())
            throw Error(QObject::tr("%1 is unavailable right now (%2).").arg(QStringLiteral("Comick")).arg(response.status), response.status);
        const auto array = response.json().array();
        return {comickEntries(array, mature), array.size() >= limit};
    }
};

// ---------------------------------------------------------------- AniList

// What a shelf shows of a title: also who wrote it and how it begins (its
// first lines are kept, see shortened).
const char *kAniListCardFields = R"(
  id idMal format status(version: 2) chapters countryOfOrigin startDate { year }
  averageScore isAdult siteUrl description(asHtml: false)
  staff(perPage: 3, sort: [RELEVANCE, ID]) { edges { role node { name { full } } } }
  title { romaji english native } synonyms coverImage { large }
)";
const char *kAniListFields = R"(
  id idMal format status(version: 2) chapters countryOfOrigin startDate { year }
  averageScore isAdult siteUrl description(asHtml: false)
  title { romaji english native } synonyms coverImage { large }
)";

QJsonObject anilist(const QString &query, const QJsonObject &variables) {
    Http::expectPictures(QStringLiteral("s4.anilist.co"));
    const auto response = Http::postJson(QUrl(QStringLiteral("https://graphql.anilist.co/")),
                                         QJsonDocument(QJsonObject{{"query", query}, {"variables", variables}}).toJson(QJsonDocument::Compact),
                                         {{"Accept", "application/json"}}, true);
    if (response.status == 429)
        throw Error(QObject::tr("%1 is busy. Try again in a minute.").arg(QStringLiteral("AniList")), 429);
    const auto data = QJsonDocument::fromJson(response.body).object().value("data").toObject();
    if (!response.ok() || data.isEmpty())
        throw Error(QObject::tr("%1 is unavailable right now (%2).").arg(QStringLiteral("AniList")).arg(response.status), response.status);
    return data;
}

// AniList's words on a title: by its id, else by searching its name, when
// what it finds goes by that very name.
bool fromAniList(Entry &entry, QStringList &genres) {
    const int id = entry.ids.value(QStringLiteral("anilist")).toInt();
    const auto fields = QString::fromLatin1(kAniListCardFields) + QStringLiteral(" genres");
    const auto data = id > 0
        ? anilist(QStringLiteral("query ($id: Int) { Page(perPage: 1) { media(id: $id) { %1 } } }").arg(fields), {{"id", id}})
        : anilist(QStringLiteral("query ($search: String) { Page(perPage: 6) { media(type: MANGA, search: $search, %1) { %2 } } }")
                      .arg(entry.media == QLatin1String("novel") ? QStringLiteral("format: NOVEL") : QStringLiteral("format_not_in: [NOVEL]"), fields),
                  {{"search", entry.title.simplified().left(100)}});
    QSet<QString> names;
    for (const auto &title : entry.titles + QStringList{entry.title})
        names.insert(normalizedTitle(title));
    names.remove(QString());
    for (const auto &value : data.value("Page").toObject().value("media").toArray()) {
        const auto m = value.toObject();
        const auto known = anilistEntry(m);
        if (id <= 0 && std::none_of(known.titles.cbegin(), known.titles.cend(), [&names](const QString &t) { return names.contains(normalizedTitle(t)); }))
            continue;
        complete(entry, known);
        if (genres.isEmpty())
            genres = m.value("genres").toVariant().toStringList();
        return true;
    }
    return false;
}

class AniList : public Catalogue {
public:
    bool fill(Entry &entry, QStringList &genres) override { return fromAniList(entry, genres); }
    QString key() const override { return QStringLiteral("anilist"); }
    QString label() const override { return QStringLiteral("AniList"); }
    bool supports(const QString &media) const override {
        return media == QLatin1String("comic") || media == QLatin1String("novel");
    }

    // Every shelf in one request.
    QList<Shelf> shelves(const QString &media, bool mature) override {
        QString pages;
        for (const auto &[key, args] : kShelves)
            pages += QStringLiteral("%1: Page(perPage: 24) { media(type: MANGA, %2, %3, isAdult: $adult) { ...f } }\n")
                         .arg(key, args, formatFilter(media));
        const auto data = anilist(QStringLiteral("query ($adult: Boolean) {\n%1}\nfragment f on Media { %2 }")
                                      .arg(pages, QString::fromLatin1(kAniListCardFields)),
                                  adultVariable(mature));
        QList<Shelf> out;
        for (const auto &shelf : kShelves) {
            Shelf s{shelf.first, {}, true};
            for (const auto &m : data.value(shelf.first).toObject().value("media").toArray())
                s.entries.append(entry(m.toObject(), media));
            out.append(s);
        }
        return out;
    }

    ListPage list(const QString &media, const QString &key, int page, bool mature, const QString &period) override {
        const auto it = std::find_if(kShelves.cbegin(), kShelves.cend(), [&key](const auto &s) { return s.first == key; });
        if (it == kShelves.cend())
            return Catalogue::list(media, key, page, mature, period);
        auto variables = adultVariable(mature);
        variables.insert("page", page);
        const auto data = anilist(QStringLiteral("query ($adult: Boolean, $page: Int) { Page(page: $page, perPage: %1) { pageInfo { hasNextPage } "
                                                 "media(type: MANGA, %2, %3, isAdult: $adult) { %4 } } }")
                                      .arg(kListPage)
                                      .arg(it->second, formatFilter(media), QString::fromLatin1(kAniListCardFields)),
                                  variables);
        const auto p = data.value("Page").toObject();
        ListPage out;
        for (const auto &m : p.value("media").toArray())
            out.entries.append(entry(m.toObject(), media));
        out.hasNext = p.value("pageInfo").toObject().value("hasNextPage").toBool();
        return out;
    }

    QList<Entry> search(const QString &media, const QString &query, bool mature, const QVariantMap &) override {
        auto variables = adultVariable(mature);
        variables.insert("search", query.left(100));
        const auto data = anilist(QStringLiteral("query ($search: String, $adult: Boolean) { Page(perPage: 40) { media(type: MANGA, "
                                                 "search: $search, sort: SEARCH_MATCH, %1, isAdult: $adult) { %2 } } }")
                                      .arg(formatFilter(media), QString::fromLatin1(kAniListFields)),
                                  variables);
        QList<Entry> out;
        for (const auto &m : data.value("Page").toObject().value("media").toArray())
            out.append(entry(m.toObject(), media));
        return out;
    }

private:
    static inline const QList<QPair<QString, QString>> kShelves{
        {"trending", "sort: TRENDING_DESC"},
        {"popular", "sort: POPULARITY_DESC"},
        {"top", "sort: SCORE_DESC"},
        {"newest", "sort: START_DATE_DESC, status: RELEASING, popularity_greater: 1500"}};
    // Novels are AniList "manga" in the NOVEL format; comics are the rest.
    static QString formatFilter(const QString &media) {
        return media == QLatin1String("novel") ? QStringLiteral("format: NOVEL") : QStringLiteral("format_not_in: [NOVEL]");
    }
    // Adult titles only when asked for; null means either.
    static QJsonObject adultVariable(bool mature) {
        return mature ? QJsonObject{{"adult", QJsonValue::Null}} : QJsonObject{{"adult", false}};
    }
    static Entry entry(const QJsonObject &m, const QString &media) {
        auto e = anilistEntry(m);
        e.media = media;
        return e;
    }
};

// ---------------------------------------------------------------- MyAnimeList

const char *kMalFields = "alternative_titles,media_type,num_chapters,start_date,status,mean,synopsis,main_picture,nsfw";

// Novel Updates publishes translation rankings and Series Finder results as
// HTML. Use the public series cards only. Chapter links require a separate
// account and are not reading sources.
class NovelUpdates final : public Catalogue {
public:
    QString key() const override { return QStringLiteral("novelupdates"); }
    QString label() const override { return QStringLiteral("Novel Updates"); }
    bool supports(const QString &media) const override { return media == QLatin1String("novel"); }

    QList<Shelf> shelves(const QString &, bool mature) override {
        const QStringList keys{"trending", "popular", "updated"};
        QList<std::function<ListPage()>> jobs;
        for (const auto &name : keys)
            jobs.append([name, mature] { return fetch(name, 1, mature, {}); });
        const auto results = parallel(jobs);
        QList<Shelf> shelves;
        QString error;
        int status = 0;
        for (int i = 0; i < results.size(); ++i) {
            const auto &r = results[i];
            if (!r.ok()) {
                error = r.error;
                status = r.status;
                shelves.append({keys[i], {}, false, false, true});
            } else if (!r.value->entries.isEmpty()) {
                shelves.append({keys[i], r.value->entries, r.value->hasNext});
            }
        }
        if (!error.isEmpty() && std::all_of(shelves.cbegin(), shelves.cend(), [](const auto &s) { return s.missed; }))
            throw Error(error, status);
        return shelves;
    }

    ListPage list(const QString &media, const QString &name, int page, bool mature, const QString &period) override {
        if (name != "trending" && name != "popular" && name != "updated")
            return Catalogue::list(media, name, page, mature, period);
        return fetch(name, page, mature, {});
    }

    QList<Entry> search(const QString &, const QString &query, bool mature, const QVariantMap &) override {
        return fetch(QStringLiteral("search"), 1, mature, query.simplified().left(100)).entries;
    }

private:
    static ListPage fetch(const QString &name, int page, bool mature, const QString &search) {
        const bool finder = name == "updated" || name == "search";
        QUrl url(finder ? QStringLiteral("https://www.novelupdates.com/series-finder/")
                        : QStringLiteral("https://www.novelupdates.com/series-ranking/"));
        QUrlQuery params;
        if (finder) {
            params.addQueryItem("sf", "1");
            if (!search.isEmpty())
                params.addQueryItem("sh", QString::fromLatin1(QUrl::toPercentEncoding(search)));
            params.addQueryItem("sort", name == "updated" ? "sdate" : "sread");
            params.addQueryItem("order", "desc");
        } else {
            params.addQueryItem("rank", name == "trending" ? "week" : "popular");
        }
        if (page > 1)
            params.addQueryItem("pg", QString::number(page));
        url.setQuery(params);
        const auto response = Http::get(url, {{"Accept", "text/html"}, {"User-Agent", "SCANCORE (+https://scancore.onl/)"}});
        if (!response.ok())
            throw Error(QObject::tr("%1 is unavailable right now (%2).").arg(QStringLiteral("Novel Updates")).arg(response.status), response.status);

        HtmlDocument doc(response.body);
        const auto root = doc.root();
        const auto cards = root.select(QStringLiteral(".search_main_box_nu"));
        if (cards.isEmpty() && !(name == "search" && root.first(QStringLiteral("input#seriescontains"))))
            throw Error(QStringLiteral("Novel Updates did not return a series list."));
        ListPage result;
        result.hasNext = bool(root.first(QStringLiteral("a.next_page[rel=next]")));
        QSet<QString> seen;
        for (const auto &card : cards) {
            const auto title = card.first(QStringLiteral(".search_title a"));
            if (!title) continue;
            const auto series = url.resolved(QUrl(title.attr("href")));
            if (series.scheme() != "https" || series.host() != url.host() || !series.path().startsWith("/series/"))
                continue;
            Entry entry;
            entry.catalog = QStringLiteral("novelupdates");
            entry.media = QStringLiteral("novel");
            entry.type = QStringLiteral("Novel");
            entry.title = title.textTrim();
            entry.url = series.toString();
            entry.id = card.first(QStringLiteral(".search_title [id^=sid]")).attr("id").mid(3);
            if (entry.id.isEmpty()) entry.id = series.path().section('/', 2, 2);
            if (entry.id.isEmpty() || entry.title.isEmpty() || seen.contains(entry.id)) continue;
            const auto genres = card.select(QStringLiteral(".search_genre a"));
            // No per-title age rating. Require genre information in safe mode.
            entry.adult = genres.isEmpty();
            for (const auto &genre : genres) {
                const auto tag = genre.textTrim().toLower();
                if (tag == "adult" || tag == "mature" || tag == "smut" || tag == "ecchi" || tag == "hentai")
                    entry.adult = true;
            }
            if (!mature && entry.adult) continue;
            seen.insert(entry.id);
            entry.titles.append(entry.title);
            const auto image = card.first(QStringLiteral(".search_img_nu img")).attr("src");
            const auto cover = url.resolved(QUrl(image));
            if (!image.isEmpty() && cover.scheme() == "https" &&
                (cover.host() == "novelupdates.com" || cover.host().endsWith(".novelupdates.com")))
                entry.cover = cover.toString();
            const auto ratings = card.first(QStringLiteral(".search_ratings")).textTrim();
            entry.rating = ratings.section('(', 1, 1).section(')', 0, 0).trimmed();
            result.entries.append(entry);
        }
        return result;
    }
};

bool malNovel(const QString &type) { return type == QLatin1String("novel") || type == QLatin1String("light_novel"); }

class Mal : public Catalogue {
public:
    QString key() const override { return QStringLiteral("mal"); }
    QString label() const override { return QStringLiteral("MyAnimeList"); }
    bool supports(const QString &media) const override {
        return media == QLatin1String("comic") || media == QLatin1String("novel");
    }

    QList<Shelf> shelves(const QString &media, bool mature) override {
        const auto wanted = rankings(media);
        QList<std::function<QList<Entry>()>> jobs;
        for (const auto &[key, ranking] : wanted)
            jobs.append([this, ranking, media, mature] {
                const auto rows = call(QStringLiteral("/manga/ranking"),
                                       {{"ranking_type", ranking}, {"limit", "30"}, {"fields", kMalFields}}, mature);
                return entries(rows, media);
            });
        const auto results = parallel(jobs);
        QList<Shelf> out;
        QString error;
        for (int i = 0; i < results.size(); ++i) {
            if (!results[i].ok())
                error = results[i].error;
            out.append({wanted[i].first, results[i].ok() ? results[i].value->mid(0, 24) : QList<Entry>(), true, false, !results[i].ok()});
        }
        if (std::all_of(out.cbegin(), out.cend(), [](const auto &s) { return s.missed; }))
            throw Error(error);
        return out;
    }

    ListPage list(const QString &media, const QString &key, int page, bool mature, const QString &period) override {
        const auto wanted = rankings(media);
        const auto it = std::find_if(wanted.cbegin(), wanted.cend(), [&key](const auto &r) { return r.first == key; });
        if (it == wanted.cend())
            return Catalogue::list(media, key, page, mature, period);
        ListPage out;
        out.entries = entries(call(QStringLiteral("/manga/ranking"),
                                   {{"ranking_type", it->second}, {"limit", QString::number(kListPage)},
                                    {"offset", QString::number((page - 1) * kListPage)}, {"fields", kMalFields}},
                                   mature, &out.hasNext),
                              media);
        return out;
    }

    QList<Entry> search(const QString &media, const QString &query, bool mature, const QVariantMap &) override {
        // MyAnimeList refuses queries shorter than three letters.
        if (query.size() < 3)
            return {};
        return entries(call(QStringLiteral("/manga"), {{"q", query.left(64)}, {"limit", "40"}, {"fields", kMalFields}}, mature), media);
    }

    bool fill(Entry &entry, QStringList &genres) override {
        if (entry.id.isEmpty())
            return false;
        const auto m = ask(QStringLiteral("/manga/") + entry.id,
                           {{"fields", QString::fromLatin1(kMalFields) + QStringLiteral(",genres,authors{first_name,last_name}")}}, false);
        auto known = malEntry(m);
        for (const auto &value : m.value("authors").toArray()) {
            const auto person = value.toObject().value("node").toObject();
            known.author = QStringLiteral("%1 %2").arg(person.value("first_name").toString(), person.value("last_name").toString()).simplified();
            break;
        }
        complete(entry, known);
        for (const auto &g : m.value("genres").toArray())
            genres.append(g.toObject().value("name").toString());
        return true;
    }

private:
    // Its shelves, and the rankings they are.
    static QList<QPair<QString, QString>> rankings(const QString &media) {
        if (media == QLatin1String("novel"))
            return {{"top", "novels"}, {"lightnovels", "lightnovels"}};
        return {{"top", "manga"}, {"popular", "bypopularity"}, {"manhwa", "manhwa"}, {"manhua", "manhua"}};
    }

    static QJsonObject ask(const QString &path, QList<QPair<QString, QString>> params, bool mature) {
        QString id;
        {
            QMutexLocker lock(&g_malMutex);
            id = g_malClientId;
        }
        if (mature)
            params.append({QStringLiteral("nsfw"), QStringLiteral("true")});
        QUrl url(QStringLiteral("https://api.myanimelist.net/v2") + path);
        QUrlQuery query;
        for (const auto &[k, v] : params)
            query.addQueryItem(k, QString::fromUtf8(QUrl::toPercentEncoding(v)));
        url.setQuery(query);
        const auto response = Http::get(url, {{"X-MAL-CLIENT-ID", id.toUtf8()}, {"Accept", "application/json"}});
        if (!response.ok())
            throw Error(QObject::tr("%1 is unavailable right now (%2).").arg(QStringLiteral("MyAnimeList")).arg(response.status), response.status);
        return response.json().object();
    }

    // `more`, when given, is set to whether a next page follows.
    static QJsonArray call(const QString &path, const QList<QPair<QString, QString>> &params, bool mature, bool *more = nullptr) {
        const auto body = ask(path, params, mature);
        if (more)
            *more = body.value("paging").toObject().contains("next");
        return body.value("data").toArray();
    }

    // Rankings and search mix comics and novels; keep the asked media.
    static QList<Entry> entries(const QJsonArray &rows, const QString &media) {
        QList<Entry> out;
        for (const auto &row : rows) {
            auto e = malEntry(row.toObject().value("node").toObject());
            const bool novel = e.media == QLatin1String("novel");
            if (novel == (media == QLatin1String("novel")))
                out.append(e);
        }
        return out;
    }
};

} // namespace

ListPage Catalogue::list(const QString &, const QString &, int, bool, const QString &) {
    throw Error(QStringLiteral("%1 has no more of this list.").arg(label()));
}

static void addComickRatings(QUrlQuery &q, bool mature, QStringList include = {}, QStringList exclude = {}) {
    if (!mature) {
        // A filter saved before the switch was turned off cannot opt back in.
        include.removeIf([](const QString &s) { return s != "safe" && s != "suggestive"; });
        for (const auto &rating : {QStringLiteral("erotica"), QStringLiteral("pornographic")})
            if (!exclude.contains(rating))
                exclude.append(rating);
    }
    for (const auto &rating : include)
        q.addQueryItem(QStringLiteral("content_rating"), rating);
    for (const auto &rating : exclude)
        q.addQueryItem(QStringLiteral("excluded_content_rating"), rating);
}

QUrlQuery comickQuery(const QString &query, const QVariantMap &f, bool mature) {
    QUrlQuery q;
    if (!query.isEmpty())
        q.addQueryItem(QStringLiteral("q"), query.left(100));
    q.addQueryItem(QStringLiteral("page"), QStringLiteral("1"));
    q.addQueryItem(QStringLiteral("limit"), QStringLiteral("50"));
    q.addQueryItem(QStringLiteral("showall"), f.value("showall").toBool() ? QStringLiteral("true") : QStringLiteral("false"));
    // Comick's limits per list.
    const auto states = [&f](const char *key, int wanted, int most) {
        QStringList out;
        const auto map = f.value(QLatin1String(key)).toMap();
        for (auto it = map.cbegin(); it != map.cend() && out.size() < most; ++it) {
            const auto v = it.value();
            const int state = v.typeId() == QMetaType::QVariantMap ? v.toMap().value("state").toInt() : v.toInt();
            if (state == wanted)
                out.append(it.key());
        }
        return out;
    };
    const auto add = [&q](const QString &name, const QStringList &values) {
        for (const auto &v : values)
            q.addQueryItem(name, v);
    };
    add(QStringLiteral("genres"), states("genres", 1, 10));
    add(QStringLiteral("excludes"), states("genres", 2, 40));
    add(QStringLiteral("tags"), states("tags", 1, 10));
    add(QStringLiteral("excluded-tags"), states("tags", 2, 30));
    addComickRatings(q, mature, states("content", 1, 4), states("content", 2, 4));
    add(QStringLiteral("violence_rating"), states("violence", 1, 2));
    add(QStringLiteral("excluded_violence_rating"), states("violence", 2, 2));
    add(QStringLiteral("country"), f.value("country").toStringList().mid(0, 10));
    add(QStringLiteral("demographic"), f.value("demographic").toStringList());
    for (const char *key : {"sort", "status", "time", "from", "to", "minimum", "maximum"}) {
        const auto value = f.value(QLatin1String(key)).toString();
        if (!value.isEmpty() && value != QLatin1String("0"))
            q.addQueryItem(QLatin1String(key), value);
    }
    if (const auto rating = f.value("rating").toDouble(); rating > 0)
        q.addQueryItem(QStringLiteral("minimum_rating"), QString::number(rating));
    if (f.value("completed").toBool())
        q.addQueryItem(QStringLiteral("completed"), QStringLiteral("true"));
    return q;
}

Entry comickEntry(const QJsonObject &c) {
    static const QHash<QString, QString> kinds{{"kr", "Manhwa"}, {"cn", "Manhua"}, {"jp", "Manga"}};
    static const QStringList statuses{QString(), QStringLiteral("Ongoing"), QStringLiteral("Completed"),
                                      QStringLiteral("Cancelled"), QStringLiteral("Hiatus")};
    Entry e;
    e.catalog = QStringLiteral("comick");
    e.id = c.value("hid").toString();
    e.media = QStringLiteral("comic");
    QStringList titles{c.value("title").toString()};
    for (const auto &t : c.value("md_titles").toArray())
        titles.append(t.toObject().value("title").toString());
    e.titles = cleanTitles(titles);
    e.title = e.titles.value(0);
    const auto covers = c.value("md_covers").toArray();
    auto key = covers.isEmpty() ? QString() : covers.first().toObject().value("b2key").toString();
    // The medium size ("-m", always JPEG); the original can be half a megabyte.
    if (const auto dot = key.lastIndexOf(QLatin1Char('.')); dot > 0)
        key = key.left(dot) + QStringLiteral("-m.jpg");
    if (!key.isEmpty())
        e.cover = QStringLiteral("https://meo.comick.pictures/") + key;
    e.type = kinds.value(c.value("country").toString());
    e.status = statuses.value(c.value("status").toInt());
    e.year = c.value("year").toInt();
    const auto last = c.value("last_chapter");
    e.lastChapter = last.isDouble() ? QString::number(last.toDouble()) : QString();
    e.rating = c.value("bayesian_rating").toString();
    e.description = c.value("desc").toString();
    if (const auto at = QDateTime::fromString(c.value("uploaded_at").toString(), Qt::ISODate); at.isValid())
        e.updatedAt = at.toSecsSinceEpoch();
    e.slug = c.value("slug").toString();
    if (!e.slug.isEmpty())
        e.url = QStringLiteral("https://comick.dev/comic/") + e.slug;
    // Only known non-adult ratings can pass when adult sources are off.
    const auto rating = c.value("content_rating").toString().trimmed().toLower();
    e.adult = rating != QLatin1String("safe") && rating != QLatin1String("suggestive");
    if (!e.id.isEmpty())
        e.ids.insert(QStringLiteral("comick"), e.id);
    return e;
}

Entry comickPage(const QJsonObject &page, QStringList &genres) {
    const auto comic = page.value("comic").toObject();
    auto e = comickEntry(comic);
    QStringList authors;
    // ("Name (이름)": without the second.)
    for (const auto &a : page.value("authors").toArray())
        authors.append(a.toObject().value("name").toString().section(QStringLiteral(" ("), 0, 0).trimmed());
    e.author = cleanTitles(authors).mid(0, 2).join(QStringLiteral(", "));
    const auto links = comic.value("links").toObject();
    for (const auto &[from, to] : {std::pair{"al", "anilist"}, std::pair{"mal", "mal"}})
        if (const int id = links.value(QLatin1String(from)).toVariant().toInt(); id > 0)
            e.ids.insert(QString::fromLatin1(to), id);
    for (const auto &g : comic.value("md_comic_md_genres").toArray()) {
        const auto genre = g.toObject().value("md_genres").toObject();
        // (Formats: "Full Color", "Long Strip".)
        if (genre.value("group").toString() != QLatin1String("Format"))
            genres.append(genre.value("name").toString());
    }
    genres = cleanTitles(genres);
    return e;
}

QList<Entry> comickEntries(const QJsonArray &array, bool mature) {
    // The API can return excluded ratings even on a filtered request.
    QList<Entry> out;
    for (const auto &item : array) {
        const auto comic = item.toObject();
        if (comic.value("media_type").toString() == QLatin1String("anime"))
            continue;
        auto e = comickEntry(comic);
        if (!e.id.isEmpty() && (mature || !e.adult))
            out.append(e);
    }
    return out;
}

QHash<QString, QList<Entry>> comickTopLists(const QJsonObject &top, bool mature) {
    QHash<QString, QList<Entry>> out;
    for (const auto &shelf : kComickShelves) {
        if (!shelf.top)
            continue;
        const QString key = QLatin1String(shelf.key);
        const auto value = top.value(QLatin1String(shelf.top));
        if (!shelf.periods) {
            // This season's anime adaptations come as {year, season, data: [...]}.
            out.insert(key, comickEntries(value.isObject() ? value.toObject().value("data").toArray() : value.toArray(), mature));
            continue;
        }
        const auto byDays = value.toObject();
        for (const char *days : kPeriods)
            if (byDays.contains(QLatin1String(days)))
                out.insert(key + QLatin1Char('|') + QLatin1String(days), comickEntries(byDays.value(QLatin1String(days)).toArray(), mature));
        // The shelf: the week's, or the first period there is.
        for (const char *days : kPeriods) {
            const auto list = out.value(key + QLatin1Char('|') + QLatin1String(days));
            if (!list.isEmpty()) {
                out.insert(key, list);
                break;
            }
        }
    }
    return out;
}

QList<Shelf> comickShelves(const QHash<QString, QList<Entry>> &top, const QHash<QString, QList<Entry>> &searched, int size,
                           const QStringList &missed) {
    QList<Shelf> out;
    for (const auto &shelf : kComickShelves) {
        const QString key = QLatin1String(shelf.key);
        const auto entries = (shelf.top ? top : searched).value(key);
        // (/top is missed as a whole, by an empty name.)
        const bool lost = missed.contains(shelf.top ? QString() : key);
        if (!entries.isEmpty() || lost)
            out.append({key, entries.mid(0, size), true, shelf.periods, lost});
    }
    return out;
}

QUrlQuery comickListQuery(const QString &key, int page, int limit, bool mature) {
    const auto *shelf = comickShelf(key);
    if (!shelf || !shelf->search)
        return {};
    QUrlQuery q(QString::fromLatin1(shelf->search));
    q.addQueryItem(QStringLiteral("page"), QString::number(page));
    q.addQueryItem(QStringLiteral("limit"), QString::number(limit));
    q.addQueryItem(QStringLiteral("showall"), QStringLiteral("false"));
    addComickRatings(q, mature);
    return q;
}

QStringList comickSearchedKeys() {
    QStringList out;
    for (const auto &shelf : kComickShelves)
        if (shelf.search)
            out.append(QLatin1String(shelf.key));
    return out;
}

Entry anilistEntry(const QJsonObject &m) {
    static const QHash<QString, QString> statuses{{"RELEASING", "Ongoing"}, {"FINISHED", "Completed"},
                                                  {"CANCELLED", "Cancelled"}, {"HIATUS", "Hiatus"},
                                                  {"NOT_YET_RELEASED", "Upcoming"}};
    static const QHash<QString, QString> kinds{{"KR", "Manhwa"}, {"CN", "Manhua"}, {"TW", "Manhua"}, {"JP", "Manga"}};
    Entry e;
    e.catalog = QStringLiteral("anilist");
    e.id = QString::number(m.value("id").toInt());
    const bool novel = m.value("format").toString() == QLatin1String("NOVEL");
    e.media = novel ? QStringLiteral("novel") : QStringLiteral("comic");
    const auto t = m.value("title").toObject();
    QStringList titles{t.value("english").toString(), t.value("romaji").toString(), t.value("native").toString()};
    for (const auto &s : m.value("synonyms").toArray())
        titles.append(s.toString());
    e.titles = cleanTitles(titles);
    e.title = e.titles.value(0);
    e.cover = m.value("coverImage").toObject().value("large").toString();
    e.type = novel ? QStringLiteral("Novel") : kinds.value(m.value("countryOfOrigin").toString(), QStringLiteral("Manga"));
    e.status = statuses.value(m.value("status").toString());
    e.year = m.value("startDate").toObject().value("year").toInt();
    if (const auto chapters = m.value("chapters").toInt(); chapters > 0)
        e.lastChapter = QString::number(chapters);
    e.rating = rating(m.value("averageScore").toDouble() / 10);
    e.description = m.value("description").toString();
    for (const auto &value : m.value("staff").toObject().value("edges").toArray()) {
        const auto edge = value.toObject();
        if (!edge.value("role").toString().contains(QLatin1String("Story"), Qt::CaseInsensitive))
            continue;
        e.author = edge.value("node").toObject().value("name").toObject().value("full").toString().simplified();
        break;
    }
    e.url = m.value("siteUrl").toString();
    e.adult = m.value("isAdult").toBool();
    e.ids.insert(QStringLiteral("anilist"), m.value("id").toInt());
    if (const auto mal = m.value("idMal").toInt(); mal > 0)
        e.ids.insert(QStringLiteral("mal"), mal);
    return e;
}

Entry malEntry(const QJsonObject &n) {
    static const QHash<QString, QString> statuses{{"currently_publishing", "Ongoing"}, {"finished", "Completed"},
                                                  {"discontinued", "Cancelled"}, {"on_hiatus", "Hiatus"},
                                                  {"not_yet_published", "Upcoming"}};
    static const QHash<QString, QString> kinds{{"manga", "Manga"}, {"manhwa", "Manhwa"}, {"manhua", "Manhua"},
                                               {"one_shot", "One-shot"}, {"doujinshi", "Doujinshi"},
                                               {"novel", "Novel"}, {"light_novel", "Light novel"}, {"oel", "OEL"}};
    Entry e;
    e.catalog = QStringLiteral("mal");
    e.id = QString::number(n.value("id").toInt());
    const auto type = n.value("media_type").toString();
    e.media = malNovel(type) ? QStringLiteral("novel") : QStringLiteral("comic");
    const auto alt = n.value("alternative_titles").toObject();
    QStringList titles{n.value("title").toString(), alt.value("en").toString(), alt.value("ja").toString()};
    for (const auto &s : alt.value("synonyms").toArray())
        titles.append(s.toString());
    e.titles = cleanTitles(titles);
    e.title = e.titles.value(0);
    const auto picture = n.value("main_picture").toObject();
    e.cover = picture.value("large").toString(picture.value("medium").toString());
    e.type = kinds.value(type, QStringLiteral("Manga"));
    e.status = statuses.value(n.value("status").toString());
    e.year = n.value("start_date").toString().left(4).toInt();
    if (const auto chapters = n.value("num_chapters").toInt(); chapters > 0)
        e.lastChapter = QString::number(chapters);
    e.rating = rating(n.value("mean").toDouble());
    e.description = n.value("synopsis").toString();
    e.url = QStringLiteral("https://myanimelist.net/manga/%1").arg(n.value("id").toInt());
    // MyAnimeList's "white" is safe for work; "gray" and "black" are not.
    e.adult = n.contains("nsfw") && n.value("nsfw").toString() != QLatin1String("white");
    e.ids.insert(QStringLiteral("mal"), n.value("id").toInt());
    return e;
}

QString chosen(const QString &media) {
    if (media == QLatin1String("novel"))
        return Database::pref(QStringLiteral("setting.catalogNovel"), QStringLiteral("anilist")).toString();
    const auto comic = Database::pref(QStringLiteral("setting.catalogComic")).toString();
    if (!comic.isEmpty())
        return comic;
    // Before 2.0 the only catalogue was Comick's, switched by comickCatalog.
    return Database::pref(QStringLiteral("setting.comickCatalog"), true).toBool() ? QStringLiteral("comick")
                                                                                 : QStringLiteral("none");
}

void setMalClientId(const QString &id) {
    QMutexLocker lock(&g_malMutex);
    g_malClientId = id;
}

bool malAvailable() {
    QMutexLocker lock(&g_malMutex);
    return !g_malClientId.isEmpty();
}

std::shared_ptr<Catalogue> byKey(const QString &key) {
    static const auto comick = std::make_shared<Comick>();
    static const auto anilistCatalogue = std::make_shared<AniList>();
    static const auto mal = std::make_shared<Mal>();
    static const auto novelUpdates = std::make_shared<NovelUpdates>();
    if (key == QLatin1String("novelupdates"))
        return novelUpdates;
    if (key == QLatin1String("comick"))
        return comick;
    if (key == QLatin1String("anilist"))
        return anilistCatalogue;
    if (key == QLatin1String("mal") && malAvailable())
        return mal;
    return nullptr;
}

std::shared_ptr<Catalogue> forMedia(const QString &chosen, const QString &media) {
    if (chosen.isEmpty() || chosen == QLatin1String("none"))
        return nullptr;
    if (auto catalogue = byKey(chosen); catalogue && catalogue->supports(media))
        return catalogue;
    return byKey(QStringLiteral("anilist"));
}

QVariantMap about(const Entry &asked) {
    const auto cacheKey = QStringLiteral("catalog-about:%1:%2").arg(asked.catalog, asked.id);
    if (!asked.id.isEmpty())
        if (const auto cached = Database::cacheGet(cacheKey))
            return QJsonDocument::fromJson(*cached).toVariant().toMap();
    auto entry = asked;
    QStringList genres;
    bool known = false;
    const auto ask = [&known](const std::function<bool()> &fill) {
        try {
            known = fill() || known;
        } catch (const Error &) {
            // Unreachable or without it: what is known already will do.
        }
    };
    if (const auto own = byKey(entry.catalog))
        ask([&] { return own->fill(entry, genres); });
    if (entry.catalog != QLatin1String("anilist") && (entry.description.isEmpty() || genres.isEmpty()))
        ask([&] { return fromAniList(entry, genres); });
    auto map = entry.toMap();
    map.insert(QStringLiteral("genres"), genres);
    if (known && !asked.id.isEmpty())
        Database::cachePut(cacheKey, QJsonDocument::fromVariant(map).toJson(QJsonDocument::Compact), 86400);
    return map;
}

QVariantMap openCard(const QString &media, int anilistId, const QString &title) {
    const auto name = title.simplified().left(100);
    if (anilistId <= 0 && name.isEmpty())
        return {};
    const auto cacheKey = QStringLiteral("anilist-card:%1:%2").arg(media, anilistId > 0 ? QString::number(anilistId) : QLatin1Char('=') + name.toLower());
    if (const auto cached = Database::cacheGet(cacheKey))
        return QJsonDocument::fromJson(*cached).toVariant().toMap();
    QVariantMap out;
    try {
        const auto fields = QStringLiteral("isAdult siteUrl title { romaji english native } synonyms coverImage { extraLarge large }");
        const auto data = anilistId > 0
            ? anilist(QStringLiteral("query ($id: Int) { Page(perPage: 1) { media(id: $id) { %1 } } }").arg(fields), {{"id", anilistId}})
            : anilist(QStringLiteral("query ($search: String) { Page(perPage: 6) { media(search: $search, %1) { %2 } } }")
                          .arg(media == QLatin1String("anime")   ? QStringLiteral("type: ANIME")
                               : media == QLatin1String("novel") ? QStringLiteral("type: MANGA, format: NOVEL")
                                                                 : QStringLiteral("type: MANGA, format_not_in: [NOVEL]"),
                               fields),
                      {{"search", name}});
        const auto wanted = normalizedTitle(name);
        for (const auto &value : data.value("Page").toObject().value("media").toArray()) {
            const auto m = value.toObject();
            auto names = m.value("synonyms").toVariant().toStringList();
            for (const auto &n : m.value("title").toObject())
                names.append(n.toString());
            if (anilistId <= 0 && std::none_of(names.cbegin(), names.cend(), [&wanted](const QString &n) { return normalizedTitle(n) == wanted; }))
                continue;
            if (!m.value("isAdult").toBool())
{
                const auto covers = m.value("coverImage").toObject();
                out = {{"cover", covers.value(covers.contains("extraLarge") ? "extraLarge" : "large").toString()}, {"link", m.value("siteUrl").toString()}};
            }
            break;
        }
        Database::cachePut(cacheKey, QJsonDocument::fromVariant(out).toJson(QJsonDocument::Compact), 7 * 86400);
    } catch (const Error &) {
        // Unreachable: SCANCORE's own picture.
    }
    return out;
}

QList<Entry> related(const QString &media, int anilistId, const QString &title, bool mature) {
    const auto name = title.simplified().left(100);
    if (anilistId <= 0 && name.isEmpty())
        return {};
    const auto cacheKey = QStringLiteral("anilist-related:%1:%2:%3").arg(media).arg(anilistId).arg(anilistId > 0 ? QString() : name.toLower());
    QJsonArray nodes;
    if (auto cached = Database::cacheGet(cacheKey)) {
        nodes = QJsonDocument::fromJson(*cached).array();
    } else {
        const bool novel = media == QLatin1String("novel");
        const auto pick = anilistId > 0 ? QStringLiteral("query ($id: Int) { Media(id: $id)")
                                        : QStringLiteral("query ($search: String) { Media(search: $search, type: MANGA, %1)")
                                              .arg(novel ? QStringLiteral("format: NOVEL") : QStringLiteral("format_not_in: [NOVEL]"));
        const QJsonObject variables = anilistId > 0 ? QJsonObject{{"id", anilistId}} : QJsonObject{{"search", name}};
        try {
            // (Its relations: whether there is an order to read it in.)
            const auto data = anilist(pick + QStringLiteral(" { id type format popularity relations { edges { relationType(version: 2) node { id type format popularity } } } "
                                                            "recommendations(sort: [RATING_DESC, ID_DESC], page: 1, perPage: 20) "
                                                            "{ nodes { mediaRecommendation { %1 } } } } }")
                                                 .arg(QString::fromLatin1(kAniListCardFields)),
                                      variables);
            watchorder::note(data.value("Media").toObject());
            for (const auto &n : data.value("Media").toObject().value("recommendations").toObject().value("nodes").toArray())
                if (const auto m = n.toObject().value("mediaRecommendation"); m.isObject())
                    nodes.append(m);
        } catch (const Error &e) {
            // Not a title AniList knows (404): nothing, and not asked again
            // today. Busy or unreachable: nothing for now.
            if (e.status() != 404)
                return {};
        }
        Database::cachePut(cacheKey, QJsonDocument(nodes).toJson(QJsonDocument::Compact), 86400);
    }
    QList<Entry> out;
    for (const auto &value : nodes) {
        const auto m = value.toObject();
        // Recommendations cross formats; a comic's are comics, a novel's novels.
        if ((m.value("format").toString() == QLatin1String("NOVEL")) != (media == QLatin1String("novel")))
            continue;
        if (m.value("isAdult").toBool() && !mature)
            continue;
        auto e = anilistEntry(m);
        e.media = media;
        out.append(e);
    }
    return out;
}

namespace {

// A row of them, not everybody who ever walks by.
constexpr int kCharacters = 25;

// A comic's on Comick, which goes by the page's name there and not by its id.
QVariantList fromComick(const QString &hid, QString slug) {
    if (slug.isEmpty()) {
        const auto page = Http::get(QUrl(QStringLiteral("https://api.comick.dev/v1.0/comic/%1/").arg(hid)), kComickHeaders);
        if (!page.ok())
            throw Error(QObject::tr("%1 is unavailable right now (%2).").arg(QStringLiteral("Comick")).arg(page.status), page.status);
        slug = page.json().object().value("comic").toObject().value("slug").toString();
        if (slug.isEmpty())
            return {};
    }
    const auto response = Http::get(QUrl(QStringLiteral("https://api.comick.dev/characters/titles/comic/%1/preview").arg(slug)), kComickHeaders);
    if (response.status == 404)
        return {};
    if (!response.ok())
        throw Error(QObject::tr("%1 is unavailable right now (%2).").arg(QStringLiteral("Comick")).arg(response.status), response.status);
    return comickCharacters(response.json().object());
}

QVariantList fromAniList(const QString &media, int anilistId, const QString &name) {
    const auto fields = QStringLiteral("title { romaji english native } synonyms characters(sort: [ROLE, RELEVANCE, ID], page: 1, perPage: %1) "
                                       "{ edges { role node { id name { full } image { large } dateOfBirth { month day } siteUrl } } }").arg(kCharacters);
    const auto data = anilistId > 0
        ? anilist(QStringLiteral("query ($id: Int) { Page(perPage: 1) { media(id: $id) { %1 } } }").arg(fields), {{"id", anilistId}})
        : anilist(QStringLiteral("query ($search: String) { Page(perPage: 4) { media(search: $search, %1) { %2 } } }")
                      .arg(media == QLatin1String("anime")   ? QStringLiteral("type: ANIME")
                           : media == QLatin1String("novel") ? QStringLiteral("type: MANGA, format: NOVEL")
                                                             : QStringLiteral("type: MANGA, format_not_in: [NOVEL]"),
                           fields),
                  {{"search", name}});
    const auto wanted = normalizedTitle(name);
    for (const auto &value : data.value("Page").toObject().value("media").toArray()) {
        const auto m = value.toObject();
        auto names = m.value("synonyms").toVariant().toStringList();
        for (const auto &n : m.value("title").toObject())
            names.append(n.toString());
        // (Another title's people would be worse than none.)
        if (anilistId > 0 || std::any_of(names.cbegin(), names.cend(), [&wanted](const QString &n) { return normalizedTitle(n) == wanted; }))
            return anilistCharacters(m);
    }
    return {};
}

} // namespace

static QVariantMap anilistPerson(const QJsonObject &who) {
    const auto name = who.value("name").toObject().value("full").toString().simplified();
    if (name.isEmpty())
        return {};
    auto picture = who.value("image").toObject().value("large").toString();
    // (Its stand-in for somebody without a picture.)
    if (picture.endsWith(QLatin1String("default.jpg")))
        picture.clear();
    const auto born = who.value("dateOfBirth").toObject();
    const int month = born.value("month").toInt(), day = born.value("day").toInt();
    return {{"id", who.value("id").toInt()},
            {"title", name},
            {"cover", picture},
            {"born", month > 0 && day > 0 ? QStringLiteral("%1-%2").arg(month, 2, 10, QLatin1Char('0')).arg(day, 2, 10, QLatin1Char('0')) : QString()},
            {"link", who.value("siteUrl").toString()}};
}

QVariantList anilistCharacters(const QJsonObject &media) {
    QVariantList out;
    for (const auto &value : media.value("characters").toObject().value("edges").toArray()) {
        const auto edge = value.toObject();
        auto person = anilistPerson(edge.value("node").toObject());
        if (person.isEmpty())
            continue;
        const auto role = edge.value("role").toString().toLower();
        person.insert(QStringLiteral("role"), role == QLatin1String("main") || role == QLatin1String("supporting") ? role : QString());
        out.append(person);
    }
    return out;
}

QVariantList anilistPeople(const QJsonArray &characters, bool mature) {
    QVariantList out;
    for (const auto &value : characters) {
        const auto who = value.toObject();
        auto person = anilistPerson(who);
        const auto best = who.value("media").toObject().value("nodes").toArray().at(0).toObject();
        if (person.isEmpty() || (!mature && best.value("isAdult").toBool()))
            continue;
        const auto title = best.value("title").toObject();
        const auto english = title.value("english").toString();
        person.insert(QStringLiteral("from"), english.isEmpty() ? title.value("romaji").toString() : english);
        out.append(person);
    }
    return out;
}

QVariantList findCharacters(const QString &query, bool mature) {
    const auto name = query.simplified().left(100);
    const auto cacheKey = QStringLiteral("people:%1:%2").arg(mature ? QStringLiteral("all") : QStringLiteral("sfw"), name.toLower());
    if (const auto cached = Database::cacheGet(cacheKey))
        return QJsonDocument::fromJson(*cached).toVariant().toList();
    const auto fields = QStringLiteral("id name { full } image { large } dateOfBirth { month day } siteUrl media(sort: POPULARITY_DESC, perPage: 1) { nodes { isAdult title { romaji english } } }");
    const auto data = name.isEmpty()
        ? anilist(QStringLiteral("query { Page(perPage: 30) { characters(sort: [FAVOURITES_DESC]) { %1 } } }").arg(fields), {})
        : anilist(QStringLiteral("query ($search: String) { Page(perPage: 30) { characters(search: $search, sort: [SEARCH_MATCH, FAVOURITES_DESC]) { %1 } } }").arg(fields),
                  {{"search", name}});
    const auto out = anilistPeople(data.value("Page").toObject().value("characters").toArray(), mature);
    Database::cachePut(cacheKey, QJsonDocument::fromVariant(out).toJson(QJsonDocument::Compact), 86400);
    return out;
}

QVariantList comickCharacters(const QJsonObject &answer) {
    QVariantList main, rest;
    for (const auto &value : answer.value("characters").toArray()) {
        const auto who = value.toObject();
        const auto name = who.value("name").toString().simplified();
        if (name.isEmpty())
            continue;
        const auto role = who.value("role").toString().toLower();
        const auto slug = who.value("slug").toString();
        const QVariantMap map{{"id", who.value("id").toInt()},
                              {"title", name},
                              {"cover", who.value("image").toString()},
                              {"role", role == QLatin1String("main") || role == QLatin1String("supporting") ? role : QString()},
                              {"link", slug.isEmpty() ? QString() : QStringLiteral("https://comick.dev/character/") + slug}};
        (role == QLatin1String("main") ? main : rest).append(map);
    }
    return (main + rest).mid(0, kCharacters);
}

QString withoutSpoilers(const QString &text) {
    static const QRegularExpression spoiler(QStringLiteral("~!.*?(?:!~|$)"), QRegularExpression::DotMatchesEverythingOption);
    return QString(text).remove(spoiler).trimmed();
}

QString characterAbout(const QString &link) {
    static const QRegularExpression page(QStringLiteral("^https://anilist\\.co/character/(\\d+)"));
    const auto match = page.match(link);
    if (!match.hasMatch())
        return {};
    const auto cacheKey = QStringLiteral("person:") + match.captured(1);
    if (const auto cached = Database::cacheGet(cacheKey))
        return QString::fromUtf8(*cached);
    const auto data = anilist(QStringLiteral("query ($id: Int) { Character(id: $id) { description } }"), {{"id", match.captured(1).toInt()}});
    const auto about = withoutSpoilers(data.value("Character").toObject().value("description").toString());
    Database::cachePut(cacheKey, about.toUtf8(), 7 * 86400);
    return about;
}

int anilistIdForMal(const QString &media, int malId) {
    if (malId <= 0)
        return 0;
    const bool anime = media == QLatin1String("anime");
    const auto cacheKey = QStringLiteral("anilist-of-mal:%1:%2").arg(anime ? QStringLiteral("anime") : QStringLiteral("manga")).arg(malId);
    if (const auto cached = Database::cacheGet(cacheKey))
        return cached->toInt();
    int id = 0;
    try {
        id = anilist(QStringLiteral("query ($id: Int) { Media(idMal: $id, type: %1) { id } }").arg(anime ? QStringLiteral("ANIME") : QStringLiteral("MANGA")),
                     {{"id", malId}}).value("Media").toObject().value("id").toInt();
    } catch (const Error &e) {
        if (e.status() != 404)
            return 0;
    }
    Database::cachePut(cacheKey, QByteArray::number(id), 30 * 86400);
    return id;
}

QVariantList characters(const QString &media, int anilistId, const QString &title, const QString &hid, const QString &slug, bool anilistFirst) {
    const auto name = title.simplified().left(100);
    if (hid.isEmpty() && anilistId <= 0 && name.isEmpty())
        return {};
    const auto cacheKey = QStringLiteral("characters:%1:%2").arg(media, !hid.isEmpty() && !anilistFirst ? QStringLiteral("comick:") + hid
                                                                        : anilistId > 0               ? QString::number(anilistId)
                                                                                                      : QLatin1Char('=') + name.toLower());
    if (const auto cached = Database::cacheGet(cacheKey))
        return QJsonDocument::fromJson(*cached).toVariant().toList();
    QVariantList out;
    // Nobody there is an answer too, and kept; no answer is not.
    bool answered = false, missed = false;
    const auto ask = [&](const std::function<QVariantList()> &from) {
        if (!out.isEmpty())
            return;
        try {
            out = from();
            answered = true;
        } catch (const Error &e) {
            if (e.status() == 499)
                throw;
            answered = answered || e.status() == 404;
            missed = missed || e.status() != 404;
        }
    };
    const auto askAniList = [&] {
        if (anilistId > 0 || !name.isEmpty())
            ask([&] { return fromAniList(media, anilistId, name); });
    };
    if (anilistFirst)
        askAniList();
    if (!hid.isEmpty())
        ask([&] { return fromComick(hid, slug); });
    if (!anilistFirst)
        askAniList();
    if (!answered || (out.isEmpty() && missed)) {
        const auto stale = Database::cacheGet(cacheKey, true);
        return stale ? QJsonDocument::fromJson(*stale).toVariant().toList() : QVariantList();
    }
    Database::cachePut(cacheKey, QJsonDocument::fromVariant(out).toJson(QJsonDocument::Compact), 86400);
    return out;
}

QHash<int, QJsonObject> sourceNovels(const QList<int> &comics) {
    QHash<int, QJsonObject> out;
    QList<int> missing;
    const auto key = [](int id) { return QStringLiteral("anilist-source-novel:%1").arg(id); };
    for (const int id : comics) {
        if (auto cached = Database::cacheGet(key(id)))
            out.insert(id, QJsonDocument::fromJson(*cached).object());
        else
            missing.append(id);
    }
    for (int at = 0; at < missing.size(); at += 20) {
        const auto some = missing.mid(at, 20);
        QStringList parts;
        // (AniList names a source only in version 2: the first one says
        // ADAPTATION both ways.)
        for (const int id : some)
            parts.append(QStringLiteral("c%1: Media(id: %1) { relations { edges { relationType(version: 2) node { %2 } } } }")
                             .arg(id).arg(QString::fromLatin1(kAniListFields)));
        const auto data = anilist(QStringLiteral("query { %1 }").arg(parts.join(QLatin1Char(' '))), {});
        for (const int id : some) {
            QJsonObject novel;
            for (const auto &value : data.value(QStringLiteral("c%1").arg(id)).toObject().value("relations").toObject().value("edges").toArray()) {
                const auto edge = value.toObject(), node = edge.value("node").toObject();
                if (edge.value("relationType").toString() == QLatin1String("SOURCE") && node.value("format").toString() == QLatin1String("NOVEL")) {
                    novel = node;
                    break;
                }
            }
            out.insert(id, novel);
            Database::cachePut(key(id), QJsonDocument(novel).toJson(QJsonDocument::Compact), 7 * 86400);
        }
    }
    return out;
}

} // namespace sc::catalogue
