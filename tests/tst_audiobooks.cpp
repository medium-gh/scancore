#include "app/SleepTimer.h"
#include "app/SoundFocus.h"
#include "sources/local/AudioTags.h"
#include "sources/local/BookFiles.h"

#include <QBuffer>
#include <QDir>
#include <QFile>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>
#include <QtEndian>

using namespace sc;
using namespace sc::local;

namespace {

constexpr qint64 kMB = 1024 * 1024;

BookFile file(const QString &path, qint64 size = kMB) { return {path, path.section(QLatin1Char('/'), -1), size, 1}; }

// "Author/Book/01.mp3" and so on, as a folder that was scanned.
BookFolder shelf(const QList<BookFile> &files, const QString &path = QStringLiteral("/books")) {
    BookFolder out;
    out.path = path;
    out.name = path.section(QLatin1Char('/'), -1);
    QMap<QString, QList<BookFile>> inner;
    for (const auto &f : files) {
        const auto rest = f.path.mid(path.size() + 1);
        if (rest.contains(QLatin1Char('/')))
            inner[rest.section(QLatin1Char('/'), 0, 0)].append(f);
        else
            out.files.append(f);
    }
    for (auto it = inner.cbegin(); it != inner.cend(); ++it)
        out.folders.append(shelf(it.value(), path + QLatin1Char('/') + it.key()));
    return out;
}

BookFolder laid(const QStringList &paths) {
    QList<BookFile> files;
    for (const auto &path : paths)
        files.append(file(QStringLiteral("/books/") + path));
    return shelf(files);
}

// "Dune: 3" for each book: its name and how many files.
QStringList said(const QList<BookGroup> &books) {
    QStringList out;
    for (const auto &book : books)
        out.append(QStringLiteral("%1: %2").arg(book.name).arg(book.files.size()));
    out.sort();
    return out;
}

} // namespace

class AudiobookTests : public QObject {
    Q_OBJECT

private slots:
    // Folders that are the discs of one book.
    void discs() {
        QVERIFY(looksLikeDiscs({"CD 1", "CD 2"}));
        QVERIFY(looksLikeDiscs({"cd01", "CD02"}));
        QVERIFY(looksLikeDiscs({"Disc 1", "Disk 2"}));
        QVERIFY(looksLikeDiscs({"Dune - CD 1", "Dune - CD 2"}));
        QVERIFY(looksLikeDiscs({"CD 1 - The Beginning", "CD 2 - The End"}));
        QVERIFY(looksLikeDiscs({"Part 1", "Part 2 of 3", "Part 3"}));
        QVERIFY(looksLikeDiscs({"Teil 4"}));
        QVERIFY(looksLikeDiscs({"Side A", "Side B"}));
        QVERIFY(looksLikeDiscs({"1", "2", "03"}));
        QVERIFY(looksLikeDiscs({QStringLiteral("Диск 1"), QStringLiteral("Диск 2")}));
        QVERIFY(!looksLikeDiscs({}));
        QVERIFY(!looksLikeDiscs({"Dune", "Emma"}));
        QVERIFY(!looksLikeDiscs({"1984"}));
        QVERIFY(!looksLikeDiscs({"CD 1", "Extras"}));
        QVERIFY(!looksLikeDiscs({"Dune CD 1", "Emma CD 1"}));
        QVERIFY(!looksLikeDiscs({"Dune 1", "Dune 2"}));
        // Two books of one story.
        QVERIFY(!looksLikeDiscs({"Part 1 - The Beginning", "Part 2 - The Escape"}));
        QVERIFY(!looksLikeDiscs({"Acd 1", "Acd 2"}));
    }

    // Which files are one book.
    void grouping() {
        // An author with two books, one of them on discs, and a single file.
        const auto mixed = laid({"Ann/Dune/1.mp3", "Ann/Dune/2.mp3", "Ann/Emma/CD 1/1.mp3", "Ann/Emma/CD 2/1.mp3", "Ann/Emma/CD 2/2.mp3", "Solo.m4b"});
        const auto books = groupBooks(mixed);
        QCOMPARE(said(books), (QStringList{"Dune: 2", "Emma: 3", "Solo.m4b: 1"}));
        // The folder chosen is a shelf: files beside folders are books too.
        QCOMPARE(said(groupBooks(laid({"Dune/1.mp3", "a.mp3", "b.mp3", "c.mp3"}))), (QStringList{"Dune: 1", "a.mp3: 1", "b.mp3: 1", "c.mp3: 1"}));
        // Unless it is the book's own.
        QCOMPARE(said(groupBooks(laid({"1.mp3", "2.mp3"}))), QStringList{"books: 2"});
        QCOMPARE(said(groupBooks(laid({"CD 1/1.mp3", "CD 2/1.mp3"}))), QStringList{"books: 2"});
        // Whole books beside each other, by their kind or their size.
        QCOMPARE(said(groupBooks(laid({"Ann/One.m4b", "Ann/Two.m4b"}))), (QStringList{"One.m4b: 1", "Two.m4b: 1"}));
        QCOMPARE(said(groupBooks(shelf(QList<BookFile>{file("/books/Ann/One.mp3", 300 * kMB), file("/books/Ann/Two.mp3", 300 * kMB)}))),
                 (QStringList{"One.mp3: 1", "Two.mp3: 1"}));
        // Many small files and one large are one book.
        QCOMPARE(said(groupBooks(shelf(QList<BookFile>{file("/books/Ann/1.mp3"), file("/books/Ann/2.mp3"), file("/books/Ann/3.mp3", 300 * kMB)}))),
                 QStringList{"Ann: 3"});
        QVERIFY(groupBooks(laid(QStringList())).isEmpty());
    }

    // A wrong guess put right, and guesses that stay.
    void choices() {
        const auto tales = laid({"Tales/One.mp3", "Tales/Two.mp3", "Tales/Three.mp3", "Dune/1.mp3"});
        QCOMPARE(said(groupBooks(tales)), (QStringList{"Dune: 1", "Tales: 3"}));
        BookChoices split;
        split.shape.insert(placeKey("/books/Tales"), "split");
        const auto apart = groupBooks(tales, split);
        QCOMPARE(said(apart), (QStringList{"Dune: 1", "One.mp3: 1", "Three.mp3: 1", "Two.mp3: 1"}));
        // Each offers to be one with the rest again; one alone does not.
        for (const auto &book : apart)
            QCOMPARE(book.joins, book.name.endsWith(QLatin1String(".mp3")) ? QStringLiteral("/books/Tales") : QString());

        const auto parts = laid({"Saga/Part 1 - Away/1.mp3", "Saga/Part 2 - Home/1.mp3"});
        const auto two = groupBooks(parts);
        QCOMPARE(said(two), (QStringList{"Part 1 - Away: 1", "Part 2 - Home: 1"}));
        QCOMPARE(two.first().joins, QStringLiteral("/books/Saga"));
        BookChoices join;
        join.shape.insert(placeKey("/books/Saga"), "join");
        QCOMPARE(said(groupBooks(parts, join)), QStringList{"Saga: 2"});

        // Files that come later: a begun book stays what it was.
        BookChoices begun;
        begun.begun.insert(placeKey("/books/Tales"));
        QCOMPARE(said(groupBooks(laid({"Tales/One.mp3", "Tales/More/1.mp3", "Tales/Extra/1.mp3"}), begun)), QStringList{"Tales: 3"});
        begun.begun = {placeKey("/books/Ann/One.mp3")};
        QCOMPARE(said(groupBooks(laid({"Ann/One.mp3", "Ann/Two.mp3", "Ann/Three.mp3"}), begun)), (QStringList{"One.mp3: 1", "Three.mp3: 1", "Two.mp3: 1"}));
    }

    // From the disk: natural order, folders before loose files, a folder of
    // another kind left out, a picture found.
    void scanning() {
        QTemporaryDir dir;
        const auto put = [&](const QString &path) {
            QDir(dir.path()).mkpath(QFileInfo(path).path());
            QFile out(dir.filePath(path));
            QVERIFY(out.open(QIODevice::WriteOnly));
            out.write("sound");
        };
        for (const auto *path : {"Dune/10.mp3", "Dune/2.mp3", "Dune/1.mp3", "Dune/cover.jpg", "Dune/notes.txt", "Dune/._1.mp3", "Emma/CD 2/1.mp3", "Emma/CD 10/1.mp3",
                                 "Emma/CD 1/1.mp3", "Emma/end.mp3", "Music/Song.mp3", "Music/Tale.m4b", "Empty/readme.txt"})
            put(QString::fromLatin1(path));
        QSet<QString> seen;
        const auto root = scanBooks(dir.path(), {placeKey(dir.filePath("Music"))}, seen);
        const auto books = groupBooks(root);
        QCOMPARE(said(books), (QStringList{"Dune: 3", "Emma: 4"}));
        const auto names = [&](const QString &name) {
            QStringList out;
            for (const auto &book : books)
                if (book.name == name)
                    for (const auto &f : book.files)
                        out.append((f.folder.isEmpty() ? QString() : f.folder + QLatin1Char('/')) + f.name);
            return out;
        };
        QCOMPARE(names("Dune"), (QStringList{"1.mp3", "2.mp3", "10.mp3"}));
        QCOMPARE(names("Emma"), (QStringList{"CD 1/1.mp3", "CD 2/1.mp3", "CD 10/1.mp3", "end.mp3"}));
        QVERIFY(books.first().art.endsWith(QLatin1String("Dune/cover.jpg")));
        // The same folder again gives nothing twice.
        QVERIFY(scanBooks(dir.filePath("Dune"), {}, seen).empty());
        // A folder of music: only what is always a book.
        QCOMPARE(said(groupBooks(scanBooks(dir.filePath("Music"), {}, seen, true))), QStringList{"Tale.m4b: 1"});
    }

    void places() {
        QCOMPARE(placeKey("content://com.android.externalstorage.documents/tree/primary%3ABooks"),
                 placeKey("content://com.android.externalstorage.documents/tree/primary%3ABooks/document/primary%3ABooks"));
        const auto books = placeKey("content://com.android.externalstorage.documents/tree/primary%3ABooks");
        QVERIFY(isWithin(placeKey("content://com.android.externalstorage.documents/tree/primary%3A/document/primary%3ABooks%2FDune"), books));
        QVERIFY(!isWithin(placeKey("content://com.android.externalstorage.documents/tree/primary%3A/document/primary%3ABooks%20Two"), books));
        QVERIFY(isWithin(placeKey("/a/b/c"), placeKey("/a/b/")));
        QVERIFY(isWithin(placeKey("/a"), placeKey("/")));
        QVERIFY(!isWithin(placeKey("/a/bc"), placeKey("/a/b")));
        QVERIFY(!isWithin(placeKey("/a"), {}));
        QCOMPARE(folderName("content://x/tree/primary%3AMusic%2FAlbum"), QStringLiteral("Album"));
        QCOMPARE(folderName("D:/Books/"), QStringLiteral("Books"));
    }

    // An iPhone gives the app's own folder a new address with every update.
    void movedHome() {
        const QString before = "/private/var/mobile/Containers/Data/Application/0A1B-22/Documents/Books/Dune.m4b";
        QCOMPARE(underHome(before, "/var/mobile/Containers/Data/Application/77-FF"),
                 QStringLiteral("/var/mobile/Containers/Data/Application/77-FF/Documents/Books/Dune.m4b"));
        QCOMPARE(underHome("/var/mobile/Containers/Data/Application/0A1B-22", "~"), QStringLiteral("~"));
        const QString cloud = "/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/Books";
        QCOMPARE(underHome(cloud, "~"), cloud);
    }

    // A moved book is known by its files; one whose size is not said is not.
    void prints() {
        const auto one = printOf({file("/a/1.mp3", 10), file("/a/2.mp3", 20)});
        QCOMPARE(printOf({file("/b/1.mp3", 10), file("/b/2.mp3", 20)}), one);
        QVERIFY(printOf({file("/b/1.mp3", 10), file("/b/2.mp3", 21)}) != one);
        QVERIFY(printOf({file("/b/2.mp3", 20), file("/b/1.mp3", 10)}) != one);
        QVERIFY(printOf({file("/a/1.mp3", -1)}).isEmpty());
        QVERIFY(printOf({}).isEmpty());
    }

    // Chapters as odd files have them.
    void chapters() {
        const auto starts = [](const QList<BookChapter> &list) {
            QStringList out;
            for (const auto &c : list)
                out.append(QStringLiteral("%1 %2").arg(c.start).arg(c.title).trimmed());
            return out;
        };
        QCOMPARE(starts(cleanChapters({{40, "Storm"}, {0, " Low  Tide "}, {20, ""}, {20, "Boats"}, {-5, "Before"}, {70, "After"}}, 60)),
                 (QStringList{"0 Low Tide", "20 Boats", "40 Storm"}));
        // The first begins with the file.
        QCOMPARE(starts(cleanChapters({{1.5, "One"}, {30, "Two"}}, 60)), (QStringList{"0 One", "30 Two"}));
        QCOMPARE(starts(cleanChapters({{0, "One"}, {0.01, "Same"}, {std::nan(""), "None"}}, 0)), QStringList{"0 One"});
        QCOMPARE(starts(cleanChapters({}, 60)), QStringList{"0"});
        QCOMPARE(starts(cleanChapters({{99, "Past"}}, 60)), QStringList{"0"});
    }

    // Twenty seconds on and back, across the files of a book.
    void jumping() {
        const QList<double> lengths{100, 50, 200};
        QCOMPARE(movedBy(lengths, {0, 10}, 20), (BookPlace{0, 30}));
        QCOMPARE(movedBy(lengths, {0, 10}, -20), (BookPlace{0, 0}));
        // On: never past the start of the next file.
        QCOMPARE(movedBy(lengths, {0, 90}, 20), (BookPlace{1, 0}));
        QCOMPARE(movedBy(lengths, {1, 5}, -20), (BookPlace{0, 85}));
        QCOMPARE(movedBy(lengths, {2, 5}, -100), (BookPlace{1, 0}));
        // It does not end the book.
        QCOMPARE(movedBy(lengths, {2, 190}, 20), (BookPlace{2, 198}));
        QCOMPARE(movedBy(lengths, {2, 199}, 20), (BookPlace{2, 199}));
        // A length that is not known.
        QCOMPARE(movedBy({0, 50}, {0, 500}, 20), (BookPlace{0, 520}));
        QCOMPARE(movedBy({0, 50}, {1, 5}, -20), (BookPlace{1, 0}));

        QCOMPARE(partHeard(lengths, {0, 0}), 0.0);
        QCOMPARE(partHeard(lengths, {1, 25}), 125.0 / 350);
        QCOMPARE(partHeard(lengths, {2, 500}), 1.0);
        QCOMPARE(partHeard({0, 0, 0, 0}, {2, 40}), 0.5);
        QCOMPARE(partHeard({}, {0, 40}), 0.0);
    }

    // The files beside this, as they are told apart and read.
    void files() {
        const QString dir = QStringLiteral(FIXTURES "/audiobooks");
        QSet<QString> seen;
        auto root = groupBooks(scanBooks(dir + "/books", {}, seen));
        QCOMPARE(said(root), (QStringList{"A Long Walk: 3", "Cut Short.m4b: 1", "Noise.m4b: 1", "The Harbour.m4b: 1", "Two Discs: 3"}));
        const auto harbour = readAudioTags(dir + "/books/The Harbour.m4b", "The Harbour.m4b", true);
        QCOMPARE(harbour.title, QStringLiteral("The Harbour"));
        QCOMPARE(harbour.artists, QStringList{"Ada Example"});
        QCOMPARE(harbour.duration, 60.0);
        QVERIFY(harbour.art.startsWith("\x89PNG"));
        QVERIFY(readAudioTags(dir + "/books/The Harbour.m4b", "The Harbour.m4b", false).art.isEmpty());
        QCOMPARE(readAudioTags(dir + "/books/A Long Walk/Walk 2.mp3", "Walk 2.mp3", false).duration, 12.024);
        QVERIFY(readAudioTags(dir + "/books/Damaged/Noise.m4b", "Noise.m4b", true).title.isEmpty());
        QCOMPARE(readAudioTags(dir + "/books/Damaged/Cut Short.m4b", "Cut Short.m4b", true).duration, 90.0);
        QVERIFY(isBookFile("x.M4B"));
        QVERIFY(!isAudio("x.m4b"));
    }

    // The tables of a long book are stepped over, whatever their size, and a
    // file cut off inside them says what came before.
    void longMp4() {
        const auto atom = [](const QByteArray &type, const QByteArray &body) {
            QByteArray size(4, 0);
            qToBigEndian(quint32(body.size() + 8), size.data());
            return size + type + body;
        };
        QByteArray mvhd(100, 0);
        qToBigEndian<quint32>(1000, mvhd.data() + 12);
        qToBigEndian<quint32>(360000000, mvhd.data() + 16); // 100 hours
        const auto title = atom("\xa9nam", atom("data", QByteArray(8, 0) + "Long"));
        const auto udta = atom("udta", atom("meta", QByteArray(4, 0) + atom("hdlr", QByteArray(25, 0)) + atom("ilst", title)));
        const auto whole = atom("moov", atom("mvhd", mvhd) + atom("trak", QByteArray(40 * kMB, 1)) + udta);
        const auto read = [](QByteArray data) {
            QBuffer buffer(&data);
            buffer.open(QIODevice::ReadOnly);
            return readAudioTags(buffer, "a.m4b", true);
        };
        QCOMPARE(read(whole).title, QStringLiteral("Long"));
        QCOMPARE(read(whole).duration, 360000.0);
        const auto cut = read(whole.left(20 * kMB));
        QVERIFY(cut.title.isEmpty());
        QCOMPARE(cut.duration, 360000.0);
        QVERIFY(read(whole.left(20)).title.isEmpty());
    }

    // Its clock stands while nothing plays.
    void sleepTimer() {
        SleepTimer timer;
        QSignalSpy over(&timer, &SleepTimer::over);
        QCOMPARE(timer.mode(), QStringLiteral("off"));
        timer.set(1);
        QCOMPARE(timer.mode(), QStringLiteral("minutes"));
        QTest::qWait(60);
        QCOMPARE(timer.left(), 60000);
        timer.setRunning(true);
        QTest::qWait(60);
        const auto left = timer.left();
        QVERIFY(left < 60000 && left > 59000);
        timer.setRunning(false);
        const auto stood = timer.left();
        QTest::qWait(60);
        QCOMPARE(timer.left(), stood);
        timer.set(-1);
        QVERIFY(timer.atChapterEnd());
        QCOMPARE(timer.left(), 0);
        QCOMPARE(timer.endsAt(), 0);
        timer.set(0);
        QCOMPARE(over.size(), 0);
    }

    // A book, a song and a voice take turns; a video gives them back.
    void turns() {
        QObject song, book, voice, video;
        QStringList heard;
        auto *focus = SoundFocus::instance();
        const auto set = [&](QObject *who, SoundFocus::Kind kind, bool on, const QString &name) {
            focus->set(who, kind, on, [&heard, name] { heard.append(name + " off"); }, [&heard, name] { heard.append(name + " on"); });
        };
        set(&song, SoundFocus::Song, true, "song");
        set(&book, SoundFocus::Book, true, "book");
        QCOMPARE(heard, QStringList{"song off"});
        set(&song, SoundFocus::Song, false, "song");
        set(&voice, SoundFocus::Voice, true, "voice");
        QCOMPARE(heard, (QStringList{"song off", "book off"}));
        set(&book, SoundFocus::Book, false, "book");
        // (A song and a voice still may play together.)
        set(&song, SoundFocus::Song, true, "song");
        QCOMPARE(heard.size(), 2);
        set(&song, SoundFocus::Song, false, "song");
        set(&voice, SoundFocus::Voice, false, "voice");
        heard.clear();
        set(&book, SoundFocus::Book, true, "book");
        set(&video, SoundFocus::Video, true, "video");
        QCOMPARE(heard, QStringList{"book off"});
        set(&book, SoundFocus::Book, false, "book");
        focus->gone(&video);
        QCOMPARE(heard, (QStringList{"book off", "book on"}));
        for (auto *who : {&song, &book, &voice})
            focus->gone(who);
    }
};

QTEST_GUILESS_MAIN(AudiobookTests)
#include "tst_audiobooks.moc"
