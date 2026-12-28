#pragma once

#include <QByteArray>
#include <QJsonObject>
#include <QJsonValue>
#include <QString>
#include <QUrl>

#include <functional>

namespace sc::mana {

// An installed Mana source: its source key ("mana:<id>") and its bundle.
struct SourceRef {
    QString key;
    QString path;
};

struct Answer {
    QJsonValue value;
    // The picture a call ends with (its `body`), taken from the engine.
    QByteArray body;
};

// Runs Mana sources: JavaScript newer than QJSEngine reads (async, private
// fields, generators everywhere), so in QuickJS. Each source has an engine
// of its own on one of a few threads, made on first use and dropped after a
// quarter of an hour without any. Its requests go through SCANCORE's
// network on the shared pool, with the same limits as novel plugins'
// (sources reach sites on the internet, never this device or the account),
// and what it stores is kept in the database. JavaScript that runs too long
// is stopped, so one source cannot hold up the others on its thread.
class Script {
public:
    // Blocking, on a worker thread: one of the methods in
    // resources/plugins/mana.js. Throws Error with the source's message.
    static Answer call(const SourceRef &source, const QString &method, const QJsonObject &params, int timeoutMs = 60000);
    // Drops the source's engine (after an update or its removal).
    static void unload(const QString &key);

    // Pages nobody sees, for sources whose site only answers its own scripts
    // (Mana's WebViewPage). The app has a browser engine and sets this; where
    // it has none, sources find no WebViewPage and say so. `ask` is {page:
    // its name, do: "goto" (url, wait: "load" or "domcontentloaded"),
    // "evaluate" (script, args: what it calls `args`) or "close", timeoutMs};
    // `done` is called once, on any thread, with a value or an error.
    using PageAnswer = std::function<void(const QJsonValue &value, const QString &error)>;
    static void setPages(std::function<void(const QJsonObject &ask, PageAnswer done)> pages);
};

} // namespace sc::mana
