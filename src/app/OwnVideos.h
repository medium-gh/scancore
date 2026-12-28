#pragma once

#include "core/Task.h"

#include <QObject>
#include <QQmlEngine>

namespace sc {

// The reader's own videos (LocalVideos): which titles their folders are.
// Looked up by itself on AniList, then among TV shows, one after another in
// the background; what is not sure waits for a word on their page.
class OwnVideos : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool looking READ looking NOTIFY changed)
    Q_PROPERTY(int done READ done NOTIFY changed)
    Q_PROPERTY(int total READ total NOTIFY changed)
    // How many wait for a word.
    Q_PROPERTY(int open READ open NOTIFY changed)

public:
    static OwnVideos *instance();
    static OwnVideos *create(QQmlEngine *, QJSEngine *) { return instance(); }

    // Whether names are looked up without being asked to (the setting).
    static bool looksUp();
    // Whether this show of theirs may be (worker threads): it is named as
    // shows are, or was looked up by hand.
    static bool mayAsk(const QString &url);

    bool looking() const { return m_looking; }
    int done() const { return m_done; }
    int total() const { return m_total; }
    int open() const { return m_open; }

    // Looks up what is not known yet; `again` also what was looked for in
    // vain a short while ago.
    Q_INVOKABLE void look(bool again = false);
    // Every show, one row for each season it has: [{seriesId, url, title,
    // where, season (0: no more than one), files, episodes: "1–12", state:
    // "open" | "found" | "off" | "waits", match: {anilistId | tmdbId, title,
    // cover}, maybe, missing: "5–7", by}]
    Q_INVOKABLE sc::Task *rows();
    // What the reader says one is: {anilistId | tmdbId, kind, title}, {own}
    // for nothing at all, or {} to have it looked up. `season` for one of
    // several, all its files at once.
    Q_INVOKABLE void choose(const QString &seriesId, int season, const QVariantMap &match);

signals:
    void changed();
    // Covers and names came in.
    void found();

private:
    explicit OwnVideos(QObject *parent = nullptr);
    void recount();
    void finish(int found, bool later);

    bool m_looking = false;
    bool m_again = false;
    int m_done = 0;
    int m_total = 0;
    int m_open = 0;
};

} // namespace sc
