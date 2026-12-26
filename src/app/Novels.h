#pragma once

#include "core/Task.h"

#include <QObject>
#include <QQmlEngine>

namespace sc {

class Novels : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit Novels(QObject *parent = nullptr) : QObject(parent) {}

    Q_INVOKABLE QVariantList sources() const;
    Q_INVOKABLE QString seriesId(const QString &url) const;

    // {shelves: [{title, books}]}
    // One source by itself (plugins), as Comics.browse and Comics.filters.
    Q_INVOKABLE sc::Task *browse(const QString &source, const QString &listing, int page,
                                 const QString &query = QString(), const QVariantList &filters = {}, bool refresh = false);
    Q_INVOKABLE sc::Task *filters(const QString &source);
    Q_INVOKABLE QString imageReferer(const QString &url) const;
    // The book's page on its site, for "Open on the website".
    Q_INVOKABLE sc::Task *webUrl(const QString &url);
    Q_INVOKABLE sc::Task *discover(bool refresh = false, const QString &scope = QStringLiteral("all"),
                                 const QString &listing = QStringLiteral("popular"), int limit = 36);
    // Novels in the novel catalogue the user chose (AniList, Novel Updates or MyAnimeList): {books: [{catalog, catalogId, title, titles, cover, ...}]}.
    Q_INVOKABLE sc::Task *catalog(const QString &query);
    // {catalog, label, shelves: [{key, items, more, periods}]}
    Q_INVOKABLE sc::Task *catalogFeeds(bool mature = false, bool refresh = false);
    // A shelf's whole list a page at a time, as Comics.catalogList.
    Q_INVOKABLE sc::Task *catalogList(const QString &key, int page, const QString &period = {});
    // Where a catalogue novel can be read, as Comics.resolve (same scopes).
    Q_INVOKABLE sc::Task *resolve(const QVariantMap &item, const QString &scope = QString());
    // Whether an LNReader plugin is installed and on.
    Q_INVOKABLE bool hasExtensions() const;
    Q_INVOKABLE bool isExtension(const QString &sourceKey) const;
    // {books, providers}
    Q_INVOKABLE sc::Task *search(const QString &query, const QString &source = QStringLiteral("all"));
    // {series, chapters, offline}
    Q_INVOKABLE sc::Task *book(const QString &url, const QVariantMap &summary = {});
    // {title, blocks: [{kind, text, html}], offline}
    Q_INVOKABLE sc::Task *chapter(const QString &chapterUrl, const QString &seriesId = QString());

    static QVariantList fetchUnits(const QString &url);
    Q_INVOKABLE sc::Task *retryChapter(const QString &chapterUrl);
    // Where `text` stands in a book, in the chapters (their addresses) that
    // are here: saved, read lately, or in a file on this device. {places:
    // [{chapter, block, start, end, quote, words}], looked}, more as it goes.
    Q_INVOKABLE sc::Task *find(const QString &seriesId, const QStringList &chapters, const QString &text);
    static QVariantMap fetchChapter(const QString &chapterUrl, bool refresh = false);
    // True when fetchChapter would answer from the cache, without the network.
    static bool hasCachedChapter(const QString &chapterUrl);
};

} // namespace sc
