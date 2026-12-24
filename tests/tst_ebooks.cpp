// FB2 and MOBI books for the novel reader: their titles, authors, covers and
// chapters, windows-1251 and zipped FB2, PalmDOC with trailing entries, the
// books refused with a message, and the "On this device" source reading
// them by chapter. Fixtures: tests/fixtures/ebooks (make.py writes them).

#include "core/Epub.h"
#include "core/Html.h"
#include "core/Http.h"
#include "sources/local/Ebooks.h"
#include "sources/local/LocalSources.h"
#include "sources/novels/NovelSource.h"

#include <QFile>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTest>
#include <QUrl>

using namespace sc;
using namespace sc::local;

namespace {

QString fixturePath(const QString &name) { return QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/ebooks/") + name; }

QByteArray fixture(const QString &name) {
    QFile f(fixturePath(name));
    if (!f.open(QIODevice::ReadOnly))
        qFatal("missing fixture %s", qPrintable(name));
    return f.readAll();
}

QString textOf(const EbookChapter &chapter) { return QString::fromUtf8(chapter.html); }

// Record 0 of a PDB file starts at the first entry of its record list.
void setRecord0Field(QByteArray &book, int at, quint16 value) {
    const auto start = qsizetype(quint32(uchar(book[78])) << 24 | quint32(uchar(book[79])) << 16 | quint32(uchar(book[80])) << 8 | uchar(book[81]));
    book[start + at] = char(value >> 8);
    book[start + at + 1] = char(value & 0xFF);
}

} // namespace

class Ebooks : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() { QStandardPaths::setTestModeEnabled(true); }

    void kinds() {
        QVERIFY(isEbook(QStringLiteral("a.fb2")));
        QVERIFY(isEbook(QStringLiteral("A.FB2.ZIP")));
        QVERIFY(isEbook(QStringLiteral("b.mobi")));
        QVERIFY(isEbook(QStringLiteral("c.azw3")));
        QVERIFY(isEbook(QStringLiteral("d.prc")));
        QVERIFY(!isEbook(QStringLiteral("e.epub")));
        QVERIFY(!isEbook(QStringLiteral("f.cbz")));
    }

    void fb2() {
        const auto book = readFb2(fixture(QStringLiteral("book.fb2")));
        QCOMPARE(book.title, QStringLiteral("The Test Book"));
        QCOMPARE(book.author, QStringLiteral("Anna K. Writer"));
        QCOMPARE(book.description, QStringLiteral("A book for the tests.\n\nSecond line."));
        QVERIFY(book.cover.startsWith("\x89PNG"));
        QCOMPARE(book.coverSuffix, QStringLiteral("png"));
        // The book's title before the first section is no chapter; "Part
        // Two" has no text of its own; the footnotes are one chapter.
        QStringList titles;
        for (const auto &c : book.chapters)
            titles.append(c.title);
        QCOMPARE(titles, (QStringList{QStringLiteral("Chapter 1 The Start"), QStringLiteral("Chapter 2"), QStringLiteral("Part 3"),
                                      QStringLiteral("Notes")}));
        const auto first = textOf(book.chapters[0]);
        QVERIFY2(first.startsWith(QStringLiteral("<h2>Chapter 1 The Start</h2>")), qPrintable(first));
        QVERIFY(first.contains(QStringLiteral("<blockquote><p>An epigraph.</p><p><i>Someone</i></p></blockquote>")));
        QVERIFY(first.contains(QStringLiteral("<i>slanted</i> and <b>bold</b>.</p>")));
        QVERIFY(first.contains(QStringLiteral("<br>")));
        QVERIFY(!first.contains(QStringLiteral("The Test Book")));
        const auto second = textOf(book.chapters[1]);
        QVERIFY2(second.contains(QStringLiteral("<h3>A subtitle</h3><div><p>Line one</p><p>Line two</p></div>")), qPrintable(second));
        QVERIFY(!second.contains(QStringLiteral("Part Two")));
        QCOMPARE(textOf(book.chapters[2]), QStringLiteral("<p>A section without a title.</p>"));
        QCOMPARE(textOf(book.chapters[3]), QStringLiteral("<p><b>1</b></p><p>The footnote.</p>"));

        // For lists: no chapters, the rest the same.
        const auto meta = readFb2(fixture(QStringLiteral("book.fb2")), true);
        QCOMPARE(meta.title, book.title);
        QCOMPARE(meta.author, book.author);
        QCOMPARE(meta.cover, book.cover);
        QVERIFY(meta.chapters.isEmpty());
    }

    void linkedNotes() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QFile file(dir.filePath("notes.fb2"));
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write(R"(<FictionBook xmlns:l="http://www.w3.org/1999/xlink">
          <body><section><p>First <a l:href="#one">[1]</a> again <a l:href="#one">[1]</a>
          <a l:href="#absent">[2]</a><a l:href="https://example.invalid">outside</a></p></section></body>
          <body name="notes"><section id="one"><p>Green &amp; blue</p></section></body>
        </FictionBook>)");
        file.close();
        novels::SourceConfig config;
        config.key = QStringLiteral("local");
        config.engine = QStringLiteral("local");
        config.base = QStringLiteral("file://");
        auto source = createNovelSource(config);
        QString title;
        const auto list = source->chapter(QUrl::fromLocalFile(file.fileName()).toString() + "#ch=0", title);
        QVERIFY(!list.isEmpty());
        QCOMPARE(list.first().html.count("note:Green%20%26%20blue"), 2);
        QVERIFY(!list.first().html.contains("absent"));
        QVERIFY(!list.first().html.contains("https://"));
        QVERIFY(list.first().text.contains("[2]"));
    }

    // Pictures of a book are shown: one with no text of its own goes with
    // what follows, above its title.
    void pictures() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QByteArray png = QByteArray::fromBase64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==");
        novels::SourceConfig config;
        config.key = QStringLiteral("local");
        config.engine = QStringLiteral("local");
        config.base = QStringLiteral("file://");
        auto source = createNovelSource(config);
        const auto shape = [](const QList<novels::Block> &blocks) {
            QStringList out;
            for (const auto &b : blocks)
                out.append(b.kind != QLatin1String("image") ? b.text : b.above ? QStringLiteral("[above]") : QStringLiteral("[picture]"));
            return out.join(QLatin1Char('|'));
        };
        const auto kept = [&](const QList<novels::Block> &blocks) {
            return std::all_of(blocks.begin(), blocks.end(), [&](const novels::Block &b) {
                QFile file(QUrl(b.image).toLocalFile());
                return b.kind != QLatin1String("image") || (file.open(QIODevice::ReadOnly) && file.readAll() == png);
            });
        };

        QFile file(dir.filePath("art.fb2"));
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write(R"(<FictionBook xmlns:l="http://www.w3.org/1999/xlink">
          <body><section><image l:href="#map"/></section>
          <section><title><p>One</p></title><p>Before.</p><image l:href="#art"/><p>After.</p><image l:href="#gone"/></section>
          <section><title><p>Two</p></title><p>Words.</p></section></body>
          <binary id="map" content-type="image/png">)" + png.toBase64() + R"(</binary>
          <binary id="art" content-type="image/png">)" + png.toBase64() + R"(</binary></FictionBook>)");
        file.close();
        const auto fb2 = QUrl::fromLocalFile(file.fileName()).toString();
        QList<novels::ChapterRef> chapters;
        source->book(fb2, chapters);
        QCOMPARE(chapters.size(), 2);
        QString title;
        const auto one = source->chapter(chapters[0].url, title);
        QCOMPARE(title, QStringLiteral("One"));
        QCOMPARE(shape(one), QStringLiteral("[above]|Before.|[picture]|After."));
        QVERIFY(kept(one));
        QCOMPARE(shape(source->chapter(chapters[1].url, title)), QStringLiteral("Words."));

        // An EPUB, as SCANCORE itself writes them.
        EpubBook made;
        made.title = QStringLiteral("Art");
        made.illustrations.insert(QStringLiteral("https://example.invalid/a.png"), png);
        made.chapters.append({QStringLiteral("One"), QVariantList{QVariantMap{{"kind", "paragraph"}, {"text", "Words."}, {"html", "Words."}},
                                                                  QVariantMap{{"kind", "image"}, {"image", "https://example.invalid/a.png"}}}});
        QFile epub(dir.filePath("art.epub"));
        QVERIFY(epub.open(QIODevice::WriteOnly));
        epub.write(writeEpub(made));
        epub.close();
        chapters.clear();
        source->book(QUrl::fromLocalFile(epub.fileName()).toString(), chapters);
        QVERIFY(!chapters.isEmpty());
        const auto written = source->chapter(chapters.last().url, title);
        QCOMPARE(shape(written), QStringLiteral("Words.|[picture]"));
        QVERIFY(kept(written));

        // Publishers' pages: a picture in the title, one wrapped in SVG.
        const auto at = [](const HtmlNode &node) {
            const auto href = node.attr("xlink:href");
            return node.attr("src") + (href.isEmpty() ? node.attr("href") : href);
        };
        HtmlDocument page(QStringLiteral("<body><img src=\"a\"><h1><img src=\"b\">Title</h1><p>Text</p>"
                                         "<div><svg viewBox=\"0 0 1 1\"><image xlink:href=\"c\" width=\"600\"/></svg></div></body>"));
        const auto blocks = novels::textBlocks(page.body(), {}, {}, at, page.first(QStringLiteral("h1")));
        QCOMPARE(shape(blocks), QStringLiteral("[above]|[above]|Text|[picture]"));
        QCOMPARE(blocks.last().image, QStringLiteral("c"));
    }

    void fb2Cyrillic() {
        const auto raw = fixture(QStringLiteral("book-1251.fb2"));
        QVERIFY(!raw.contains(QStringLiteral("Глава").toUtf8())); // really windows-1251
        const auto book = readFb2(raw);
        QCOMPARE(book.title, QStringLiteral("Тестовая книга"));
        QCOMPARE(book.author, QStringLiteral("Анна К. Писатель"));
        QCOMPARE(book.chapters.size(), 4);
        QCOMPARE(book.chapters[0].title, QStringLiteral("Глава 1 The Start"));
        QVERIFY(textOf(book.chapters[0]).contains(QStringLiteral("Первый абзац, с буквами ёЁ «кавычками» и")));
    }

    void fb2Zip() {
        const auto book = readEbook(fixturePath(QStringLiteral("book.fb2.zip")));
        QCOMPARE(book.title, QStringLiteral("The Test Book"));
        QCOMPARE(book.chapters.size(), 4);
    }

    void fb2Broken() {
        QVERIFY_THROWS_EXCEPTION(Error, readFb2("<?xml version=\"1.0\"?><FictionBook><body><section><p>cut"));
    }

    void mobi() {
        const auto book = readMobi(fixture(QStringLiteral("book.mobi")));
        // EXTH's updated title over the header's; its author, description
        // and cover (the first image record).
        QCOMPARE(book.title, QStringLiteral("The MOBI Book (Updated)"));
        QCOMPARE(book.author, QStringLiteral("Mo Bi"));
        QCOMPARE(book.description, QStringLiteral("A MOBI for the tests."));
        QVERIFY(book.cover.startsWith("\x89PNG"));
        QCOMPARE(book.coverSuffix, QStringLiteral("png"));
        // The short title page goes with chapter one.
        QCOMPARE(book.chapters.size(), 3);
        QCOMPARE(book.chapters[0].title, QStringLiteral("Chapter One"));
        QCOMPARE(book.chapters[1].title, QStringLiteral("Chapter Two"));
        QCOMPARE(book.chapters[2].title, QStringLiteral("Part 3"));
        const auto one = textOf(book.chapters[0]);
        QVERIFY(one.contains(QStringLiteral("<h1>The MOBI Book</h1>")));
        QVERIFY(one.contains(QStringLiteral("<p>Ünïcödé — “quotes” ✓</p>")));
        // The character over the first record's end, whole (the multibyte
        // overlap and the trailing entry cut off).
        QVERIFY2(one.contains(QStringLiteral("xxx✓</p>")), qPrintable(one.right(40)));
        QVERIFY(!one.contains(QChar(0xFFFD)));
        const auto three = textOf(book.chapters[2]);
        QVERIFY(three.contains(QStringLiteral("sit29 amet29")));
        QVERIFY(three.trimmed().endsWith(QStringLiteral("</body></html>")));
        for (const auto &c : book.chapters)
            QVERIFY(!c.html.contains('\x82') && !c.html.contains('\x07'));

        const auto meta = readMobi(fixture(QStringLiteral("book.mobi")), true);
        QCOMPARE(meta.title, book.title);
        QVERIFY(meta.chapters.isEmpty());
    }

    void mobiRefused_data() {
        QTest::addColumn<int>("field");
        QTest::addColumn<int>("value");
        QTest::addColumn<QString>("message");
        QTest::newRow("drm") << 12 << 2 << QStringLiteral("DRM");
        QTest::newRow("huffman") << 0 << 17480 << QStringLiteral("Huffman");
        QTest::newRow("unknown") << 0 << 9 << QStringLiteral("compression 9");
    }
    void mobiRefused() {
        QFETCH(int, field);
        QFETCH(int, value);
        QFETCH(QString, message);
        auto data = fixture(QStringLiteral("book.mobi"));
        setRecord0Field(data, field, quint16(value));
        try {
            readMobi(data);
            QFAIL("no error");
        } catch (const Error &e) {
            QVERIFY2(e.message().contains(message), qPrintable(e.message()));
        }
        QVERIFY_THROWS_EXCEPTION(Error, readMobi("not a book"));
    }

    // The novels' "On this device" source: the book and its chapters by
    // "#ch=N" addresses, as text blocks with the heading as the title.
    void source() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        for (const auto name : {"book.fb2", "book.mobi"})
            QVERIFY(QFile::copy(fixturePath(QLatin1String(name)), dir.filePath(QLatin1String(name))));
        novels::SourceConfig config;
        config.key = QStringLiteral("local");
        config.engine = QStringLiteral("local");
        config.base = QStringLiteral("file://");
        auto source = createNovelSource(config);

        const auto url = QUrl::fromLocalFile(dir.filePath(QStringLiteral("book.fb2"))).toString();
        QList<novels::ChapterRef> chapters;
        const auto book = source->book(url, chapters);
        QCOMPARE(book.title, QStringLiteral("The Test Book"));
        QCOMPARE(book.author, QStringLiteral("Anna K. Writer"));
        QCOMPARE(book.chapterCount, 4);
        QVERIFY(book.cover.startsWith(QStringLiteral("file://")));
        QVERIFY(QFile::exists(QUrl(book.cover).toLocalFile()));
        QCOMPARE(chapters.size(), 4);
        QCOMPARE(chapters[1].url, url + QStringLiteral("#ch=1"));
        QCOMPARE(chapters[1].title, QStringLiteral("Chapter 2"));
        QCOMPARE(chapters[1].number, QStringLiteral("2"));

        QString title;
        const auto blocks = source->chapter(chapters[0].url, title);
        QCOMPARE(title, QStringLiteral("Chapter 1 The Start"));
        QStringList texts;
        for (const auto &b : blocks)
            texts.append(b.kind + QLatin1Char(':') + b.text);
        QVERIFY2(texts.contains(QStringLiteral("paragraph:The first paragraph, with slanted and bold.")), qPrintable(texts.join(u'|')));
        QVERIFY(!texts.join(u'|').contains(QStringLiteral("Chapter 1")));

        QVERIFY_THROWS_EXCEPTION(Error, source->chapter(url + QStringLiteral("#ch=9"), title));

        const auto mobiUrl = QUrl::fromLocalFile(dir.filePath(QStringLiteral("book.mobi"))).toString();
        chapters.clear();
        QCOMPARE(source->book(mobiUrl, chapters).title, QStringLiteral("The MOBI Book (Updated)"));
        QCOMPARE(chapters.size(), 3);
        const auto two = source->chapter(chapters[1].url, title);
        QCOMPARE(title, QStringLiteral("Chapter Two"));
        QVERIFY(two.size() >= 30);

        // A changed file is read again, not served from memory.
        QFile::remove(dir.filePath(QStringLiteral("book.fb2")));
        QVERIFY(QFile::copy(fixturePath(QStringLiteral("book-1251.fb2")), dir.filePath(QStringLiteral("book.fb2"))));
        QFile touched(dir.filePath(QStringLiteral("book.fb2")));
        QVERIFY(touched.open(QIODevice::ReadWrite));
        QVERIFY(touched.setFileTime(QDateTime::currentDateTime().addSecs(60), QFileDevice::FileModificationTime));
        touched.close();
        chapters.clear();
        QCOMPARE(source->book(url, chapters).title, QStringLiteral("Тестовая книга"));
    }
};

QTEST_GUILESS_MAIN(Ebooks)
#include "tst_ebooks.moc"
