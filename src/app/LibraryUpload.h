#pragma once

#include "core/Database.h"
#include "core/Http.h"
#include <QObject>
#include <QDateTime>
#include <QJsonArray>
#include <QJsonObject>
#include <QRandomGenerator>
#include <QSet>
#include <algorithm>

namespace sc::LibraryUpload {

inline const QString key = QStringLiteral("account.libraryUpload");
struct Result {
    int saved = 0;
    int delay = 0; // Seconds until a background continuation, zero when done.
};

inline QString statusFor(const QString &category) {
    if (category == QLatin1String("completed"))
        return QStringLiteral("COMPLETED");
    if (category == QLatin1String("dropped"))
        return QStringLiteral("DROPPED");
    if (category == QLatin1String("planned"))
        return QStringLiteral("PLANNED");
    return QStringLiteral("IN_PROGRESS");
}

inline Result run(const QString &site, const QSet<QString> &remoteIds) {
    auto state = Database::pref(key).toMap();
    const auto now = Database::now();
    const int failures = state.value("failures").toInt();
    const auto wait = state.value("until").toLongLong() - now;
    if (wait > 0)
        return {0, failures >= 4 ? 0 : int(std::min<qint64>(wait, 86400))};

    // Imports often give thousands of entries the same second. Close only
    // completed seconds so a concurrent save cannot fall behind the cursor.
    const auto since = state.value("at", Database::pref(QStringLiteral("account.libraryPushedAt"), 0)).toLongLong();
    const auto after = state.value("id").toString();
    const auto rows = Database::query(QStringLiteral(
        "SELECT s.id, s.media, s.source_url, l.category, l.added_at FROM library l JOIN series s ON s.id=l.series_id "
        "WHERE (l.added_at > ? OR (l.added_at = ? AND s.id > ?)) AND l.added_at <= ? AND s.id NOT LIKE '%:local:%' "
        "ORDER BY l.added_at, s.id LIMIT 3601"), {since, since, after, now});
    Result result;
    int requests = 0;
    int i = 0;
    auto checkpoint = [&] {
        if (CancelScope::cancelled())
            throw Error(QStringLiteral("Cancelled"), 499);
        if (i > 0) {
            const auto last = rows.at(i - 1).toMap();
            state["at"] = last.value("added_at");
            state["id"] = last.value("id");
        }
        Database::setPref(key, state);
    };
    while (i < rows.size()) {
        if (CancelScope::cancelled())
            throw Error(QStringLiteral("Cancelled"), 499);
        const auto row = rows.at(i).toMap();
        if (row.value("added_at").toLongLong() >= now || requests >= 30 || i >= 3600) {
            result.delay = 65;
            state["until"] = Database::now() + result.delay;
            break;
        }
        if (remoteIds.contains(row.value("id").toString())) {
            ++i;
            continue;
        }
        const bool comic = row.value("media") == "comic";
        int end = i + 1;
        QByteArray body;
        if (comic) {
            QJsonArray urls;
            int bytes = 16;
            for (end = i; end < rows.size() && end < 3600 && urls.size() < 120; ++end) {
                const auto item = rows.at(end).toMap();
                if (item.value("media") != "comic" || item.value("added_at").toLongLong() >= now)
                    break;
                if (remoteIds.contains(item.value("id").toString()))
                    continue;
                const auto url = item.value("source_url").toString();
                bytes += QJsonDocument(QJsonArray{url}).toJson(QJsonDocument::Compact).size();
                if (bytes > 16384 && !urls.isEmpty())
                    break;
                urls.append(url);
            }
            body = QJsonDocument(QJsonObject{{"urls", urls}}).toJson(QJsonDocument::Compact);
        } else {
            body = QJsonDocument(QJsonObject{{"sourceUrl", row.value("source_url").toString()},
                                            {"status", statusFor(row.value("category").toString())}}).toJson(QJsonDocument::Compact);
        }
        Response response;
        ++requests;
        try {
            response = Http::postJson(QUrl(site + (comic ? "/api/library/import" : "/api/library")), body, {{"Accept", "application/json"}});
        } catch (const Error &e) {
            response.status = e.status();
        }
        if (response.status == 401) {
            checkpoint();
            throw Error(QObject::tr("Your session ended. Sign in again."), 401);
        }
        // A missing series is terminal for this save. Never replay the
        // completed prefix because of a later throttled or failed request.
        if (!response.ok() && response.status != 404 && response.status != 400 && response.status != 422) {
            const int n = std::min(5, state.value("failures").toInt() + 1);
            const auto retry = Http::retryAfterMs(response, QDateTime::currentDateTimeUtc());
            const int seconds = std::max(65 << (n - 1), int(std::clamp<qint64>(retry, 0, 86400000) + 999) / 1000)
                                + int(QRandomGenerator::global()->bounded(10));
            state["until"] = Database::now() + seconds;
            state["failures"] = n;
            if (n < 4)
                result.delay = seconds;
            checkpoint();
            return result;
        }
        state.remove("failures");
        if (response.ok())
            result.saved += comic ? QJsonDocument::fromJson(response.body).object().value("imported").toInt() : 1;
        i = end;
        checkpoint();
    }
    if (i > 0 || result.delay)
        checkpoint();
    return result;
}

} // namespace sc::LibraryUpload
