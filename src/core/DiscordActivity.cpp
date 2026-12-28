#include "DiscordActivity.h"

#include <QJsonArray>
#include <QRegularExpression>
#include <QUrl>

namespace sc::discord {

namespace {

// Two letters at the least, or Discord takes none of it.
QString line(QString text) {
    text = text.simplified();
    if (text.size() > 128)
        text = text.left(127) + QChar(0x2026);
    while (!text.isEmpty() && text.size() < 2)
        text += QChar(0x200B);
    return text;
}

bool isWeb(const QString &url) {
    return url.startsWith(QLatin1String("https://")) && url.size() <= 256;
}

} // namespace

QString publicCover(const QString &cover) {
    static const QStringList known{"anilist.co", "myanimelist.net", "comick.pictures", "tmdb.org", "mangabaka.org",
                                   "googleusercontent.com", "ytimg.com", "ggpht.com", "sndcdn.com", "animethemes.moe"};
    if (!isWeb(cover))
        return {};
    const auto host = QUrl(cover).host().toLower();
    for (const auto &site : known)
        if (host == site || host.endsWith(QLatin1Char('.') + site)) {
            // Google's are asked for as small as the app's rows show them.
            static const QRegularExpression size(QStringLiteral("=w\\d+-h\\d+"));
            return QString(cover).replace(size, QStringLiteral("=w512-h512"));
        }
    return {};
}

QJsonObject activity(const QVariantMap &what, bool hide) {
    const auto media = what.value("media").toString();
    const bool music = media == QLatin1String("music"), watching = media == QLatin1String("anime");
    const bool paused = what.value("paused").toBool();
    QJsonObject out{{"type", music ? 2 : watching ? 3 : 0}};
    QJsonObject assets{{"large_image", "logo"}, {"large_text", "SCANCORE"}};
    QJsonArray buttons;
    if (hide) {
        out.insert("details", music      ? QStringLiteral("Listening to music")
                              : watching ? QStringLiteral("Watching anime")
                              : media == QLatin1String("novel") ? QStringLiteral("Reading a novel")
                                                                : QStringLiteral("Reading a comic"));
    } else {
        out.insert("details", line(what.value("title").toString()));
        auto unit = what.value("unit").toString();
        if (paused)
            unit = unit.isEmpty() ? QStringLiteral("Paused") : unit + QStringLiteral(" · Paused");
        if (!unit.simplified().isEmpty())
            out.insert("state", line(unit));
        // The list of members says the title too, not only SCANCORE.
        if (music || watching)
            out.insert("status_display_type", 2);
        if (const auto cover = publicCover(what.value("cover").toString()); !cover.isEmpty()) {
            const auto title = what.value("title").toString(), album = what.value("album").toString().simplified();
            assets = {{"large_image", cover}, {"small_image", "logo"}, {"small_text", "SCANCORE"}};
            // (Under a song it stands as a line of its own: not the title twice.)
            if (!music)
                assets.insert("large_text", line(album.isEmpty() ? title : album));
            else if (!album.isEmpty() && album.compare(title.simplified(), Qt::CaseInsensitive) != 0)
                assets.insert("large_text", line(album));
        }
        if (const auto link = what.value("link").toString(); isWeb(link)) {
            out.insert("details_url", link);
            const auto host = QUrl(link).host();
            buttons.append(QJsonObject{{"label", host.endsWith(QLatin1String("youtube.com")) ? "Play on YouTube Music" : "About this title"}, {"url", link}});
        }
    }
    buttons.append(QJsonObject{{"label", "Get SCANCORE"}, {"url", "https://scancore.onl"}});
    const auto start = what.value("start").toLongLong(), end = what.value("end").toLongLong();
    if (start > 0 && !paused) {
        QJsonObject times{{"start", start}};
        if (end > start)
            times.insert("end", end);
        out.insert("timestamps", times);
    }
    out.insert("assets", assets);
    out.insert("buttons", buttons);
    return out;
}

QJsonObject forAndroid(QJsonObject activity) {
    if (activity.isEmpty())
        return activity;
    activity.insert("name", "SCANCORE");
    // It shows a picture by its address (as it does covers), not by the name
    // it has on Discord.
    auto assets = activity.value("assets").toObject();
    for (const auto *image : {"large_image", "small_image"})
        if (assets.value(QLatin1String(image)).toString() == QLatin1String("logo"))
            assets.insert(QLatin1String(image), "https://scancore.onl/apple-touch-icon.png");
    activity.insert("assets", assets);
    return activity;
}

} // namespace sc::discord
