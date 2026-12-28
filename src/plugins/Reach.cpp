#include "Reach.h"

#include "core/Cookies.h"
#include "core/Http.h"
#include "core/OldText.h"

#include <QHostAddress>
#include <QHostInfo>
#include <QRegularExpression>
#include <QStringDecoder>

namespace sc::plugins {

static bool loopbackAllowed() {
    static const bool allowed = qEnvironmentVariableIsSet("SCANCORE_PLUGIN_TEST_LOOPBACK");
    return allowed;
}

QString refusal(const QUrl &url) {
    if (url.scheme() != QLatin1String("https") && url.scheme() != QLatin1String("http"))
        return QStringLiteral("Plugins can only open web links.");
    const auto host = url.host().toLower();
    // The session there is the user's account.
    if (CookieJar::isProtected(url))
        return QStringLiteral("Plugins cannot reach SCANCORE's own site or your sync server.");
    if (host.endsWith(QLatin1String(".test")) || loopbackAllowed())
        return {};
    static const QRegularExpression privateHost(
        QStringLiteral(R"(^(localhost|.*\.local|127\.\d+\.\d+\.\d+|10\.\d+\.\d+\.\d+|192\.168\.\d+\.\d+|169\.254\.\d+\.\d+|)"
                       R"(172\.(1[6-9]|2\d|3[01])\.\d+\.\d+|0\.0\.0\.0|\[?::1\]?|\[?f[cd][0-9a-f:]*\]?)$)"));
    if (privateHost.match(host).hasMatch())
        return QStringLiteral("Plugins cannot reach this device or its network.");
    return {};
}

QString reachRefusal(const QUrl &url) {
    if (const auto refused = refusal(url); !refused.isEmpty())
        return refused;
    const auto host = url.host().toLower();
    if (host.endsWith(QLatin1String(".test")) || loopbackAllowed())
        return {};
    QList<QHostAddress> addresses;
    if (QHostAddress literal(host); !literal.isNull())
        addresses.append(literal);
    else
        addresses = QHostInfo::fromName(host).addresses();
    for (const auto &address : std::as_const(addresses))
        if (Http::isLocalAddress(address))
            return QStringLiteral("Plugins cannot reach this device or its network.");
    return {};
}

QString charsetOf(const QByteArray &contentType) {
    const auto at = contentType.toLower().indexOf("charset=");
    if (at < 0)
        return {};
    auto value = contentType.mid(at + 8);
    const auto end = value.indexOf(';');
    if (end >= 0)
        value.truncate(end);
    return QString::fromLatin1(value.trimmed().replace('"', ""));
}

QString decodeText(const QByteArray &bytes, const QString &label) {
    if (label.isEmpty() || label.compare(QLatin1String("utf-8"), Qt::CaseInsensitive) == 0 ||
        label.compare(QLatin1String("utf8"), Qt::CaseInsensitive) == 0)
        return QString::fromUtf8(bytes);
    QStringDecoder decoder(label.toLatin1().constData());
    if (!decoder.isValid()) {
        const int page = codepageOf(label);
        return page ? fromCodepage(bytes, page) : QString::fromUtf8(bytes);
    }
    return decoder.decode(bytes);
}

} // namespace sc::plugins
