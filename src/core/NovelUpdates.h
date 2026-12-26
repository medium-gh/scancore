#pragma once

#include <QByteArray>
#include <QHash>
#include <QList>
#include <QMap>
#include <QPair>
#include <QString>

#include <functional>
#include <optional>

// The reading list of a Novel Updates account. The site has no API: this
// asks for the same small addresses its own pages do, and reads the answers.
// Of each novel it keeps the last release read ("v2c13"), not a number.
namespace sc::novelupdates {

// Where a release stands, from its name: "c12", "v2c5", "c100-101",
// "c12 part2". `to` is -1 where it names no chapter ("v3 afterword").
struct Place {
    int volume = 0;
    double from = -1, to = -1;
    int part = 0;
    bool valid() const { return to >= 0; }
    bool operator==(const Place &) const = default;
};
Place placeOf(const QString &name);

struct Release {
    qint64 id = 0;
    QString name;
    Place place;
};
// The site's answer for one novel's releases, newest first.
QList<Release> releasesIn(const QByteArray &html);
// Whether its chapters count from 1 again in each volume.
bool restarts(const QList<Release> &all);
// The release the chapter numbered `progress` is: the last one up to it, or,
// where volumes count anew, the `progress`th chapter there is. None when all
// releases come later.
std::optional<Release> releaseFor(const QList<Release> &all, int progress);

struct Row {
    // The names of the release read last and of the newest.
    QString read;
    QString latest;
};
// One of the account's lists: 0 is Reading, 1 Completed and 2 Plan to Read,
// unless they were renamed; more can be made.
struct ListPage {
    bool signedIn = false;
    QMap<int, QString> lists;
    QHash<qint64, Row> rows;
};
ListPage listPageIn(const QByteArray &html);

// The user name in WordPress' sign-in cookie ("name|until|…").
QString nameIn(const QByteArray &cookie);

class Account {
public:
    // Asks the site for `path`: a form is posted, without one it is fetched.
    // Throws Error.
    using Form = QList<QPair<QString, QString>>;
    using Fetch = std::function<QByteArray(const QString &path, const Form &form)>;
    explicit Account(Fetch fetch) : m_fetch(std::move(fetch)) {}

    bool signedIn() { return page(0).signedIn; }
    // The novel is read up to `progress`: on the Reading list if it was on
    // none, or planned, and that release ticked. Never back. Throws Error
    // (401 when signed out).
    void read(qint64 series, int progress);
    // How far the account is with these. A chapter in a volume says nothing
    // by itself and is left out.
    QHash<qint64, int> standings(const QList<qint64> &series);

private:
    struct Found {
        int list = 0;
        Row row;
    };
    const ListPage &page(int list);
    std::optional<Found> find(qint64 series);
    const QList<Release> &releases(qint64 series, int progress);
    QByteArray ask(const QString &path, const Form &form = {});
    void change(const QString &path);

    Fetch m_fetch;
    template <typename T> struct Kept {
        T value;
        qint64 at = 0;
    };
    QMap<int, Kept<ListPage>> m_pages;
    QHash<qint64, Kept<QList<Release>>> m_releases;
};

} // namespace sc::novelupdates
