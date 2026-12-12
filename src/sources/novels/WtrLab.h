#pragma once

#include "NovelSource.h"
#include <QJsonDocument>
#include <QRegularExpression>

namespace sc::novels {

// Public book metadata is server-rendered. The site itself renders chapter
// text, translations and any sign-in or access prompts in WebNovel.qml.
class WtrLab final : public Source {
public:
    WtrLab() : Source(configuration()) {}

    static SourceConfig configuration() {
        SourceConfig c;
        c.key = QStringLiteral("wtr-lab");
        c.label = QStringLiteral("WTR-LAB");
        c.base = QStringLiteral("https://wtr-lab.com");
        c.engine = c.key;
        c.searchable = false;
        return c;
    }

    static QString canonical(const QUrl &url) {
        if (!url.isValid() || !url.userInfo().isEmpty() || url.port() != -1 ||
            (url.scheme() != QLatin1String("https") && url.scheme() != QLatin1String("http")) ||
            (url.host() != QLatin1String("wtr-lab.com") && url.host() != QLatin1String("www.wtr-lab.com")))
            return {};
        static const QRegularExpression path(QStringLiteral(
            R"(^/(?:([a-zA-Z-]{2,10})/)?novel/([1-9][0-9]*)/([^/?#]+)(?:/(?:chapter-[0-9]+|continue))?/?$)"));
        const auto match = path.match(url.path());
        if (!match.hasMatch() || match.captured(3) == "." || match.captured(3) == "..")
            return {};
        const auto lang = match.captured(1).isEmpty() ? QStringLiteral("en") : match.captured(1);
        QUrl result(QStringLiteral("https://wtr-lab.com"));
        result.setPath(QStringLiteral("/%1/novel/%2/%3").arg(lang, match.captured(2), match.captured(3)));
        return result.toString();
    }

    bool owns(const QUrl &url) const override { return !canonical(url).isEmpty(); }
    bool canBrowse() const override { return true; }
    QString imageReferer() const override { return origin(); }
    QList<Book> search(const QString &) override { return {}; }

    static QJsonObject metadata(const QByteArray &html) {
        HtmlDocument doc(html);
        const auto script = doc.first(QStringLiteral("script#__NEXT_DATA__"));
        if (!script)
            throw Error(QStringLiteral("WTR-LAB did not return its catalogue. Open the site to continue."));
        const auto props = QJsonDocument::fromJson(script.text().toUtf8()).object().value("props").toObject()
                               .value("pageProps").toObject();
        if (props.isEmpty())
            throw Error(QStringLiteral("WTR-LAB did not return book data. Open the website to check availability."));
        return props;
    }

    static Book summary(const QJsonObject &series) {
        Book book;
        const auto data = series.value("data").toObject();
        const auto raw = series.value("raw_id").toInt();
        const auto slug = series.value("slug").toString();
        if (raw <= 0 || slug.isEmpty() || slug.contains(QLatin1Char('/')))
            return book;
        book.source = QStringLiteral("wtr-lab");
        book.url = canonical(QUrl(QStringLiteral("https://wtr-lab.com/en/novel/%1/%2").arg(raw).arg(slug)));
        book.title = data.value("title").toString().trimmed();
        book.author = data.value("author").toString();
        book.description = data.value("description").toString();
        const QUrl cover(data.value("image").toString());
        if (cover.scheme() == "https" && cover.host() == "img.wtr-lab.com")
            book.cover = cover.toString();
        book.chapterCount = series.value("chapter_count").toInt();
        return book;
    }

    Listing browse(const QString &, int number, const QString &, const QJsonArray &) override {
        const auto props = metadata(page(origin() + QStringLiteral("en/novel-list?page=%1").arg(std::max(1, number))).body);
        return parseList(props, number);
    }

    static Listing parseList(const QJsonObject &props, int number) {
        if (!props.value("series").isArray())
            throw Error(QStringLiteral("WTR-LAB did not return its novel list."));
        Listing out;
        for (const auto &row : props.value("series").toArray()) {
            const auto book = summary(row.toObject());
            if (!book.url.isEmpty() && !book.title.isEmpty())
                out.items.append(book);
        }
        // The public catalogue currently serializes the total as a string.
        bool known = false;
        const auto total = props.value("count").toVariant().toLongLong(&known);
        out.hasNextPage = !out.items.isEmpty() && (known ? number * 10LL < total : out.items.size() >= 10);
        return out;
    }

    static Book parseBook(const QString &url, const QJsonObject &props, QList<ChapterRef> &chapters) {
        const auto detail = props.value("serie").toObject();
        const auto row = detail.value("serie_data").toObject();
        auto book = summary(row);
        if (book.title.isEmpty() || book.url.isEmpty() || url.isEmpty() ||
            QUrl(url).path().section('/', 3, 3) != QString::number(row.value("raw_id").toInt()))
            throw Error(QStringLiteral("WTR-LAB returned a different or unavailable book."));
        book.url = url;
        if (book.chapterCount <= 0 || book.chapterCount > 50000)
            throw Error(QStringLiteral("WTR-LAB did not supply a usable chapter count."));
        QHash<int, QString> titles;
        for (const auto &value : detail.value("last_chapters").toArray()) {
            const auto chapter = value.toObject();
            const auto title = chapter.value("title").toString().trimmed();
            if (!title.isEmpty())
                titles.insert(chapter.value("order").toInt(), title);
        }
        for (int i = 1; i <= book.chapterCount; ++i)
            chapters.append({url + QStringLiteral("/chapter-%1").arg(i),
                             titles.value(i, QStringLiteral("Chapter %1").arg(i)), QString::number(i)});
        return book;
    }

    Book book(const QString &url, QList<ChapterRef> &chapters) override {
        const auto address = canonical(QUrl(url));
        if (address.isEmpty())
            throw Error(QStringLiteral("Paste a WTR-LAB book or chapter link."));
        return parseBook(address, metadata(page(address).body), chapters);
    }

    QList<Block> chapter(const QString &, QString &) override {
        throw Error(QStringLiteral("WTR-LAB chapters open online in the web reader. For offline reading, open an EPUB."));
    }
};
} // namespace sc::novels
