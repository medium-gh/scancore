#include "OwnVideos.h"

#include "Anime.h"
#include "Library.h"

#include "core/Database.h"
#include "core/Http.h"
#include "sources/anime/EpisodeFacts.h"
#include "sources/local/LocalVideos.h"

#include <QTimer>

#include <algorithm>

namespace sc {

namespace {

QString idOf(const local::OwnShow &show) { return Library::idFor(QStringLiteral("anime"), local::kVideosKey, show.url); }

QVariantMap seriesOf(const local::OwnShow &show) {
    QVariantMap out{{"id", idOf(show)}, {"source", local::kVideosKey}, {"sourceUrl", show.url}, {"title", show.title}, {"year", show.year}};
    if (!show.other.isEmpty())
        out.insert("catalogTitle", show.other);
    return out;
}

bool settled(const QVariantMap &match) {
    return match.value("own").toBool() || match.value("anilistId").toInt() > 0 || match.value("tmdbId").toInt() > 0;
}

// Whether it is to be looked up now: not known, and not looked for in vain
// these three days. (One more season in its folder has a title of its own.)
bool due(const local::OwnShow &show, bool again) {
    if (!show.named)
        return false;
    const auto match = Database::pref(QStringLiteral("show.match:") + idOf(show)).toMap();
    if (settled(match))
        return !match.value("own").toBool() && (!match.contains("about") || match.value("parts").toInt() != anime::seasonsOf(local::unitsOf(show)).size());
    return again || !match.value("none").toBool() || !match.contains("maybe") || Database::now() - match.value("at").toLongLong() >= 3 * 86400;
}

QString episodesOf(const local::OwnShow::Part &part) {
    QList<int> numbers;
    for (const double n : part.numbers)
        if (n > 0 && n == int(n) && !numbers.contains(int(n)))
            numbers.append(int(n));
    std::sort(numbers.begin(), numbers.end());
    return anime::ranges(numbers);
}

// One row for each season of a show.
QVariantList rowsOf(const local::OwnShow &show, const QVariantMap &facts) {
    const auto match = facts.value("match").toMap();
    const auto seasons = match.value("seasons").toMap();
    const auto lost = match.value("lost").toList();
    const bool several = std::count_if(show.parts.begin(), show.parts.end(), [](const auto &p) { return p.season > 0; }) > 1;
    QVariantList out;
    for (const auto &part : show.parts) {
        // (Specials go with the show.)
        if (several && part.season <= 0)
            continue;
        // (What was said it is, else what the show goes on with there.)
        auto picked = several ? seasons.value(QString::number(part.season)).toMap() : QVariantMap();
        if (several && picked.isEmpty())
            picked = match.value("titles").toMap().value(QString::number(part.season)).toMap();
        const auto own = !picked.isEmpty() ? picked : settled(match) && !(several && lost.contains(part.season)) ? match : QVariantMap();
        QVariantMap row{{"seriesId", idOf(show)}, {"url", show.url}, {"title", show.title},
                        {"season", several ? part.season : 0}, {"files", part.files}, {"episodes", episodesOf(part)}, {"film", show.film},
                        {"by", match.value("by")}, {"maybe", match.value("maybe")}};
        row.insert("state", match.value("own").toBool() ? QStringLiteral("off")
                            : !own.isEmpty()            ? QStringLiteral("found")
                            : !show.named               ? QStringLiteral("off")
                            : match.isEmpty()           ? QStringLiteral("waits")
                                                        : QStringLiteral("open"));
        if (!own.isEmpty() && !match.value("own").toBool())
            row.insert("match", QVariantMap{{"anilistId", own.value("anilistId")}, {"tmdbId", own.value("tmdbId")}, {"title", own.value("title")},
                                            {"cover", !picked.isEmpty() ? picked.value("cover") : match.value("about").toMap().value("cover")}});
        for (const auto &value : facts.value("missing").toList())
            if (const auto gone = value.toMap(); gone.value("season").toInt() == 0 || gone.value("season").toInt() == part.season)
                row.insert("missing", gone.value("text"));
        out.append(row);
        if (!several)
            break;
    }
    return out;
}

} // namespace

OwnVideos::OwnVideos(QObject *parent) : QObject(parent) {
    QTimer::singleShot(0, this, &OwnVideos::recount);
}

OwnVideos *OwnVideos::instance() {
    static auto *videos = [] {
        auto *created = new OwnVideos;
        QJSEngine::setObjectOwnership(created, QJSEngine::CppOwnership);
        return created;
    }();
    return videos;
}

bool OwnVideos::looksUp() { return Database::pref(QStringLiteral("setting.matchVideos"), true).toBool(); }

bool OwnVideos::mayAsk(const QString &url) {
    if (!looksUp())
        return false;
    const auto shows = local::ownShows();
    return std::any_of(shows.begin(), shows.end(), [&](const local::OwnShow &show) { return show.named && show.url == url; });
}

void OwnVideos::look(bool again) {
    if (m_looking) {
        m_again = m_again || again;
        return;
    }
    if (!looksUp() || local::videoFolders().isEmpty())
        return recount();
    m_looking = true;
    m_done = m_total = 0;
    emit changed();
    runInBackground([this, again] {
        int found = 0;
        bool later = false;
        const auto tell = [this](int done, int total) {
            QMetaObject::invokeMethod(this, [this, done, total] {
                m_done = done;
                m_total = total;
                emit changed();
            });
        };
        try {
            auto shows = local::ownShows(true);
            shows.removeIf([&](const local::OwnShow &show) { return !due(show, again); });
            const int total = int(shows.size());
            for (int i = 0; i < total && looksUp(); ++i) {
                tell(i, total);
                try {
                    found += settled(Anime::lookUp(seriesOf(shows.at(i)), local::unitsOf(shows.at(i)), again).value("match").toMap());
                } catch (const Error &e) {
                    // Asked enough for now, or no connection: the rest later.
                    if (e.status() == 404)
                        continue;
                    later = true;
                    break;
                }
                // (The first covers are seen before the last are looked up.)
                if (found && found % 8 == 0)
                    QMetaObject::invokeMethod(this, &OwnVideos::found);
            }
        } catch (const Error &e) {
            qWarning().noquote() << "Own videos:" << e.message();
        }
        QMetaObject::invokeMethod(this, [this, found, later] { finish(found, later); });
    });
}

void OwnVideos::finish(int found, bool later) {
    m_looking = false;
    recount();
    if (found)
        emit this->found();
    if (std::exchange(m_again, false))
        look(true);
    // (Offline all day: less and less often.)
    static int waits = 0;
    if (!later)
        waits = 0;
    else if (!m_looking)
        QTimer::singleShot(75000 << std::min(waits++, 5), this, [this] { look(); });
}

void OwnVideos::recount() {
    runInBackground([this] {
        int open = 0;
        for (const auto &show : local::ownShows())
            for (const auto &row : rowsOf(show, {{"match", Database::pref(QStringLiteral("show.match:") + idOf(show)).toMap()}}))
                open += row.toMap().value("state").toString() == QLatin1String("open");
        QMetaObject::invokeMethod(this, [this, open] {
            m_open = open;
            emit changed();
        });
    });
}

Task *OwnVideos::rows() {
    return Task::run([]() -> QVariant {
        QVariantList out;
        for (const auto &show : local::ownShows(true))
            out.append(rowsOf(show, Anime::lookUp(seriesOf(show), local::unitsOf(show), false, true)));
        return out;
    });
}

void OwnVideos::choose(const QString &seriesId, int season, const QVariantMap &match) {
    runInBackground([this, seriesId, season, match] {
        local::OwnShow show;
        for (const auto &one : local::ownShows())
            if (idOf(one) == seriesId)
                show = one;
        int first = 0;
        for (const auto &part : show.parts)
            if (part.season > 0)
                first = first ? std::min(first, part.season) : part.season;
        const bool whole = season <= 0 || match.value("own").toBool();
        const auto seasons = Database::pref(QStringLiteral("show.match:") + seriesId).toMap().value("seasons").toMap();
        if (whole || season == first) {
            Anime::chooseMatch(seriesId, match);
            // (The others keep what was said of them.)
            if (!whole)
                for (auto it = seasons.begin(); it != seasons.end(); ++it)
                    Anime::setSeasonMatch(seriesId, it.key().toInt(), it.value().toMap());
        }
        if (!whole && (season != first || first > 1))
            Anime::setSeasonMatch(seriesId, season, match);
        try {
            if (!show.url.isEmpty() && !match.value("own").toBool() && (!match.isEmpty() || (looksUp() && show.named)))
                Anime::lookUp(seriesOf(show), local::unitsOf(show), true);
        } catch (const Error &e) {
            qWarning().noquote() << "Own videos:" << e.message();
        }
        QMetaObject::invokeMethod(this, [this] {
            recount();
            emit found();
        });
    });
}

} // namespace sc
