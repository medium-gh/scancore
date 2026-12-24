#include "Listens.h"

#include "YtMusic.h"

#include <QCryptographicHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>

#include <algorithm>

namespace sc::listens {

QVariantMap lineOf(const QVariantMap &song, double length) {
    const auto artists = song.value("artists").toStringList();
    auto title = song.value("title").toString().trimmed();
    auto artist = artists.value(0).trimmed();
    // "Artist - Title (Official Video)" is the song of that name.
    if (song.value("isVideo").toBool()) {
        title = ytm::cleanTitle(title);
        const auto dash = title.indexOf(QStringLiteral(" - "));
        if (dash > 0 && title.left(dash).contains(artist, Qt::CaseInsensitive))
            title = title.mid(dash + 3).trimmed();
    }
    if (title.isEmpty() || artist.isEmpty())
        return {};
    return {{"title", title}, {"artist", artist}, {"artists", artists.join(QStringLiteral(", "))},
            {"album", song.value("album").toString()}, {"length", qRound(length > 0 ? length : song.value("duration").toDouble())}};
}

QByteArray listenBrainzBody(const QString &type, const QVariantList &lines) {
    QJsonArray payload;
    for (const auto &v : lines) {
        const auto line = v.toMap();
        QJsonObject about{{"media_player", "SCANCORE"}, {"submission_client", "SCANCORE"}, {"submission_client_version", QStringLiteral(SCANCORE_VERSION)}};
        if (const auto length = line.value("length").toInt(); length > 0)
            about.insert(QStringLiteral("duration"), length);
        QJsonObject track{{"artist_name", line.value("artists").toString()}, {"track_name", line.value("title").toString()}, {"additional_info", about}};
        if (const auto album = line.value("album").toString(); !album.isEmpty())
            track.insert(QStringLiteral("release_name"), album);
        QJsonObject listen{{"track_metadata", track}};
        if (type != QLatin1String("playing_now"))
            listen.insert(QStringLiteral("listened_at"), line.value("at").toLongLong());
        payload.append(listen);
    }
    return QJsonDocument(QJsonObject{{"listen_type", type}, {"payload", payload}}).toJson(QJsonDocument::Compact);
}

QList<QPair<QString, QString>> signedForm(QList<QPair<QString, QString>> fields, const QString &secret) {
    std::sort(fields.begin(), fields.end());
    QString all;
    for (const auto &[name, value] : std::as_const(fields))
        all += name + value;
    fields.append({QStringLiteral("api_sig"), QString::fromLatin1(QCryptographicHash::hash((all + secret).toUtf8(), QCryptographicHash::Md5).toHex())});
    return fields;
}

} // namespace sc::listens
