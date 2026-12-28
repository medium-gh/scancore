#include "Package.h"

#include <QCryptographicHash>
#include <QJsonArray>
#include <QObject>
#include <QRegularExpression>
#include <QVersionNumber>

#include <algorithm>
#include <initializer_list>

namespace sc::ext {

// Previously installed hosts and cached source failures can still use
// implementation names in their messages.
QString extensionErrorText(const QString &message) {
    if (message.contains(QLatin1String("com.lagradost.cloudstream3.plugins.Plugin")) && message.contains(QLatin1String("$stable")))
        return QStringLiteral("This extension is incompatible with the installed video runtime.");
    if (message.contains(QLatin1String("CloudStream support is not downloaded yet")))
        return QStringLiteral("Open Extensions to download video support.");
    if (message.contains(QLatin1String("Echo support is not downloaded yet")))
        return QStringLiteral("Open Extensions to download music support.");
    if (message.contains(QLatin1String("is not a CloudStream plugin")))
        return QStringLiteral("Choose a compatible video extension.");
    if (message.contains(QLatin1String("is not an Echo extension")) || message.contains(QLatin1String("is not an Echo music extension")))
        return QStringLiteral("Choose a compatible music extension.");
    return plainReason(message);
}

QString plainReason(const QString &message) {
    const auto has = [&](std::initializer_list<const char *> words) {
        return std::any_of(words.begin(), words.end(), [&](const char *w) { return message.contains(QLatin1String(w), Qt::CaseInsensitive); });
    };
    static const QRegularExpression status(QStringLiteral("(?:\\bHTTP(?:\\s+(?:error|status|code))*|\\bstatus(?:\\s+code)?|\\berror\\s+code)[\\s:=(]*([45]\\d\\d)\\b"),
                                           QRegularExpression::CaseInsensitiveOption);
    if (const auto m = status.match(message); m.hasMatch()) {
        const int code = m.captured(1).toInt();
        switch (code) {
        case 401:
        case 403: return QObject::tr("The site refused the request (%1).").arg(code);
        case 404:
        case 410: return QObject::tr("The site does not have this any more (%1).").arg(code);
        case 408:
        case 504:
        case 524: return QObject::tr("The site took too long to respond.");
        case 429: return QObject::tr("The site was asked too often. Wait a moment (%1).").arg(code);
        case 451: return QObject::tr("The site is blocked where you are (%1).").arg(code);
        default: break;
        }
        if (code >= 500)
            return QObject::tr("The site has a problem of its own (%1). Try again later.").arg(code);
        return QObject::tr("The site refused the request (%1).").arg(code);
    }
    // (The site's page is not what the source was written for.)
    if (has({"NullPointerException", "NoSuchElementException", "IndexOutOfBounds", "NumberFormatException", "SerializationException",
             "JsonDecodingException", "JSONException", "kotlinx.serialization", "Unexpected JSON token", "Expected BEGIN_", "Expected start of the",
             "Cannot read propert", "undefined is not", "null is not an object", "is not valid JSON", "Unexpected token", "JSON Parse error",
             "List is empty", "Collection is empty", "Element not found", "must not be null", "lateinit property"}))
        return QObject::tr("The site changed, and this source does not understand it yet.");
    if (has({"SSLHandshake", "SSLPeerUnverified", "CertPathValidator", "CertificateException", "Trust anchor", "SSL handshake"}))
        return QObject::tr("No secure connection to the site.");
    if (has({"SocketTimeout", "timed out", "ETIMEDOUT"}))
        return QObject::tr("The site took too long to respond.");
    if (has({"ConnectException", "Connection refused", "Connection reset", "Failed to connect", "unexpected end of stream", "ECONNRE"}))
        return QObject::tr("The site could not be reached.");
    return message;
}

QString kindName(Kind kind) {
    switch (kind) {
    case Kind::Mihon: return QStringLiteral("mihon");
    case Kind::Aniyomi: return QStringLiteral("aniyomi");
    case Kind::LNReader: return QStringLiteral("lnreader");
    case Kind::Music: return QStringLiteral("music");
    case Kind::CloudStream: return QStringLiteral("cloudstream");
    case Kind::Echo: return QStringLiteral("echo");
    case Kind::Mana: return QStringLiteral("mana");
    }
    return {};
}

std::optional<Kind> kindFrom(const QString &name) {
    if (name == QLatin1String("mihon"))
        return Kind::Mihon;
    if (name == QLatin1String("aniyomi"))
        return Kind::Aniyomi;
    if (name == QLatin1String("lnreader"))
        return Kind::LNReader;
    if (name == QLatin1String("music"))
        return Kind::Music;
    if (name == QLatin1String("cloudstream"))
        return Kind::CloudStream;
    if (name == QLatin1String("echo"))
        return Kind::Echo;
    if (name == QLatin1String("mana"))
        return Kind::Mana;
    return std::nullopt;
}

QString kindMedia(Kind kind) {
    switch (kind) {
    case Kind::Mihon: return QStringLiteral("comic");
    case Kind::Aniyomi: return QStringLiteral("anime");
    case Kind::LNReader: return QStringLiteral("novel");
    case Kind::Music: return QStringLiteral("music");
    case Kind::CloudStream: return QStringLiteral("anime");
    case Kind::Echo: return QStringLiteral("music");
    case Kind::Mana: return QStringLiteral("comic");
    }
    return {};
}

QString mediaOf(Kind kind, const QStringList &types) {
    return kind == Kind::Mana && types == QStringList{QStringLiteral("novel")} ? QStringLiteral("novel") : kindMedia(kind);
}

static QString hashedSourceId(const QString &name) {
    const auto hash = QCryptographicHash::hash(name.toUtf8(), QCryptographicHash::Md5);
    quint64 id = 0;
    for (int i = 0; i < 8; ++i)
        id = (id << 8) | quint8(hash[i]);
    return QString::number(id & 0x7fffffffffffffffULL);
}

QString cloudStreamSourceId(const QString &pkg) { return hashedSourceId(QStringLiteral("cloudstream/%1").arg(pkg)); }

QString echoSourceId(const QString &pkg) { return hashedSourceId(QStringLiteral("echo/%1").arg(pkg)); }

QJsonObject Package::toJson() const {
    QJsonArray list;
    for (const auto &s : sources)
        list.append(QJsonObject{{"id", s.id}, {"name", s.name}, {"lang", s.lang}, {"baseUrl", s.baseUrl}});
    return {{"kind", kindName(kind)},
            {"pkg", pkg},
            {"name", name},
            {"versionName", versionName},
            {"versionCode", QString::number(versionCode)},
            {"lib", lib},
            {"lang", lang},
            {"warning", int(warning)},
            {"fileUrl", fileUrl},
            {"jarUrl", jarUrl},
            {"iconUrl", iconUrl},
            {"site", site},
            {"torrent", torrent},
            {"sources", list},
            {"indexUrl", indexUrl},
            {"mediaTypes", QJsonArray::fromStringList(mediaTypes)}};
}

Package Package::fromJson(const QJsonObject &o) {
    Package p;
    p.kind = kindFrom(o.value("kind").toString()).value_or(Kind::Mihon);
    p.pkg = o.value("pkg").toString();
    p.name = o.value("name").toString();
    p.versionName = o.value("versionName").toString();
    p.versionCode = o.value("versionCode").toString().toLongLong();
    p.lib = o.value("lib").toString();
    p.lang = o.value("lang").toString();
    p.warning = ContentWarning(std::clamp(o.value("warning").toInt(), 0, 2));
    p.fileUrl = o.value("fileUrl").toString();
    p.jarUrl = o.value("jarUrl").toString();
    p.iconUrl = o.value("iconUrl").toString();
    p.site = o.value("site").toString();
    p.torrent = o.value("torrent").toBool();
    p.indexUrl = o.value("indexUrl").toString();
    for (const auto &type : o.value("mediaTypes").toArray())
        p.mediaTypes.append(type.toString());
    for (const auto &value : o.value("sources").toArray()) {
        const auto s = value.toObject();
        p.sources.append({s.value("id").toString(), s.value("name").toString(), s.value("lang").toString(),
                          s.value("baseUrl").toString()});
    }
    return p;
}

QStringList Package::languages() const {
    QStringList out;
    for (const auto &s : sources)
        if (!out.contains(s.lang))
            out.append(s.lang);
    return out;
}

QJsonObject Repository::toJson() const {
    return {{"kind", kindName(kind)}, {"url", url},         {"name", name},      {"badge", badge},
            {"website", website},     {"signingKey", signingKey}, {"listUrl", listUrl}};
}

Repository Repository::fromJson(const QJsonObject &o) {
    Repository r;
    r.kind = kindFrom(o.value("kind").toString()).value_or(Kind::Mihon);
    r.url = o.value("url").toString();
    r.name = o.value("name").toString();
    r.badge = o.value("badge").toString();
    r.website = o.value("website").toString();
    r.signingKey = o.value("signingKey").toString();
    r.listUrl = o.value("listUrl").toString();
    return r;
}

QString normalizedFingerprint(const QString &fingerprint) {
    static const QRegularExpression separators(QStringLiteral("[^0-9a-fA-F]"));
    return QString(fingerprint).remove(separators).toLower();
}

QStringList supportedLibs(Kind kind) {
    switch (kind) {
    case Kind::Mihon: return {QStringLiteral("1.4"), QStringLiteral("1.5"), QStringLiteral("1.6"), QStringLiteral("1.7")};
    case Kind::Aniyomi: return {QStringLiteral("14"), QStringLiteral("16"), QStringLiteral("17")};
    case Kind::CloudStream:
    case Kind::Echo: return {QStringLiteral("1")};
    case Kind::LNReader:
    case Kind::Music:
    case Kind::Mana: return {};
    }
    return {};
}

LibSupport libSupport(Kind kind, const QString &lib) {
    if (isPluginKind(kind))
        return LibSupport::Supported;
    const auto supported = supportedLibs(kind);
    const auto wanted = QVersionNumber::fromString(lib);
    if (wanted.isNull())
        return LibSupport::Unknown;
    for (const auto &s : supported)
        if (QVersionNumber::fromString(s).normalized() == wanted.normalized())
            return LibSupport::Supported;
    if (wanted > QVersionNumber::fromString(supported.last()))
        return LibSupport::TooNew;
    if (wanted < QVersionNumber::fromString(supported.first()))
        return LibSupport::TooOld;
    // Between two supported versions but not one of them.
    return LibSupport::Unknown;
}

} // namespace sc::ext
