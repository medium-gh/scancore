#include "DesktopNotices.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDebug>
#include <QDir>
#include <QElapsedTimer>
#include <QFileInfo>
#include <QGuiApplication>
#include <QHash>
#include <QIcon>
#include <QPixmap>
#include <QSettings>
#include <QStandardPaths>
#include <QUrl>

#ifdef Q_OS_WIN
#ifndef NOMINMAX
#define NOMINMAX // std::max, not windows.h's macro
#endif
#include <windows.h>
#include <winrt/Windows.Data.Xml.Dom.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.UI.Notifications.h>
#endif

#ifdef SCANCORE_HAVE_DBUS
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#endif

namespace sc::desktopnotices {

namespace {

std::function<void(const QString &)> g_tapped;

// A library check can find thirty series with something new: the first pops
// up, the others only join the system's list.
bool quietly(const platform::Notice &) {
    static QElapsedTimer last;
    const bool soon = last.isValid() && last.elapsed() < 20000;
    if (!soon)
        last.start();
    return soon;
}

} // namespace

#if defined(Q_OS_WIN)

namespace {

using namespace winrt::Windows::UI::Notifications;
using winrt::Windows::Data::Xml::Dom::XmlDocument;
using winrt::Windows::Foundation::IInspectable;

constexpr auto kId = L"MediumDev.SCANCORE";
constexpr auto kIdKey = "HKEY_CURRENT_USER\\Software\\Classes\\AppUserModelId\\MediumDev.SCANCORE";
constexpr auto kGroup = L"scancore";

// Kept while they can still be tapped: a toast let go of is not heard.
QHash<QString, ToastNotification> g_toasts;

winrt::hstring wide(const QString &s) { return winrt::hstring(s.toStdWString()); }

// What Windows calls the sender and shows as its picture. (Not the process's
// own id: the taskbar would no longer put its window under a pinned shortcut.)
void introduce() {
    static const bool done = [] {
        const auto icon = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation) + QStringLiteral("/notice-icon.png");
        QDir().mkpath(QFileInfo(icon).absolutePath());
        if (!QFileInfo::exists(icon))
            QGuiApplication::windowIcon().pixmap(QSize(96, 96), 1.0).save(icon, "PNG");
        QSettings id(QString::fromLatin1(kIdKey), QSettings::NativeFormat);
        id.setValue(QStringLiteral("DisplayName"), QStringLiteral("SCANCORE"));
        id.setValue(QStringLiteral("IconUri"), QDir::toNativeSeparators(icon));
        return true;
    }();
    Q_UNUSED(done)
}

// Whether scancore:// links open this very copy (the installer sets that
// up): a tap then works once SCANCORE has quit, too.
bool linksComeHere() {
    static const bool here = [] {
        const QSettings open(QStringLiteral("HKEY_CLASSES_ROOT\\scancore\\shell\\open\\command"), QSettings::NativeFormat);
        return open.value(QStringLiteral(".")).toString().contains(QDir::toNativeSeparators(QCoreApplication::applicationFilePath()), Qt::CaseInsensitive);
    }();
    return here;
}

// As XML takes it: nothing below a space but a line's end.
QString plain(QString s) {
    s.removeIf([](QChar c) { return c.unicode() < 0x20 && c != QLatin1Char('\n'); });
    return s.toHtmlEscaped();
}

QString toastXml(const platform::Notice &notice) {
    const auto kind = linksComeHere() ? QStringLiteral("protocol") : QStringLiteral("foreground");
    // (A link of its own: an empty one cannot be launched.)
    const auto link = notice.link.isEmpty() ? QStringLiteral("scancore://open") : notice.link;
    auto xml = QStringLiteral("<toast activationType=\"%1\" launch=\"%2\"><visual><binding template=\"ToastGeneric\"><text hint-maxLines=\"1\">%3</text><text>%4</text>")
                   .arg(kind, plain(link), plain(notice.title), plain(notice.body));
    if (!notice.picture.isEmpty())
        xml += QStringLiteral("<image placement=\"appLogoOverride\" src=\"%1\"/>").arg(plain(QUrl::fromLocalFile(notice.picture).toString(QUrl::FullyEncoded)));
    xml += QStringLiteral("</binding></visual>");
    if (!notice.buttons.isEmpty()) {
        xml += QStringLiteral("<actions>");
        for (const auto &[label, act] : notice.buttons)
            xml += QStringLiteral("<action content=\"%1\" activationType=\"%2\" arguments=\"%3\"/>").arg(plain(label), kind, plain(act));
        xml += QStringLiteral("</actions>");
    }
    return xml + QStringLiteral("</toast>");
}

} // namespace

void start(std::function<void(const QString &)> tapped) { g_tapped = std::move(tapped); }

bool show(const platform::Notice &notice) {
    if (!g_tapped)
        return false;
    try {
        introduce();
        const auto notifier = ToastNotificationManager::CreateToastNotifier(kId);
        XmlDocument document;
        document.LoadXml(wide(toastXml(notice)));
        ToastNotification toast(document);
        const auto tag = QString::fromLatin1(QCryptographicHash::hash(notice.tag.toUtf8(), QCryptographicHash::Md5).toHex().left(16));
        toast.Tag(wide(tag));
        toast.Group(kGroup);
        toast.SuppressPopup(quietly(notice));
        toast.Activated([tag](const ToastNotification &, const IInspectable &args) {
            const auto tapped = args.try_as<ToastActivatedEventArgs>();
            const auto link = tapped ? QString::fromStdWString(std::wstring(tapped.Arguments())) : QString();
            QMetaObject::invokeMethod(QCoreApplication::instance(), [tag, link] {
                g_toasts.remove(tag);
                g_tapped(link == QLatin1String("scancore://open") ? QString() : link);
            });
        });
        toast.Failed([](const ToastNotification &, const ToastFailedEventArgs &args) {
            qWarning("A notification did not show: 0x%08x", unsigned(args.ErrorCode()));
        });
        notifier.Show(toast);
        if (g_toasts.size() > 60)
            g_toasts.clear();
        g_toasts.insert(tag, toast);
        return true;
    } catch (const winrt::hresult_error &e) {
        qWarning().noquote() << "Windows' notifications:" << QString::fromStdWString(std::wstring(e.message()));
        return false;
    }
}

#elif defined(SCANCORE_HAVE_DBUS)

namespace {

const QString kService = QStringLiteral("org.freedesktop.Notifications");
const QString kPath = QStringLiteral("/org/freedesktop/Notifications");

class Bus final : public QObject {
    Q_OBJECT

public:
    explicit Bus(QObject *parent) : QObject(parent) {
        auto bus = QDBusConnection::sessionBus();
        if (!bus.isConnected())
            return;
        // What the desktop's own can do; it is started if it was not.
        auto *asked = new QDBusPendingCallWatcher(bus.asyncCall(QDBusMessage::createMethodCall(kService, kPath, kService, QStringLiteral("GetCapabilities"))), this);
        connect(asked, &QDBusPendingCallWatcher::finished, this, [this, asked] {
            const QDBusPendingReply<QStringList> reply = *asked;
            asked->deleteLater();
            if (reply.isError())
                return;
            const auto can = reply.value();
            m_actions = can.contains(QLatin1String("actions"));
            m_markup = can.contains(QLatin1String("body-markup"));
            m_ready = true;
        });
        bus.connect(kService, kPath, kService, QStringLiteral("ActionInvoked"), this, SLOT(invoked(uint, QString)));
        bus.connect(kService, kPath, kService, QStringLiteral("NotificationClosed"), this, SLOT(closed(uint, uint)));
        bus.connect(kService, kPath, kService, QStringLiteral("ActivationToken"), this, SLOT(token(uint, QString)));
    }

    bool show(const platform::Notice &notice) {
        if (!m_ready)
            return false;
        // What a tap on each does: "default" is the notification itself.
        QHash<QString, QString> links{{QStringLiteral("default"), notice.link}};
        QStringList actions;
        if (m_actions) {
            actions << QStringLiteral("default") << QCoreApplication::translate("Notifications", "Open");
            for (int i = 0; i < notice.buttons.size(); ++i) {
                const auto name = QString::number(i);
                actions << name << notice.buttons[i].first;
                links.insert(name, notice.buttons[i].second);
            }
        }
        QVariantMap hints{{QStringLiteral("desktop-entry"), QStringLiteral("com.mediumdev.scancore")}};
        if (!notice.picture.isEmpty())
            hints.insert(QStringLiteral("image-path"), QUrl::fromLocalFile(notice.picture).toString(QUrl::FullyEncoded));
        if (quietly(notice))
            hints.insert(QStringLiteral("urgency"), QVariant::fromValue<uchar>(0));
        auto call = QDBusMessage::createMethodCall(kService, kPath, kService, QStringLiteral("Notify"));
        call << QStringLiteral("SCANCORE") << m_byTag.value(notice.tag) << QStringLiteral("com.mediumdev.scancore") << notice.title
             << (m_markup ? notice.body.toHtmlEscaped() : notice.body) << actions << hints << -1;
        auto *sent = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(call), this);
        connect(sent, &QDBusPendingCallWatcher::finished, this, [this, sent, links, tag = notice.tag] {
            const QDBusPendingReply<uint> reply = *sent;
            sent->deleteLater();
            if (reply.isError()) {
                qWarning().noquote() << "The desktop's notifications:" << reply.error().message();
                return;
            }
            m_links.insert(reply.value(), links);
            m_byTag.insert(tag, reply.value());
        });
        return true;
    }

private slots:
    void invoked(uint id, const QString &action) {
        const auto links = m_links.constFind(id);
        if (links == m_links.cend() || !g_tapped)
            return;
        const auto link = links->value(action);
        m_links.erase(links);
        g_tapped(link);
    }
    void closed(uint id, uint) {
        m_links.remove(id);
        m_byTag.removeIf([id](const std::pair<const QString &, uint &> &known) { return known.second == id; });
    }
    // Wayland: what lets the window come to the front (told before the tap).
    void token(uint id, const QString &token) {
        if (m_links.contains(id))
            qputenv("XDG_ACTIVATION_TOKEN", token.toUtf8());
    }

private:
    bool m_ready = false, m_actions = false, m_markup = false;
    QHash<uint, QHash<QString, QString>> m_links;
    QHash<QString, uint> m_byTag;
};

Bus *g_bus = nullptr;

} // namespace

void start(std::function<void(const QString &)> tapped) {
    g_tapped = std::move(tapped);
    if (!g_bus)
        g_bus = new Bus(QCoreApplication::instance());
}

bool show(const platform::Notice &notice) { return g_bus && g_bus->show(notice); }

#else

void start(std::function<void(const QString &)> tapped) { g_tapped = std::move(tapped); }
bool show(const platform::Notice &) { return false; }

#endif

} // namespace sc::desktopnotices

#ifdef SCANCORE_HAVE_DBUS
#include "DesktopNotices.moc"
#endif
