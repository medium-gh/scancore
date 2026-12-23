#include "HomeWidget.h"

#include "App.h"
#include "Library.h"
#include "Lock.h"
#include "Platform.h"
#include "core/Database.h"
#include "core/ImageCache.h"
#include "core/Profiles.h"
#include "core/Task.h"
#include "sources/comics/Registry.h"

#include <QCoreApplication>
#include <QDir>
#include <QGuiApplication>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QStandardPaths>

#ifdef Q_OS_ANDROID
#include <QJniObject>
#endif

namespace sc {

namespace {

constexpr int kRows = 3;
constexpr int kTvRows = 10;

// Not where anyone passing the TV sees it: with a PIN on the app or on this
// profile the row stays empty.
bool tvRowWanted() {
    return App::instance()->settings().value(QStringLiteral("tvHomeRow"), true).toBool() && !Lock::instance()->enabled() &&
           !profiles::locked(profiles::active());
}

// One show or film as TvRow.java takes it; empty when there is nothing to
// watch of it (caught up).
QJsonObject tvRow(const QVariantMap &entry) {
    const auto extra = entry.value(QStringLiteral("extra")).toMap();
    const bool film = extra.value(QStringLiteral("mediaKind")).toString() == QLatin1String("movie");
    const double number = entry.value(QStringLiteral("unitNumber")).toString().toDouble();
    const bool next = entry.value(QStringLiteral("completed")).toBool();
    if (next && (film || entry.value(QStringLiteral("knownUnits")).toInt() <= number))
        return {};
    const auto position = entry.value(QStringLiteral("position")).toMap();
    const bool timed = !next && position.value(QStringLiteral("type")).toString() == QLatin1String("video");
    const auto ms = [&](const char *key) { return timed ? qint64(position.value(QLatin1String(key)).toDouble() * 1000) : 0; };
    return {{"id", entry.value(QStringLiteral("id")).toString()},
            {"title", entry.value(QStringLiteral("title")).toString()},
            {"episode", next ? QString() : entry.value(QStringLiteral("unitTitle")).toString()},
            {"number", number > 0 ? QString::number(next ? number + 1 : number) : QString()},
            {"cover", entry.value(QStringLiteral("cover")).toString()},
            {"film", film},
            {"next", next},
            {"position", ms("seconds")},
            {"duration", ms("duration")},
            {"at", entry.value(QStringLiteral("progressAt")).toLongLong()}};
}

QString detailOf(const QVariantMap &entry) {
    const bool anime = entry.value(QStringLiteral("media")).toString() == QLatin1String("anime");
    const auto number = entry.value(QStringLiteral("unitNumber")).toString();
    const bool film = entry.value(QStringLiteral("extra")).toMap().value(QStringLiteral("mediaKind")).toString() == QLatin1String("movie");
    QString detail;
    if (film)
        detail = QCoreApplication::translate("HomeWidget", "Film");
    else if (!number.isEmpty() && number != QLatin1String("0"))
        detail = (anime ? QCoreApplication::translate("HomeWidget", "Episode %1") : QCoreApplication::translate("HomeWidget", "Chapter %1")).arg(number);
    else
        detail = entry.value(QStringLiteral("unitTitle")).toString();
    const int percent = qRound(entry.value(QStringLiteral("percent")).toDouble() * (entry.value(QStringLiteral("percent")).toDouble() <= 1.0 ? 100 : 1));
    if (percent > 0 && percent < 100)
        detail += QStringLiteral(" · %1%").arg(percent);
    return detail;
}

} // namespace

QString HomeWidget::picture(const QString &url, const QString &source, const QString &path, const QSize &size, bool crop) {
    if (url.isEmpty())
        return {};
    QByteArray bytes;
    try {
        bytes = ImageCache::fetch(url, QString());
    } catch (const Error &) {
    }
    if (bytes.isEmpty()) {
        // Some sites want their own page as the referer.
        if (const auto site = comics::Registry::byKey(source)) {
            try {
                bytes = ImageCache::fetch(url, site->imageReferer());
            } catch (const Error &) {
            }
        }
    }
    QImage image;
    if (bytes.isEmpty() || !image.loadFromData(bytes))
        return {};
    image = image.scaled(size, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
    if (crop)
        image = image.copy((image.width() - size.width()) / 2, (image.height() - size.height()) / 4, size.width(), size.height());
    return image.save(path, "JPG", 85) ? path : QString();
}

HomeWidget *HomeWidget::instance() {
    static auto *widget = new HomeWidget(QCoreApplication::instance());
    return widget;
}

HomeWidget::HomeWidget(QObject *parent) : QObject(parent) {
    m_later.setSingleShot(true);
    m_later.setInterval(3000);
    connect(&m_later, &QTimer::timeout, this, &HomeWidget::write);
}

void HomeWidget::start() {
#ifdef Q_OS_ANDROID
    connect(Library::instance(), &Library::changed, &m_later, qOverload<>(&QTimer::start));
    if (platform::isTv()) {
        const auto check = [this] {
            if (tvRowWanted() != m_tvShown)
                m_later.start();
        };
        connect(App::instance(), &App::settingsChanged, this, check);
        connect(Lock::instance(), &Lock::changed, this, check);
    }
    // Leaving the app: what was read last is on the widget at once.
    connect(qGuiApp, &QGuiApplication::applicationStateChanged, this, [this](Qt::ApplicationState state) {
        if (state != Qt::ApplicationActive && m_later.isActive()) {
            m_later.stop();
            write();
        }
    });
    m_later.start();
#endif
}

void HomeWidget::write() {
    if (m_writing) {
        m_again = true;
        return;
    }
    m_writing = true;
    if (platform::isTv())
        return writeTv();
    const QJsonObject labels{{"title", tr("Continue")},
                             {"empty", tr("Nothing yet: what you read and watch shows here.")},
                             {"open", tr("Open SCANCORE")}};
    const int updates = Library::instance()->unreadUpdates();
    const auto updatesText = updates == 1 ? tr("1 new chapter") : updates > 1 ? tr("%1 new chapters").arg(updates) : QString();
    auto *task = Library::instance()->continueItems(QString(), kRows);
    // Never handed to QML: deleted here once it answers.
    connect(task, &Task::finished, this, [this, task, labels, updatesText](const QVariant &result) {
        task->deleteLater();
        const auto list = result.toList();
        runInBackground([this, list, labels, updatesText] {
            const auto dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/widget");
            QDir().mkpath(dir);
            QJsonArray rows;
            for (int i = 0; i < list.size() && i < kRows; ++i) {
                const auto entry = list.at(i).toMap();
                rows.append(QJsonObject{{"id", entry.value(QStringLiteral("id")).toString()},
                                        {"title", entry.value(QStringLiteral("title")).toString()},
                                        {"detail", detailOf(entry)},
                                        {"media", entry.value(QStringLiteral("media")).toString()},
                                        {"cover", picture(entry.value(QStringLiteral("cover")).toString(),
                                                          entry.value(QStringLiteral("source")).toString(),
                                                          dir + QStringLiteral("/cover-%1.jpg").arg(i), {120, 170})}});
            }
            QJsonObject root = labels;
            root.insert(QStringLiteral("updates"), updatesText);
            root.insert(QStringLiteral("rows"), rows);
            QSaveFile file(dir + QStringLiteral("/widget.json"));
            if (file.open(QIODevice::WriteOnly)) {
                file.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
                file.commit();
            }
            QMetaObject::invokeMethod(this, [this] {
#ifdef Q_OS_ANDROID
                QJniObject::callStaticMethod<void>("com/mediumdev/scancore/HomeWidget", "refresh", "(Landroid/content/Context;)V",
                                                   QNativeInterface::QAndroidApplication::context().object());
#endif
                wrote();
            });
        });
    });
    connect(task, &Task::failed, this, [this, task] {
        task->deleteLater();
        m_writing = false;
    });
}

void HomeWidget::wrote() {
    m_writing = false;
    if (m_again) {
        m_again = false;
        m_later.start();
    }
}

void HomeWidget::writeTv() {
    m_tvShown = tvRowWanted();
    const auto send = [this](const QByteArray &json) {
#ifdef Q_OS_ANDROID
        QJniObject::callStaticMethod<void>("com/mediumdev/scancore/TvRow", "show", "(Landroid/content/Context;Ljava/lang/String;)V",
                                           QNativeInterface::QAndroidApplication::context().object(),
                                           QJniObject::fromString(QString::fromUtf8(json)).object<jstring>());
#else
        Q_UNUSED(json)
#endif
        QMetaObject::invokeMethod(this, &HomeWidget::wrote);
    };
    if (!m_tvShown) {
        runInBackground([send] { send("[]"); });
        return;
    }
    auto *task = Library::instance()->continueItems(QStringLiteral("anime"), kTvRows);
    connect(task, &Task::finished, this, [task, send](const QVariant &result) {
        task->deleteLater();
        const auto list = result.toList();
        runInBackground([list, send] {
            QJsonArray rows;
            for (const auto &value : list)
                if (const auto row = tvRow(value.toMap()); !row.isEmpty())
                    rows.append(row);
            send(QJsonDocument(rows).toJson(QJsonDocument::Compact));
        });
    });
    connect(task, &Task::failed, this, [this, task] {
        task->deleteLater();
        wrote();
    });
}

} // namespace sc
