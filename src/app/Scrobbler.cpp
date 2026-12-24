#include "Scrobbler.h"

#include "App.h"
#include "Listens.h"
#include "core/Database.h"
#include "core/Http.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QThread>
#include <QUrl>

#include <algorithm>

#ifndef SCANCORE_LASTFM_KEY
#define SCANCORE_LASTFM_KEY ""
#endif
#ifndef SCANCORE_LASTFM_SECRET
#define SCANCORE_LASTFM_SECRET ""
#endif

namespace sc {

namespace {

const QString kAccounts = QStringLiteral("scrobble.accounts");
const QString kOwed = QStringLiteral("scrobble.owed");
const QString kBrainz = QStringLiteral("listenbrainz");
const QString kLastFm = QStringLiteral("lastfm");
const QString kKey = QStringLiteral(SCANCORE_LASTFM_KEY);
const QString kSecret = QStringLiteral(SCANCORE_LASTFM_SECRET);
constexpr int kMostOwed = 1000;
constexpr int kAtOnce = 40;

QVariantMap accountOf(const QString &key) { return Database::pref(kAccounts).toMap().value(key).toMap(); }

using Form = QList<QPair<QString, QString>>;

// Last.fm's answer, or why not. Its own numbers: 9 is a session that ended.
QJsonObject lastFm(const Form &fields) {
    auto form = listens::signedForm(fields, kSecret);
    form.append({QStringLiteral("format"), QStringLiteral("json")});
    const auto answer = Http::postForm(QUrl(QStringLiteral("https://ws.audioscrobbler.com/2.0/")), form);
    const auto o = answer.json().object();
    if (const auto code = o.value(QLatin1String("error")).toInt(); code != 0)
        throw Error(o.value(QLatin1String("message")).toString(), code == 9 || code == 4 ? 401 : code == 14 ? 403 : code == 11 || code == 16 || code == 29 ? 503 : 400);
    if (!answer.ok())
        throw Error(QObject::tr("Last.fm didn't answer."), answer.status);
    return o;
}

void listenBrainz(const QString &token, const QByteArray &body) {
    const auto answer = Http::postJson(QUrl(QStringLiteral("https://api.listenbrainz.org/1/submit-listens")), body,
                                       {{"Authorization", "Token " + token.toUtf8()}});
    if (!answer.ok())
        throw Error(QObject::tr("ListenBrainz didn't answer."), answer.status);
}

Form lastFmFields(const QString &method, const QString &session) {
    return {{QStringLiteral("method"), method}, {QStringLiteral("api_key"), kKey}, {QStringLiteral("sk"), session}};
}

void tell(const QString &service, const QVariantMap &account, const QVariantList &lines, bool now) {
    const auto token = account.value("token").toString();
    if (service == kBrainz) {
        listenBrainz(token, listens::listenBrainzBody(now ? QStringLiteral("playing_now") : lines.size() == 1 ? QStringLiteral("single") : QStringLiteral("import"), lines));
        return;
    }
    auto fields = lastFmFields(now ? QStringLiteral("track.updateNowPlaying") : QStringLiteral("track.scrobble"), token);
    for (int i = 0; i < lines.size(); ++i) {
        const auto line = lines.at(i).toMap();
        const auto at = now ? QString() : QStringLiteral("[%1]").arg(i);
        fields.append({QStringLiteral("artist") + at, line.value("artist").toString()});
        fields.append({QStringLiteral("track") + at, line.value("title").toString()});
        if (const auto album = line.value("album").toString(); !album.isEmpty())
            fields.append({QStringLiteral("album") + at, album});
        if (const auto length = line.value("length").toInt(); length > 0)
            fields.append({QStringLiteral("duration") + at, QString::number(length)});
        if (!now)
            fields.append({QStringLiteral("timestamp") + at, QString::number(line.value("at").toLongLong())});
    }
    lastFm(fields);
}

} // namespace

Scrobbler::Scrobbler(QObject *parent) : QObject(parent) {}

Scrobbler *Scrobbler::instance() {
    static auto *scrobbler = [] {
        auto *created = new Scrobbler;
        QJSEngine::setObjectOwnership(created, QJSEngine::CppOwnership);
        return created;
    }();
    return scrobbler;
}

QVariantList Scrobbler::services() const {
    QVariantList out{QVariantMap{{"key", kBrainz}, {"label", "ListenBrainz"}, {"name", accountOf(kBrainz).value("name").toString()}}};
    if (!kKey.isEmpty() && !kSecret.isEmpty())
        out.prepend(QVariantMap{{"key", kLastFm}, {"label", "Last.fm"}, {"name", accountOf(kLastFm).value("name").toString()}});
    return out;
}

bool Scrobbler::active() const { return !Database::pref(kAccounts).toMap().isEmpty(); }

namespace {
void keepAccount(const QString &key, const QVariantMap &account) {
    auto all = Database::pref(kAccounts).toMap();
    if (account.isEmpty())
        all.remove(key);
    else
        all.insert(key, account);
    Database::setPref(kAccounts, all);
}
} // namespace

Task *Scrobbler::useToken(const QString &token) {
    const auto t = token.trimmed();
    auto *task = Task::run([t]() -> QVariant {
        const auto answer = Http::get(QUrl(QStringLiteral("https://api.listenbrainz.org/1/validate-token")), {{"Authorization", "Token " + t.toUtf8()}});
        const auto o = answer.json().object();
        if (!o.value(QLatin1String("valid")).toBool())
            throw Error(answer.ok() || answer.status == 401 ? QObject::tr("ListenBrainz doesn't know this token.") : QObject::tr("ListenBrainz didn't answer."), answer.status);
        return QVariantMap{{"name", o.value(QLatin1String("user_name")).toString()}, {"token", t}};
    });
    connect(task, &Task::finished, this, [this](const QVariant &account) {
        keepAccount(kBrainz, account.toMap());
        emit changed();
    });
    return task;
}

Task *Scrobbler::askLastFm() {
    return Task::run([]() -> QVariant {
        const auto token = lastFm({{QStringLiteral("method"), QStringLiteral("auth.getToken")}, {QStringLiteral("api_key"), kKey}}).value(QLatin1String("token")).toString();
        if (token.isEmpty())
            throw Error(QObject::tr("Last.fm didn't answer."));
        return QVariantMap{{"token", token}, {"url", QStringLiteral("https://www.last.fm/api/auth/?api_key=%1&token=%2").arg(kKey, token)}};
    });
}

Task *Scrobbler::joinLastFm(const QString &token) {
    auto *task = Task::run([token]() -> QVariant {
        // Ten minutes to allow it.
        for (int i = 0; i < 200; ++i) {
            for (int ms = 0; ms < 3000; ms += 100) {
                if (CancelScope::cancelled())
                    throw Error(QStringLiteral("Cancelled"));
                QThread::msleep(100);
            }
            try {
                const auto s = lastFm({{QStringLiteral("method"), QStringLiteral("auth.getSession")}, {QStringLiteral("api_key"), kKey}, {QStringLiteral("token"), token}})
                                   .value(QLatin1String("session")).toObject();
                if (const auto key = s.value(QLatin1String("key")).toString(); !key.isEmpty())
                    return QVariantMap{{"name", s.value(QLatin1String("name")).toString()}, {"token", key}};
            } catch (const Error &e) {
                // Not allowed yet, or no connection for a moment.
                if (e.status() != 403 && e.status() != 503 && e.status() != 0)
                    throw;
            }
        }
        throw Error(QStringLiteral("Cancelled"));
    });
    connect(task, &Task::finished, this, [this](const QVariant &account) {
        keepAccount(kLastFm, account.toMap());
        emit changed();
    });
    return task;
}

void Scrobbler::leave(const QString &key) {
    keepAccount(key, {});
    auto owed = Database::pref(kOwed).toList();
    owed.removeIf([&](const QVariant &v) { return v.toMap().value("to").toString() == key; });
    Database::setPref(kOwed, owed);
    emit changed();
}

void Scrobbler::playing(const QVariantMap &song, double length) {
    const auto accounts = Database::pref(kAccounts).toMap();
    const auto line = listens::lineOf(song, length);
    if (accounts.isEmpty() || line.isEmpty() || App::instance()->incognito())
        return;
    runInBackground([accounts, line] {
        for (auto it = accounts.cbegin(); it != accounts.cend(); ++it) {
            try {
                tell(it.key(), it.value().toMap(), {line}, true);
            } catch (const Error &) {
                // The next song says it again.
            }
        }
    });
}

void Scrobbler::heard(const QVariantMap &song, double length, double at) {
    const auto accounts = Database::pref(kAccounts).toMap();
    auto line = listens::lineOf(song, length);
    if (accounts.isEmpty() || line.isEmpty() || App::instance()->incognito())
        return;
    line.insert("at", qint64(at / 1000));
    auto owed = Database::pref(kOwed).toList();
    for (const auto &key : accounts.keys()) {
        line.insert("to", key);
        owed.append(line);
    }
    while (owed.size() > kMostOwed)
        owed.removeFirst();
    Database::setPref(kOwed, owed);
    pay();
}

void Scrobbler::pay() {
    if (m_paying)
        return;
    const auto accounts = Database::pref(kAccounts).toMap();
    const auto owed = Database::pref(kOwed).toList();
    if (accounts.isEmpty() || owed.isEmpty())
        return;
    m_paying = true;
    auto *task = Task::run([accounts, owed]() -> QVariant {
        QVariantList done;
        QStringList ended;
        for (auto it = accounts.cbegin(); it != accounts.cend(); ++it) {
            QVariantList mine;
            for (const auto &v : owed)
                if (v.toMap().value("to").toString() == it.key())
                    mine.append(v);
            for (int from = 0; from < mine.size(); from += kAtOnce) {
                const auto some = mine.mid(from, kAtOnce);
                try {
                    tell(it.key(), it.value().toMap(), some, false);
                } catch (const Error &e) {
                    if (e.status() == 401)
                        ended.append(it.key());
                    // Not taken however often it is said (another refusal is
                    // the connection's or the service's: later).
                    if (e.status() != 400)
                        break;
                }
                done += some;
            }
        }
        return QVariantMap{{"done", done}, {"ended", ended}};
    });
    QJSEngine::setObjectOwnership(task, QJSEngine::CppOwnership);
    connect(task, &Task::finished, this, [this, task](const QVariant &result) {
        task->deleteLater();
        m_paying = false;
        const auto done = result.toMap().value("done").toList();
        auto left = Database::pref(kOwed).toList();
        left.removeIf([&](const QVariant &v) { return done.contains(v); });
        Database::setPref(kOwed, left);
        for (const auto &key : result.toMap().value("ended").toStringList())
            leave(key);
    });
    connect(task, &Task::failed, this, [this, task] {
        task->deleteLater();
        m_paying = false;
    });
}

} // namespace sc
