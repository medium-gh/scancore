#pragma once

#include <QString>
#include <QUrl>

namespace sc {

// Trackers that are signed in to on their own site, on a page open inside
// SCANCORE: the site's cookies are the sign-in. They stay with the account,
// extensions never get them, and the page may go wherever a sign-in goes.
// (BrowserCheck.java has the same list.)
struct SignInPage {
    QString service;
    QString label;
    QString page;
    // The address whose cookies they are.
    QString cookies;
};

inline const SignInPage *signInPage(const QString &url) {
    static const SignInPage pages[] = {
        {QStringLiteral("novellist"), QStringLiteral("NovelList"), QStringLiteral("https://www.novellist.co/sign-in"), QStringLiteral("https://www.novellist.co/sign-in")},
        {QStringLiteral("novelupdates"), QStringLiteral("Novel Updates"), QStringLiteral("https://www.novelupdates.com/login/"),
         QStringLiteral("https://www.novelupdates.com/wp-admin/")},
    };
    for (const auto &page : pages)
        if (page.page == url || page.service == url)
            return &page;
    return nullptr;
}
inline const SignInPage *signInPage(const QUrl &url) { return signInPage(url.toString()); }

// Ticked for the reader, as a sign-in without it ends after two days.
inline QString rememberMe() {
    return QStringLiteral("(() => { const box = document.getElementById('rememberme'); if (box) box.checked = true })()");
}

} // namespace sc
