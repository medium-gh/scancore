#include "ManaHost.h"

#include "Script.h"
#include "core/Text.h"
#include "extensions/ExtensionSource.h"
#include "sources/comics/ComicSource.h"

#include <QDateTime>
#include <QElapsedTimer>
#include <QFile>
#include <QJsonArray>
#include <QMutex>
#include <QObject>
#include <QRegularExpression>
#include <QSet>
#include <QTimeZone>

#include <cmath>

namespace sc::mana {

namespace {

QMutex g_puzzleMutex;
std::function<QByteArray(const QByteArray &, const ManaHost::Tiles &)> g_puzzle;

// The chapters in the reader's language, when the source has any: sites with
// many languages list them all together. Several left, each says its own.
QJsonArray inOwnLanguage(const QJsonArray &chapters) {
    const auto wanted = contentLanguage();
    QSet<QString> languages;
    for (const auto &value : chapters)
        languages.insert(baseLanguage(value.toObject().value("language").toString()));
    const bool own = languages.contains(wanted);
    QJsonArray out;
    for (const auto &value : chapters) {
        auto c = value.toObject();
        const auto language = c.value("language").toString();
        if (own && baseLanguage(language) != wanted)
            continue;
        if (!own && languages.size() > 1) {
            const auto name = languageNameIn(language);
            const auto group = c.value("scanlator").toString();
            if (!name.isEmpty())
                c.insert("scanlator", group.isEmpty() ? name : group + QStringLiteral(" · ") + name);
        }
        c.insert("name", ManaHost::chapterName(c.value("number").toDouble(-1), c.value("name").toString()));
        out.append(c);
    }
    return out;
}

} // namespace

void ManaHost::setPuzzle(std::function<QByteArray(const QByteArray &, const Tiles &)> solve) {
    QMutexLocker lock(&g_puzzleMutex);
    g_puzzle = std::move(solve);
}

QString ManaHost::chapterName(double number, const QString &title) {
    const auto own = title.trimmed();
    if (number < 0)
        return own;
    const auto digits = number == std::floor(number) ? QString::number(qint64(number)) : QString::number(number);
    const auto label = comics::chapterLabel(contentLanguage(), digits);
    if (own.isEmpty())
        return label;
    // ("Chapter 12", "Ch. 12: The end" and "12" say it already.)
    const QRegularExpression said(QStringLiteral(R"((^|[^\d.])0*%1($|[^\d.]|\.\D|\.$))").arg(QRegularExpression::escape(digits)));
    return said.match(own).hasMatch() ? own : label + QStringLiteral(": ") + own;
}

QJsonValue ManaHost::call(const QString &method, const QJsonObject &params) {
    const SourceRef source{ext::sourceKey(ext::Kind::Mana, params.value("source").toString()), params.value("apk").toString()};
    auto asked = params;
    for (const auto *name : {"source", "pkg", "apk", "target"})
        asked.remove(QLatin1String(name));
    const auto ask = [&](const QString &what, const QJsonObject &with) {
        try {
            return Script::call(source, what, with);
        } catch (const Error &e) {
            if (e.verifyUrl().isEmpty())
                throw;
            throw Error(QObject::tr("The site asked for a browser check."), e.status() ? e.status() : 403, e.verifyUrl());
        }
    };
    const auto answer = ask(method, asked);
    if (method == QLatin1String("chapters"))
        return inOwnLanguage(answer.value.toArray());
    if (method != QLatin1String("fetchImage"))
        return answer.value;
    auto picture = answer.body;
    if (const auto cut = answer.value.toObject().value("redraw").toString(); !cut.isEmpty() && !picture.isEmpty()) {
        QMutexLocker lock(&g_puzzleMutex);
        const auto solve = g_puzzle;
        lock.unlock();
        if (solve)
            picture = solve(picture, [&](const QSize &size) {
                return ask(QStringLiteral("redraw"), {{"url", cut}, {"width", size.width()}, {"height", size.height()}}).value.toObject();
            });
    }
    if (picture.isEmpty())
        throw Error(QObject::tr("Image unavailable."), 502);
    QFile file(params.value("target").toString());
    if (!file.open(QIODevice::WriteOnly) || file.write(picture) != picture.size())
        throw Error(QStringLiteral("The picture could not be saved (%1).").arg(file.errorString()));
    return QJsonValue();
}

// ---------------------------------------------------------------- novels
NovelSource::NovelSource(const ext::SourceEntry &entry)
    : novels::Source([&] {
          novels::SourceConfig config;
          config.key = entry.key;
          config.label = entry.name;
          config.engine = QStringLiteral("mana");
          config.base = entry.baseUrl;
          config.language = entry.lang;
          config.enabled = entry.enabled && entry.blocked.isEmpty();
          config.disabledReason = entry.blocked;
          return config;
      }()),
      m_entry(entry) {}

QJsonValue NovelSource::call(const QString &method, QJsonObject params) {
    if (!m_entry.blocked.isEmpty())
        throw Error(m_entry.blocked);
    params.insert(QStringLiteral("source"), m_entry.id);
    params.insert(QStringLiteral("apk"), m_entry.path);
    QElapsedTimer clock;
    clock.start();
    try {
        const auto result = ext::requireHost(m_entry.kind)->call(method, params);
        ext::Manager::recordSourceResult(key(), {}, method, clock.elapsed());
        return result;
    } catch (const Error &e) {
        if (e.status() != 499)
            ext::Manager::recordSourceResult(key(), e.message(), method);
        throw Error(ext::extensionErrorText(e.message()), e.status(), e.verifyUrl());
    }
}

QString NovelSource::unwrap(const QString &url) const {
    const auto wrapped = ext::unwrapUrl(url);
    return wrapped && wrapped->key == key() ? wrapped->url : url;
}

QList<novels::Book> NovelSource::search(const QString &query) { return browse(QStringLiteral("search"), 1, query, {}).items; }

novels::Listing NovelSource::browse(const QString &listing, int page, const QString &query, const QJsonArray &filters) {
    QJsonObject params{{"page", std::max(1, page)}};
    auto method = listing;
    if (listing != QLatin1String("popular") && listing != QLatin1String("latest")) {
        method = QStringLiteral("search");
        params.insert("query", query.trimmed());
        params.insert("filters", filters);
    }
    const auto o = call(method, params).toObject();
    novels::Listing out;
    for (const auto &value : o.value("items").toArray()) {
        const auto item = value.toObject();
        novels::Book book;
        book.source = key();
        book.url = ext::wrapUrl(key(), item.value("url").toString());
        book.title = item.value("title").toString().trimmed();
        book.cover = item.value("cover").toString();
        if (!book.title.isEmpty())
            out.items.append(book);
    }
    out.hasNextPage = o.value("hasNextPage").toBool();
    return out;
}

novels::Book NovelSource::book(const QString &url, QList<novels::ChapterRef> &chapters) {
    const auto link = unwrap(url);
    const auto o = call(QStringLiteral("details"), {{"url", link}}).toObject();
    novels::Book book;
    book.source = key();
    book.url = url;
    book.title = o.value("title").toString().trimmed();
    book.cover = o.value("cover").toString();
    book.author = o.value("author").toString();
    book.description = o.value("description").toString();
    book.status = ext::ExtensionSource::statusName(o.value("status").toInt());
    for (const auto &genre : o.value("genres").toArray())
        book.genres.append(genre.toString());
    const auto list = call(QStringLiteral("chapters"), {{"url", link}}).toArray();
    // Listed newest first; books are read from the first on.
    for (auto it = list.end(); it != list.begin();) {
        const auto c = (--it)->toObject();
        novels::ChapterRef ref;
        ref.url = ext::wrapUrl(key(), c.value("url").toString());
        ref.title = c.value("name").toString();
        if (const auto number = c.value("number").toDouble(-1); number >= 0)
            ref.number = QString::number(number);
        if (const auto uploaded = qint64(c.value("uploaded").toDouble()); uploaded > 0)
            ref.released = QDateTime::fromMSecsSinceEpoch(uploaded, QTimeZone::UTC).toString(Qt::ISODate);
        chapters.append(ref);
    }
    book.chapterCount = int(chapters.size());
    return book;
}

QList<novels::Block> NovelSource::chapter(const QString &url, QString &title) {
    Q_UNUSED(title)
    const auto o = call(QStringLiteral("text"), {{"url", unwrap(url)}}).toObject();
    auto text = o.value("text").toString();
    if (text.trimmed().isEmpty())
        throw Error(QObject::tr("The plugin found no text in this chapter."));
    if (!o.value("html").toBool(true)) {
        QString html;
        for (const auto &line : text.split(QLatin1Char('\n'), Qt::SkipEmptyParts))
            html += QStringLiteral("<p>") + line.toHtmlEscaped() + QStringLiteral("</p>");
        text = html;
    }
    HtmlDocument document(text);
    return novels::textBlocks(document.body(), {}, origin());
}

QJsonArray NovelSource::filters() { return call(QStringLiteral("filters"), {}).toArray(); }

QJsonArray NovelSource::preferences() { return call(QStringLiteral("preferences"), {}).toArray(); }

void NovelSource::setPreference(const QString &setting, const QJsonValue &value) {
    call(QStringLiteral("setPreference"), {{"key", setting}, {"value", value}});
}

QString NovelSource::webUrl(const QString &url) { return call(QStringLiteral("webUrl"), {{"url", unwrap(url)}}).toString(); }

} // namespace sc::mana
