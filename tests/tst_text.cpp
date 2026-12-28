#include "core/Aes.h"
#include "core/Ed25519.h"
#include "core/OldText.h"
#include "core/Epub.h"
#include "core/ShaderPasses.h"
#include "core/Text.h"
#include "core/translation/Cloud.h"
#include "core/translation/Layout.h"
#include "core/Http.h"
#include "core/SyncExport.h"
#include "core/Tombstone.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include "sources/local/AudioTags.h"
#include "sources/local/LocalSources.h"

#include <QBuffer>
#include <QtEndian>

#include <QTemporaryDir>
#include <QUrl>

#include <QTest>

using namespace sc;

// Text helpers that need no network or database.
class TextTests : public QObject {
    Q_OBJECT

    static QStringList split(const QString &text) {
        QStringList out;
        for (const auto &[start, length] : sentenceSpans(text))
            out.append(text.mid(start, length));
        return out;
    }

private slots:
    // Android's record of a crash: which thread, and where it was.
    void readsAndroidsCrashRecord() {
        const auto number = [](quint64 v) {
            QByteArray out;
            for (; v > 127; v >>= 7)
                out.append(char(v | 0x80));
            return out.append(char(v));
        };
        const auto value = [&](int field, quint64 v) { return number(field << 3) + number(v); };
        const auto bytes = [&](int field, const QByteArray &data) { return number(field << 3 | 2) + number(data.size()) + data; };
        const auto thread = [&](int id, const QByteArray &name, const QByteArray &frames) {
            return bytes(16, value(1, id) + bytes(2, value(1, id) + bytes(2, name) + bytes(3, bytes(1, "pc") + value(2, ~0ull)) + frames));
        };
        const auto frame = [&](quint64 at, const QByteArray &function, const QByteArray &file) {
            return bytes(4, value(1, at) + value(2, at + 4096) + (function.isEmpty() ? QByteArray() : bytes(4, function) + value(5, 12)) + bytes(6, file));
        };
        const auto signal = bytes(10, value(1, 11) + bytes(2, "SIGSEGV") + value(3, 1) + bytes(4, "SEGV_MAPERR") + value(8, 1));
        const auto record = value(5, 100) + value(6, 102) + signal + bytes(15, bytes(1, "null pointer dereference")) +
                            thread(100, "main", frame(16, "poll", "/apex/libc.so")) +
                            thread(102, "QtThread", frame(0, {}, "<unknown>") + frame(0x1234, "QRhi::draw", "/data/app/~~x==/lib/libQt6Gui.so")) + bytes(17, "maps");
        QCOMPARE(tombstone::crashedThread(record), "signal 11 (SIGSEGV), SEGV_MAPERR at 0x0, thread QtThread\nnull pointer dereference\n"
                                                   "#0 <unknown> 0x0\n#1 libQt6Gui.so 0x1234 (QRhi::draw+12)");
        // What its registers led to: a library, or an object whose class is
        // in one. Nothing of what else is in memory.
        const auto word = [](quint64 v) {
            QByteArray out;
            for (int i = 0; i < 8; ++i)
                out.append(char(v >> (8 * i)));
            return out;
        };
        const auto map = [&](quint64 from, quint64 to, quint64 offset, const QByteArray &name) {
            return bytes(17, value(1, from) + value(2, to) + value(3, offset) + bytes(7, name));
        };
        const auto reg = [&](const QByteArray &name, quint64 v) { return bytes(3, bytes(1, name) + value(2, v)); };
        const auto held = value(5, 100) + value(6, 102) + signal +
                          thread(102, "QtThread", reg("x0", 0xb400000000050020) + reg("x1", 7) + reg("x8", 0x12010) + reg("sp", 0x12010) + frame(0, {}, "<unknown>") +
                                                      bytes(5, bytes(1, "x0") + value(3, 0x50000) + bytes(4, QByteArray("password12345678") + word(0x12000) + word(0) + word(0x21040) + word(5) + word(0x10008))) +
                                                      bytes(5, bytes(1, "x1") + value(3, 0) + bytes(4, "private text here")))
                          + map(0x10000, 0x12000, 0, "/data/app/~~x==/lib/libscancore.so") + map(0x12000, 0x13000, 0x2000, "/data/app/~~x==/lib/libscancore.so") +
                          map(0x13000, 0x14000, 0, "[anon:heap]") + map(0x21000, 0x22000, 0x1000, "/data/app/~~x==/lib/libQt6Core.so") + map(0x50000, 0x51000, 0, "[anon:heap]");
        QVERIFY2(tombstone::crashedThread(held).endsWith("#0 <unknown> 0x0\nRegisters:\nx0 [0] libQt6Core.so+0x40 [16] libscancore.so+0x8\nx8 libscancore.so+0x2010"),
                 qPrintable(tombstone::crashedThread(held)));
        // Cut short, or something else: never past its end.
        for (const auto &whole : {record, held})
            for (qsizetype size = 0; size < whole.size(); ++size)
                tombstone::crashedThread(QByteArray(whole.constData(), size));
        QVERIFY(tombstone::crashedThread("not a record").isEmpty() && tombstone::crashedThread({}).isEmpty());
    }

    // Sharpening is switched on a few passes at a time: each part is a shader
    // file of its own, and the last part is the whole file.
    void cutsShaderFilesByPass() {
        const QByteArray file = "// Licence\n\n//!DESC one\n//!HOOK MAIN\n//!WHEN OUTPUT.w 2 >\n//!SAVE a\nvec4 hook() { return A; }\n"
                                "//!DESC two\n//!HOOK MAIN\n//!WHEN OUTPUT.w 2 >\nvec4 hook() { return B; }\n";
        QCOMPARE(shaders::passes(file).size(), 2);
        QVERIFY(shaders::conditional(file));
        QCOMPARE(shaders::firstPasses(file, 1, false), file.left(file.indexOf("//!DESC two")));
        QCOMPARE(shaders::firstPasses(file, 2, false), file);
        QCOMPARE(shaders::firstPasses(file, 5, false), file);
        QCOMPARE(shaders::firstPasses(file, 0, true), QByteArray("// Licence\n\n"));
        const auto now = shaders::firstPasses(file, 1, true);
        QCOMPARE(now, QByteArray("// Licence\n\n//!DESC one\n//!HOOK MAIN\n//!SAVE a\nvec4 hook() { return A; }\n"));
        QVERIFY(!shaders::conditional(now));
        QVERIFY(shaders::passes({}).isEmpty() && !shaders::conditional({}));
        // Files with Windows line ends, and one that starts with its first pass.
        auto windows = file;
        windows.replace("\n", "\r\n");
        QCOMPARE(shaders::firstPasses(windows, 1, true).count("WHEN"), 0);
        QCOMPARE(shaders::passes("//!DESC a\nx\n//!DESC b\ny\n"), (QList<qsizetype>{0, 12}));
    }

    // What an account downloads holds every device's copy; one device's own
    // file is a copy itself. Cut short, or something else: said, not taken.
    void readsSyncedDataFiles() {
        const auto read = [](const QByteArray &json, QStringList *names) {
            QBuffer file;
            file.setData(json);
            file.open(QIODevice::ReadOnly);
            return syncexport::each(file, [&](const QJsonObject &copy) { names->append(copy.value("device").toString()); });
        };
        // (Written with ' for ": moc loses its way in raw strings like these.)
        const auto json = [](QByteArray text) { return text.replace('\'', '"'); };
        const QByteArray one = json("{'format':'scancore-sync','device':'a \\'b\\' {[','list':[{'x':[1,2]}]}");
        const QByteArray two = json("{'format':'scancore-sync','device':'devices','note':']}'}");
        QStringList names;
        QCOMPARE(read(json("{'format':'scancore-sync-export','version':1,'devices':[") + one + "," + two + json(",{}],'at':'now'}"), &names), 2);
        QCOMPARE(names, (QStringList{"a \"b\" {[", "devices"}));
        // A copy across the pieces the file is read in.
        names.clear();
        const QByteArray big = json("{'format':'scancore-sync','device':'big','pad':'") + QByteArray(700 * 1024, 'x') + json("'}");
        QCOMPARE(read(json("{'format':'scancore-sync-export','devices':[") + big + "," + one + "]}", &names), 2);
        QCOMPARE(names.first(), QStringLiteral("big"));
        names.clear();
        QCOMPARE(read(one, &names), 1);
        for (const QByteArray &bad : {QByteArray(json("{'format':'scancore-sync-export','devices':[") + one + ","), json("{'hello':[{'format':'scancore-sync'}]}"), QByteArray("not json")}) {
            bool threw = false;
            try {
                read(bad, &names);
            } catch (const Error &) {
                threw = true;
            }
            QVERIFY(threw);
        }
    }

    // Release signatures: RFC 8032's first vector and one OpenSSL made;
    // any changed byte, or another key, fails.
    void verifiesEd25519() {
        const auto hex = [](const char *text) { return QByteArray::fromHex(text); };
        QVERIFY(ed25519::verify(hex("e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b"),
                                hex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a"), QByteArray()));
        const auto key = hex("98ba2a5ebb4df5e2efe69124548cf3d7ac5bd5e61c0c4e6a2d584e58f668da76");
        const auto signature = hex("75112aa29e726537afebf9450af0edcc8d0b8cf83541a5300d9b8a822a3737318b9ecfcc82fcf063f914982bd3341042ced86ba89775631245310e7956599c0f");
        QVERIFY(ed25519::verify(signature, key, QByteArray("abc")));
        QBuffer device;
        device.setData("abc");
        QVERIFY(device.open(QIODevice::ReadOnly));
        QVERIFY(ed25519::verify(signature, key, device));
        QVERIFY(!ed25519::verify(signature, key, QByteArray("abd")));
        for (const int at : {0, 31, 32, 63}) {
            auto changed = signature;
            changed[at] = char(changed[at] ^ 1);
            QVERIFY(!ed25519::verify(changed, key, QByteArray("abc")));
        }
        auto otherKey = key;
        otherKey[3] = char(otherKey[3] ^ 4);
        QVERIFY(!ed25519::verify(signature, otherKey, QByteArray("abc")));
        QVERIFY(!ed25519::verify(signature.left(63), key, QByteArray("abc")));
    }

    // One number per chapter whichever source names it, so it shares one
    // discussion and moves between sources by number (v3 plan, section 5).
    void chapterNumbers() {
        const QList<std::tuple<QString, QString, QString>> cases{
            {"12", "", "12"},
            {"012", "", "12"},
            {"12.50", "", "12.5"},
            {"12,5", "", "12.5"},
            {"0", "", "0"},
            {"", "Chapter 12", "12"},
            {"", "Ch. 12.5 - The Return", "12.5"},
            {"", "Vol. 3 Ch. 12", "12"},
            {"Vol.3 Ch.12", "", "12"},
            {"", "Vol.03 Chapter 007: Night", "7"},
            {"", "Episode 5", "5"},
            {"", "Ep. 05", "5"},
            {"", "#45", "45"},
            {"", "Capítulo 7", "7"},
            {"", "Chương 9", "9"},
            {"", QString::fromUtf8("第12話"), "12"},
            {"", QString::fromUtf8("第 3 话 再会"), "3"},
            {"", QString::fromUtf8("제12화"), "12"},
            {"", QString::fromUtf8("12화"), "12"},
            {"", "12 - A New Start", "12"},
            {"", "Chapter 12a", "12"},
            {"", "Chapter 12 Part 2", "12"},
            {"", "Prologue", "0"},
            // A volume or an extra is not a numbered chapter.
            {"", "Volume 4", ""},
            {"", "Extra 2", ""},
            {"", QString::fromUtf8("番外 1"), ""},
            {"", "Oneshot", ""},
            {"", "", ""},
            // The number field wins over a title that disagrees.
            {"13", "Chapter 12.5 (Special)", "13"},
        };
        for (const auto &[number, title, expected] : cases)
            QCOMPARE(chapterNumber(number, title), expected);
    }

    // Music files' own tags, from hand-made headers of each kind.
    void readsAudioTags() {
        const auto be = [](quint32 v) { QByteArray b(4, 0); qToBigEndian(v, b.data()); return b; };
        const auto le = [](quint32 v) { QByteArray b(4, 0); qToLittleEndian(v, b.data()); return b; };
        const auto read = [](const QByteArray &data, const char *name) {
            QBuffer buffer;
            buffer.setData(data);
            buffer.open(QIODevice::ReadOnly);
            return local::readAudioTags(buffer, QString::fromLatin1(name), true);
        };
        // ID3v2.3: text in Latin-1 and UTF-16, a front cover, then an MPEG-1
        // Layer III frame whose Xing header says 1000 frames (26.1 s).
        const auto frame = [&](const char *id, const QByteArray &body) { return QByteArray(id) + be(body.size()) + QByteArray(2, 0) + body; };
        QByteArray utf16("\x01\xff\xfe", 3);
        for (const QChar c : QStringLiteral("Gurenge"))
            utf16 += QByteArray(1, char(c.unicode() & 0xff)) + QByteArray(1, char(c.unicode() >> 8));
        auto frames = frame("TIT2", utf16) + frame("TPE1", QByteArray("\0LiSA", 5)) + frame("TRCK", QByteArray("\0" "3/12", 5)) +
                      frame("APIC", QByteArray("\0image/jpeg\0\x03\0", 14) + QByteArray("\xff\xd8JPEGDATA", 10));
        QByteArray size(4, 0);
        for (int i = 0; i < 4; ++i)
            size[i] = char((frames.size() >> (7 * (3 - i))) & 0x7f);
        QByteArray mpeg("\xff\xfb\x90\x00", 4);
        mpeg += QByteArray(32, 0) + "Xing" + be(1) + be(1000) + QByteArray(400, 0);
        const auto mp3 = read(QByteArray("ID3\x03\x00\x00", 6) + size + frames + mpeg, "a.mp3");
        QCOMPARE(mp3.title, QStringLiteral("Gurenge"));
        QCOMPARE(mp3.artists, QStringList{QStringLiteral("LiSA")});
        QCOMPARE(mp3.track, 3);
        QCOMPARE(mp3.art, QByteArray("\xff\xd8JPEGDATA"));
        QCOMPARE(qRound(mp3.duration * 10), 261);

        // Marked as Latin-1: what it says is, UTF-8 and Russian Windows' letters.
        const auto marked = [&](const QByteArray &title) {
            const auto one = frame("TIT2", QByteArray(1, 0) + title);
            return read(QByteArray("ID3\x03\x00\x00\x00\x00\x00", 9) + QByteArray(1, char(one.size())) + one, "t.mp3").title;
        };
        QCOMPARE(marked("Caf\xe9 M\xfcller"), QStringLiteral("Caf\u00e9 M\u00fcller"));
        QCOMPARE(marked("\xe3\x82\xb3\xe3\x83\x8d"), QStringLiteral("\u30b3\u30cd"));
        QCOMPARE(marked("\xca\xe8\xed\xee - \xc3\xf0\xf3\xef\xef\xe0 1"), QStringLiteral("\u041a\u0438\u043d\u043e - \u0413\u0440\u0443\u043f\u043f\u0430 1"));

        // FLAC: STREAMINFO (44.1 kHz, 441000 samples) and Vorbis comments.
        QByteArray info(18, 0);
        info[10] = char(0x0a); info[11] = char(0xc4); info[12] = char(0x42); // 44100 << 4 | channels
        qToBigEndian<quint32>(441000, info.data() + 14);
        QByteArray comments = le(6) + "vendor" + le(3);
        for (const QByteArray c : {QByteArray("TITLE=Zankyou Sanka"), QByteArray("ARTIST=Aimer"), QByteArray("LYRICS=[00:01.00]hi")})
            comments += le(c.size()) + c;
        const auto block = [&](int type, bool last, const QByteArray &body) {
            return QByteArray(1, char(type | (last ? 0x80 : 0))) + be(body.size()).mid(1) + body;
        };
        const auto flac = read("fLaC" + block(0, false, info) + block(4, true, comments), "b.flac");
        QCOMPARE(flac.title, QStringLiteral("Zankyou Sanka"));
        QCOMPARE(flac.artists, QStringList{QStringLiteral("Aimer")});
        QCOMPARE(flac.lyrics, QStringLiteral("[00:01.00]hi"));
        QCOMPARE(flac.duration, 10.0);

        // M4A: moov after the audio, mvhd (1000 per second, 95 s), ilst.
        const auto atom = [&](const QByteArray &type, const QByteArray &body) { return be(body.size() + 8) + type + body; };
        const auto item = [&](const QByteArray &type, int kind, const QByteArray &value) {
            return atom(type, atom("data", be(kind) + be(0) + value));
        };
        QByteArray mvhd(100, 0);
        qToBigEndian<quint32>(1000, mvhd.data() + 12);
        qToBigEndian<quint32>(95000, mvhd.data() + 16);
        const auto ilst = atom("ilst", item("\xa9nam", 1, "Unravel") + item("\xa9" "ART", 1, "TK") +
                                           item("trkn", 0, QByteArray("\0\0\0\x07\0\x0c\0\0", 8)));
        const auto moov = atom("moov", atom("mvhd", mvhd) + atom("udta", atom("meta", QByteArray(4, 0) + atom("hdlr", QByteArray(25, 0)) + ilst)));
        const auto m4a = read(atom("ftyp", "M4A ") + atom("mdat", QByteArray(64, 0)) + moov, "c.m4a");
        QCOMPARE(m4a.title, QStringLiteral("Unravel"));
        QCOMPARE(m4a.artists, QStringList{QStringLiteral("TK")});
        QCOMPARE(m4a.track, 7);
        QCOMPARE(m4a.duration, 95.0);

        // Not music, or cut short: nothing, and no crash.
        QVERIFY(read(QByteArray("ID3\x04\x00\x00\x7f\x7f\x7f\x7f", 10), "d.mp3").title.isEmpty());
        QVERIFY(read("fLaC", "e.flac").title.isEmpty());
        QVERIFY(read(atom("moov", QByteArray(3, 0)), "f.m4a").title.isEmpty());
        QVERIFY(local::isAudio(QStringLiteral("x.OPUS")));
        QVERIFY(!local::isAudio(QStringLiteral("x.lrc")));
    }
    // Reading aloud speaks a sentence at a time.
    // Names said another way than they are written.
    void saysWords() {
        const QList<QPair<QString, QString>> words{{"Rin", "Reen"}, {"Rin Tohsaka", "Reen Toe-saka"}, {"SSS", "triple S"}, {"凛", "りん"}, {"", "x"}};
        QCOMPARE(asSaid(QStringLiteral("Rin smiled; RIN's string is SSS-rank."), words), QStringLiteral("Reen smiled; Reen's string is triple S-rank."));
        QCOMPARE(asSaid(QStringLiteral("Rin Tohsaka, Rin."), words), QStringLiteral("Reen Toe-saka, Reen."));
        QCOMPARE(asSaid(QStringLiteral("遠坂凛は笑った"), words), QStringLiteral("遠坂りんは笑った"));
        QCOMPARE(asSaid(QStringLiteral("Drinking"), words), QStringLiteral("Drinking"));
        QCOMPARE(asSaid(QStringLiteral("Rin"), {}), QStringLiteral("Rin"));
    }

    // Subtitle files and sites from before UTF-8.
    void oldEncodings_data() {
        QTest::addColumn<QByteArray>("bytes");
        QTest::addColumn<QString>("text");
        QTest::addColumn<int>("codepage");
        const auto hex = [](const char *h) { return QByteArray::fromHex(h); };
        QTest::newRow("russian") << hex("cff0e8e2e5f22c20eae0ea20e4e5ebe03f20df20f2e5e1ff20e6e4e0eb20e2f1fe20e6e8e7edfc2e")
                              << QStringLiteral("Привет, как дела? Я тебя ждал всю жизнь.") << 1251;
        QTest::newRow("japanese") << hex("82b182f182c982bf82cd814182a88cb38b4382c582b782a98148")
                              << QStringLiteral("こんにちは、お元気ですか？") << 932;
        QTest::newRow("chinese") << hex("c4e3cac7cbada3bfced2c3c7b2bbd6aab5c0cbfbb5c4c3fbd7d6a1a3d5e2cac7ced2b5c4bcd2a1a3")
                              << QStringLiteral("你是谁？我们不知道他的名字。这是我的家。") << 936;
        QTest::newRow("korean") << hex("bec8b3e7c7cfbcbcbfe42c20c0fab4c220b4e7bdc5c0bb20b1e2b4d9b8aeb0ed20c0d6befabeeebfe42e")
                              << QStringLiteral("안녕하세요, 저는 당신을 기다리고 있었어요.") << 949;
        QTest::newRow("spanish") << hex("bf5175e920706173f33f204573746f7920617175ed2c206d61f1616e61")
                              << QStringLiteral("¿Qué pasó? Estoy aquí, mañana") << 1252;
        QTest::newRow("polish") << hex("4e6965207769656d2c2067647a6965206a657374659c2e2050726f737aea2c2070f36a649f207a65206d6eb92c20bf6562799c20bf79b3")
                              << QStringLiteral("Nie wiem, gdzie jesteś. Proszę, pójdź ze mną, żebyś żył") << 1250;
    }
    void oldEncodings() {
        QFETCH(QByteArray, bytes);
        QFETCH(QString, text);
        QFETCH(int, codepage);
        QVERIFY(!isUtf8(bytes));
        QCOMPARE(guessCodepage(bytes), codepage);
        QCOMPARE(readableText(bytes), text);
        // Text in UTF-8 is never touched.
        QCOMPARE(readableText(text.toUtf8()), text);
        QCOMPARE(readableText(QByteArray("\xEF\xBB\xBF") + text.toUtf8()), text);
    }
    void namesOfCodepages() {
        QCOMPARE(codepageOf(QStringLiteral("GBK")), 936);
        QCOMPARE(codepageOf(QStringLiteral("windows-1251")), 1251);
        QCOMPARE(codepageOf(QStringLiteral("Shift_JIS")), 932);
        QCOMPARE(codepageOf(QStringLiteral("euc-kr")), 949);
        QCOMPARE(codepageOf(QStringLiteral("klingon")), 0);
        QCOMPARE(usualCode(QStringLiteral("pob")), QStringLiteral("pt-br"));
        QCOMPARE(usualCode(QStringLiteral("eng")), QStringLiteral("eng"));
        QVERIFY(languageNameIn(QStringLiteral("pob"), QStringLiteral("en")).contains(QStringLiteral("Brazil")));
    }

    void sentences() {
        QCOMPARE(split(QStringLiteral("He ran. She stayed! Why?  ")),
                 (QStringList{QStringLiteral("He ran."), QStringLiteral("She stayed!"), QStringLiteral("Why?")}));
        // Quotes stay with their sentence; a lone ellipsis is not one.
        QCOMPARE(split(QStringLiteral("“Wait.” He turned. …")),
                 (QStringList{QStringLiteral("“Wait.”"), QStringLiteral("He turned.")}));
        // Chinese and Japanese full stops.
        QCOMPARE(split(QStringLiteral("他走了。她留下！为什么？")),
                 (QStringList{QStringLiteral("他走了。"), QStringLiteral("她留下！"), QStringLiteral("为什么？")}));
        QCOMPARE(split(QString()).size(), 0);
        QCOMPARE(split(QStringLiteral("***")).size(), 0);
        // Positions point into the original text.
        const auto spans = sentenceSpans(QStringLiteral("  One. Two."));
        QCOMPARE(spans.size(), 2);
        QCOMPARE(spans[0].first, 2);
        QCOMPARE(spans[1].first, 7);
        QCOMPARE(spans[1].second, 4);
    }

    // CryptoJS's AES, as sites use it for chapter lists (vector made with
    // OpenSSL's own AES-256-CBC and key derivation).
    void decryptsCryptoJs() {
        const auto data = QByteArray::fromBase64(
            "NOU6l25NzRPiNPCe9QKc2dUf6ctPLw7uP7yM14/ZyFnJBQi7f98Q40HAU/wU1NuDLd430sJ9ufOvGBO4Bw8ebyoYp6fOZlqHB5+Weu4czEw=");
        const auto out = cryptoJsDecrypt("not-the-site-key", QByteArray::fromHex("0123456789abcdef"), data);
        QVERIFY(out.has_value());
        QCOMPARE(QString::fromUtf8(*out), QStringLiteral("[{\"slug\":\"1-abc\",\"number\":\"1\"},{\"slug\":\"2-def\",\"number\":\"2\"}] — capítulo"));
        // The wrong key: the padding gives it away.
        QVERIFY(!cryptoJsDecrypt("wrong", QByteArray::fromHex("0123456789abcdef"), data).has_value());
    }

    // Page translation: lines found on a page become bubbles.
    void groupsLinesIntoBubbles() {
        using namespace translation;
        // Two bubbles of horizontal Korean text, far apart.
        const QList<TextLine> lines{{QRectF(100, 100, 200, 30), QStringLiteral("안녕하세요,")},
                                    {QRectF(110, 135, 180, 30), QStringLiteral("반갑습니다.")},
                                    {QRectF(500, 600, 150, 30), QStringLiteral("뭐라고?")}};
        const auto blocks = groupLines(lines, QStringLiteral("ko"));
        QCOMPARE(blocks.size(), 2);
        QCOMPARE(blocks[0].text, QStringLiteral("안녕하세요, 반갑습니다."));
        QCOMPARE(blocks[0].box, QRectF(100, 100, 200, 65));
        QCOMPARE(blocks[1].text, QStringLiteral("뭐라고?"));
        // Japanese columns read right to left, joined without spaces.
        const QList<TextLine> columns{{QRectF(200, 100, 30, 150), QStringLiteral("ですか")},
                                      {QRectF(240, 100, 30, 160), QStringLiteral("本当")}};
        const auto ja = groupLines(columns, QStringLiteral("ja"));
        QCOMPARE(ja.size(), 1);
        QVERIFY(ja[0].vertical);
        QCOMPARE(ja[0].text, QStringLiteral("本当ですか"));
        // A word broken over two lines joins again.
        const auto en = groupLines({{QRectF(0, 0, 100, 20), QStringLiteral("a won-")}, {QRectF(0, 24, 100, 20), QStringLiteral("derful day")}},
                                   QStringLiteral("en"));
        QCOMPARE(en.size(), 1);
        QCOMPARE(en.first().text, QStringLiteral("a wonderful day"));
    }

    // The services, answered here: what is sent and how answers are read.
    void cloudEngines() {
        QList<Request> seen;
        Http::setTestHandler([&](const Request &request) -> std::optional<Response> {
            seen.append(request);
            Response r;
            r.status = 200;
            const auto host = request.url.host();
            if (host == QLatin1String("api-free.deepl.com"))
                r.body = R"({"translations":[{"text":"Hello"},{"text":"What?"}]})";
            else if (host == QLatin1String("translation.googleapis.com"))
                r.body = R"({"data":{"translations":[{"translatedText":"Hello"}]}})";
            else if (host == QLatin1String("llm.test"))
                r.body = QJsonDocument(QJsonObject{{"choices", QJsonArray{QJsonObject{{"message", QJsonObject{{"content", "```json\n[\"Hi\", \"No way\"]\n```"}}}}}}})
                             .toJson();
            else if (host == QLatin1String("vision.googleapis.com"))
                r.body = R"({"responses":[{"fullTextAnnotation":{"pages":[{"blocks":[{"paragraphs":[
                    {"boundingBox":{"vertices":[{"x":10,"y":10},{"x":110,"y":10},{"x":110,"y":40},{"x":10,"y":40}]},
                     "words":[{"symbols":[{"text":"안"},{"text":"녕","property":{"detectedBreak":{"type":"SPACE"}}}]},
                              {"symbols":[{"text":"하"},{"text":"세"},{"text":"요"}]}]}]}]}]}}]})";
            else
                return std::nullopt;
            return r;
        });
        using namespace translation;
        QCOMPARE(deepl({QStringLiteral("안녕"), QStringLiteral("뭐?")}, QStringLiteral("ko"), QStringLiteral("en"), QStringLiteral("k:fx")),
                 (QStringList{QStringLiteral("Hello"), QStringLiteral("What?")}));
        QCOMPARE(seen.last().headers.value(0).second, QByteArray("DeepL-Auth-Key k:fx"));
        const auto deeplBody = QJsonDocument::fromJson(seen.last().body).object();
        QCOMPARE(deeplBody.value(QStringLiteral("target_lang")).toString(), QStringLiteral("EN-US"));
        QCOMPARE(deeplBody.value(QStringLiteral("source_lang")).toString(), QStringLiteral("KO"));

        QCOMPARE(google({QStringLiteral("안녕")}, QString(), QStringLiteral("en"), QStringLiteral("g")), QStringList{QStringLiteral("Hello")});
        QVERIFY(seen.last().url.query().contains(QStringLiteral("key=g")));

        QCOMPARE(chatModel({QStringLiteral("안녕"), QStringLiteral("말도 안 돼")}, QStringLiteral("ko"), QStringLiteral("en"),
                           QStringLiteral("http://llm.test/v1/"), QString(), QStringLiteral("m")),
                 (QStringList{QStringLiteral("Hi"), QStringLiteral("No way")}));
        QCOMPARE(seen.last().url.path(), QStringLiteral("/v1/chat/completions"));

        const auto blocks = googleVision("jpeg", QStringLiteral("ko"), QStringLiteral("g"));
        QCOMPARE(blocks.size(), 1);
        QCOMPARE(blocks[0].text, QStringLiteral("안녕 하세요"));
        QCOMPARE(blocks[0].box, QRectF(10, 10, 100, 30));

        // No key: a message saying where to put it, nothing sent.
        const auto before = seen.size();
        QVERIFY_THROWS_EXCEPTION(Error, deepl({QStringLiteral("x")}, {}, QStringLiteral("en"), {}));
        QCOMPARE(seen.size(), before);
        Http::setTestHandler({});
    }

    // Exported novels open in SCANCORE's own EPUB reader again, chapters,
    // titles and text intact, markup that is not XHTML written as text.
    void epubRoundTrip() {
        EpubBook book;
        book.id = QStringLiteral("novel:test:1");
        book.title = QStringLiteral("The Lantern & the Hill");
        // A 1 x 1 PNG used by two image blocks.
        book.illustrations.insert("https://example.org/p.png", QByteArray::fromBase64(
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="));
        book.author = QStringLiteral("Test Author");
        book.chapters.append({QStringLiteral("One"),
                              {QVariantMap{{"kind", "paragraph"}, {"text", "Plain text."}, {"html", "Plain <i>text</i>."}},
                               QVariantMap{{"kind", "image"}, {"image", "https://example.org/p.png"}, {"text", "Hill & sky"}},
                               QVariantMap{{"kind", "image"}, {"image", "https://example.org/p.png"}},
                               QVariantMap{{"kind", "image"}, {"image", "https://example.org/missing.jpg"}, {"text", "The lantern"}},
                               QVariantMap{{"kind", "break"}},
                               QVariantMap{{"kind", "paragraph"}, {"text", "Broken < markup"}, {"html", "Broken <b>markup"}}}});
        book.chapters.append({QStringLiteral("Two"), {QVariantMap{{"kind", "paragraph"}, {"text", "Second."}, {"html", "Second."}}}});
        const auto bytes = writeEpub(book);
        QVERIFY(bytes.mid(30, 8) == "mimetype");
        QVERIFY(bytes.contains("illustration-1.png"));
        QVERIFY(!bytes.contains("illustration-2"));
        QTemporaryDir dir;
        const auto path = dir.filePath(QStringLiteral("book.epub"));
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write(bytes);
        file.close();

        novels::SourceConfig config;
        config.key = QStringLiteral("local");
        const auto source = local::createNovelSource(config);
        QList<novels::ChapterRef> chapters;
        const auto read = source->book(QUrl::fromLocalFile(path).toString(), chapters);
        QCOMPARE(read.title, book.title);
        QCOMPARE(chapters.size(), 2);
        QString title;
        const auto blocks = source->chapter(chapters[0].url, title);
        QCOMPARE(title, QStringLiteral("One"));
        QStringList texts;
        for (const auto &b : blocks)
            texts.append(b.text);
        QVERIFY(texts.contains(QStringLiteral("The lantern")));
        QVERIFY2(texts.contains(QStringLiteral("Plain text.")), qPrintable(texts.join(" | ")));
        QVERIFY2(texts.contains(QStringLiteral("Broken < markup")), qPrintable(texts.join(" | ")));
    }

    // What sources write of a title: Markdown (with its escapes), HTML, both
    // at once, or plain words, which stay as they are.
    // The languages of tracks, in the app's own.
    void languageNames() {
        QCOMPARE(languageNameIn("jpn", "en"), QStringLiteral("Japanese"));
        QCOMPARE(languageNameIn("ja", "de"), QStringLiteral("Japanisch"));
        QCOMPARE(languageNameIn("ZH", "en_US"), QStringLiteral("Chinese"));
        QCOMPARE(languageNameIn("pt_BR", "en"), QStringLiteral("Brazilian Portuguese"));
        QCOMPARE(languageNameIn("en-US", "fr"), QStringLiteral("Anglais"));
        QCOMPARE(languageNameIn("hin", "xx"), QStringLiteral("Hindi"));
        QCOMPARE(languageNameIn("und", "en"), QString());
        QCOMPARE(languageNameIn("", "en"), QString());
    }

    void summaries_data() {
        QTest::addColumn<QString>("text");
        QTest::addColumn<QString>("styled");
        QTest::addColumn<QString>("plain");
        const auto row = [](const char *name, const char *text, const char *styled, const char *plain) {
            QTest::newRow(name) << QString::fromUtf8(text) << QString::fromUtf8(styled) << QString::fromUtf8(plain);
        };
        row("escaped", R"(\[By the **Studio** that brought you \<***Necromancer's Traits***\>)",
            "[By the <b>Studio</b> that brought you &lt;<b><i>Necromancer's Traits</i></b>&gt;",
            "[By the Studio that brought you <Necromancer's Traits>");
        row("paragraphs", "One\r\n\r\n\r\n\r\nTwo\\\nThree", "One<br><br>Two<br>Three", "One\n\nTwo\nThree");
        row("plain", "2 * 3 * 4, snake_case_name and a < b & c", "2 * 3 * 4, snake_case_name and a &lt; b &amp; c",
            "2 * 3 * 4, snake_case_name and a < b & c");
        row("html", "<i>Rain</i> &amp; <b>sun</b>.<br><br>\n(Source: <a href=\"https://a_b.c/d_e\">Kodansha</a>)",
            "<i>Rain</i> &amp; <b>sun</b>.<br><br>(Source: Kodansha)", "Rain & sun.\n\n(Source: Kodansha)");
        row("both", "**Rating**: 8.5<br>_Good_ &#39;one&#39;", "<b>Rating</b>: 8.5<br><i>Good</i> &#39;one&#39;", "Rating: 8.5\nGood 'one'");
        row("links", "Words\n\n---\n**Links:**\n- [Official (en)](https://x.y/z_(1))\n* [Raw](https://a.b)", "Words<br><br><b>Links:</b><br>• Official (en)<br>• Raw",
            "Words\n\nLinks:\n• Official (en)\n• Raw");
        row("heading", "## Story ##\n> quoted ~~gone~~ `code`", "<b>Story</b><br>quoted gone code", "Story\nquoted gone code");
        row("unclosed", "**Bold with no end and *this", "**Bold with no end and *this", "**Bold with no end and *this");
        row("not a tag", "He said <3 and <Hero> won", "He said &lt;3 and &lt;Hero&gt; won", "He said <3 and <Hero> won");
        row("empty", "", "", "");
    }
    void summaries() {
        QFETCH(QString, text);
        QTEST(styledSummary(text), "styled");
        QTEST(plainSummary(text), "plain");
    }

    void epubProviderImport() {
        EpubBook book;
        book.title = QStringLiteral("A borrowed book");
        book.chapters.append({QStringLiteral("One"), {QVariantMap{{"kind", "paragraph"}, {"text", "First."}}}});
        book.chapters.append({QStringLiteral("Two"), {QVariantMap{{"kind", "paragraph"}, {"text", "Second."}}}});
        QTemporaryDir dir;
        const auto pick = [&](const QByteArray &bytes, const QString &name) {
            struct Stream : QIODevice {
                QBuffer data;
                bool isSequential() const override { return true; }
                qint64 readData(char *out, qint64 size) override { return data.read(out, size); }
                qint64 writeData(const char *, qint64) override { return -1; }
            } input;
            input.data.setData(bytes);
            input.data.open(QIODevice::ReadOnly);
            input.open(QIODevice::ReadOnly);
            return local::importEpub(input, name, dir.path());
        };
        const auto bytes = writeEpub(book);
        const auto imported = pick(bytes, QStringLiteral("../A #1.EPUB"));
        const auto path = QUrl(imported).toLocalFile();
        QVERIFY(path.startsWith(dir.path() + "/"));
        QCOMPARE(QFileInfo(path).fileName(), QStringLiteral("A #1.epub"));
        QCOMPARE(pick(bytes, QStringLiteral("A #1.EPUB")), imported);
        QVERIFY_THROWS_EXCEPTION(Error, pick("broken", QStringLiteral("A #1.EPUB")));
        book.title = QStringLiteral("Another book");
        QVERIFY(pick(writeEpub(book), QStringLiteral("A #1.EPUB")) != imported);

        const auto source = local::createNovelSource({});
        QList<novels::ChapterRef> chapters;
        QString title;
        QCOMPARE(source->book(imported, chapters).title, QStringLiteral("A borrowed book"));
        QCOMPARE(chapters.size(), 2);
        QVERIFY(!source->chapter(chapters[1].url, title).isEmpty());
        QCOMPARE(title, QStringLiteral("Two"));
    }
};

QTEST_GUILESS_MAIN(TextTests)
#include "tst_text.moc"
