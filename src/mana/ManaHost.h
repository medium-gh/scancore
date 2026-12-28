#pragma once

#include "extensions/Host.h"
#include "extensions/Manager.h"
#include "sources/novels/NovelSource.h"

#include <QSize>

#include <functional>

namespace sc::mana {

// Mana sources (.mana bundles) behind the calls the other comic extensions
// answer (extensions/ExtensionSource.h), and two of their own:
//   text   {source, url} -> {text, html}: a novel's chapter
//   webUrl {source, url} -> a title's or chapter's page on its site
class ManaHost : public ext::Host {
public:
    bool available() const override { return true; }
    QJsonValue call(const QString &method, const QJsonObject &params) override;

    // Puts a picture that came cut into tiles together: `where` says, for
    // its size, which part goes where ({size, commands: [{source,
    // destination}]}), or has no commands when it is whole. Set by the app,
    // which reads and writes pictures.
    using Tiles = std::function<QJsonObject(const QSize &)>;
    static void setPuzzle(std::function<QByteArray(const QByteArray &picture, const Tiles &where)> solve);

    // A chapter's name as SCANCORE lists it: its number and its own title.
    static QString chapterName(double number, const QString &title);
};

// The novels of a Mana source.
class NovelSource : public novels::Source {
public:
    explicit NovelSource(const ext::SourceEntry &entry);

    bool owns(const QUrl &) const override { return false; }
    QList<novels::Book> search(const QString &query) override;
    novels::Book book(const QString &url, QList<novels::ChapterRef> &chapters) override;
    QList<novels::Block> chapter(const QString &url, QString &title) override;

    bool canBrowse() const override { return true; }
    bool hasLatestListing() const override { return true; }
    novels::Listing browse(const QString &listing, int page, const QString &query, const QJsonArray &filters) override;
    QJsonArray filters() override;
    QJsonArray preferences() override;
    void setPreference(const QString &key, const QJsonValue &value) override;
    QString imageReferer() const override { return m_entry.baseUrl; }
    // The book's or chapter's page on the site. Blocking.
    QString webUrl(const QString &url);

private:
    QJsonValue call(const QString &method, QJsonObject params);
    QString unwrap(const QString &url) const;

    ext::SourceEntry m_entry;
};

} // namespace sc::mana
