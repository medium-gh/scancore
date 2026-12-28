#include "SourceFilter.h"
#include "Novels.h"
#include "ShelfCache.h"
#include "SourceFeed.h"

#include "App.h"
#include "Comics.h"
#include "Downloads.h"
#include "Library.h"
#include "Resolve.h"
#include "core/Database.h"
#include "core/Parallel.h"
#include "core/Text.h"
#include "extensions/Host.h"
#include "mana/ManaHost.h"
#include "plugins/PluginSource.h"
#include "sources/novels/WtrLab.h"
#include "sources/novels/Registry.h"

#include <QObject>
#include <QElapsedTimer>
#include <QFile>
#include <QJsonDocument>

namespace sc {

using namespace sc::novels;

namespace {

std::shared_ptr<Source> requireSource(const QString &url) {
    auto source = Registry::forUrl(url);
    if (!source) {
        const auto host = QUrl(url).host();
        if (ext::unwrapUrl(url) || host.isEmpty())
            throw Error(QObject::tr("That source is not installed."), ext::kSourceMissing);
        throw Error(QStringLiteral("SCANCORE does not support %1 yet.").arg(host));
    }
    return source;
}

QVariantMap bookMap(const Book &book, const QString &label) {
    auto map = book.toMap();
    map.insert(QStringLiteral("id"), Library::idFor(QStringLiteral("novel"), book.source, book.url));
    map.insert(QStringLiteral("media"), QStringLiteral("novel"));
    map.insert(QStringLiteral("sourceLabel"), label);
    return map;
}

QVariantList unitsFrom(const QList<ChapterRef> &chapters) {
    QVariantList units;
    for (const auto &c : chapters) {
        QVariantMap unit{{"key", c.url}, {"url", c.url}, {"title", c.title}, {"number", c.number}};
        if (!c.released.isEmpty())
            unit.insert(QStringLiteral("released"), c.released);
        units.append(unit);
    }
    return units;
}

} // namespace

QVariantList Novels::sources() const {
    QVariantList out;
    for (const auto &s : Registry::all())
        out.append(QVariantMap{{"key", s->key()},
                               {"label", s->label()},
                               {"enabled", s->config().enabled},
                               {"searchable", s->config().searchable},
                               {"disabledReason", s->config().disabledReason},
                               {"base", s->config().base},
                               {"extended", s->config().options.value("extended").toBool()},
                               {"language", s->config().language},
                               {"languageName", languageName(s->config().language)},
                               {"canBrowse", s->canBrowse()},
                               {"browseLatest", s->hasLatestListing()},
                               {"extension", s->key().contains(QLatin1Char(':'))}});
    App::pinnedFirst(out);
    return out;
}

static QVariant novelBrowse(const QString &key, const QString &listing, int page, const QString &query, const QVariantList &filters, bool refresh) {
    auto source = Registry::byKey(key);
    if (!source || !source->canBrowse())
        throw Error(QStringLiteral("That source cannot be browsed."));
    if (!source->config().enabled)
        throw Error(source->config().disabledReason.isEmpty() ? QObject::tr("That source is switched off.")
                                                               : source->config().disabledReason);
    // Popular and latest pages change slowly; a search with filters is
    // asked afresh.
    const bool cached = listing != QLatin1String("search");
    const auto cacheKey = QStringLiteral("browse:Novels:%1:%2:%3").arg(key, listing).arg(page);
    if (cached)
        if (auto hit = cachedShelf(cacheKey, refresh))
            return *hit;
    const auto result = source->browse(listing, page, query, QJsonArray::fromVariantList(filters));
    QVariantList items;
    for (const auto &book : result.items) {
        auto map = bookMap(book, source->label());
        map.insert(QStringLiteral("sourceUrl"), book.url);
        map.insert(QStringLiteral("referer"), source->imageReferer());
        items.append(map);
    }
    const QVariantMap out{{"items", items}, {"hasNextPage", result.hasNextPage}};
    if (cached && !items.isEmpty())
        Database::cachePut(cacheKey, QJsonDocument::fromVariant(out).toJson(QJsonDocument::Compact), 900);
    return out;
}

Task *Novels::browse(const QString &key, const QString &listing, int page, const QString &query, const QVariantList &filters, bool refresh) {
    return Task::run([key, listing, page, query, filters, refresh]() -> QVariant {
        return novelBrowse(key, listing, page, query, filters, refresh);
    });
}

Task *Novels::filters(const QString &key) {
    return Task::run([key]() -> QVariant {
        auto source = Registry::byKey(key);
        if (!source)
            throw Error(QObject::tr("That source is not installed."));
        return source->filters().toVariantList();
    });
}

Task *Novels::webUrl(const QString &url) {
    return Task::run([url]() -> QVariant {
        if (url.startsWith(QLatin1String("http")))
            return url;
        if (auto plugin = std::dynamic_pointer_cast<plugins::PluginSource>(Registry::forUrl(url)))
            return plugin->webUrl(url);
        if (auto book = std::dynamic_pointer_cast<mana::NovelSource>(Registry::forUrl(url)))
            return book->webUrl(url);
        throw Error(QStringLiteral("This book has no page on the web."));
    });
}

QString Novels::imageReferer(const QString &url) const {
    auto source = Registry::forUrl(url);
    return source ? source->imageReferer() : QString();
}

QString Novels::seriesId(const QString &url) const {
    auto source = Registry::forUrl(url);
    return Library::idFor(QStringLiteral("novel"), source ? source->key() : QString(), url);
}

Task *Novels::discover(bool refresh, const QString &scope, const QString &listing, int limit) {
    return Task::run([refresh, scope, listing, limit]() -> QVariant {
        QStringList keys;
        const SourceFilter filter;
        for (const auto &source : Registry::all()) {
            if (!filter.allows(source->key(), source->config().language) || !source->config().enabled || !source->canBrowse()) continue;
            if (scope != "all" && !source->config().searchable) continue;
            if (listing == "latest" && !source->hasLatestListing()) continue;
            keys.append(source->key());
        }
        auto result = sourceFeed(keys, scope, limit, [listing, refresh](const QString &key, int page) {
            return novelBrowse(key, listing, page, {}, {}, refresh).toMap();
        }, Task::report);
        QVariantList shelves;
        if (!result.value("items").toList().isEmpty())
            shelves.append(QVariantMap{{"title", tr("Popular novels")}, {"books", result.value("items")}});
        result.insert("shelves", shelves);
        return result;
    });
}

Task *Novels::catalog(const QString &query) {
    const auto q = query.simplified();
    const bool mature = App::instance()->settings().value(QStringLiteral("showNsfwSources")).toBool();
    return Task::run([q, mature]() -> QVariant { return Comics::catalogSearch(QStringLiteral("novel"), q, mature); });
}

Task *Novels::catalogFeeds(bool mature, bool refresh) {
    return Task::run([mature, refresh]() -> QVariant { return Comics::catalogShelves(QStringLiteral("novel"), mature, refresh); });
}

Task *Novels::catalogList(const QString &key, int page, const QString &period) {
    const bool mature = App::instance()->settings().value(QStringLiteral("showNsfwSources")).toBool();
    return Task::run([key, page, period, mature]() -> QVariant {
        return Comics::catalogListing(QStringLiteral("novel"), key, page, mature, period);
    });
}

bool Novels::hasExtensions() const {
    const SourceFilter filter;
    for (const auto &s : Registry::all())
        if (filter.allows(s->key(), s->config().language) && s->config().enabled && s->isExtension())
            return true;
    return false;
}

bool Novels::isExtension(const QString &sourceKey) const {
    for (const auto &s : Registry::all())
        if (s->key() == sourceKey)
            return s->isExtension();
    return false;
}

Task *Novels::resolve(const QVariantMap &item, const QString &scope) {
    return Task::run([item, scope]() -> QVariant {
        const auto names = Comics::catalogNames(item);
        QList<std::shared_ptr<Source>> sources;
        const SourceFilter filter;
        for (const auto &s : Registry::all())
            if (filter.allows(s->key(), s->config().language) && resolveAsks(scope, s->key(), s->config().enabled, s->isExtension(),
                            s->config().enabled && s->config().searchable && s->key() != QLatin1String("local")))
                sources.append(s);
        if (sources.isEmpty() && !scope.isEmpty() && scope != QLatin1String("extensions") && !scope.startsWith(QLatin1String("with:")))
            throw Error(QObject::tr("That source is unavailable."));
        // Matches show as sources answer, not after the slowest.
        const auto report = [](const QVariantList &sofar) {
            Task::report(QVariantMap{{"matches", sofar}, {"contentLanguage", contentLanguage()}});
        };
        return QVariantMap{{"matches", resolveAcross<std::shared_ptr<Source>>(sources, names, {}, {}, report)},
                           {"contentLanguage", contentLanguage()}};
    });
}

Task *Novels::search(const QString &query, const QString &only) {
    if (only == QLatin1String("local"))
        Library::instance()->followOwnFiles();
    return Task::run([query = query.simplified(), only]() -> QVariant {
        // Books on this device are listed without a search.
        if (query.isEmpty() && only != QLatin1String("local"))
            return QVariantMap{{"books", QVariantList()}, {"providers", QVariantList()}};
        // A pasted book link opens that book directly.
        const QUrl link(query);
        if (link.scheme() == QLatin1String("http") || link.scheme() == QLatin1String("https")) {
            if (auto source = Registry::forUrl(query)) {
                QList<ChapterRef> chapters;
                const auto book = source->book(query, chapters);
                return QVariantMap{{"books", QVariantList{bookMap(book, source->label())}}, {"providers", QVariantList()}};
            }
            throw Error(tr("No installed novel source handles this link. Check Extensions or open an EPUB file."));
        }
        // "pick:key,key": the sources chosen for a selective search.
        const bool picked = only.startsWith(QLatin1String("pick:"));
        const auto pickedList = picked ? only.mid(5).split(QLatin1Char(','), Qt::SkipEmptyParts) : QStringList();
        const QSet<QString> pickedKeys(pickedList.begin(), pickedList.end());
        QList<std::shared_ptr<Source>> selected;
        const SourceFilter filter;
        for (const auto &s : Registry::all())
            if (filter.allows(s->key(), s->config().language) && s->config().enabled && s->config().searchable &&
                (only == QLatin1String("all") ? true
                 : picked                     ? pickedKeys.contains(s->key())
                                              : s->key() == only))
                selected.append(s);
        if (selected.isEmpty() && picked)
            throw Error(QObject::tr("None of the sources you chose is on. Choose others, or switch them on in Extensions."));
        QList<std::function<QList<Book>()>> jobs;
        for (const auto &s : selected)
            jobs.append([s, query] { return s->search(query); });
        const auto q = normalizedTitle(query);
        const auto words = q.split(QLatin1Char(' '), Qt::SkipEmptyParts);
        struct Ranked {
            int tier;
            bool preferred;
            int order;
            QVariantMap book;
        };
        const auto wantedLanguage = contentLanguage();
        QList<Ranked> ranked;
        QList<QVariantMap> providerAt(selected.size());
        bool anyOk = false;
        // Equally good titles in the content language first.
        const auto snapshot = [&] {
            auto order = ranked;
            std::stable_sort(order.begin(), order.end(), [](const Ranked &a, const Ranked &b) {
                if (a.tier != b.tier)
                    return a.tier < b.tier;
                if (a.preferred != b.preferred)
                    return a.preferred;
                return a.order < b.order;
            });
            QVariantList books;
            books.reserve(order.size());
            for (const auto &r : order)
                books.append(r.book);
            QVariantList providers;
            int pending = 0;
            for (int i = 0; i < selected.size(); ++i) {
                if (providerAt[i].isEmpty()) {
                    ++pending;
                    providers.append(QVariantMap{{"source", selected[i]->key()}, {"label", selected[i]->label()}, {"pending", true}});
                } else {
                    providers.append(providerAt[i]);
                }
            }
            return QVariantMap{{"books", books}, {"providers", providers}, {"pending", pending}};
        };
        // Results show source by source as they come in, a few times a
        // second at most.
        QElapsedTimer sinceReport;
        sinceReport.start();
        int answered = 0;
        parallelEach<QList<Book>>(jobs, 20000, [&](int i, const Outcome<QList<Book>> &r) {
            ++answered;
            providerAt[i] = QVariantMap{{"source", selected[i]->key()},
                                        {"label", selected[i]->label()},
                                        {"ok", r.ok()},
                                        {"count", r.ok() ? r.value->size() : 0},
                                        {"error", r.error},
                                        {"verifyUrl", r.verifyUrl}};
            if (!r.ok())
                return;
            anyOk = true;
            int order = 0;
            for (const auto &b : *r.value) {
                const auto t = normalizedTitle(b.title);
                // Sites that ignore the query return their default ranking;
                // keep only titles that mention every searched word.
                const bool matchesAll =
                    std::all_of(words.begin(), words.end(), [&](const QString &w) { return t.contains(w); });
                if (!matchesAll)
                    continue;
                const int tier = t == q ? 0 : t.startsWith(q) ? 1 : 2;
                ranked.append({tier, baseLanguage(selected[i]->config().language) == wantedLanguage, order++,
                               bookMap(b, selected[i]->label())});
            }
            if (answered < selected.size() && order > 0 && (answered == 1 || sinceReport.elapsed() > 250)) {
                Task::report(snapshot());
                sinceReport.restart();
            }
        });
        if (!anyOk && !selected.isEmpty())
            throw Error(QObject::tr("Novel sources are unavailable right now. Check your connection and try again."));
        return snapshot();
    });
}

QVariantList Novels::fetchUnits(const QString &url) {
    QList<ChapterRef> chapters;
    requireSource(url)->book(url, chapters);
    return unitsFrom(chapters);
}

Task *Novels::book(const QString &url, const QVariantMap &summary) {
    return Task::run([url, summary]() -> QVariant {
        auto source = requireSource(url);
        const auto id = Library::idFor(QStringLiteral("novel"), source->key(), url);
        QVariantMap series = summary;
        series.insert(QStringLiteral("id"), id);
        series.insert(QStringLiteral("media"), QStringLiteral("novel"));
        series.insert(QStringLiteral("source"), source->key());
        series.insert(QStringLiteral("sourceLabel"), source->label());
        series.insert(QStringLiteral("sourceUrl"), url);
        const auto known = Library::instance()->seriesRow(id);
        const auto withKnown = [&known](QVariantMap of) {
            for (auto it = known.begin(); it != known.end(); ++it)
                if (of.value(it.key()).toString().isEmpty())
                    of.insert(it.key(), it.value());
            return of;
        };
        // What is known of it already, while the site is asked: words that
        // come late would push the chapters down.
        Task::report(QVariantMap{{"series", withKnown(series)}});
        try {
            QList<ChapterRef> chapters;
            const auto book = source->book(url, chapters);
            const auto fresh = bookMap(book, source->label());
            for (auto it = fresh.begin(); it != fresh.end(); ++it)
                if (!it.value().toString().isEmpty() || it.value().typeId() == QMetaType::QStringList)
                    series.insert(it.key(), it.value());
            series.insert(QStringLiteral("id"), id);
            series.insert(QStringLiteral("sourceUrl"), url);
            const auto units = unitsFrom(chapters);
            Library::upsertSeries(series);
            const auto stored = Library::storeUnits(id, units);
            return QVariantMap{{"series", series}, {"chapters", stored}, {"offline", false}};
        } catch (const Error &e) {
            const auto cached = Library::cachedUnits(id);
            if (cached.isEmpty())
                throw;
            return QVariantMap{{"series", withKnown(series)}, {"chapters", cached}, {"offline", true}, {"error", e.message()}};
        }
    });
}

namespace {
QString chapterCacheKey(const QString &chapterUrl) {
    // (Books on this device: since their pictures are shown too.)
    return (chapterUrl.startsWith(QLatin1String("http")) ? QStringLiteral("novel-chapter:") : QStringLiteral("novel-chapter:2:")) + chapterUrl;
}
} // namespace

bool Novels::hasCachedChapter(const QString &chapterUrl) {
    return Database::cacheGet(chapterCacheKey(chapterUrl)).has_value();
}

Task *Novels::retryChapter(const QString &url) {
    return Task::run([url]() -> QVariant { return fetchChapter(url, true); });
}

QVariantMap Novels::fetchChapter(const QString &chapterUrl, bool refresh) {
    const auto cacheKey = chapterCacheKey(chapterUrl);
    if (!refresh) {
        if (auto cached = Database::cacheGet(cacheKey)) {
            const auto chapter = QJsonDocument::fromJson(*cached).toVariant().toMap();
            const auto blocks = chapter.value("blocks").toList();
            // A book's pictures go when storage is cleared.
            const bool gone = std::any_of(blocks.begin(), blocks.end(), [](const QVariant &b) {
                const QUrl image(b.toMap().value("image").toString());
                return image.isLocalFile() && !QFile::exists(image.toLocalFile());
            });
            if (!blocks.isEmpty() && !gone) return chapter;
        }
    }
    QString title;
    const auto source = requireSource(chapterUrl);
    const auto blocks = source->chapter(chapterUrl, title);
    QVariantList list;
    for (const auto &b : blocks) {
        QVariantMap block{{"kind", b.kind}, {"text", b.text}, {"html", b.html}};
        if (!b.image.isEmpty()) {
            block.insert("image", b.image);
            block.insert("referer", source->imageReferer());
            if (b.above) block.insert("above", true);
        }
        list.append(block);
    }
    if (list.isEmpty()) throw Error(QObject::tr("No chapter text was returned."));
    QVariantMap result{{"title", title}, {"blocks", list}};
    // Chapter text rarely changes; keeping it lets recently read chapters
    // open instantly and offline.
    Database::cachePut(cacheKey, QJsonDocument::fromVariant(result).toJson(QJsonDocument::Compact), 14 * 86400);
    return result;
}

namespace {
// The same letters whatever their case, accents and quotation marks, each in
// its place.
QString folded(QString text) {
    for (auto &c : text) {
        const auto u = c.unicode();
        if (u == 0x2018 || u == 0x2019 || u == 0x02bc)
            c = QLatin1Char('\'');
        else if (u == 0x201c || u == 0x201d || u == 0x201e)
            c = QLatin1Char('"');
        else if (u == 0xa0)
            c = QLatin1Char(' ');
        else if (u >= 0xc0 && (u < 0x400 || (u >= 0x1e00 && u < 0x2000)) && c.decompositionTag() == QChar::Canonical)
            c = c.decomposition().at(0);
        c = c.toLower();
    }
    return text;
}
// The words round a place, the place itself in bold.
QString wordsRound(const QString &text, qsizetype at, qsizetype length) {
    auto from = std::max<qsizetype>(0, at - 36), to = std::min(text.size(), at + length + 90);
    if (from > 0)
        if (const auto gap = text.indexOf(QLatin1Char(' '), from); gap >= 0 && gap < at)
            from = gap + 1;
    return (from > 0 ? QStringLiteral("… ") : QString()) + text.mid(from, at - from).toHtmlEscaped() + QStringLiteral("<b>")
        + text.mid(at, length).toHtmlEscaped() + QStringLiteral("</b>") + text.mid(at + length, to - at - length).toHtmlEscaped();
}
} // namespace

Task *Novels::find(const QString &seriesId, const QStringList &chapters, const QString &text) {
    return Task::run([seriesId, chapters, wanted = folded(text.simplified())]() -> QVariant {
        QVariantList places;
        int looked = 0;
        const auto told = [&] { return QVariantMap{{"places", places}, {"looked", looked}}; };
        QElapsedTimer since;
        since.start();
        for (int i = 0; !wanted.isEmpty() && i < chapters.size() && places.size() < 300; ++i) {
            if (CancelScope::cancelled())
                throw Error(QStringLiteral("Cancelled"), 499);
            const auto &url = chapters[i];
            QVariantList blocks = seriesId.isEmpty() ? QVariantList() : Downloads::localNovelChapter(seriesId, url).value("blocks").toList();
            if (blocks.isEmpty())
                if (const auto kept = Database::cacheGet(chapterCacheKey(url)))
                    blocks = QJsonDocument::fromJson(*kept).toVariant().toMap().value("blocks").toList();
            // (Read from its file, not kept: a whole book would be.)
            if (blocks.isEmpty() && (url.startsWith(QLatin1String("file:")) || url.startsWith(QLatin1String("content:")))) {
                try {
                    QString title;
                    for (const auto &b : requireSource(url)->chapter(url, title))
                        blocks.append(QVariantMap{{"text", b.text}});
                } catch (const Error &) {
                }
            }
            if (blocks.isEmpty())
                continue;
            ++looked;
            for (int b = 0; b < blocks.size() && places.size() < 300; ++b) {
                const auto words = blocks[b].toMap().value("text").toString();
                const auto plain = folded(words);
                for (auto at = plain.indexOf(wanted); at >= 0 && places.size() < 300; at = plain.indexOf(wanted, at + wanted.size()))
                    places.append(QVariantMap{{"chapter", i}, {"block", b}, {"start", at}, {"end", at + wanted.size()},
                                              {"quote", words.mid(at, wanted.size())}, {"words", wordsRound(words, at, wanted.size())}});
            }
            if (since.elapsed() > 250) {
                Task::report(told());
                since.restart();
            }
        }
        return told();
    });
}

Task *Novels::chapter(const QString &chapterUrl, const QString &seriesId) {
    return Task::run([chapterUrl, seriesId]() -> QVariant {
        if (!seriesId.isEmpty()) {
            auto local = Downloads::localNovelChapter(seriesId, chapterUrl);
            if (!local.isEmpty()) {
                if (local.value("blocks").toList().isEmpty())
                    throw Error(QObject::tr("The downloaded chapter has no text."));
                local.insert(QStringLiteral("offline"), true);
                return local;
            }
        }
        auto result = fetchChapter(chapterUrl);
        result.insert(QStringLiteral("offline"), false);
        return result;
    });
}

} // namespace sc
