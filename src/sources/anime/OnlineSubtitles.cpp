#include "OnlineSubtitles.h"

#include "core/Http.h"
#include "core/Text.h"

#include <QCoreApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QObject>
#include <QRegularExpression>
#include <QUrlQuery>

#include <algorithm>

namespace sc::opensubs {

namespace {

const QString kScheme = QStringLiteral("opensubtitles:");

QJsonObject ask(const QString &key, const QString &path, const QUrlQuery &query, const QByteArray &body = {}) {
    Request request;
    // (Tests have one of their own.)
    const auto host = qEnvironmentVariable("SCANCORE_OPENSUBTITLES", QStringLiteral("https://api.opensubtitles.com"));
    request.url = QUrl(host + QStringLiteral("/api/v1/") + path);
    if (!query.isEmpty())
        request.url.setQuery(query);
    request.headers = {{"Api-Key", key.trimmed().toUtf8()},
                       {"User-Agent", "SCANCORE v" + QCoreApplication::applicationVersion().toUtf8()},
                       {"Accept", "application/json"}};
    if (!body.isEmpty()) {
        request.method = "POST";
        request.body = body;
        request.headers.emplaceBack("Content-Type", "application/json");
    } else {
        request.repeatable = true;
    }
    request.ownCookies = true;
    const auto response = Http::send(request);
    if (response.status == 401 || response.status == 403)
        throw Error(QObject::tr("OpenSubtitles does not accept this key."), response.status);
    if (response.status == 406)
        throw Error(QObject::tr("Your OpenSubtitles downloads for today are used up."), response.status);
    if (!response.ok())
        throw Error(QObject::tr("OpenSubtitles could not be reached."), response.status);
    return QJsonDocument::fromJson(response.body).object();
}

// What a release's name says of it.
struct Release {
    QString group, source, size;
    QString plain;
};
Release read(const QString &name) {
    static const QRegularExpression ending(QStringLiteral(R"(\.(?:mkv|mp4|avi|m4v|webm|ts|srt|ass|ssa|vtt|sub)$)"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression before(QStringLiteral(R"(^\[([^\]]{2,30})\])")), after(QStringLiteral(R"(-([A-Za-z0-9]{2,20})(?:\[[^\]]*\])?$)"));
    static const QRegularExpression height(QStringLiteral(R"(\b(2160|1080|720|576|480)[pi]\b|\b(4k)\b)"), QRegularExpression::CaseInsensitiveOption);
    static const QList<std::pair<QRegularExpression, QString>> sources = [] {
        QList<std::pair<QRegularExpression, QString>> all;
        for (const auto &[pattern, kind] : std::initializer_list<std::pair<const char *, const char *>>{
                 {R"(\bblu-?ray|\bbd-?rip|\bbr-?rip|\bbd-?remux|\bremux)", "disc"}, {R"(\bweb\b|\bweb-?dl|\bweb-?rip|\b(amzn|nf|dsnp|hmax|cr)\b)", "web"},
                 {R"(\bhdtv|\bpdtv|\bdsr)", "tv"}, {R"(\bdvd)", "dvd"}, {R"(\bcam\b|\bhdcam|\btelesync|\bts\b)", "cam"}})
            all.append({QRegularExpression(QString::fromLatin1(pattern), QRegularExpression::CaseInsensitiveOption), QString::fromLatin1(kind)});
        return all;
    }();
    Release out;
    const auto bare = QString(name).trimmed().remove(ending);
    if (const auto m = before.match(bare); m.hasMatch())
        out.group = m.captured(1).toLower();
    else if (const auto n = after.match(bare); n.hasMatch())
        out.group = n.captured(1).toLower();
    const auto spaced = QString(bare).replace(QLatin1Char('.'), QLatin1Char(' ')).replace(QLatin1Char('_'), QLatin1Char(' '));
    for (const auto &[pattern, kind] : sources)
        if (pattern.match(spaced).hasMatch()) {
            out.source = kind;
            break;
        }
    if (const auto m = height.match(spaced); m.hasMatch())
        out.size = m.captured(1).isEmpty() ? QStringLiteral("2160") : m.captured(1);
    out.plain = normalizedTitle(spaced);
    return out;
}

} // namespace

bool isOne(const QString &url) { return url.startsWith(kScheme); }

int fits(const QString &playing, const QString &release) {
    if (playing.isEmpty() || release.isEmpty())
        return 0;
    const auto a = read(playing), b = read(release);
    if (!a.plain.isEmpty() && a.plain == b.plain)
        return 100;
    int points = 0;
    if (!a.group.isEmpty() && !b.group.isEmpty())
        points += a.group == b.group ? 45 : 0;
    // (From a disc and from the web they are cut differently.)
    if (!a.source.isEmpty() && !b.source.isEmpty())
        points += a.source == b.source ? 25 : -20;
    if (!a.size.isEmpty() && a.size == b.size)
        points += 5;
    return points;
}

QJsonArray search(const QString &key, const Wanted &wanted) {
    QUrlQuery query;
    const bool show = wanted.season > 0;
    if (wanted.imdb.startsWith(QLatin1String("tt")))
        query.addQueryItem(show ? QStringLiteral("parent_imdb_id") : QStringLiteral("imdb_id"), QString::number(wanted.imdb.mid(2).toLongLong()));
    else if (wanted.tmdb > 0)
        query.addQueryItem(show ? QStringLiteral("parent_tmdb_id") : QStringLiteral("tmdb_id"), QString::number(wanted.tmdb));
    else if (!wanted.name.isEmpty()) {
        query.addQueryItem(QStringLiteral("query"), QString::fromLatin1(QUrl::toPercentEncoding(wanted.name)));
        if (wanted.year > 0 && !show)
            query.addQueryItem(QStringLiteral("year"), QString::number(wanted.year));
    } else
        return {};
    if (show) {
        query.addQueryItem(QStringLiteral("season_number"), QString::number(wanted.season));
        query.addQueryItem(QStringLiteral("episode_number"), QString::number(wanted.episode));
    }
    QStringList languages;
    for (const auto &code : wanted.languages) {
        // (It has these two only by their country.)
        if (code == QLatin1String("pt"))
            languages << QStringLiteral("pt-br") << QStringLiteral("pt-pt");
        else if (code == QLatin1String("zh"))
            languages << QStringLiteral("zh-cn") << QStringLiteral("zh-tw");
        else
            languages << code;
    }
    languages.sort();
    if (!languages.isEmpty())
        query.addQueryItem(QStringLiteral("languages"), languages.join(QLatin1Char(',')));
    if (wanted.hash.size() == 16)
        query.addQueryItem(QStringLiteral("moviehash"), wanted.hash.toLower());
    QJsonArray out;
    for (const auto &value : ask(key, QStringLiteral("subtitles"), query).value("data").toArray()) {
        const auto of = value.toObject().value("attributes").toObject();
        const auto files = of.value("files").toArray();
        // (Of a film on two discs only halves.)
        if (files.size() != 1)
            continue;
        const auto file = files.first().toObject();
        const auto id = qint64(file.value("file_id").toDouble());
        if (id <= 0)
            continue;
        const auto release = of.value("release").toString().trimmed();
        out.append(QJsonObject{{"url", kScheme + QString::number(id)},
                               {"lang", of.value("language").toString()},
                               {"name", release.isEmpty() ? file.value("file_name").toString() : release},
                               {"from", "OpenSubtitles"},
                               {"hi", of.value("hearing_impaired").toBool()},
                               {"forced", of.value("foreign_parts_only").toBool()},
                               {"machine", of.value("machine_translated").toBool() || of.value("ai_translated").toBool()},
                               {"same", of.value("moviehash_match").toBool()}});
    }
    return out;
}

QUrl fileAddress(const QString &key, const QString &url) {
    const auto answer = ask(key, QStringLiteral("download"), {}, QJsonDocument(QJsonObject{{"file_id", url.mid(kScheme.size()).toLongLong()}}).toJson(QJsonDocument::Compact));
    const QUrl link(answer.value("link").toString());
    if (link.scheme() != QLatin1String("https") && !qEnvironmentVariableIsSet("SCANCORE_OPENSUBTITLES"))
        throw Error(QObject::tr("These subtitles could not be loaded."));
    return link;
}

} // namespace sc::opensubs
