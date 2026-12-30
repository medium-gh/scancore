#include "Debrid.h"
#include "core/Http.h"
#include "core/Profiles.h"

#include <QFile>
#include <QElapsedTimer>
#include <QJsonArray>
#include <QCoreApplication>
#include <QRegularExpression>
#include <QSaveFile>
#include <QThread>

namespace sc::debrid {
namespace {
QString normalized(QString id) {
    static const QRegularExpression hex(QStringLiteral("\\A[0-9a-fA-F]{40}\\z"));
    if (hex.match(id).hasMatch())
        return id.toLower();
    // v1 magnet links may encode the same 20 bytes in base32.
    static const QRegularExpression base32(QStringLiteral("\\A[A-Za-z2-7]{32}\\z"));
    if (!base32.match(id).hasMatch())
        return {};
    QByteArray bytes;
    unsigned bits = 0, count = 0;
    for (const auto c : id.toUpper()) {
        const auto n = QByteArrayView("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567").indexOf(c.toLatin1());
        bits = (bits << 5) | unsigned(n);
        count += 5;
        if (count >= 8) {
            count -= 8;
            bytes.append(char((bits >> count) & 255));
        }
    }
    return QString::fromLatin1(bytes.toHex());
}

// Outside prefs, exports, the SQLite recovery copies and account sync.
QString keyPath() {
    const auto dir = profiles::ownDir();
    return dir.isEmpty() || profiles::maturity() != profiles::All ? QString() : dir + QStringLiteral("/torbox.key");
}

QByteArray storedKey() {
    QFile file(keyPath());
    if (file.fileName().isEmpty() || !file.open(QIODevice::ReadOnly))
        return {};
    return file.read(257);
}

bool valid(const QByteArray &key) {
    static const QRegularExpression format(QStringLiteral("\\A[A-Za-z0-9._~-]{1,256}\\z"));
    return format.match(QString::fromLatin1(key)).hasMatch();
}

Error failed() { return Error(QCoreApplication::translate("Debrid", "TorBox request failed.")); }

QJsonValue api(const QByteArray &key, const QString &path, const QByteArray &body = {}) {
    if (CancelScope::cancelled())
        throw Error(QStringLiteral("Cancelled"), 499);
    const bool pairing = path.startsWith(QLatin1String("user/auth/device/"));
    if (!pairing && !valid(key))
        throw Error(QCoreApplication::translate("Debrid", "Check your TorBox API key."), 401);
    Request req;
    req.url = QUrl(QStringLiteral("https://api.torbox.app/v1/api/") + path);
    req.ownCookies = true;
    req.maxBytes = 4 * 1024 * 1024;
    // Only the link request takes the token in its query. Never give this
    // endpoint to the player, follow redirects or expose transport errors.
    if (path.startsWith(QLatin1String("torrents/requestdl?"))) {
        QUrlQuery query(req.url);
        query.addQueryItem(QStringLiteral("token"), QString::fromLatin1(key));
        req.url.setQuery(query);
    } else if (!pairing) {
        req.headers.append(qMakePair(QByteArray("Authorization"), "Bearer " + key));
    }
    if (!body.isEmpty()) {
        req.method = "POST";
        req.headers.append(qMakePair(QByteArray("Content-Type"), QByteArray(pairing ? "application/json" : "multipart/form-data; boundary=scancore-form")));
        req.body = body;
    }
    req.guard = [url = req.url](const QUrl &next) { return next == url ? QString() : QStringLiteral("Redirect refused"); };
    Response response;
    try {
        response = Http::send(req);
    } catch (const std::exception &) {
        if (CancelScope::cancelled())
            throw Error(QStringLiteral("Cancelled"), 499);
        throw failed();
    }
    const auto json = QJsonDocument::fromJson(response.body).object();
    if (pairing && response.status == 400 && json.value("error").toString() == QLatin1String("DEVICE_CODE_NOT_USED"))
        return QJsonValue(QJsonValue::Undefined);
    if (response.status == 401 || response.status == 403 || json.value("error").toString() == QLatin1String("BAD_TOKEN"))
        throw Error(QCoreApplication::translate("Debrid", "Check your TorBox API key."), response.status);
    if (response.status == 429)
        throw Error(QCoreApplication::translate("Debrid", "Try again later."), 429);
    if (!response.ok() || !json.value("success").toBool())
        throw failed();
    return json.value("data");
}

QJsonObject videoFile(const QJsonArray &files, int index, const QString &filename) {
    static const QRegularExpression video(QStringLiteral("\\.(mkv|mp4|m4v|webm|avi|mov|mpg|mpeg|ts|m2ts|flv|ogv|wmv)\\z"),
                                          QRegularExpression::CaseInsensitiveOption);
    QJsonObject best;
    for (const auto &entry : files) {
        const auto file = entry.toObject();
        const auto name = file.value("name").toString().section(QLatin1Char('/'), -1);
        if (!video.match(name).hasMatch() || file.value("id").toInt(-1) < 0)
            continue;
        if (index >= 0) {
            if (file.value("id").toInt() == index)
                return file;
        } else if (!filename.isEmpty() && name == filename) {
            return file;
        } else if (best.isEmpty() || file.value("size").toDouble() > best.value("size").toDouble()) {
            best = file;
        }
    }
    if (best.isEmpty())
        throw Error(QCoreApplication::translate("Debrid", "No matching video file."));
    return best;
}
} // namespace

QString hashOf(const QJsonObject &stream) {
    const auto hash = stream.value("infoHash").toString();
    if (!hash.isEmpty())
        return normalized(hash);
    const auto raw = stream.value("url").toString();
    if (raw.size() > 16384 || !raw.startsWith(QLatin1String("magnet:?"), Qt::CaseInsensitive))
        return {};
    const auto topics = QUrlQuery(QUrl(raw)).allQueryItemValues(QStringLiteral("xt"), QUrl::FullyDecoded);
    for (const auto &topic : topics)
        if (topic.startsWith(QLatin1String("urn:btih:"), Qt::CaseInsensitive))
            return normalized(topic.mid(9));
    return {};
}

QString magnet(const QString &hash) {
    const auto id = normalized(hash);
    return id.isEmpty() ? QString() : QStringLiteral("magnet:?xt=urn:btih:") + id;
}

bool connected() { return valid(storedKey()); }

bool disconnect() {
    const auto path = keyPath();
    return !path.isEmpty() && (!QFile::exists(path) || QFile::remove(path));
}

void connectAccount(const QString &input) {
    const auto path = keyPath();
    const auto key = input.trimmed().toUtf8();
    if (path.isEmpty() || !api(key, QStringLiteral("user/me")).isObject() || CancelScope::cancelled())
        throw failed();
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly) || !file.setPermissions(QFile::ReadOwner | QFile::WriteOwner)
        || file.write(key) != key.size() || !file.commit())
        throw Error(QCoreApplication::translate("Debrid", "Could not save the API key."));
}

void pairAccount(const std::function<void(const QVariantMap &)> &show) {
    const auto path = keyPath();
    if (path.isEmpty())
        throw failed();
    QElapsedTimer timer;
    timer.start();
    const auto start = api({}, QStringLiteral("user/auth/device/start?app=SCANCORE")).toObject();
    const auto secret = start.value("device_code").toString();
    const auto code = start.value("code").toString();
    const auto interval = start.value("interval").toInt();
    const auto expires = qMin(600, start.value("expires_in").toInt());
    static const QRegularExpression digits(QStringLiteral("\\A[0-9]{6}\\z"));
    if (secret.isEmpty() || !digits.match(code).hasMatch() || interval < 1 || interval >= expires)
        throw failed();

    // Only the public digits go to the browser. The device credential stays
    // here, separate from the challenge displayed by QML.
    const auto url = QStringLiteral("https://torbox.app/oauth/device?app=SCANCORE&code=") + code;
    show({{"code", code}, {"url", url}, {"seconds", expires}});
    const auto body = QJsonDocument(QJsonObject{{"device_code", secret}}).toJson(QJsonDocument::Compact);
    while (timer.elapsed() < expires * 1000) {
        const auto next = timer.elapsed() + interval * 1000;
        while (timer.elapsed() < next && timer.elapsed() < expires * 1000) {
            if (CancelScope::cancelled())
                throw Error(QStringLiteral("Cancelled"), 499);
            QThread::msleep(100);
        }
        if (timer.elapsed() >= expires * 1000 || path != keyPath())
            break;
        const auto data = api({}, QStringLiteral("user/auth/device/token"), body);
        if (data.isUndefined())
            continue;
        const auto key = data.toObject().value("access_token").toString();
        if (key.isEmpty() || path != keyPath())
            throw failed();
        connectAccount(key);
        return;
    }
    throw Error(QCoreApplication::translate("TvSignIn", "That code ran out"), 410);
}

QVariantMap resolve(const QVariantMap &source) {
    const auto key = storedKey();
    const auto link = magnet(source.value("hash").toString());
    if (link.isEmpty() || key.isEmpty())
        throw failed();
    // This is called only for a manual pick. Never enable seeding, and never
    // delete a transfer that may already belong to the user's account.
    QByteArray body;
    const auto field = [&](const QByteArray &name, const QByteArray &value) {
        body += "--scancore-form\r\nContent-Disposition: form-data; name=\"" + name + "\"\r\n\r\n" + value + "\r\n";
    };
    field("magnet", link.toLatin1());
    field("seed", "3");
    field("details", "true");
    body += "--scancore-form--\r\n";
    const auto added = api(key, QStringLiteral("torrents/createtorrent"), body).toObject();
    const auto id = added.value("torrent_id").toInteger(-1);
    if (id <= 0)
        throw failed();
    auto item = added.value("details").toObject();
    for (int attempt = 0; item.value("files").toArray().isEmpty(); ++attempt) {
        if (attempt >= 6)
            throw Error(QCoreApplication::translate("Debrid", "Still downloading in TorBox. Try again later."));
        for (int i = 0; attempt && i < 40; ++i) {
            if (CancelScope::cancelled()) throw Error(QStringLiteral("Cancelled"), 499);
            QThread::msleep(100);
        }
        if (key != storedKey())
            throw failed();
        item = api(key, QStringLiteral("torrents/myitem?id=%1&bypass_cache=true").arg(id)).toObject();
    }
    if (key != storedKey() || (!item.value("hash").toString().isEmpty() && magnet(item.value("hash").toString()) != link))
        throw failed();
    const auto file = videoFile(item.value("files").toArray(), source.value("fileIdx", -1).toInt(), source.value("filename").toString());
    if (key != storedKey())
        throw failed();
    const auto address = api(key, QStringLiteral("torrents/requestdl?torrent_id=%1&file_id=%2&redirect=false")
                                     .arg(id).arg(file.value("id").toInt())).toString();
    const QUrl url(address, QUrl::StrictMode);
    if (!url.isValid() || url.scheme() != QLatin1String("https") || url.host().isEmpty() || !url.userInfo().isEmpty()
        || url.host() == QLatin1String("api.torbox.app") || QUrl::fromPercentEncoding(address.toUtf8()).contains(QString::fromLatin1(key)) || key != storedKey())
        throw failed();
    return {{"url", address}, {"filename", file.value("name").toString().section(QLatin1Char('/'), -1)},
            {"size", file.value("size").toDouble()}, {"initialized", true}};
}
} // namespace sc::debrid
