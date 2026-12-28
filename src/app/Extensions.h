#pragma once

#include "core/Task.h"

#include <QJsonObject>
#include <QObject>
#include <QQmlEngine>
#include <QSet>
#include <QTimer>

#include <atomic>

namespace sc::ext {
struct Package;
enum class Kind;
}

namespace sc {

// Optional add-ons downloaded on request: the Extensions runtime (desktop),
// which runs extensions. It goes into the app data folder; nothing is
// installed system-wide.
class Extensions : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // A runtime exists for this computer (desktop; on Linux x64 only).
    Q_PROPERTY(bool runtimeAvailable READ runtimeAvailable CONSTANT)
    // It came with the app (desktop packages): nothing to download or remove.
    Q_PROPERTY(bool runtimeBundled READ runtimeBundled CONSTANT)
    // Extensions can run: the runtime is installed (or a development host
    // is built in).
    Q_PROPERTY(bool runtimeInstalled READ runtimeInstalled NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    // What is being installed: "runtime", or empty.
    Q_PROPERTY(QString busyWith READ busyWith NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    // Bumped whenever repositories, extensions or their sources change, so
    // bindings that list them read again.
    Q_PROPERTY(int revision READ revision NOTIFY extensionsChanged)
    // Extensions being installed or updated right now ("<kind>:<pkg>").
    Q_PROPERTY(QStringList installing READ installing NOTIFY installingChanged)
    Q_PROPERTY(int updateCount READ updateCount NOTIFY extensionsChanged)
    // When the repositories were last read for updates (seconds), or 0.
    Q_PROPERTY(qint64 checkedAt READ checkedAt NOTIFY extensionsChanged)
    // Extensions installing in the background (after adding a repository):
    // how many in all and how many are done; both 0 when none are.
    Q_PROPERTY(int queueTotal READ queueTotal NOTIFY queueChanged)
    Q_PROPERTY(int queueDone READ queueDone NOTIFY queueChanged)
    // Bumped when a source answered or failed (at most once a second).
    Q_PROPERTY(int healthRevision READ healthRevision NOTIFY healthChanged)

public:
    static Extensions *instance();
    static Extensions *create(QQmlEngine *, QJSEngine *) { return instance(); }

    bool runtimeAvailable() const;
    bool runtimeBundled() const;
    bool runtimeInstalled() const;
    bool busy() const { return m_busy; }
    QString busyWith() const { return m_busy ? m_busyWith : QString(); }
    QString status() const { return m_status; }

    // Downloads (or updates) the Extensions runtime, about 100 MB.
    Q_INVOKABLE sc::Task *installRuntime();
    Q_INVOKABLE void removeRuntime();
    // Computers: what the extension host and its extensions wrote since it
    // last started (stack traces), as a file:// address, or "" before then.
    Q_INVOKABLE QString hostLog() const;
    // Extensions → Diagnostics: the runtime and host (its version, the
    // extension libraries it takes), the sites each extension contacted
    // this session ({package: [{host, requests, last}]}), the end of the
    // host's log and the system, as one report that can be copied.
    Q_INVOKABLE sc::Task *diagnostics();
    // One source asked for everything a reader would, step after step
    // (sources/SourceTest.h); each change comes as the task's partial result.
    Q_INVOKABLE sc::Task *testSource(const QString &key);

    // How the sources asked for something lately have done, those that fail
    // first: [{key, name, language, media ("comic", "novel", "anime",
    // "music"), state ("good", "unsteady", "failing"), recent (a list of
    // bools, oldest first), worked, okAt, errorAt (seconds, or 0), error,
    // step, ms (what an answer takes on average)}] (extensions/Health.h).
    Q_INVOKABLE QVariantList sourceHealth() const;
    // One source set right as far as that goes from here: its site's cookies
    // and kept answers are forgotten, and its extension is updated when there
    // is a newer version ({updated}). Whether it works, a test says.
    Q_INVOKABLE sc::Task *repairSource(const QString &key);
    int healthRevision() const { return m_healthRevision; }

    int revision() const { return m_revision; }
    QStringList installing() const;
    int updateCount() const;
    qint64 checkedAt() const;

    // ---- repositories and extensions (the Extensions page)
    // [{url, name, kind, media, website, domain, count, error}]
    Q_INVOKABLE QVariantList repositories() const;
    // The repository a link names: a one-tap link (scancore://, tachiyomi://,
    // mihon://, aniyomi://, lnreader://) or a plain address. {url, kind}, or
    // an empty map when `text` is no link at all.
    Q_INVOKABLE QVariantMap repositoryLink(const QString &text) const;
    // Reads a repository without adding it: {url, name, domain, kind, media,
    // count, languages: [{value, label, count}], autoInstall: [names],
    // language, languageName}.
    Q_INVOKABLE sc::Task *previewRepository(const QString &link, const QString &kind = QString());
    // Adds a previewed repository: {name, media, queued}. With `install`
    // its extensions in the content language install in the background
    // (queueTotal, installsFinished), so the app can be used meanwhile.
    Q_INVOKABLE sc::Task *addRepository(const QString &url, bool install = false);
    // The background installs still waiting are dropped.
    Q_INVOKABLE void stopInstalls();
    int queueTotal() const { return m_queueTotal; }
    int queueDone() const { return m_queueDone; }
    Q_INVOKABLE void removeRepository(const QString &url);
    Q_INVOKABLE sc::Task *refreshRepositories();

    // Installed extensions of one kind ("mihon", "aniyomi", "lnreader"; empty
    // for all): [{id, kind, media, pkg, name, version, lang, languageName,
    // icon, nsfw, trusted, problem, update, repo, signer, sources: [{key,
    // name, lang, languageName, preferred, baseUrl, enabled, error}]}]
    Q_INVOKABLE QVariantList installed(const QString &kind = QString()) const;
    // The same without each one's sources: their count (sourceCount), how
    // many fail (brokenCount) and their names and sites (sourceText, lower
    // case); one's sources by its id ("mihon:<pkg>") when it is opened.
    // With `query`: those whose name, sources' names or sites hold it. Pages
    // hand the list to a ListView as it comes: kept in a QML property, its
    // hundreds of rows are converted at every step.
    Q_INVOKABLE QVariantList installedBrief(const QString &kind = QString(), const QString &query = QString()) const;
    Q_INVOKABLE QVariantList installedSources(const QString &id) const;
    Q_INVOKABLE int installedCount(const QString &kind = QString()) const;
    // Extensions the repositories list that are not installed, content
    // language first: [{id, kind, media, pkg, name, version, lang,
    // languageName, icon, nsfw, problem, preferred}]
    Q_INVOKABLE QVariantList available(const QString &kind = QString()) const;
    // The same chosen by {query, language (its name), media, repo}, the
    // first `limit` of them; each row says whether it starts its language
    // (heading).
    Q_INVOKABLE QVariantList availableRows(const QVariantMap &filter) const;
    // How many are available and their languages, and which of those is the
    // content language: {count, languages, own}.
    Q_INVOKABLE QVariantMap availableSummary() const;
    // The Extensions page's rows, `columns` to a row: {tab ("installed" or
    // "available"), query, media, repo, language (its name; those with
    // several languages come after it), columns}. Each is a group's heading
    // {key, heading, group, label, count, first} or a line of it {key, cells:
    // [as installedBrief or availableRows]}. A search looks through both.
    QVariantList pageRows(const QVariantMap &filter) const;
    // The kinds ("comic", "novel", "anime", "music") some extension here is.
    Q_INVOKABLE QStringList installedKinds() const;
    // One extension, installed (as installedBrief) or offered, by its id
    // ("mihon:<pkg>"), with `installed`, its repository's name (repoName) and
    // the sources in it when it is offered (offers: [{name, languageName,
    // baseUrl}]). Empty when there is none.
    Q_INVOKABLE QVariantMap extension(const QString &id) const;
    // The extension a repository here offers for a source key
    // ("aniyomi:<id>"), installed or not: {kind, pkg, name, source (its
    // name), installed, ready (it can run here)}; empty when none. One
    // installed that no repository offers any more: {source, installed}.
    Q_INVOKABLE QVariantMap offering(const QString &sourceKey) const;
    Q_INVOKABLE sc::Task *install(const QString &kind, const QString &pkg);
    Q_INVOKABLE void uninstall(const QString &kind, const QString &pkg);
    Q_INVOKABLE void trust(const QString &kind, const QString &pkg);
    // The version from before the last update, back and held there; and
    // whether an extension stays at its version ("held" in its row, with
    // "earlier": the version kept).
    Q_INVOKABLE sc::Task *goBack(const QString &kind, const QString &pkg);
    Q_INVOKABLE void hold(const QString &kind, const QString &pkg, bool held);
    // Installs every update (trusted signers only): {installed}.
    Q_INVOKABLE sc::Task *updateAll();

    // ---- the setup, following the account and given by link
    // This device's repositories and extensions, in its sync snapshot:
    // {repos: [url], packages: ["kind:pkg"]}.
    static QJsonObject setupForSync();
    // Another device's, from its snapshot (offered, never installed by itself).
    static void noteSetupElsewhere(const QString &deviceId, const QString &deviceName, const QJsonObject &setup);
    // What could be set up here: the repositories and extensions the
    // account's other devices have, and extensions series in the library
    // come from: {repos, packages, rows: [{id, name}], devices: [name],
    // series: n, key}; empty when there is nothing (or it was put aside).
    Q_INVOKABLE QVariantMap setupOffer() const;
    // Puts aside what an offer holds: it is not offered again.
    Q_INVOKABLE void dismissSetupOffer(const QVariantMap &offer);
    // Adds the repositories, then installs the extensions in the
    // background: {repos, queued, missing, error}.
    Q_INVOKABLE sc::Task *applySetup(const QStringList &repos, const QStringList &packages);
    // This setup as a link to give someone, and one read back: {repos,
    // packages, rows} or empty when the text is no setup link.
    Q_INVOKABLE QString setupLink() const;
    Q_INVOKABLE QVariantMap readSetupLink(const QString &text) const;

    Q_INVOKABLE void setSourceEnabled(const QString &key, bool enabled);
    // Pinned sources come first wherever sources are listed (App::
    // pinnedFirst); an extension's pin is all of its sources'.
    Q_INVOKABLE void setPinned(const QString &key, bool pinned);
    Q_INVOKABLE void setExtensionPinned(const QString &id, bool pinned);
    // A source's own settings, as its extension describes them: [{key,
    // title, summary, type (switch, list, multiselect, text, info), entries,
    // values, value, enabled}]
    Q_INVOKABLE sc::Task *sourceSettings(const QString &key);
    Q_INVOKABLE sc::Task *setSourceSetting(const QString &key, const QString &setting, const QVariant &value);

    // The registries were rebuilt after extensions changed (main()).
    void notifyExtensionsChanged();

    // Sets up the extension host at start-up (main()); stopHost() at exit.
    void startHost();
    void stopHost();

signals:
    void changed();
    void extensionsChanged();
    // An install started or ended (the lists themselves follow extensionsChanged).
    void installingChanged();
    void healthChanged();
    void statusChanged(const QString &status);
    void queueChanged();
    // The background installs are done (or stopped).
    void installsFinished(int installed, int failed, const QString &firstError);
    // Another device's setup arrived, or one was applied or put aside.
    void setupOfferChanged();

private:
    QVariantList installedRows(const QString &kind, bool brief, const QString &query = QString()) const;
    // Private so QML uses create(): Qt builds its own instance of a
    // singleton it can default-construct, and C++ and QML would then
    // work on different objects.
    explicit Extensions(QObject *parent = nullptr);

    void setStatus(const QString &status);
    void setInstalling(const QString &id, bool on);
    QSet<QString> m_installing;
    void installInBackground(const QList<ext::Package> &packages);
    void ensureRuntime(ext::Kind kind);
    void queueProgress();
    std::atomic<int> m_queueTotal{0};
    std::atomic<int> m_queueDone{0};
    QTimer m_healthTimer;
    std::atomic_bool m_healthPending = false;
    int m_healthRevision = 0;
    std::atomic<int> m_queueBatches{0};
    std::atomic<bool> m_stopQueue{false};
    std::atomic<bool> m_progressPending{false};
    // A refresh of the lists due while installs run (one every 2 s at most:
    // each one reads every source list again on the interface thread).
    bool m_listsPending = false;
    void listsChangedSoon();
    int m_revision = 0;
    mutable int m_updateCount = 0;
    mutable int m_updateCountAt = -1;
    bool m_busy = false;
    QString m_busyWith;
    QString m_status;
};

} // namespace sc
