#include "TvRemote.h"

#include "Activity.h"
#include "App.h"
#include "Cast.h"
#include "Platform.h"
#include "core/Profiles.h"

#include <QCryptographicHash>
#include <QFile>
#include <QFutureWatcher>
#include <QGuiApplication>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QtConcurrent/QtConcurrentRun>

#include <algorithm>
#include <utility>

namespace sc {

namespace {

QString storePath() { return profiles::ownDir(QStringLiteral("default")) + QStringLiteral("/tv-remote.json"); }

QString digest(const QByteArray &certificate) {
    return QString::fromLatin1(QCryptographicHash::hash(certificate, QCryptographicHash::Sha256).toHex());
}

// Android's key codes; 0 for a name there is none for.
int codeOf(const QString &key) {
    static const QHash<QString, int> codes{{"home", 3},     {"back", 4},      {"up", 19},          {"down", 20},
                                           {"left", 21},    {"right", 22},    {"ok", 23},          {"volumeUp", 24},
                                           {"volumeDown", 25}, {"power", 26}, {"play", 85},        {"mute", 164}};
    return codes.value(key);
}

} // namespace

bool TvRemote::offered() {
    static const bool yes = !platform::isTv() && DeviceKey::possible();
    return yes;
}

TvRemote *TvRemote::instance() {
    static auto *one = new TvRemote(App::instance());
    return one;
}

TvRemote::TvRemote(QObject *parent) : QObject(parent) {
    connect(&m_remote, &atv::Remote::stateChanged, this, &TvRemote::remoteChanged);
    connect(&m_remote, &atv::Remote::powerChanged, this, &TvRemote::powerChanged);
    connect(&m_remote, &atv::Remote::volumeChanged, this, &TvRemote::volumeChanged);
    connect(&m_remote, &atv::Remote::fieldChanged, this, &TvRemote::fieldChanged);
    connect(&m_remote, &atv::Remote::keyboardChanged, this, &TvRemote::keyboardChanged);
    connect(&m_remote, &atv::Remote::appChanged, this, [this] {
        auto *tv = known(m_tv.certificate);
        if (!tv || !m_remote.app().startsWith(QLatin1String("com.mediumdev.scancore")) || tv->package == m_remote.app())
            return;
        tv->package = m_tv.package = m_remote.app();
        save();
        emit scancoreChanged();
    });
    // The certificate says which TV this is, not its address: paired before,
    // it needs no code at another one either.
    m_remote.known = [this](const QByteArray &certificate) {
        const auto *tv = known(digest(certificate));
        if (!tv)
            return false;
        m_tv.certificate = tv->certificate;
        if (m_tv.service.isEmpty())
            m_tv.service = tv->service;
        if (m_tv.package != tv->package) {
            m_tv.package = tv->package;
            emit scancoreChanged();
        }
        return true;
    };
    m_leave.setSingleShot(true);
    m_leave.setInterval(20000);
    connect(&m_leave, &QTimer::timeout, this, [this] {
        m_remote.stop();
        m_away = false;
        m_tv = {};
        setState({});
    });
    // Gone for a while: perhaps it has another address now.
    m_look.setInterval(30000);
    connect(&m_look, &QTimer::timeout, this, [] { Cast::instance()->search(); });
    connect(Cast::instance(), &Cast::devicesChanged, this, [this] {
        look();
        emit othersChanged();
    });
    connect(qGuiApp, &QGuiApplication::applicationStateChanged, this, [this](Qt::ApplicationState state) {
        if (state == Qt::ApplicationActive) {
            if (std::exchange(m_away, false))
                begin();
            else
                m_remote.wake();
        } else if (App::instance()->mobile() && (state == Qt::ApplicationSuspended || state == Qt::ApplicationHidden) &&
                   m_remote.state() != atv::Remote::Off) {
            // Off the screen, a phone's connections die without a word.
            m_away = m_open;
            m_remote.stop();
        }
    });
}

void TvRemote::load() {
    if (std::exchange(m_loaded, true))
        return;
    QFile file(storePath());
    if (!file.open(QIODevice::ReadOnly))
        return;
    const auto all = QJsonDocument::fromJson(file.readAll()).object();
    const auto bytes = [&](const char *name) { return QByteArray::fromBase64(all.value(QLatin1String(name)).toString().toLatin1()); };
    m_key = {bytes("key"), bytes("certificate")};
    // (Without the key they were paired with, they are strangers.)
    if (!m_key.valid() || !RsaNumbers::of(m_key.certificate).valid()) {
        m_key = {};
        return;
    }
    for (const auto &value : all.value(QLatin1String("tvs")).toArray()) {
        const auto one = value.toObject();
        Tv tv;
        tv.name = one.value(QLatin1String("name")).toString();
        tv.address = one.value(QLatin1String("address")).toString();
        tv.port = one.value(QLatin1String("port")).toInt(atv::kRemotePort);
        tv.certificate = one.value(QLatin1String("certificate")).toString();
        tv.service = one.value(QLatin1String("service")).toString();
        tv.package = one.value(QLatin1String("package")).toString();
        if (!tv.certificate.isEmpty() && !tv.address.isEmpty())
            m_tvs.append(tv);
    }
}

void TvRemote::save() {
    QJsonArray tvs;
    for (const auto &tv : m_tvs)
        tvs.append(QJsonObject{{"name", tv.name}, {"address", tv.address}, {"port", tv.port}, {"certificate", tv.certificate},
                               {"service", tv.service}, {"package", tv.package}});
    QSaveFile file(storePath());
    if (!file.open(QIODevice::WriteOnly))
        return;
    file.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    file.write(QJsonDocument(QJsonObject{{"key", QString::fromLatin1(m_key.key.toBase64())},
                                         {"certificate", QString::fromLatin1(m_key.certificate.toBase64())},
                                         {"tvs", tvs}})
                   .toJson());
    file.commit();
}

TvRemote::Tv *TvRemote::known(const QString &certificate) {
    const auto it = std::find_if(m_tvs.begin(), m_tvs.end(), [&](const Tv &tv) { return tv.certificate == certificate; });
    return certificate.isEmpty() || it == m_tvs.end() ? nullptr : &*it;
}

QVariantList TvRemote::others() const {
    if (!offered())
        return {};
    const_cast<TvRemote *>(this)->load();
    const auto there = Cast::instance()->devices();
    QVariantList out;
    for (const auto &tv : m_tvs)
        if (std::none_of(there.begin(), there.end(), [&](const QVariant &d) {
                const auto device = d.toMap();
                return device.value(QStringLiteral("address")).toString() == tv.address ||
                       (!tv.service.isEmpty() && device.value(QStringLiteral("service")).toString() == tv.service);
            }))
            out.append(QVariantMap{{"id", QStringLiteral("remote:") + tv.address}, {"name", tv.name}, {"kind", "remote"},
                                   {"address", tv.address}, {"remote", tv.port}, {"service", tv.service}});
    return out;
}

void TvRemote::use(const QVariantMap &device) {
    if (!offered())
        return;
    load();
    m_leave.stop();
    m_open = true;
    const auto address = device.value(QStringLiteral("address")).toString();
    const bool same = address == m_tv.address && !m_state.isEmpty() && m_state != QLatin1String("failed");
    if (same)
        return m_remote.wake();
    stopPairing();
    m_remote.stop();
    m_tv = {};
    m_tv.name = device.value(QStringLiteral("name")).toString();
    m_tv.address = address;
    m_tv.port = device.value(QStringLiteral("remote")).toInt();
    m_tv.service = device.value(QStringLiteral("service")).toString();
    m_state.clear();
    emit scancoreChanged();
    begin();
}

// As far as its address tells: the certificate decides.
bool TvRemote::pairedHere() const {
    return std::any_of(m_tvs.begin(), m_tvs.end(), [this](const Tv &tv) {
        return tv.address == m_tv.address || (!tv.service.isEmpty() && tv.service == m_tv.service);
    });
}

void TvRemote::begin() {
    if (m_tv.address.isEmpty())
        return;
    m_expired = false;
    setState(pairedHere() ? QStringLiteral("connecting") : QStringLiteral("asking"));
    if (m_key.valid()) {
        m_remote.setKey(m_key);
        // (Nothing paired yet: straight to the code.)
        return m_tvs.isEmpty() ? pair() : m_remote.start(m_tv.address, quint16(m_tv.port));
    }
    if (std::exchange(m_making, true))
        return;
    auto *watcher = new QFutureWatcher<DeviceKey>(this);
    connect(watcher, &QFutureWatcher<DeviceKey>::finished, this, [this, watcher] {
        watcher->deleteLater();
        m_making = false;
        m_key = watcher->result();
        if (!m_key.valid()) {
            qWarning("TV remote: no key could be made");
            return setState(QStringLiteral("failed"));
        }
        save();
        if (m_open)
            begin();
    });
    watcher->setFuture(QtConcurrent::run([] { return DeviceKey::make(DeviceKey::randomName()); }));
}

void TvRemote::pair() {
    stopPairing();
    m_remote.stop();
    m_expired = false;
    setState(QStringLiteral("asking"));
    m_pairing = new atv::Pairing(m_key, QStringLiteral("SCANCORE (%1)").arg(Activity::deviceName()), this);
    connect(m_pairing, &atv::Pairing::codeShown, this, [this] { setState(QStringLiteral("code")); });
    connect(m_pairing, &atv::Pairing::failed, this, [this](bool) {
        m_expired = m_state == QLatin1String("code");
        stopPairing();
        setState(QStringLiteral("failed"));
    });
    connect(m_pairing, &atv::Pairing::paired, this, [this](const QByteArray &certificate) {
        stopPairing();
        m_tv.certificate = digest(certificate);
        if (auto *tv = known(m_tv.certificate))
            *tv = m_tv;
        else
            m_tvs.append(m_tv);
        save();
        emit othersChanged();
        m_remote.start(m_tv.address, quint16(m_tv.port));
    });
    // (The port beside the remote's.)
    m_pairing->start(m_tv.address, quint16(m_tv.port + 1));
}

void TvRemote::stopPairing() {
    if (auto *pairing = std::exchange(m_pairing, nullptr)) {
        pairing->disconnect(this);
        pairing->deleteLater();
    }
}

void TvRemote::leave() {
    m_open = false;
    m_away = false;
    if (m_pairing || m_remote.state() == atv::Remote::Off) {
        // The TV takes its code off the screen.
        stopPairing();
        m_remote.stop();
        m_tv = {};
        return setState({});
    }
    m_leave.start();
}

void TvRemote::again() {
    if (m_state == QLatin1String("failed"))
        begin();
    else
        m_remote.wake();
}

void TvRemote::enterCode(const QString &code) {
    if (!m_pairing || !m_pairing->waitsForCode())
        return;
    if (m_pairing->enter(code))
        setState(QStringLiteral("checking"));
    else
        emit wrongCode();
}

void TvRemote::forget() {
    const auto gone = m_tv;
    m_remote.stop();
    stopPairing();
    m_tvs.removeIf([&](const Tv &tv) { return gone.certificate.isEmpty() ? tv.address == gone.address : tv.certificate == gone.certificate; });
    m_tv = {};
    save();
    setState({});
    emit othersChanged();
}

void TvRemote::press(const QString &key) {
    if (const int code = codeOf(key))
        m_remote.key(code);
}
void TvRemote::hold(const QString &key) {
    if (const int code = codeOf(key))
        m_remote.key(code, atv::Press::Down);
}
void TvRemote::release(const QString &key) {
    if (const int code = codeOf(key))
        m_remote.key(code, atv::Press::Up);
}

void TvRemote::open(const QString &link) { m_remote.open(link); }

void TvRemote::setState(const QString &state) {
    m_state = state;
    if (state == QLatin1String("lost")) {
        if (!m_look.isActive())
            m_look.start();
    } else {
        m_look.stop();
    }
    emit stateChanged();
}

void TvRemote::remoteChanged() {
    switch (m_remote.state()) {
    case atv::Remote::Off: break;
    case atv::Remote::Connecting: setState(pairedHere() ? QStringLiteral("connecting") : QStringLiteral("asking")); break;
    case atv::Remote::Lost: setState(QStringLiteral("lost")); break;
    case atv::Remote::Refused: pair(); break;
    case atv::Remote::Ready:
        if (auto *tv = known(m_tv.certificate); tv && (tv->address != m_tv.address || tv->name != m_tv.name || tv->port != m_tv.port ||
                                                       (tv->service != m_tv.service && !m_tv.service.isEmpty()))) {
            *tv = m_tv;
            save();
            emit othersChanged();
        }
        setState(QStringLiteral("ready"));
        break;
    }
}

void TvRemote::look() {
    if (m_state != QLatin1String("lost"))
        return;
    const auto address = Cast::instance()->remoteAddress(m_tv.service);
    if (address.isEmpty() || address == m_tv.address)
        return;
    m_tv.address = address;
    m_remote.start(address, quint16(m_tv.port));
}

} // namespace sc
