// HTTP add-ons as anime sources (see Addon.h): catalogues to browse and
// search, a film's or show's page and episodes from its "meta", and the
// streams of an episode as one hoster. Magnets are separate manual actions,
// never videos that autoplay, downloads or a source test can open.

#include "Addon.h"
#include "Debrid.h"
#include "core/Profiles.h"

#include "core/Database.h"
#include "core/Http.h"
#include "core/Parallel.h"
#include "extensions/AnimeSource.h"
#include "extensions/Host.h"

#include <QDateTime>
#include <QElapsedTimer>
#include <QHash>
#include <QJsonDocument>
#include <QMutex>
#include <QRegularExpression>
#include <QSet>
#include <QUrl>

#include <algorithm>

namespace sc::addons {

namespace {

constexpr qint64 kManifestTtl = 6 * 3600;

// Shows and films an add-on has streams for but no page of its own: their
// pages from the public metadata add-ons (IMDb ids, and Kitsu for anime).
const QString kMetaImdb = QStringLiteral("https://v3-cinemeta.strem.io");
const QString kMetaKitsu = QStringLiteral("https://anime-kitsu.strem.fun");

QString enc(const QString &s) { return QString::fromLatin1(QUrl::toPercentEncoding(s)); }
QString dec(const QString &s) { return QUrl::fromPercentEncoding(s.toUtf8()); }

// "name=value&…" as add-ons read the extra part of a path.
QString extraPart(const QList<QPair<QString, QString>> &extra) {
    QStringList parts;
    for (const auto &[k, v] : extra)
        if (!v.isEmpty())
            parts.append(k + QLatin1Char('=') + enc(v));
    return parts.join(QLatin1Char('&'));
}

QJsonObject fetch(const QString &base, const QString &resource, const QString &type, const QString &id,
                  const QList<QPair<QString, QString>> &extra = {}, int timeoutMs = 15000) {
    auto path = QStringLiteral("/%1/%2/%3").arg(resource, enc(type), enc(id));
    if (const auto e = extraPart(extra); !e.isEmpty())
        path += QLatin1Char('/') + e;
    const auto response = Http::get(QUrl(under(base, path + QStringLiteral(".json"))), {{"Accept", "application/json"}}, timeoutMs);
    if (!response.ok())
        throw Error(response.status == 0 ? QObject::tr("The add-on could not be reached.")
                                         : QObject::tr("The add-on answered with an error (%1).").arg(response.status),
                    response.status);
    return QJsonDocument::fromJson(response.body).object();
}

// What the manifest says a resource covers: its types and id prefixes
// (empty: any id).
struct Resource {
    bool offered = false;
    QStringList types;
    QStringList prefixes;
};

Resource resourceOf(const QJsonObject &manifest, const QString &name) {
    Resource r;
    for (const auto &v : manifest.value(QStringLiteral("resources")).toArray()) {
        if (v.isString() && v.toString() == name) {
            r.offered = true;
            for (const auto &t : manifest.value(QStringLiteral("types")).toArray())
                r.types.append(t.toString());
            for (const auto &p : manifest.value(QStringLiteral("idPrefixes")).toArray())
                r.prefixes.append(p.toString());
        } else if (v.isObject() && v.toObject().value(QStringLiteral("name")).toString() == name) {
            const auto o = v.toObject();
            r.offered = true;
            const auto types = o.contains(QStringLiteral("types")) ? o.value(QStringLiteral("types")).toArray()
                                                                     : manifest.value(QStringLiteral("types")).toArray();
            for (const auto &t : types)
                r.types.append(t.toString());
            const auto prefixes = o.contains(QStringLiteral("idPrefixes")) ? o.value(QStringLiteral("idPrefixes")).toArray()
                                                                            : manifest.value(QStringLiteral("idPrefixes")).toArray();
            for (const auto &p : prefixes)
                r.prefixes.append(p.toString());
        }
    }
    return r;
}

bool covers(const Resource &r, const QString &type, const QString &id) {
    if (!r.offered || (!r.types.isEmpty() && !r.types.contains(type)))
        return false;
    return r.prefixes.isEmpty() || std::any_of(r.prefixes.cbegin(), r.prefixes.cend(), [&](const QString &p) { return id.startsWith(p); });
}

bool peerToPeerOnly(const QJsonObject &manifest) {
    return manifest.value(QStringLiteral("behaviorHints")).toObject().value(QStringLiteral("p2p")).toBool();
}

// 2160, 1080, 720…, read from a stream's name and description.
int resolutionOf(const QString &text) {
    static const QRegularExpression re(QStringLiteral(R"((2160|1440|1080|720|576|480|360)p|\b(4k|uhd)\b)"),
                                       QRegularExpression::CaseInsensitiveOption);
    const auto m = re.match(text);
    if (!m.hasMatch())
        return 0;
    return m.captured(1).isEmpty() ? 2160 : m.captured(1).toInt();
}

QString linkOf(const QString &url) {
    const auto wrapped = ext::unwrapUrl(url);
    return wrapped ? wrapped->url : url;
}

// What a catalogue must be given, whether it takes something, and its genres.
QStringList required(const QJsonObject &c) {
    QStringList names;
    for (const auto &e : c.value(QStringLiteral("extra")).toArray())
        if (e.toObject().value(QStringLiteral("isRequired")).toBool())
            names.append(e.toObject().value(QStringLiteral("name")).toString());
    for (const auto &e : c.value(QStringLiteral("extraRequired")).toArray())
        names.append(e.toString());
    return names;
}

bool supports(const QJsonObject &c, const QString &name) {
    for (const auto &e : c.value(QStringLiteral("extra")).toArray())
        if (e.toObject().value(QStringLiteral("name")).toString() == name)
            return true;
    for (const auto &e : c.value(QStringLiteral("extraSupported")).toArray())
        if (e.toString() == name)
            return true;
    return false;
}

QStringList genresOf(const QJsonObject &c) {
    QStringList out;
    for (const auto &e : c.value(QStringLiteral("extra")).toArray())
        if (e.toObject().value(QStringLiteral("name")).toString() == QLatin1String("genre"))
            for (const auto &o : e.toObject().value(QStringLiteral("options")).toArray())
                out.append(o.toString());
    for (const auto &o : c.value(QStringLiteral("genres")).toArray())
        out.append(o.toString());
    out.removeAll(QString());
    out.removeDuplicates();
    return out;
}

// How a catalogue is named in Server::hiddenCatalogues.
QString catalogueKey(const QJsonObject &c) { return c.value(QStringLiteral("type")).toString() + QLatin1Char('/') + c.value(QStringLiteral("id")).toString(); }

// The catalogues that can be browsed one by one: those that need nothing but
// a genre (which the Genre filter gives them).
bool browses(const QJsonObject &c) {
    auto need = required(c);
    need.removeAll(QStringLiteral("genre"));
    return need.isEmpty();
}
bool searches(const QJsonObject &c) {
    return supports(c, QStringLiteral("search")) && required(c).value(0, QStringLiteral("search")) == QLatin1String("search");
}

std::optional<servers::Server> serverOf(const QString &sourceKey) {
    if (!sourceKey.startsWith(QLatin1String("aniyomi:server-")))
        return std::nullopt;
    auto server = servers::byId(sourceKey.mid(int(qstrlen("aniyomi:server-"))));
    if (!server || server->kind != QLatin1String("addon"))
        return std::nullopt;
    return server;
}

// A page for a film or show: the add-on's own when it has one, else the
// public metadata add-ons'.
QJsonObject metaOf(const QString &base, const QJsonObject &manifest, const QString &type, const QString &id) {
    QStringList bases;
    if (covers(resourceOf(manifest, QStringLiteral("meta")), type, id))
        bases.append(base);
    bases.append(id.startsWith(QLatin1String("kitsu:")) ? kMetaKitsu : kMetaImdb);
    QString error;
    for (const auto &b : std::as_const(bases)) {
        const auto cacheKey = QStringLiteral("addon:meta:%1:%2:%3").arg(b, type, id);
        if (const auto cached = Database::cacheGet(cacheKey))
            return QJsonDocument::fromJson(*cached).object();
        try {
            const auto meta = fetch(b, QStringLiteral("meta"), type, id).value(QStringLiteral("meta")).toObject();
            if (!meta.isEmpty()) {
                Database::cachePut(cacheKey, QJsonDocument(meta).toJson(QJsonDocument::Compact), 3 * 3600);
                return meta;
            }
        } catch (const Error &e) {
            error = e.message();
            if (const auto stale = Database::cacheGet(cacheKey, true))
                return QJsonDocument::fromJson(*stale).object();
        }
    }
    throw Error(error.isEmpty() ? QObject::tr("The add-on has no page for this.") : error, 404);
}

// ------------------------------------------------------------------ source

class AddonSource : public ext::AnimeSource {
public:
    AddonSource(const ext::SourceEntry &entry, servers::Server server)
        : AnimeSource(entry), m_server(std::move(server)), m_base(sc::addons::baseUrl(m_server.url)) {}

    bool isServer() const override { return true; }
    QString imageReferer() const override { return {}; }
    QString webUrl(const QString &url) const override {
        Q_UNUSED(url)
        return sc::addons::under(m_base, QStringLiteral("/manifest.json"));
    }

    QString byIds(const QJsonObject &ids, const QString &kind, int season) override {
        QJsonObject m;
        try {
            m = manifest(m_server);
        } catch (const Error &) {
            return {};
        }
        if (peerToPeerOnly(m) && profiles::maturity() != profiles::All)
            return {};
        const auto stream = resourceOf(m, QStringLiteral("stream"));
        const QString type = kind == QLatin1String("movie") ? QStringLiteral("movie") : QStringLiteral("series");
        const auto imdb = ids.value(QStringLiteral("imdb")).toString();
        const auto kitsu = ids.value(QStringLiteral("kitsu")).toVariant().toString();
        const auto tmdb = ids.value(QStringLiteral("tmdb")).toVariant().toString();
        // Anime by its Kitsu id (episodes numbered from 1, no seasons);
        // otherwise by IMDb, then TMDB.
        QString id;
        if (kind == QLatin1String("anime") && !kitsu.isEmpty() && kitsu != QLatin1String("0") && covers(stream, type, QStringLiteral("kitsu:")))
            id = QStringLiteral("kitsu:") + kitsu;
        else if (imdb.startsWith(QLatin1String("tt")) && covers(stream, type, imdb))
            id = imdb;
        else if (!tmdb.isEmpty() && tmdb != QLatin1String("0") && covers(stream, type, QStringLiteral("tmdb:")) &&
                 resourceOf(m, QStringLiteral("meta")).offered)
            id = QStringLiteral("tmdb:") + tmdb;
        if (id.isEmpty())
            return {};
        if (type == QLatin1String("series") && season > 0 && !id.startsWith(QLatin1String("kitsu:")))
            return ext::wrapUrl(key(), QStringLiteral("season/%1/%2/%3").arg(type, enc(id)).arg(season));
        return ext::wrapUrl(key(), QStringLiteral("meta/%1/%2").arg(type, enc(id)));
    }

protected:
    QJsonValue call(const QString &method, QJsonObject params) override {
        QElapsedTimer clock;
        clock.start();
        try {
            const auto result = answer(method, params);
            ext::Manager::recordSourceResult(key(), {}, method, clock.elapsed());
            return result;
        } catch (const Error &e) {
            // (404: it has no stream for this one, and works.)
            if (e.status() == 404 && method == QLatin1String("hosters"))
                ext::Manager::recordSourceResult(key(), {}, method);
            else if (e.status() != 499)
                ext::Manager::recordSourceResult(key(), e.message(), method);
            throw;
        }
    }

private:
    servers::Server m_server;
    QString m_base;
    QMutex m_lock;
    int m_pageSize = 0;

    QJsonValue answer(const QString &method, const QJsonObject &params) {
        const auto url = params.value(QStringLiteral("url")).toString();
        if (method == QLatin1String("popular") || method == QLatin1String("latest") || method == QLatin1String("search"))
            return listing(method, params.value(QStringLiteral("page")).toInt(1), params.value(QStringLiteral("query")).toString(),
                           params.value(QStringLiteral("filters")).toArray());
        if (method == QLatin1String("details"))
            return details(url);
        if (method == QLatin1String("episodes"))
            return episodes(url);
        if (method == QLatin1String("seasons"))
            return seasons(url);
        if (method == QLatin1String("hosters"))
            return hosters(url);
        if (method == QLatin1String("filters"))
            return filters();
        if (method == QLatin1String("preferences"))
            return QJsonArray();
        if (method == QLatin1String("setPreference"))
            return QJsonValue();
        throw Error(QObject::tr("%1 cannot do that.").arg(m_server.label));
    }

    struct Link {
        QString kind; // meta, season, ep
        QString type;
        QString id;
        int season = -1;
    };
    static Link parse(const QString &link) {
        const auto parts = link.split(QLatin1Char('/'));
        Link l{parts.value(0), dec(parts.value(1)), dec(parts.value(2))};
        if (l.kind == QLatin1String("season"))
            l.season = parts.value(3).toInt();
        return l;
    }

    QJsonObject item(const QJsonObject &meta) const {
        const auto type = meta.value(QStringLiteral("type")).toString();
        const auto id = meta.value(QStringLiteral("id")).toString();
        QJsonObject out{{"url", QStringLiteral("meta/%1/%2").arg(enc(type), enc(id))},
                        {"title", meta.value(QStringLiteral("name")).toString()},
                        {"cover", meta.value(QStringLiteral("poster")).toString()},
                        {"mediaKind", type},
                        {"fetchType", type == QLatin1String("series") && id.startsWith(QLatin1String("tt")) ? "seasons" : "episodes"}};
        static const QRegularExpression year(QStringLiteral(R"(^(\d{4}))"));
        if (const auto y = year.match(meta.value(QStringLiteral("releaseInfo")).toVariant().toString()); y.hasMatch())
            out.insert("year", y.captured(1).toInt());
        return out;
    }

    // Those the reader wants.
    QList<QJsonObject> catalogues() {
        QList<QJsonObject> out;
        for (const auto &v : manifest(m_server).value(QStringLiteral("catalogs")).toArray())
            if (const auto c = v.toObject(); !m_server.hiddenCatalogues.contains(catalogueKey(c)))
                out.append(c);
        return out;
    }
    QList<QJsonObject> browsable() {
        auto out = catalogues();
        out.removeIf([](const QJsonObject &c) { return !browses(c); });
        return out;
    }
    // As the Catalogue filter names them: two of one name with their type.
    static QStringList namesOf(const QList<QJsonObject> &catalogs) {
        QStringList names;
        for (const auto &c : catalogs) {
            auto name = c.value(QStringLiteral("name")).toString(c.value(QStringLiteral("id")).toString());
            if (const auto type = c.value(QStringLiteral("type")).toString(); names.contains(name) && !type.isEmpty())
                name += QStringLiteral(" (%1)").arg(type);
            names.append(name);
        }
        return names;
    }
    // The one a Catalogue filter picked. By its name when that came along: a
    // section of Home keeps the filter while catalogues come and go (and
    // shows one left out here all the same).
    std::optional<QJsonObject> picked(const QJsonObject &filter) {
        const int state = filter.value(QStringLiteral("state")).toInt();
        const auto name = filter.value(QStringLiteral("values")).toArray().at(state).toString();
        const auto list = browsable();
        if (name.isEmpty())
            return state >= 0 && state < list.size() ? std::optional(list.at(state)) : std::nullopt;
        if (const auto at = namesOf(list).indexOf(name); at >= 0)
            return list.at(at);
        QList<QJsonObject> all;
        for (const auto &v : manifest(m_server).value(QStringLiteral("catalogs")).toArray())
            if (browses(v.toObject()))
                all.append(v.toObject());
        const auto at = namesOf(all).indexOf(name);
        return at >= 0 ? std::optional(all.at(at)) : std::nullopt;
    }

    // Catalogue (each one the add-on lists) and Genre (every one they
    // offer), for browsing an add-on.
    QJsonArray filters() {
        const auto catalogs = browsable();
        if (catalogs.isEmpty())
            return {};
        const auto names = QJsonArray::fromStringList(namesOf(catalogs));
        QStringList genres;
        for (const auto &c : catalogs)
            genres += genresOf(c);
        genres.removeDuplicates();
        QJsonArray out{QJsonObject{{"type", "select"}, {"name", QObject::tr("Catalogue")}, {"values", names}, {"state", 0}}};
        if (!genres.isEmpty())
            out.append(QJsonObject{{"type", "select"}, {"name", QObject::tr("Genre")},
                                   {"values", QJsonArray::fromStringList(QStringList{QObject::tr("Any")} + genres)}, {"state", 0}});
        return out;
    }

    // The catalogues of shows and films (and anime) the add-on lists, a
    // page at a time ("skip"). Popular: the first; Latest: the second when
    // there is one; a search asks every catalogue that can search, or the
    // one the Catalogue filter picked, in the Genre picked.
    QJsonObject listing(const QString &method, int page, const QString &query, const QJsonArray &filterStates = {}) {
        const auto catalogs = catalogues();
        QString genre;
        QList<QJsonObject> chosen;
        if (method == QLatin1String("search") && !filterStates.isEmpty()) {
            const auto list = browsable();
            QStringList genres{QString()};
            for (const auto &c : list)
                genres += genresOf(c);
            genres.removeDuplicates();
            for (const auto &v : filterStates) {
                const auto f = v.toObject();
                const int state = f.value(QStringLiteral("state")).toInt();
                if (f.value(QStringLiteral("name")).toString() == QObject::tr("Catalogue")) {
                    if (const auto one = picked(f))
                        chosen.append(*one);
                } else if (f.value(QStringLiteral("name")).toString() == QObject::tr("Genre") && state > 0)
                    genre = genres.value(state);
            }
            // A search in a catalogue that cannot search: every one that can.
            if (!chosen.isEmpty() && !query.trimmed().isEmpty() && !supports(chosen.first(), QStringLiteral("search")))
                chosen.clear();
            // A catalogue that needs a genre, with none picked: its first.
            if (!chosen.isEmpty() && genre.isEmpty() && required(chosen.first()).contains(QStringLiteral("genre")))
                genre = genresOf(chosen.first()).value(0);
            if (!chosen.isEmpty() && !genre.isEmpty() && !supports(chosen.first(), QStringLiteral("genre")))
                genre.clear();
        }
        if (!chosen.isEmpty()) {
            // Picked with the filters above.
        } else if (method == QLatin1String("search")) {
            for (const auto &c : catalogs)
                if (searches(c))
                    chosen.append(c);
        } else {
            QList<QJsonObject> plain;
            for (const auto &c : catalogs)
                if (required(c).isEmpty())
                    plain.append(c);
            if (!plain.isEmpty())
                chosen.append(method == QLatin1String("latest") && plain.size() > 1 ? plain.at(1) : plain.first());
        }
        QJsonArray items;
        QSet<QString> seen;
        bool more = false;
        for (const auto &c : std::as_const(chosen)) {
            QList<QPair<QString, QString>> extra;
            if (method == QLatin1String("search") && !query.trimmed().isEmpty())
                extra.append({QStringLiteral("search"), query.trimmed()});
            if (!genre.isEmpty())
                extra.append({QStringLiteral("genre"), genre});
            const int pageSize = [&] {
                QMutexLocker lock(&m_lock);
                return m_pageSize;
            }();
            if (page > 1) {
                if (!supports(c, QStringLiteral("skip")))
                    continue;
                extra.append({QStringLiteral("skip"), QString::number((page - 1) * std::max(pageSize, 1))});
            }
            QJsonArray metas;
            try {
                metas = fetch(m_base, QStringLiteral("catalog"), c.value(QStringLiteral("type")).toString(), c.value(QStringLiteral("id")).toString(), extra)
                            .value(QStringLiteral("metas"))
                            .toArray();
            } catch (const Error &) {
                if (chosen.size() == 1)
                    throw;
                continue;
            }
            if (page == 1 && query.trimmed().isEmpty()) {
                QMutexLocker lock(&m_lock);
                m_pageSize = int(metas.size());
            }
            for (const auto &v : metas) {
                const auto meta = v.toObject();
                const auto id = meta.value(QStringLiteral("type")).toString() + QLatin1Char('/') + meta.value(QStringLiteral("id")).toString();
                if (!seen.contains(id) && !meta.value(QStringLiteral("id")).toString().isEmpty()) {
                    seen.insert(id);
                    items.append(item(meta));
                }
            }
            more = more || (supports(c, QStringLiteral("skip")) && !metas.isEmpty());
        }
        return {{"items", items}, {"hasNextPage", more}};
    }

    QJsonObject details(const QString &link) {
        const auto l = parse(link);
        const auto meta = metaOf(m_base, manifest(m_server), l.type, l.id);
        QJsonObject out{{"title", meta.value(QStringLiteral("name")).toString()},
                        {"description", meta.value(QStringLiteral("description")).toString()},
                        {"cover", meta.value(QStringLiteral("poster")).toString()},
                        {"background", meta.value(QStringLiteral("background")).toString()},
                        {"genres", meta.value(QStringLiteral("genres")).toArray()}};
        if (l.kind == QLatin1String("season"))
            out.insert("title", QObject::tr("%1 · Season %2").arg(out.value("title").toString()).arg(l.season));
        if (const auto director = meta.value(QStringLiteral("director")).toArray(); !director.isEmpty())
            out.insert("author", director.first().toString());
        const auto seasonNumbers = seasonsIn(meta);
        out.insert("fetchType", l.kind == QLatin1String("meta") && seasonNumbers.size() > 1 ? QStringLiteral("seasons") : QStringLiteral("episodes"));
        return out;
    }

    static QList<int> seasonsIn(const QJsonObject &meta) {
        QSet<int> set;
        for (const auto &v : meta.value(QStringLiteral("videos")).toArray())
            if (const auto s = v.toObject().value(QStringLiteral("season")); s.isDouble())
                set.insert(s.toInt());
        QList<int> out(set.cbegin(), set.cend());
        // Specials (season 0) last.
        std::sort(out.begin(), out.end(), [](int a, int b) { return a == 0 ? false : b == 0 ? true : a < b; });
        return out;
    }

    QJsonArray seasons(const QString &link) {
        const auto l = parse(link);
        const auto meta = metaOf(m_base, manifest(m_server), l.type, l.id);
        const auto name = meta.value(QStringLiteral("name")).toString();
        QJsonArray out;
        for (int n : seasonsIn(meta))
            out.append(QJsonObject{{"url", QStringLiteral("season/%1/%2/%3").arg(enc(l.type), enc(l.id)).arg(n)},
                                   {"title", n == 0 ? QObject::tr("%1 · Specials").arg(name) : QObject::tr("%1 · Season %2").arg(name).arg(n)},
                                   {"season", n},
                                   {"mediaKind", l.type},
                                   {"cover", meta.value(QStringLiteral("poster")).toString()},
                                   {"fetchType", "episodes"}});
        return out;
    }

    // Newest first, as extensions list them.
    QJsonArray episodes(const QString &link) {
        const auto l = parse(link);
        const auto meta = metaOf(m_base, manifest(m_server), l.type, l.id);
        const auto videos = meta.value(QStringLiteral("videos")).toArray();
        if (videos.isEmpty() || l.type == QLatin1String("movie"))
            return {QJsonObject{{"url", QStringLiteral("ep/%1/%2").arg(enc(l.type), enc(meta.value(QStringLiteral("id")).toString(l.id)))},
                                {"name", meta.value(QStringLiteral("name")).toString()},
                                {"number", 1},
                                {"summary", meta.value(QStringLiteral("description")).toString()}}};
        QList<QJsonObject> list;
        for (const auto &v : videos) {
            const auto e = v.toObject();
            if (l.kind == QLatin1String("season") && e.value(QStringLiteral("season")).toInt(-1) != l.season)
                continue;
            list.append(e);
        }
        std::stable_sort(list.begin(), list.end(), [](const QJsonObject &a, const QJsonObject &b) {
            const int sa = a.value(QStringLiteral("season")).toInt(), sb = b.value(QStringLiteral("season")).toInt();
            // Specials after the rest.
            if (sa != sb)
                return sa == 0 ? false : sb == 0 ? true : sa < sb;
            return a.value(QStringLiteral("episode")).toInt() < b.value(QStringLiteral("episode")).toInt();
        });
        QSet<int> seasonNumbers;
        for (const auto &e : std::as_const(list))
            seasonNumbers.insert(e.value(QStringLiteral("season")).toInt(-1));
        const bool mixed = seasonNumbers.size() > 1;
        const auto now = QDateTime::currentDateTimeUtc();
        QJsonArray out;
        for (int i = 0; i < list.size(); ++i) {
            const auto &e = list.at(i);
            const auto released = QDateTime::fromString(e.value(QStringLiteral("released")).toString(), Qt::ISODateWithMs);
            // Not out yet: nothing to play.
            if (released.isValid() && released > now)
                continue;
            const int number = e.value(QStringLiteral("episode")).toInt(e.value(QStringLiteral("number")).toInt(-1));
            const auto title = e.value(QStringLiteral("name")).toString(e.value(QStringLiteral("title")).toString());
            QJsonObject episode{{"url", QStringLiteral("ep/%1/%2").arg(enc(l.type), enc(e.value(QStringLiteral("id")).toString()))},
                                {"number", mixed || number < 0 ? i + 1 : number},
                                {"name", mixed ? QStringLiteral("S%1 E%2 · %3").arg(e.value(QStringLiteral("season")).toInt()).arg(number).arg(title) : title},
                                {"summary", e.value(QStringLiteral("overview")).toString(e.value(QStringLiteral("description")).toString())}};
            if (released.isValid())
                episode.insert("uploaded", double(released.toMSecsSinceEpoch()));
            if (const auto thumb = e.value(QStringLiteral("thumbnail")).toString(); !thumb.isEmpty())
                episode.insert("preview", thumb);
            out.prepend(episode);
        }
        return out;
    }

    // One hoster, the add-on, with a video for each stream it can play. (The
    // subtitle add-ons are asked about the one that is picked: subtitlesFor.)
    QJsonArray hosters(const QString &link) {
        const auto l = parse(link);
        const bool allowTransfers = profiles::maturity() == profiles::All;
        const auto streams = fetch(m_base, QStringLiteral("stream"), l.type, l.id, {}, 25000).value(QStringLiteral("streams")).toArray();
        static const QRegularExpression archive(QStringLiteral(R"(\.(zip|rar|7z|tar|tgz|gz|exe|msi|scr|apk|torrent)([?#]|$))"), QRegularExpression::CaseInsensitiveOption);
        QJsonArray videos, torrents;
        for (const auto &v : streams) {
            const auto s = v.toObject();
            const auto url = s.value(QStringLiteral("url")).toString();
            const bool direct = url.startsWith(QLatin1String("http://")) || url.startsWith(QLatin1String("https://"));
            const auto hash = !direct && allowTransfers ? debrid::hashOf(s) : QString();
            if ((!direct && hash.isEmpty()) || (direct && archive.match(url).hasMatch()))
                continue;
            const auto hints = s.value(QStringLiteral("behaviorHints")).toObject();
            auto name = s.value(QStringLiteral("name")).toString().simplified();
            auto description = s.value(QStringLiteral("description")).toString(s.value(QStringLiteral("title")).toString());
            QStringList lines;
            for (const auto &line : description.split(QLatin1Char('\n')))
                if (!line.trimmed().isEmpty() && lines.size() < 2)
                    lines.append(line.simplified());
            QJsonObject video{{"id", QStringLiteral("addon:%1:%2").arg(m_server.id).arg(videos.size())},
                              {"url", url},
                              {"title", lines.isEmpty() ? (name.isEmpty() ? m_server.label : name)
                                                        : (name.isEmpty() ? lines.join(QStringLiteral(" · ")) : name + QStringLiteral(" · ") + lines.join(QStringLiteral(" · ")))},
                              {"resolution", resolutionOf(name + QLatin1Char(' ') + description)}};
            if (!hash.isEmpty()) {
                const int index = s.value("fileIdx").toInt(-1);
                if ((s.contains("fileIdx") && index < 0) || torrents.size() >= 100)
                    continue;
                torrents.append(QJsonObject{{"hash", hash}, {"fileIdx", index},
                                             {"title", video.value("title").toString().left(180)},
                                             {"filename", hints.value("filename").toString().left(512)}});
                continue;
            }
            if (const auto headers = hints.value(QStringLiteral("proxyHeaders")).toObject().value(QStringLiteral("request")).toObject(); !headers.isEmpty())
                video.insert("headers", headers);
            QJsonArray subs;
            for (const auto &t : s.value(QStringLiteral("subtitles")).toArray()) {
                const auto o = t.toObject();
                if (!o.value(QStringLiteral("url")).toString().isEmpty())
                    subs.append(QJsonObject{{"url", o.value(QStringLiteral("url")).toString()}, {"lang", o.value(QStringLiteral("lang")).toString()}});
            }
            video.insert("subtitles", subs);
            // Kept to stay on the same release for the next episode.
            if (const auto group = hints.value(QStringLiteral("bingeGroup")).toString(); !group.isEmpty())
                video.insert("bingeGroup", group);
            if (const auto file = hints.value(QStringLiteral("filename")).toString(); !file.isEmpty())
                video.insert("filename", file);
            if (const auto size = hints.value(QStringLiteral("videoSize")).toDouble(); size > 0)
                video.insert("size", size);
            if (const auto hash = hints.value(QStringLiteral("videoHash")).toString(); !hash.isEmpty())
                video.insert("videoHash", hash);
            videos.append(video);
        }
        if (videos.isEmpty() && torrents.isEmpty())
            throw Error(QObject::tr("%1 has no stream SCANCORE can play for this.").arg(m_server.label), 404);
        return {QJsonObject{{"id", QStringLiteral("addon")}, {"name", m_server.label}, {"lazy", false}, {"videos", videos}, {"torrents", torrents}}};
    }
};

void send(const servers::Server &server, const QString &resource, const QString &type, const QString &id,
          const QList<QPair<QString, QString>> &extra) {
    try {
        const auto m = manifest(server);
        if (!covers(resourceOf(m, resource), type, id))
            return;
        fetch(baseUrl(server.url), resource, type, id, extra, 10000);
    } catch (const Error &e) {
        qWarning() << "Add-on event not sent:" << server.label << e.message();
    }
}

} // namespace

QString baseUrl(const QString &address) {
    auto url = address.trimmed();
    if (url.startsWith(QLatin1String("stremio://"), Qt::CaseInsensitive))
        url = QStringLiteral("https://") + url.mid(10);
    url = url.section(QLatin1Char('#'), 0, 0);
    const auto asked = url.indexOf(QLatin1Char('?'));
    const auto query = asked < 0 ? QString() : url.mid(asked);
    if (asked >= 0)
        url.truncate(asked);
    while (url.endsWith(QLatin1Char('/')))
        url.chop(1);
    if (url.endsWith(QLatin1String("/manifest.json"), Qt::CaseInsensitive))
        url.chop(int(qstrlen("/manifest.json")));
    return query.size() > 1 ? url + query : url;
}

QString under(const QString &base, const QString &path) {
    const auto asked = base.indexOf(QLatin1Char('?'));
    return asked < 0 ? base + path : base.left(asked) + path + base.mid(asked);
}

QJsonObject keptManifest(const servers::Server &server) {
    const auto kept = Database::cacheGet(QStringLiteral("addon:manifest:") + baseUrl(server.url), true);
    return kept ? QJsonDocument::fromJson(*kept).object() : QJsonObject();
}

QJsonObject manifest(const servers::Server &server, bool fresh) {
    const auto base = baseUrl(server.url);
    const auto cacheKey = QStringLiteral("addon:manifest:") + base;
    if (!fresh)
        if (const auto cached = Database::cacheGet(cacheKey))
            return QJsonDocument::fromJson(*cached).object();
    const auto response = Http::get(QUrl(under(base, QStringLiteral("/manifest.json"))), {{"Accept", "application/json"}}, 15000);
    const auto json = QJsonDocument::fromJson(response.body).object();
    if (response.ok() && json.contains(QStringLiteral("resources"))) {
        Database::cachePut(cacheKey, QJsonDocument(json).toJson(QJsonDocument::Compact), kManifestTtl);
        return json;
    }
    if (!fresh)
        if (const auto stale = keptManifest(server); !stale.isEmpty())
            return stale;
    if (response.ok())
        throw Error(QObject::tr("That address is not an add-on: it should end in manifest.json."), 422);
    throw Error(response.status == 0 ? QObject::tr("%1 could not be reached.").arg(server.label)
                                     : QObject::tr("%1 answered with an error (%2).").arg(server.label).arg(response.status),
                response.status);
}

std::unique_ptr<ext::AnimeSource> createSource(const servers::Server &server) {
    ext::SourceEntry entry;
    entry.kind = ext::Kind::Aniyomi;
    entry.id = QStringLiteral("server-") + server.id;
    entry.key = QStringLiteral("aniyomi:") + entry.id;
    entry.name = server.label.isEmpty() ? server.url : server.label;
    entry.lang = QStringLiteral("*");
    entry.baseUrl = baseUrl(server.url);
    entry.pkg = QStringLiteral("addon");
    // Adult catalogues, as the add-on says (from the kept manifest only:
    // no network here).
    entry.nsfw = keptManifest(server).value(QStringLiteral("behaviorHints")).toObject().value(QStringLiteral("adult")).toBool();
    return std::make_unique<AddonSource>(entry, server);
}

QVariantMap about(const servers::Server &server, const QJsonObject &m) {
    const auto hints = m.value(QStringLiteral("behaviorHints")).toObject();
    QVariantList catalogues;
    for (const auto &v : m.value(QStringLiteral("catalogs")).toArray()) {
        const auto c = v.toObject();
        if (!browses(c) && !searches(c))
            continue;
        const auto key = catalogueKey(c);
        catalogues.append(QVariantMap{{"key", key},
                                      {"name", c.value(QStringLiteral("name")).toString(c.value(QStringLiteral("id")).toString())},
                                      {"type", c.value(QStringLiteral("type")).toString()},
                                      {"searches", searches(c)},
                                      {"on", !server.hiddenCatalogues.contains(key)}});
    }
    const bool peers = peerToPeerOnly(m), streams = resourceOf(m, QStringLiteral("stream")).offered && (!peers || profiles::maturity() == profiles::All),
               subtitles = resourceOf(m, QStringLiteral("subtitles")).offered, details = resourceOf(m, QStringLiteral("meta")).offered;
    const bool needsSetup = hints.value(QStringLiteral("configurationRequired")).toBool();
    const auto logo = m.value(QStringLiteral("logo")).toString();
    return {{"id", server.id},
            {"source", QStringLiteral("aniyomi:server-") + server.id},
            {"address", under(baseUrl(server.url), QStringLiteral("/manifest.json"))},
            {"host", QUrl(server.url).host()},
            {"known", !m.isEmpty()},
            {"name", server.label.isEmpty() || server.label == QUrl(server.url).host() ? m.value(QStringLiteral("name")).toString(server.label) : server.label},
            {"version", m.value(QStringLiteral("version")).toString()},
            {"about", m.value(QStringLiteral("description")).toString().simplified()},
            {"logo", logo.isEmpty() ? QString() : QUrl(under(baseUrl(server.url), QStringLiteral("/manifest.json"))).resolved(QUrl(logo)).toString()},
            {"adult", hints.value(QStringLiteral("adult")).toBool()},
            {"streams", streams},
            {"subtitles", subtitles},
            {"details", details},
            {"catalogues", catalogues},
            {"peerToPeer", peers},
            {"needsSetup", needsSetup},
            {"configurable", needsSetup || hints.value(QStringLiteral("configurable")).toBool()},
            {"setup", under(baseUrl(server.url), QStringLiteral("/configure"))},
            {"usable", !needsSetup && (streams || subtitles || !catalogues.isEmpty())},
            {"hooks", resourceOf(m, QStringLiteral("player")).offered || resourceOf(m, QStringLiteral("library")).offered},
            {"events", server.events}};
}

// The release one was made for: some add-ons say it, with others the file is
// called that.
static QString subtitleName(const QJsonObject &track) {
    for (const auto *key : {"title", "name", "SubFileName", "filename"})
        if (const auto name = track.value(QLatin1String(key)).toString().trimmed(); !name.isEmpty())
            return name.left(200);
    static const QRegularExpression file(QStringLiteral(R"(^.*[ ._-].*[ ._-].*\.(?:srt|ass|ssa|vtt|sub)$)"), QRegularExpression::CaseInsensitiveOption);
    const auto name = QUrl(track.value(QStringLiteral("url")).toString()).fileName(QUrl::FullyDecoded);
    return file.match(name).hasMatch() ? name.left(200) : QString();
}

QJsonArray subtitles(const QString &type, const QString &videoId, const Release &release, const std::function<void(const QJsonArray &)> &some) {
    QList<QPair<QString, QString>> extra;
    if (!release.hash.isEmpty())
        extra.append({QStringLiteral("videoHash"), release.hash});
    if (release.size > 0)
        extra.append({QStringLiteral("videoSize"), QString::number(qint64(release.size))});
    if (!release.filename.isEmpty())
        extra.append({QStringLiteral("filename"), release.filename});
    QList<std::function<QJsonArray()>> jobs;
    QStringList names;
    for (const auto &server : servers::load()) {
        if (server.kind != QLatin1String("addon"))
            continue;
        names.append(server.label);
        jobs.append([server, type, videoId, extra] {
            if (!covers(resourceOf(manifest(server), QStringLiteral("subtitles")), type, videoId))
                return QJsonArray();
            const auto cacheKey = QStringLiteral("addon:subs:%1:%2:%3:%4").arg(server.id, type, videoId, extraPart(extra));
            if (const auto cached = Database::cacheGet(cacheKey))
                return QJsonDocument::fromJson(*cached).array();
            const auto list = fetch(baseUrl(server.url), QStringLiteral("subtitles"), type, videoId, extra, 10000).value(QStringLiteral("subtitles")).toArray();
            Database::cachePut(cacheKey, QJsonDocument(list).toJson(QJsonDocument::Compact), 3600);
            return list;
        });
    }
    QList<QJsonArray> lists(jobs.size());
    // In the order of the add-ons, whichever answers first; the tracks known
    // to match this release's timing before the rest.
    const auto together = [&] {
        QJsonArray timed, rest;
        QSet<QString> seen;
        for (qsizetype i = 0; i < lists.size(); ++i)
            for (const auto &v : std::as_const(lists[i])) {
                const auto o = v.toObject();
                const auto url = o.value(QStringLiteral("url")).toString();
                if (url.isEmpty() || seen.contains(url))
                    continue;
                seen.insert(url);
                const bool wellTimed = (o.contains(QStringLiteral("subGroup")) && o.value(QStringLiteral("subGroup")).toInt(-1) == 0) ||
                                       o.contains(QStringLiteral("subGroupOffset"));
                QJsonObject track{{"url", url}, {"lang", o.value(QStringLiteral("lang")).toString()}, {"from", names[i]}, {"addon", true}};
                if (const auto name = subtitleName(o); !name.isEmpty())
                    track.insert(QStringLiteral("name"), name);
                if (wellTimed && !release.hash.isEmpty())
                    track.insert(QStringLiteral("same"), true);
                for (const auto &[ours, theirs] : {std::pair{"hi", "hearing_impaired"}, std::pair{"forced", "foreign_parts_only"}, std::pair{"machine", "ai_translated"}})
                    if (o.value(QLatin1String(ours)).toBool() || o.value(QLatin1String(theirs)).toBool())
                        track.insert(QLatin1String(ours), true);
                (wellTimed ? timed : rest).append(track);
            }
        for (const auto &t : std::as_const(rest))
            timed.append(t);
        return timed;
    };
    int left = int(jobs.size());
    parallelEach<QJsonArray>(jobs, 15000, [&](int index, const Outcome<QJsonArray> &outcome) {
        --left;
        if (!outcome.ok() || outcome.value->isEmpty())
            return;
        lists[index] = *outcome.value;
        if (some && left > 0)
            some(together());
    });
    return together();
}

int subtitlesOf(const servers::Server &server, const QString &type, const QString &videoId) {
    if (!covers(resourceOf(manifest(server), QStringLiteral("subtitles")), type, videoId))
        return 0;
    return int(fetch(baseUrl(server.url), QStringLiteral("subtitles"), type, videoId).value(QStringLiteral("subtitles")).toArray().size());
}

QJsonArray subtitlesFor(const QString &sourceKey, const QString &episodeUrl, const QVariantMap &video,
                        const std::function<void(const QJsonArray &)> &some) {
    const auto link = linkOf(episodeUrl);
    if (!link.startsWith(QLatin1String("ep/")) || !serverOf(sourceKey))
        return {};
    const auto parts = link.split(QLatin1Char('/'));
    return subtitles(dec(parts.value(1)), dec(parts.value(2)),
                     {video.value(QStringLiteral("filename")).toString(), video.value(QStringLiteral("size")).toDouble(),
                      video.value(QStringLiteral("videoHash")).toString()},
                     some);
}

QVariantMap withSubtitles(const QString &sourceKey, const QString &episodeUrl, QVariantMap video) {
    const auto found = subtitlesFor(sourceKey, episodeUrl, video);
    if (found.isEmpty())
        return video;
    auto tracks = video.value(QStringLiteral("subtitles")).toList();
    QSet<QString> there;
    for (const auto &t : std::as_const(tracks))
        there.insert(t.toMap().value(QStringLiteral("url")).toString());
    for (const auto &t : found)
        if (const auto track = t.toObject().toVariantMap(); !there.contains(track.value(QStringLiteral("url")).toString()))
            tracks.append(track);
    video.insert(QStringLiteral("subtitles"), tracks);
    return video;
}

void playerEvent(const QString &sourceKey, const QString &episodeUrl, const QString &action, double seconds, double duration) {
    const auto server = serverOf(sourceKey);
    const auto link = linkOf(episodeUrl);
    if (!server || !server->events || !link.startsWith(QLatin1String("ep/")))
        return;
    const auto parts = link.split(QLatin1Char('/'));
    send(*server, QStringLiteral("player"), dec(parts.value(1)), dec(parts.value(2)),
         {{QStringLiteral("action"), action},
          {QStringLiteral("currentTime"), QString::number(qint64(seconds * 1000))},
          {QStringLiteral("duration"), QString::number(qint64(duration * 1000))}});
}

void libraryEvent(const QString &sourceKey, const QString &seriesUrl, const QString &action, const QString &episodeUrl) {
    const auto server = serverOf(sourceKey);
    if (!server || !server->events)
        return;
    const auto parts = linkOf(seriesUrl).split(QLatin1Char('/'));
    if (parts.value(0) != QLatin1String("meta") && parts.value(0) != QLatin1String("season"))
        return;
    QList<QPair<QString, QString>> extra{{QStringLiteral("action"), action}};
    if (const auto episode = linkOf(episodeUrl); episode.startsWith(QLatin1String("ep/")))
        extra.append({QStringLiteral("videoId"), dec(episode.section(QLatin1Char('/'), 2, 2))});
    send(*server, QStringLiteral("library"), dec(parts.value(1)), dec(parts.value(2)), extra);
}

} // namespace sc::addons
