#pragma once

#include "LineHost.h"

#include <QStringList>

#include <memory>
#include <optional>

namespace sc::ext {

// The extension host inside the app on iPhone and iPad: a Java of its own
// (tools/ios/extensions) in the app's package runs the host for computers,
// and lines go to it and come back through a framework's functions. It
// starts with the first call and then stays: Java cannot end or start again
// within a program.
class AppleHost : public LineHost {
public:
    // The framework's functions, see tools/ios/extensions/Runner/Run.h.
    struct Java {
        using Said = void (*)(const char *line, void *context);
        const char *(*start)(const char *library, const char *mainClass, const char *const *options, int optionCount,
                             const char *const *arguments, int argumentCount, Said said, void *context) = nullptr;
        void (*send)(const char *line) = nullptr;
        void (*memory)(quint64 *used, quint64 *left) = nullptr;
    };
    struct Launch {
        QString app;       // the app's folder, with Frameworks and ExtensionHost
        QString root;      // the host's data folder (cookies, memos, settings)
        QString log;       // what Java and extensions print
        QString userAgent; // so browser-check cookies stay valid
        QString appVersion;
    };

    // Null where the package has no Java.
    static std::shared_ptr<AppleHost> create(Launch launch);
    static std::shared_ptr<AppleHost> create(Java java, Launch launch);
    ~AppleHost() override;

    bool available() const override { return true; }
    QJsonValue call(const QString &method, const QJsonObject &params) override;

    // Java's own options, for `left` bytes that the app may still take.
    static QStringList options(const Launch &launch, quint64 left);

protected:
    void sendLine(const QByteArray &line) override;

private:
    AppleHost(Java java, Launch launch);
    static void said(const char *line, void *);

    struct State;
    std::unique_ptr<State> m_state;
};

} // namespace sc::ext
