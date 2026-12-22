#include "Shows.h"

#include "app/Anime.h"
#include "core/Database.h"
#include "core/ImageCache.h"
#include "core/Parallel.h"
#include "core/Text.h"
#include "sources/catalogue/Tmdb.h"

#include <QDate>
#include <QImage>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>
#include <algorithm>

#ifndef SCANCORE_TMDB_API_KEY
#define SCANCORE_TMDB_API_KEY ""
#endif

namespace sc {

namespace {
const QString kKey = QStringLiteral(SCANCORE_TMDB_API_KEY);

// Logos asked for since the start, by logoKey().
QMutex g_logoLock;
QHash<QString, QVariantMap> g_logos;

QString logoKey(const QVariantMap &of) {
    const auto ids = of.value(QStringLiteral("externalIds")).toMap();
    const int tmdb = of.value(QStringLiteral("tmdbId"), ids.value(QStringLiteral("tmdb"))).toInt();
    const int anilist = of.value(QStringLiteral("anilistId")).toInt();
    const auto imdb = ids.value(QStringLiteral("imdb")).toString();
    const auto title = of.value(QStringLiteral("title")).toString();
    if (anilist > 0)
        return QStringLiteral("anilist:%1:%2").arg(anilist).arg(title);
    const auto kind = of.value(QStringLiteral("kind")).toString() == QLatin1String("movie") ? QStringLiteral("movie") : QStringLiteral("tv");
    if (tmdb > 0)
        return QStringLiteral("%1:%2:%3").arg(kind).arg(tmdb).arg(title);
    return imdb.startsWith(QLatin1String("tt")) ? QStringLiteral("imdb:%1:%2").arg(imdb, title) : QString();
}

// The part of a logo's picture that is drawn on, some come with wide empty
// edges, and how light it is (0 to 1). Nothing when it is not cut out, or
// too dark to read over a dark picture.
QRect logoArea(const QImage &logo, double *light) {
    if (logo.isNull() || !logo.hasAlphaChannel())
        return {};
    const auto full = logo.convertToFormat(QImage::Format_ARGB32);
    int left = full.width(), right = -1, top = full.height(), bottom = -1;
    for (int y = 0; y < full.height(); ++y) {
        const auto *line = reinterpret_cast<const QRgb *>(full.constScanLine(y));
        for (int x = 0; x < full.width(); ++x) {
            if (qAlpha(line[x]) < 24)
                continue;
            left = std::min(left, x);
            right = std::max(right, x);
            top = std::min(top, y);
            bottom = std::max(bottom, y);
        }
    }
    if (right < left)
        return {};
    const QRect area(QPoint(left, top), QPoint(right, bottom));
    const auto small = full.copy(area).scaled(160, 80, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    *light = 0;
    int solid = 0;
    for (int y = 0; y < small.height(); ++y) {
        const auto *line = reinterpret_cast<const QRgb *>(small.constScanLine(y));
        for (int x = 0; x < small.width(); ++x) {
            if (qAlpha(line[x]) < 128)
                continue;
            ++solid;
            *light += (0.2126 * qRed(line[x]) + 0.7152 * qGreen(line[x]) + 0.0722 * qBlue(line[x])) / 255.0;
        }
    }
    const int all = small.width() * small.height();
    if (!solid || solid > all * 0.97)
        return {};
    *light /= solid;
    return *light < 0.22 ? QRect() : area;
}

QVariantMap findLogo(const QVariantMap &of) {
    auto ids = QJsonObject::fromVariantMap(of.value(QStringLiteral("externalIds")).toMap());
    if (const int id = of.value(QStringLiteral("tmdbId")).toInt(); id > 0)
        ids.insert("tmdb", id);
    bool film = of.value(QStringLiteral("kind")).toString() == QLatin1String("movie");
    int season = of.value(QStringLiteral("season")).toInt();
    if (const int anilist = of.value(QStringLiteral("anilistId")).toInt(); anilist > 0) {
        ids = Anime::idsOf(anilist);
        film = ids.value("film").toBool();
        season = ids.value("tvdbSeason").toInt();
    }
    const auto title = of.value(QStringLiteral("title")).toString();
    QStringList urls;
    QString name;
    // Not answered (offline): asked again another time.
    bool missed = false;
    if (const int tmdb = ids.value("tmdb").toVariant().toInt(); tmdb > 0 && !kKey.isEmpty()) {
        try {
            const auto found = catalogue::tmdb::logos(kKey, film ? QStringLiteral("movie") : QStringLiteral("tv"), tmdb, contentLanguage());
            urls = found.value("logos").toStringList();
            name = found.value("name").toString();
        } catch (const Error &) {
            missed = true;
        }
    }
    if (const auto imdb = ids.value("imdb").toString(); imdb.startsWith(QLatin1String("tt")))
        urls.append(QStringLiteral("https://images.metahub.space/logo/medium/%1/img").arg(imdb));
    if (urls.isEmpty() && of.contains(QStringLiteral("anilistId")) && !ids.contains(QStringLiteral("mal")))
        missed = true;
    int tried = 0;
    for (const auto &url : std::as_const(urls)) {
        if (++tried > 4)
            break;
        QImage image;
        try {
            image = QImage::fromData(ImageCache::fetch(url, {}));
        } catch (const Error &) {
            missed = true;
            continue;
        }
        double light = 0;
        const auto area = logoArea(image, &light);
        if (area.width() < 40 || area.height() < 12)
            continue;
        auto rest = name.isEmpty() ? QString() : catalogue::tmdb::titleRest(title, name);
        if (rest.isEmpty() && !film && season > 1)
            rest = QObject::tr("Season %1").arg(season);
        return {{"url", url}, {"width", image.width()}, {"height", image.height()}, {"rest", rest},
                {"left", area.x()}, {"top", area.y()}, {"across", area.width()}, {"down", area.height()}, {"light", light}};
    }
    return {{"none", true}, {"missed", missed}};
}
} // namespace

QVariantMap Shows::knownLogo(const QVariantMap &of) const {
    const auto key = logoKey(of);
    if (key.isEmpty())
        return {{"none", true}};
    QMutexLocker lock(&g_logoLock);
    return g_logos.value(key);
}

Task *Shows::logo(const QVariantMap &of) {
    return Task::run([of]() -> QVariant {
        const auto key = logoKey(of);
        if (key.isEmpty())
            return QVariantMap{{"none", true}};
        const auto kept = QStringLiteral("logo2:%1:%2").arg(contentLanguage(), key);
        QVariantMap found;
        if (const auto cached = Database::cacheGet(kept))
            found = QJsonDocument::fromJson(*cached).object().toVariantMap();
        else {
            found = findLogo(of);
            const bool none = found.contains(QStringLiteral("none"));
            if (!found.take(QStringLiteral("missed")).toBool())
                Database::cachePut(kept, QJsonDocument(QJsonObject::fromVariantMap(found)).toJson(QJsonDocument::Compact), (none ? 3 : 30) * 24 * 3600);
        }
        QMutexLocker lock(&g_logoLock);
        if (g_logos.size() > 400)
            g_logos.clear();
        g_logos.insert(key, found);
        return found;
    });
}

bool Shows::available() const { return !kKey.isEmpty(); }

Task *Shows::search(const QString &kind, const QString &query, int page) {
    return Task::run([kind, query, page]() -> QVariant { return catalogue::tmdb::search(kKey, kind, query, page); });
}

Task *Shows::list(const QString &kind, const QString &list, int page) {
    return Task::run([kind, list, page]() -> QVariant { return catalogue::tmdb::list(kKey, kind, list, page); });
}

Task *Shows::details(const QString &kind, int tmdbId) {
    return Task::run([kind, tmdbId]() -> QVariant { return catalogue::tmdb::details(kKey, kind, tmdbId); });
}

Task *Shows::season(int tmdbId, int number) {
    return Task::run([tmdbId, number]() -> QVariant { return catalogue::tmdb::season(kKey, tmdbId, number); });
}

Task *Shows::collection(int collectionId) {
    return Task::run([collectionId]() -> QVariant { return catalogue::tmdb::collection(kKey, collectionId); });
}

Task *Shows::upcoming(const QVariantList &shows) {
    return Task::run([shows]() -> QVariant {
        QList<std::function<QVariantMap()>> jobs;
        QVariantList wanted;
        QSet<int> seen;
        for (const auto &value : shows) {
            const auto show = value.toMap();
            const int id = show.value("tmdbId").toInt();
            if (id <= 0 || seen.contains(id) || jobs.size() >= 120)
                continue;
            seen.insert(id);
            wanted.append(show);
            jobs.append([id] { return catalogue::tmdb::details(kKey, QStringLiteral("tv"), id); });
        }
        const auto results = parallel(jobs);
        const auto today = QDate::currentDate();
        QVariantList out;
        for (int i = 0; i < results.size(); ++i) {
            if (!results[i].ok())
                continue;
            const auto &details = *results[i].value;
            for (const char *field : {"lastEpisode", "nextEpisode"}) {
                const auto e = details.value(QLatin1String(field)).toMap();
                const auto date = QDate::fromString(e.value("airDate").toString(), Qt::ISODate);
                if (!date.isValid() || date < today.addDays(-7) || date > today.addDays(60))
                    continue;
                auto row = wanted[i].toMap();
                row.insert("season", e.value("season"));
                row.insert("number", e.value("number"));
                row.insert("episodeTitle", e.value("title"));
                row.insert("airDate", date.toString(Qt::ISODate));
                row.insert("aired", date <= today);
                if (row.value("cover").toString().isEmpty())
                    row.insert("cover", details.value("cover"));
                out.append(row);
            }
        }
        std::stable_sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
            return a.toMap().value("airDate").toString() < b.toMap().value("airDate").toString();
        });
        return out;
    });
}

QString Shows::pageUrl(const QString &kind, int tmdbId) const {
    if ((kind != QLatin1String("tv") && kind != QLatin1String("movie")) || tmdbId <= 0)
        return {};
    return QStringLiteral("https://www.themoviedb.org/%1/%2").arg(kind).arg(tmdbId);
}

} // namespace sc
