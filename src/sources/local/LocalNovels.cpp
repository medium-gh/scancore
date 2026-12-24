#include "Ebooks.h"
#include "Local.h"
#include "LocalSources.h"

#include "core/Html.h"

#include <QCollator>
#include <QCryptographicHash>
#include <QDir>
#include <QFileInfo>
#include <QDateTime>
#include <QHash>
#include <QMutex>
#include <QSaveFile>
#include <QRegularExpression>
#include <QSet>
#include <QStandardPaths>
#include <QTemporaryFile>
#include <QUrl>
#include <QXmlStreamReader>

namespace sc::local {

namespace {

// An EPUB's package: what it says about itself and its reading order.
struct Epub {
    QString title;
    QString author;
    QString description;
    QString coverEntry;
    // Entry paths inside the archive, in reading order, with their titles
    // from the table of contents where it names them.
    QStringList spine;
    QHash<QString, QString> titles;
};

QString joinPath(const QString &dir, const QString &href) {
    const auto clean = QUrl::fromPercentEncoding(href.section(QLatin1Char('#'), 0, 0).toUtf8());
    return QDir::cleanPath(dir.isEmpty() ? clean : dir + QLatin1Char('/') + clean);
}

// Titles from an EPUB 3 contents page (<nav epub:type="toc">).
void readNav(const QString &archive, const QString &navPath, QHash<QString, QString> &titles) {
    const auto data = zipEntry(archive, navPath);
    if (data.isEmpty())
        return;
    HtmlDocument doc(data);
    const auto dir = QFileInfo(navPath).path() == QLatin1String(".") ? QString() : QFileInfo(navPath).path();
    for (const auto &link : doc.select(QStringLiteral("nav a[href]"))) {
        const auto entry = joinPath(dir, link.attr("href"));
        if (!titles.contains(entry) && !link.textTrim().isEmpty())
            titles.insert(entry, link.textTrim());
    }
}

// Titles from an EPUB 2 table of contents (toc.ncx).
void readNcx(const QString &archive, const QString &ncxPath, QHash<QString, QString> &titles) {
    QXmlStreamReader xml(zipEntry(archive, ncxPath));
    const auto dir = QFileInfo(ncxPath).path() == QLatin1String(".") ? QString() : QFileInfo(ncxPath).path();
    QString label;
    while (!xml.atEnd()) {
        xml.readNext();
        if (!xml.isStartElement())
            continue;
        if (xml.name() == QLatin1String("text"))
            label = xml.readElementText().simplified();
        else if (xml.name() == QLatin1String("content")) {
            const auto entry = joinPath(dir, xml.attributes().value(QStringLiteral("src")).toString());
            if (!titles.contains(entry) && !label.isEmpty())
                titles.insert(entry, label);
        }
    }
}

Epub readEpub(const QString &archive) {
    if (!QFileInfo::exists(archive))
        throw Error(QStringLiteral("%1 is no longer on this device.").arg(QDir::toNativeSeparators(archive)), 404);
    QString opfPath;
    {
        QXmlStreamReader xml(zipEntry(archive, QStringLiteral("META-INF/container.xml")));
        while (!xml.atEnd() && opfPath.isEmpty())
            if (xml.readNext() == QXmlStreamReader::StartElement && xml.name() == QLatin1String("rootfile"))
                opfPath = xml.attributes().value(QStringLiteral("full-path")).toString();
    }
    if (opfPath.isEmpty())
        throw Error(QStringLiteral("%1 is not an EPUB book.").arg(QFileInfo(archive).fileName()));
    const auto dir = QFileInfo(opfPath).path() == QLatin1String(".") ? QString() : QFileInfo(opfPath).path();

    Epub book;
    struct Item {
        QString href;
        QString type;
        QString properties;
    };
    QHash<QString, Item> manifest;
    QStringList spineIds;
    QString coverId, ncxId;
    QXmlStreamReader xml(zipEntry(archive, opfPath));
    while (!xml.atEnd()) {
        if (xml.readNext() != QXmlStreamReader::StartElement)
            continue;
        const auto name = xml.name();
        const auto a = xml.attributes();
        if (name == QLatin1String("title") && book.title.isEmpty())
            book.title = xml.readElementText().simplified();
        else if (name == QLatin1String("creator") && book.author.isEmpty())
            book.author = xml.readElementText().simplified();
        else if (name == QLatin1String("description") && book.description.isEmpty())
            book.description = HtmlDocument(xml.readElementText()).root().textTrim();
        else if (name == QLatin1String("meta") && a.value(QStringLiteral("name")) == QLatin1String("cover"))
            coverId = a.value(QStringLiteral("content")).toString();
        else if (name == QLatin1String("item"))
            manifest.insert(a.value(QStringLiteral("id")).toString(),
                            {joinPath(dir, a.value(QStringLiteral("href")).toString()), a.value(QStringLiteral("media-type")).toString(),
                             a.value(QStringLiteral("properties")).toString()});
        else if (name == QLatin1String("spine"))
            ncxId = a.value(QStringLiteral("toc")).toString();
        else if (name == QLatin1String("itemref"))
            spineIds.append(a.value(QStringLiteral("idref")).toString());
    }
    for (auto it = manifest.begin(); it != manifest.end(); ++it) {
        if (it->properties.contains(QLatin1String("cover-image")) || (book.coverEntry.isEmpty() && it.key() == coverId))
            book.coverEntry = it->href;
        if (it->properties.contains(QLatin1String("nav")))
            readNav(archive, it->href, book.titles);
    }
    if (manifest.contains(ncxId))
        readNcx(archive, manifest.value(ncxId).href, book.titles);
    for (const auto &id : spineIds) {
        const auto item = manifest.value(id);
        if (!item.href.isEmpty() && (item.type.contains(QLatin1String("html")) || item.type.isEmpty()))
            book.spine.append(item.href);
    }
    if (book.title.isEmpty())
        book.title = titleFrom(archive);
    return book;
}

QString coverUrl(const QString &archive, const Epub &book) {
    if (book.coverEntry.isEmpty())
        return {};
    const auto file = cacheFile(archive, QStringLiteral("cover.") + QFileInfo(book.coverEntry).suffix());
    if (!QFileInfo::exists(file)) {
        const auto data = zipEntry(archive, book.coverEntry);
        QSaveFile out(file);
        if (data.isEmpty() || !out.open(QIODevice::WriteOnly) || out.write(data) != data.size() || !out.commit())
            return {};
    }
    return QUrl::fromLocalFile(file).toString();
}

// XHTML closes empty elements at once (<title/>), which HTML reads as left
// open: everything after it would be part of the title.
QByteArray closedTags(const QByteArray &xhtml) {
    static const QRegularExpression empty(QStringLiteral(R"(<([A-Za-z][\w:.-]*)((?:\s[^<>]*?)?)\s*/>)"));
    static const QSet<QString> single{
        QStringLiteral("area"), QStringLiteral("base"),  QStringLiteral("br"),     QStringLiteral("col"),
        QStringLiteral("hr"),   QStringLiteral("img"),   QStringLiteral("input"),  QStringLiteral("link"),
        QStringLiteral("meta"), QStringLiteral("param"), QStringLiteral("source"), QStringLiteral("wbr")};
    const auto text = QString::fromLatin1(xhtml); // byte for byte
    QString out;
    qsizetype from = 0;
    for (auto it = empty.globalMatch(text); it.hasNext();) {
        const auto m = it.next();
        if (single.contains(m.captured(1).toLower()))
            continue;
        out += text.mid(from, m.capturedStart() - from) + QStringLiteral("<%1%2></%1>").arg(m.captured(1), m.captured(2));
        from = m.capturedEnd();
    }
    return from ? (out + text.mid(from)).toLatin1() : xhtml;
}

QString pictureName(const HtmlNode &node) {
    for (const char *attr : {"recindex", "src", "xlink:href", "href"})
        if (const auto name = node.attr(attr).trimmed(); !name.isEmpty())
            return name.startsWith(QLatin1String("data:")) ? QString() : name;
    return {};
}

// A picture of a book, kept beside its cover while the book is read.
QString pictureFile(const QString &path, const QString &name) {
    const auto type = QFileInfo(name).suffix().toLower();
    static const QSet<QString> known{QStringLiteral("jpg"),  QStringLiteral("jpeg"), QStringLiteral("png"), QStringLiteral("gif"),
                                     QStringLiteral("webp"), QStringLiteral("svg"),  QStringLiteral("bmp")};
    return cacheFile(path, QStringLiteral("picture-") +
                               QString::fromLatin1(QCryptographicHash::hash(name.toUtf8(), QCryptographicHash::Sha1).toHex().left(16)) +
                               QLatin1Char('.') + (known.contains(type) ? type : QStringLiteral("img")));
}

bool keepPicture(const QString &file, const QByteArray &data) {
    QSaveFile out(file);
    return !data.isEmpty() && out.open(QIODevice::WriteOnly) && out.write(data) == data.size() && out.commit();
}

// FB2 and MOBI books are read whole (a few MB at most), so the last ones
// opened stay in memory while their chapters are read one by one.
struct CachedEbook {
    QString path;
    QDateTime modified;
    Ebook book;
};
QMutex g_ebooksLock;
QList<CachedEbook> g_ebooks;

Ebook ebookAt(const QString &path) {
    if (!QFileInfo::exists(path))
        throw Error(QStringLiteral("%1 is no longer on this device.").arg(QDir::toNativeSeparators(path)), 404);
    const auto modified = QFileInfo(path).lastModified();
    {
        QMutexLocker lock(&g_ebooksLock);
        for (int i = 0; i < g_ebooks.size(); ++i)
            if (g_ebooks[i].path == path && g_ebooks[i].modified == modified) {
                g_ebooks.move(i, 0);
                return g_ebooks.first().book;
            }
    }
    auto book = readEbook(path);
    if (book.title.isEmpty())
        book.title = titleFrom(path);
    QMutexLocker lock(&g_ebooksLock);
    g_ebooks.prepend({path, modified, book});
    while (g_ebooks.size() > 3)
        g_ebooks.removeLast();
    return book;
}

QString ebookCover(const QString &path, const Ebook &book) {
    if (book.cover.isEmpty())
        return {};
    const auto file = cacheFile(path, QStringLiteral("cover.") + book.coverSuffix);
    if (!QFileInfo::exists(file)) {
        QSaveFile out(file);
        if (!out.open(QIODevice::WriteOnly) || out.write(book.cover) != book.cover.size() || !out.commit())
            return {};
    }
    return QUrl::fromLocalFile(file).toString();
}

// Keep encoded slashes in Android document IDs when stripping a chapter.
QString bookPath(const QUrl &url) {
    return url.isLocalFile() ? url.toLocalFile() : url.toString(QUrl::RemoveFragment | QUrl::FullyEncoded);
}

QList<Entry> bookFiles() {
    QList<Entry> files;
    const auto collect = [&](const Entry &entry) {
        if (!entry.dir && (isEpub(entry.name) || isEbook(entry.name)))
            files.append(entry);
    };
    for (const auto &root : folders()) {
        for (const auto &entry : entries(root)) {
            if (entry.dir) {
                for (const auto &child : entries(entry.path))
                    collect(child);
            } else {
                collect(entry);
            }
        }
    }
    QCollator collator;
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(files.begin(), files.end(), [&](const Entry &a, const Entry &b) { return collator.compare(a.name, b.name) < 0; });
    return files;
}

Epub listedEpub(QString &path, const QString &name) {
    try {
        return readEpub(path);
    } catch (const Error &) {
        // Some providers return a pipe. Only fall back to a private copy
        // when the ZIP reader couldn't read the document directly.
        QFile input(path);
        if (!path.startsWith(QLatin1String("content://")) || !input.open(QIODevice::ReadOnly))
            throw;
        const auto dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/books");
        path = QUrl(importEpub(input, name, dir)).toLocalFile();
        return readEpub(path);
    }
}

class LocalNovelSource : public novels::Source {
public:
    using novels::Source::Source;

    bool owns(const QUrl &url) const override {
        return url.isLocalFile() || url.scheme() == QLatin1String("content");
    }

    // Books in the chosen folders and one folder below.
    QList<novels::Book> search(const QString &query) override {
        const auto words = query.toLower().split(QLatin1Char(' '), Qt::SkipEmptyParts);
        QList<novels::Book> out;
        for (const auto &file : bookFiles()) {
            auto path = file.path;
            const auto title = titleFrom(file.name);
            const auto lower = title.toLower();
            if (!std::all_of(words.begin(), words.end(), [&](const QString &w) { return lower.contains(w); }))
                continue;
            novels::Book book;
            book.source = key();
            book.title = title;
            try {
                if (isEbook(file.name)) {
                    const auto ebook = readEbook(path, true);
                    if (!ebook.title.isEmpty())
                        book.title = ebook.title;
                    book.author = ebook.author;
                    book.cover = ebookCover(path, ebook);
                } else {
                    const auto epub = listedEpub(path, file.name);
                    book.title = epub.title;
                    book.author = epub.author;
                    book.cover = coverUrl(path, epub);
                    book.chapterCount = int(epub.spine.size());
                }
            } catch (const Error &) {
            }
            book.url = path.startsWith(QLatin1String("content://")) ? path : QUrl::fromLocalFile(path).toString();
            out.append(book);
        }
        return out;
    }

    novels::Book book(const QString &url, QList<novels::ChapterRef> &chapters) override {
        const auto path = bookPath(QUrl(url));
        if (isEbook(path)) {
            const auto ebook = ebookAt(path);
            for (int i = 0; i < ebook.chapters.size(); ++i) {
                novels::ChapterRef ref;
                ref.url = url + QStringLiteral("#ch=%1").arg(i);
                ref.title = ebook.chapters[i].title;
                ref.number = QString::number(i + 1);
                chapters.append(ref);
            }
            novels::Book book;
            book.source = key();
            book.url = url;
            book.title = ebook.title;
            book.author = ebook.author;
            book.description = ebook.description;
            book.cover = ebookCover(path, ebook);
            book.chapterCount = int(chapters.size());
            return book;
        }
        const auto epub = readEpub(path);
        int untitled = 0;
        for (const auto &entry : epub.spine) {
            novels::ChapterRef ref;
            ref.url = url + QLatin1Char('#') + QString::fromLatin1(QUrl::toPercentEncoding(entry));
            ref.title = epub.titles.value(entry);
            if (ref.title.isEmpty())
                ref.title = QStringLiteral("Part %1").arg(++untitled);
            ref.number = QString::number(chapters.size() + 1);
            chapters.append(ref);
        }
        novels::Book book;
        book.source = key();
        book.url = url;
        book.title = epub.title;
        book.author = epub.author;
        book.description = epub.description;
        book.cover = coverUrl(path, epub);
        book.chapterCount = int(chapters.size());
        return book;
    }

    QList<novels::Block> chapter(const QString &url, QString &title) override {
        const QUrl parsed(url);
        const auto path = bookPath(parsed);
        const auto entry = QUrl::fromPercentEncoding(parsed.fragment(QUrl::FullyEncoded).toUtf8());
        QByteArray data;
        QHash<QString, QString> notes;
        if (isEbook(path)) {
            const auto ebook = ebookAt(path);
            const int index = entry.startsWith(QLatin1String("ch=")) ? entry.mid(3).toInt() : -1;
            if (index < 0 || index >= ebook.chapters.size())
                throw Error(QStringLiteral("This part of %1 could not be read.").arg(QFileInfo(path).fileName()));
            data = ebook.chapters[index].html;
            notes = ebook.notes;
        } else {
            data = closedTags(zipEntry(path, entry));
        }
        if (data.isEmpty())
            throw Error(QStringLiteral("This part of %1 could not be read.").arg(QFileInfo(path).fileName()));
        HtmlDocument doc(data);
        // The first heading is the chapter's title, shown above the text.
        HtmlNode heading;
        for (const auto &node : doc.select(QStringLiteral("h1, h2, h3"))) {
            if (const auto words = node.textTrim(); !words.isEmpty()) {
                heading = node;
                title = words;
                break;
            }
        }
        // Only fragments in the current EPUB document. Never resolve arbitrary links.
        if (!isEbook(path)) {
            for (const auto &node : doc.select(QStringLiteral("aside[id], [role=doc-footnote][id]"))) {
                if (node.attr("role") == "doc-footnote" || node.attr("epub:type") == "footnote")
                    notes.insert(node.attr("id"), node.textTrim().left(4096));
            }
        }
        // Its pictures: each is taken out of the book the first time.
        const auto folder = QFileInfo(entry).path() == QLatin1String(".") ? QString() : QFileInfo(entry).path();
        if (isEbook(path)) {
            QStringList missing;
            for (const auto &node : doc.select(QStringLiteral("img")))
                if (const auto name = pictureName(node); !name.isEmpty() && !QFileInfo::exists(pictureFile(path, name)))
                    missing.append(name);
            const auto found = bookPictures(path, missing);
            for (auto it = found.begin(); it != found.end(); ++it)
                keepPicture(pictureFile(path, it.key()), it.value());
        }
        const auto picture = [&](const HtmlNode &node) -> QString {
            auto name = pictureName(node);
            // (A character that is a picture, in the middle of a line.)
            if (name.isEmpty() || node.attr("class").contains(QLatin1String("gaiji")))
                return {};
            if (!isEbook(path))
                name = joinPath(folder, name);
            const auto file = pictureFile(path, name);
            if (!QFileInfo::exists(file) && (isEbook(path) || !keepPicture(file, zipEntry(path, name))))
                return {};
            return QUrl::fromLocalFile(file).toString();
        };
        return novels::textBlocks(doc.body(), notes, {}, picture, heading);
    }
};

} // namespace

QString importEpub(QIODevice &input, const QString &name, const QString &directory) {
    QDir dir(directory);
    QTemporaryFile file(dir.filePath(QStringLiteral("import-XXXXXX")));
    if (!dir.mkpath(QStringLiteral(".")) || !file.open())
        throw Error(QObject::tr("Could not create a copy of this book."));

    // Providers can return a pipe with no known size or seek support.
    QCryptographicHash hash(QCryptographicHash::Sha256);
    QByteArray block(256 * 1024, Qt::Uninitialized);
    for (;;) {
        const auto n = input.read(block.data(), block.size());
        if (n < 0)
            throw Error(QObject::tr("Could not read the selected book."));
        if (!n)
            break;
        if (file.write(block.constData(), n) != n)
            throw Error(QObject::tr("Could not copy the book. Check free space."));
        hash.addData(QByteArrayView(block.constData(), n));
    }
    if (!file.flush())
        throw Error(QObject::tr("Could not save the book."));
    file.close();

    // Never use a provider's display name as a path. Identical imports
    // share one copy, while different books with the same name stay separate.
    const auto key = QString::fromLatin1(hash.result().toHex());
    auto base = QFileInfo(name).completeBaseName().left(60).trimmed();
    if (base.isEmpty())
        base = QStringLiteral("Book");
    const auto path = dir.filePath(key + QLatin1Char('/') + base + QStringLiteral(".epub"));
    if (!QFileInfo::exists(path)) {
        if (zipEntry(file.fileName(), QStringLiteral("META-INF/container.xml")).isEmpty())
            throw Error(QObject::tr("The selected file is not an EPUB book."));
        if (!dir.mkpath(key) || !file.rename(path))
            throw Error(QObject::tr("Could not save the book."));
        file.setAutoRemove(false);
    }
    return QUrl::fromLocalFile(path).toString();
}

std::unique_ptr<novels::Source> createNovelSource(const novels::SourceConfig &config) {
    return std::make_unique<LocalNovelSource>(config);
}

} // namespace sc::local
