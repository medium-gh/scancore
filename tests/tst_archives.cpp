// Comics in RAR, 7z and tar files, read by the app itself. The RAR files in
// fixtures/archives come from libarchive's own tests; the others hold three
// small pages, made with 7-Zip.
#include "core/Http.h"
#include "sources/local/Archives.h"
#include "sources/local/Local.h"

#include <QFileInfo>
#include <QImage>
#include <QLocale>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTest>
#include <QUrl>
#include <QtCore/private/qzipwriter_p.h>

using namespace sc;

namespace {
QString fixture(const QString &name) { return QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/archives/") + name; }

QHash<QString, QByteArray> all(const QString &path) {
    QHash<QString, QByteArray> out;
    local::readArchive(path, [](const QString &) { return true; }, [&](const QString &name, const QByteArray &data) {
        out.insert(name, data);
        return true;
    });
    return out;
}
} // namespace

class Archives : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() { QStandardPaths::setTestModeEnabled(true); }

    void readsRar() {
        const auto stored = all(fixture(QStringLiteral("rar4-stored.rar")));
        QCOMPARE(stored.value(QStringLiteral("test.txt")), QByteArray("test text document\r\n"));
        QCOMPARE(stored.value(QStringLiteral("testdir/test.txt")), QByteArray("test text document\r\n"));
        QCOMPARE(all(fixture(QStringLiteral("rar4.rar"))).value(QStringLiteral("lowdist-reset.bin")).size(), 64);
        const auto normal = all(fixture(QStringLiteral("rar4-normal.rar")));
        QCOMPARE(normal.value(QStringLiteral("LibarchiveAddingTest.html")).size(), 20111);
        QVERIFY(normal.value(QStringLiteral("LibarchiveAddingTest.html")).endsWith("</HTML>"));
        QCOMPARE(normal.value(QStringLiteral("testdir/LibarchiveAddingTest.html")), normal.value(QStringLiteral("LibarchiveAddingTest.html")));

        // The numbers libarchive's own tests write into these files.
        const auto right = [](const QByteArray &data, int magic) {
            for (int i = 0; i < data.size() / 4; ++i) {
                const auto *at = reinterpret_cast<const uchar *>(data.constData()) + i * 4;
                const int value = int(at[0] | at[1] << 8 | at[2] << 16 | quint32(at[3]) << 24);
                const int k = i + 1;
                if (value != std::max(0, k * k - 3 * k + 1 + magic))
                    return false;
            }
            return !data.isEmpty();
        };
        const auto one = all(fixture(QStringLiteral("rar5.rar"))).value(QStringLiteral("test.bin"));
        QCOMPARE(one.size(), 1200);
        QVERIFY(right(one, 0));
        const auto solid = all(fixture(QStringLiteral("rar5-solid.rar")));
        QCOMPARE(solid.size(), 7);
        for (int i = 1; i <= 6; ++i)
            QVERIFY2(right(solid.value(QStringLiteral("test%1.bin").arg(i)), i), qPrintable(QString::number(i)));
    }

    // Names in other scripts, by RAR 4 and by RAR 5.
    void keepsNames() {
        const auto old = local::archiveEntries(fixture(QStringLiteral("rar4-names.rar")));
        QVERIFY2(old.contains(QStringLiteral("abcdefghijklmnopqrsテスト.txt")), qPrintable(old.join(QLatin1Char('|'))));
        const auto names = local::archiveEntries(fixture(QStringLiteral("rar5-names.rar")));
        QVERIFY2(names.contains(QStringLiteral("👋🌎.txt")), qPrintable(names.join(QLatin1Char('|'))));
    }

    void opensPages_data() {
        QTest::addColumn<QString>("file");
        for (const auto *name : {"pages.cb7", "old.cb7", "ppmd.cb7", "pages.cbt"})
            QTest::newRow(name) << QString::fromLatin1(name);
    }
    // The pages in reading order (2 before 10), under names that are not
    // plain English letters, and nothing that is not a page.
    void opensPages() {
        QFETCH(QString, file);
        QTemporaryDir dir;
        // Another name each time: pages unpacked before are read again.
        const auto copy = dir.filePath(QStringLiteral("第1話 ") + file);
        QVERIFY(QFile::copy(fixture(file), copy));
        QCOMPARE(local::archiveEntries(copy).filter(QStringLiteral(".png")).size(), 3);
        const auto cover = local::cover(copy);
        QVERIFY2(!cover.isEmpty(), "no cover");
        const auto pages = local::pages(copy);
        QCOMPARE(pages.size(), 3);
        const auto colour = [](const QString &url) { return QImage(QUrl(url).toLocalFile()).pixelColor(0, 0); };
        QCOMPARE(colour(pages[0]), QColor(200, 40, 40));
        QCOMPARE(colour(pages[1]), QColor(40, 200, 40));
        QCOMPARE(colour(pages[2]), QColor(40, 40, 200));
        QCOMPARE(colour(cover), QColor(200, 40, 40));
    }

    // Page 2 before page 10 without a language too.
    void countsWithoutALanguage() {
        const QLocale before;
        QLocale::setDefault(QLocale::c());
        QStringList names{QStringLiteral("10.jpg"), QStringLiteral("2.jpg"), QStringLiteral("1.jpg")};
        local::naturalSort(names);
        QLocale::setDefault(before);
        QCOMPARE(names, (QStringList{QStringLiteral("1.jpg"), QStringLiteral("2.jpg"), QStringLiteral("10.jpg")}));
    }

    // A ZIP whose entry holds more than is allowed, saying so or not.
    void stopsAtALimit() {
        QTemporaryDir dir;
        const auto path = dir.filePath(QStringLiteral("large.cbz"));
        const QByteArray large(3 * 1024 * 1024, 'a'), small("hello");
        {
            QZipWriter zip(path);
            zip.setCompressionPolicy(QZipWriter::AlwaysCompress);
            zip.addFile(QStringLiteral("small.txt"), small);
            zip.addFile(QStringLiteral("large.jpg"), large);
            zip.setCompressionPolicy(QZipWriter::NeverCompress);
            zip.addFile(QStringLiteral("stored.txt"), small);
        }
        const auto same = [&](qint64 most) {
            QCOMPARE(local::zipEntry(path, QStringLiteral("small.txt"), most), small);
            QCOMPARE(local::zipEntry(path, QStringLiteral("stored.txt"), most), small);
            QVERIFY(local::zipEntry(path, QStringLiteral("none.txt"), most).isEmpty());
            QCOMPARE(local::zipEntry(path, QStringLiteral("large.jpg"), large.size()), large);
            QVERIFY(local::zipEntry(path, QStringLiteral("large.jpg"), large.size() - 1).isEmpty());
        };
        same(1000);
        // Now it says it is ten bytes, in both places.
        QFile file(path);
        QVERIFY(file.open(QIODevice::ReadWrite));
        auto bytes = file.readAll();
        const QByteArray size("\x00\x00\x30\x00", 4), ten("\x0a\x00\x00\x00", 4);
        QCOMPARE(bytes.count(size), 2);
        bytes.replace(size, ten);
        file.seek(0);
        file.write(bytes);
        file.close();
        same(1000);
        QFile again(path);
        QVERIFY(again.open(QIODevice::ReadOnly));
        const auto files = local::unzip(again.readAll(), 1000);
        QCOMPARE(files.size(), 2);
        QCOMPARE(files.value(QStringLiteral("small.txt")), small);
    }

    void saysWhatIsWrong() {
        for (const auto *name : {"locked.cb7", "rar4-locked.rar", "rar5-locked.rar"}) {
            QString said;
            try {
                all(fixture(QString::fromLatin1(name)));
            } catch (const Error &e) {
                said = e.message();
            }
            QVERIFY2(said.contains(QStringLiteral("password")), qPrintable(QString::fromLatin1(name) + QStringLiteral(": ") + said));
        }
        QTemporaryDir dir;
        QFile broken(dir.filePath(QStringLiteral("broken.cbr")));
        QVERIFY(broken.open(QIODevice::WriteOnly));
        broken.write(QByteArray(5000, 'x'));
        broken.close();
        QVERIFY_THROWS_EXCEPTION(Error, local::pages(broken.fileName()));
        QVERIFY(local::cover(broken.fileName()).isEmpty());
    }
};

QTEST_GUILESS_MAIN(Archives)
#include "tst_archives.moc"
