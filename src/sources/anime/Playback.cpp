#include "Playback.h"

#include <QHash>
#include <QRegularExpression>
#include <QSet>

#include <algorithm>
#include <cmath>

namespace sc::anime {

QVariantMap videoMap(const QJsonObject &video) {
    static const QHash<QString, QString> types{
        {"Opening", "op"}, {"Ending", "ed"}, {"Recap", "recap"}, {"MixedOp", "mixed-op"}};
    QVariantList skips;
    for (const auto &value : video.value("timestamps").toArray()) {
        const auto t = value.toObject();
        if (const auto type = types.value(t.value("type").toString()); !type.isEmpty())
            skips.append(QVariantMap{{"type", type}, {"start", t.value("start").toDouble()}, {"end", t.value("end").toDouble()}});
    }
    auto map = video.toVariantMap();
    map.insert(QStringLiteral("skips"), skips);
    return map;
}

QVariantList videoList(const QJsonArray &videos) {
    QVariantList out;
    out.reserve(videos.size());
    for (const auto &v : videos)
        out.append(videoMap(v.toObject()));
    return out;
}

QVariant bestVideo(const QVariantList &hosters) {
    enum Pass { Preferred, WithAddress, Unresolved };
    for (const auto pass : {Preferred, WithAddress, Unresolved})
        for (int h = 0; h < hosters.size(); ++h) {
            const auto hoster = hosters[h].toMap();
            if (hoster.value("state").toString() != QLatin1String("ready"))
                continue;
            const auto videos = hoster.value("videos").toList();
            for (int v = 0; v < videos.size(); ++v) {
                const auto video = videos[v].toMap();
                if (video.value("localServer").toBool())
                    continue;
                const bool hasUrl = !video.value("url").toString().isEmpty();
                const bool usable = pass == Preferred     ? video.value("preferred").toBool()
                                    : pass == WithAddress ? hasUrl
                                                          : !video.value("initialized").toBool();
                if (usable)
                    return QVariantMap{{"hoster", h}, {"video", v}};
            }
        }
    return {};
}

QString episodeNumbered(const QJsonArray &episodes, double number, const QString &audio) {
    bool numbered = false;
    const auto kind = audio.isEmpty() ? QString() : audio == QLatin1String("ja") ? QStringLiteral("Subbed") : QStringLiteral("Dubbed");
    QString other;
    for (const auto &value : episodes) {
        const auto e = value.toObject();
        const double n = e.value("number").toDouble(-1);
        numbered = numbered || n >= 0;
        if (n < 0 || std::abs(n - number) >= 0.001)
            continue;
        const auto url = e.value("url").toString(), said = e.value("language").toString();
        if (kind.isEmpty() || said.isEmpty() || said == kind)
            return url;
        if (other.isEmpty())
            other = url;
    }
    if (!other.isEmpty())
        return other;
    const int index = int(number) - 1;
    if (!numbered && index >= 0 && index < episodes.size())
        return episodes[index].toObject().value("url").toString();
    return {};
}

int audioFit(const QString &text, const QString &audio, const QString &from) {
    static const QHash<QString, QStringList> languages{
        {"ja", {"japanese", "jap", "jpn", "jp"}},
        {"en", {"english", "eng"}},
        {"es", {"spanish", "español", "espanol", "latino", "castellano", "esp"}},
        {"pt", {"portuguese", "português", "portugues", "dublado", "ptbr"}},
        {"fr", {"french", "français", "francais", "vf"}},
        {"de", {"german", "deutsch", "ger"}},
        {"it", {"italian", "italiano", "ita"}},
        {"hi", {"hindi", "hin"}},
        {"ta", {"tamil"}},
        {"te", {"telugu"}},
        {"ar", {"arabic", "عربي", "مدبلج"}},
        {"ru", {"russian", "русский", "рус"}},
        {"tr", {"turkish", "türkçe", "turkce"}},
        {"pl", {"polish", "polski"}},
        {"id", {"indonesian", "indonesia"}},
        {"ko", {"korean", "한국어"}},
        {"zh", {"chinese", "mandarin", "中文", "国语"}}};
    static const QSet<QString> dubs{"dub", "dubs", "dubbed", "dublado", "doblado", "doblaje", "vf", "مدبلج"};
    static const QSet<QString> subs{"sub", "subs", "subbed", "softsub", "hardsub", "raw", "vostfr", "legendado", "subtitulado"};
    static const QRegularExpression between(QStringLiteral(R"([\s\-_.,·:;()\[\]{}/|+&]+)"));
    if (audio.isEmpty())
        return 0;
    const auto list = text.toLower().split(between, Qt::SkipEmptyParts);
    const QSet<QString> words(list.begin(), list.end());
    const bool dub = words.intersects(dubs), sub = words.intersects(subs);
    const bool several = words.contains(QStringLiteral("dual")) || words.contains(QStringLiteral("multi"));
    const auto own = languages.value(audio);
    const bool named = std::any_of(own.begin(), own.end(), [&](const QString &w) { return words.contains(w); });
    if (audio == QLatin1String("ja"))
        return several ? 0 : dub ? (named ? 0 : -1) : sub || named ? 1 : 0;
    // "English sub" names the subtitles' language, not the voices'.
    if (named && (dub || several || !sub))
        return 1;
    // A dub that does not say which: the source's own language.
    const auto usual = from.isEmpty() || from == QLatin1String("*") || from == QLatin1String("all") || from == QLatin1String("multi")
                           ? QStringLiteral("en") : from.section(QLatin1Char('-'), 0, 0).toLower();
    if (dub || several) {
        const bool another = std::any_of(languages.begin(), languages.end(), [&](const QStringList &names) {
            return std::any_of(names.begin(), names.end(), [&](const QString &w) { return w != QLatin1String("vf") && words.contains(w); });
        });
        return usual == audio && !another ? 1 : 0;
    }
    return sub ? -1 : 0;
}

} // namespace sc::anime
