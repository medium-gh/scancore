#pragma once

#include "LineHost.h"

#include <QHash>

#include <atomic>
#include <memory>
#include <mutex>
#include <optional>

class QTimer;

namespace sc::ext {

// The extension host on iPhone and iPad (iOS 26 and newer), in the package
// that has one: Java runs in a helper process the system starts from an app
// extension (tools/ios/extensions), never in the app itself. The two share no
// files, so an extension's file goes there as bytes and a picture comes back
// as bytes. The helper starts with the first call; iOS may end it whenever it
// wants its memory, and the call it had then is made once more.
class AppleHost : public LineHost {
public:
    // The functions of the framework that finds the helper and passes the
    // lines (Link/Link.swift): `line` for each one from there, `gone` once
    // with the reason, both on a thread of its own and not after close().
    struct Link {
        using Said = void (*)(const char *text, void *context);
        void *(*open)(Said line, Said gone, void *context) = nullptr;
        void (*send)(void *link, const char *line) = nullptr;
        void (*close)(void *link) = nullptr;
    };
    struct Launch {
        QString userAgent; // so browser-check cookies stay valid
        QString appVersion;
    };

    // This app's, or nothing: an older system, or the package without it.
    static std::optional<Link> find();

    AppleHost(Link link, Launch launch);
    ~AppleHost() override;

    bool available() const override { return true; }
    QJsonValue call(const QString &method, const QJsonObject &params) override;

    // Ends the helper now; the next call starts another.
    void stop();
    void setIdleTimeout(int ms);

protected:
    void sendLine(const QByteArray &line) override;

private:
    struct Run;
    std::shared_ptr<Run> running() const;
    std::shared_ptr<Run> started();
    QJsonValue callOn(const std::shared_ptr<Run> &run, const QString &method, QJsonObject params);
    QString handed(const std::shared_ptr<Run> &run, const QString &path, const QString &pkg);
    void lost(Run *run, const QString &why);
    void end(const std::shared_ptr<Run> &run);

    const Link m_link;
    const Launch m_launch;
    std::timed_mutex m_starting;
    mutable std::mutex m_mutex;
    std::shared_ptr<Run> m_run;
    std::atomic<int> m_ending{0}; // helpers told to finish that have not yet
    QTimer *m_idle;
};

} // namespace sc::ext
