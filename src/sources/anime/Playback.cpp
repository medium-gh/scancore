#include "Playback.h"

#include "core/Text.h"

#include <QHash>
#include <QLocale>
#include <QRegularExpression>
#include <QSet>
#include <QStringConverter>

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

int heightNamed(const QString &name) {
    static const QRegularExpression written(QStringLiteral(R"((?<!\d)(\d{3,4})\s*p\b)"), QRegularExpression::CaseInsensitiveOption),
        uhd(QStringLiteral(R"(\b(4k|uhd)\b)"), QRegularExpression::CaseInsensitiveOption),
        sized(QStringLiteral(R"(\b\d{3,4}\s*x\s*(\d{3,4})\b)"));
    if (const auto m = written.match(name); m.hasMatch())
        return m.captured(1).toInt();
    if (const auto m = sized.match(name); m.hasMatch())
        return m.captured(1).toInt();
    return uhd.match(name).hasMatch() ? 2160 : 0;
}

QVariantList withinHeight(const QVariantList &hosters, int height) {
    if (height <= 0)
        return hosters;
    int fits = 0, above = 0;
    bool unnamed = false;
    for (const auto &hoster : hosters)
        for (const auto &value : hoster.toMap().value("videos").toList()) {
            const auto video = value.toMap();
            if (video.value("localServer").toBool())
                continue;
            const int h = heightNamed(video.value("title").toString());
            unnamed = unnamed || h == 0;
            if (h > 0 && h <= height)
                fits = std::max(fits, h);
            else if (h > height)
                above = above ? std::min(above, h) : h;
        }
    const int wanted = fits ? fits : unnamed ? 0 : above;
    auto out = hosters;
    for (auto &value : out) {
        auto hoster = value.toMap();
        auto videos = hoster.value("videos").toList();
        videos.removeIf([&](const QVariant &v) { return heightNamed(v.toMap().value("title").toString()) != wanted; });
        hoster.insert("videos", videos);
        value = hoster;
    }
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

QString episodeAt(const QJsonArray &episodes, int season, double episode) {
    if (season == 0)
        return episodes.isEmpty() ? QString() : episodes.first().toObject().value("url").toString();
    QSet<int> seasons;
    for (const auto &value : episodes)
        if (const int s = value.toObject().value("season").toInt(); s > 0)
            seasons.insert(s);
    if (seasons.size() < 2)
        return episodeNumbered(episodes, episode);
    for (const auto &value : episodes) {
        const auto e = value.toObject();
        const double n = e.value("episode").toDouble(e.value("number").toDouble(-1));
        if (e.value("season").toInt() == season && std::abs(n - episode) < 0.001)
            return e.value("url").toString();
    }
    return {};
}

Wanted wantedOf(const QString &typed) {
    static const QRegularExpression both(QStringLiteral(R"(\bs(?:eason)?\s*(\d{1,2})[\s.,:·-]*e(?:p(?:isode)?)?\.?\s*(\d{1,4})\b)"),
                                         QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression times(QStringLiteral(R"(\b(\d{1,2})x(\d{1,3})\b)"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression season(QStringLiteral(R"(\bs(?:eason\s*)?(\d{1,2})\s*$)"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression alone(QStringLiteral(R"(\be(?:p(?:isode)?)?\.?\s*(\d{1,4})\s*$)"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression year(QStringLiteral(R"(\(?\b((?:19|20)\d{2})\b\)?\s*$)"));
    Wanted out;
    auto rest = typed.simplified();
    // (A title that is nothing but that stays one: "1917", "S1".)
    const auto take = [&](const QRegularExpressionMatch &m) {
        const auto left = rest.left(m.capturedStart()).trimmed();
        if (!m.hasMatch() || left.isEmpty())
            return false;
        rest = left;
        return true;
    };
    auto m = both.match(rest);
    if (!m.hasMatch())
        m = times.match(rest);
    if (take(m)) {
        out.season = m.captured(1).toInt();
        out.episode = m.captured(2).toInt();
    } else {
        if (m = alone.match(rest); take(m))
            out.episode = m.captured(1).toInt();
        if (m = season.match(rest); take(m))
            out.season = m.captured(1).toInt();
    }
    if (m = year.match(rest); take(m))
        out.year = m.captured(1).toInt();
    static const QRegularExpression edge(QStringLiteral(R"([\s·|:,–—-]+$)"));
    out.title = rest.remove(edge);
    return out;
}

QString subtitleCode(const QString &name) {
    static const QRegularExpression rest(QStringLiteral(R"(\s*[\[(/|:,·].*$|\s+[-–—]\s.*$|\s+(?:cc|sdh|forced|full|subs?|subtitles?|\d+)\b.*$)"),
                                         QRegularExpression::CaseInsensitiveOption);
    static const QHash<QString, QString> names = [] {
        QHash<QString, QString> all;
        for (int i = QLocale::C + 1; i <= QLocale::LastLanguage; ++i)
            if (const auto code = QLocale::languageToCode(QLocale::Language(i)); code.size() == 2)
                all.insert(QLocale::languageToString(QLocale::Language(i)).toLower(), code);
        return all;
    }();
    const auto plain = QString(name).remove(rest).trimmed();
    // Codes subtitle sites have of their own.
    static const QHash<QString, QString> own{{"pob", "pt"}, {"pb", "pt"}, {"zht", "zh"}, {"zhe", "zh"}, {"spl", "es"}, {"spn", "es"}, {"ea", "es"}};
    if (const auto code = own.value(plain.toLower()); !code.isEmpty())
        return code;
    if (const auto code = names.value(plain.toLower()); !code.isEmpty())
        return code;
    const auto said = baseLanguage(languageCode(plain));
    const auto language = QLocale::codeToLanguage(said);
    return language == QLocale::AnyLanguage || language == QLocale::C ? QString() : QLocale::languageToCode(language);
}

QString subtitleKind(const QByteArray &file) {
    const auto head = file.left(16 * 1024);
    const auto wide = QStringConverter::encodingForData(head);
    const auto text = (wide ? QString(QStringDecoder(*wide).decode(head)) : QString::fromLatin1(head)).trimmed();
    static const QRegularExpression times(QStringLiteral(R"(\d{1,2}:\d{2}:\d{2}[,.]\d{1,3}\s*-->)")), frames(QStringLiteral(R"(^\{\d+\}\{\d+\})"));
    return text.startsWith(QLatin1String("WEBVTT"))                 ? QStringLiteral("vtt")
         : text.contains(QLatin1String("[Script Info]"))            ? QStringLiteral("ass")
         : text.contains(times)                                     ? QStringLiteral("srt")
         : text.contains(frames)                                    ? QStringLiteral("sub")
                                                                    : QString();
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
