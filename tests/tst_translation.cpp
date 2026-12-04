// The translator's languages (core/translation/Languages) and what the
// services are asked (core/translation/Cloud): codes as each service wants
// them, the source said only when it is known, the language a text is in.
#include "core/Http.h"
#include "core/translation/Cloud.h"
#include "core/translation/Languages.h"
#include "core/translation/Layout.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QtTest>

using namespace sc;
using namespace sc::translation;

class TranslationTests : public QObject {
    Q_OBJECT
    QList<QJsonObject> m_asked;
    QList<QUrl> m_urls;

    void answerLikeGoogle() {
        m_asked.clear();
        m_urls.clear();
        Http::setTestHandler([this](const Request &request) -> std::optional<Response> {
            const auto body = QJsonDocument::fromJson(request.body).object();
            m_asked.append(body);
            m_urls.append(request.url);
            Response response;
            response.status = 200;
            QJsonArray out;
            if (request.url.host().contains(QLatin1String("deepl"))) {
                for (const auto &t : body.value(QStringLiteral("text")).toArray())
                    out.append(QJsonObject{{"text", t.toString() + QStringLiteral("!")}});
                response.body = QJsonDocument(QJsonObject{{"translations", out}}).toJson();
            } else {
                for (const auto &t : body.value(QStringLiteral("q")).toArray())
                    out.append(QJsonObject{{"translatedText", t.toString() + QStringLiteral("!")}});
                response.body = QJsonDocument(QJsonObject{{"data", QJsonObject{{"translations", out}}}}).toJson();
            }
            response.contentType = "application/json";
            return response;
        });
    }

private slots:
    void cleanup() { Http::setTestHandler({}); }

    void canonicalCodes() {
        QCOMPARE(canonical(QStringLiteral("pt_BR")), QStringLiteral("pt-BR"));
        QCOMPARE(canonical(QStringLiteral("pt-pt")), QStringLiteral("pt-PT"));
        QCOMPARE(canonical(QStringLiteral("pt")), QStringLiteral("pt"));
        QCOMPARE(canonical(QStringLiteral("zh_CN")), QStringLiteral("zh"));
        QCOMPARE(canonical(QStringLiteral("zh-Hans")), QStringLiteral("zh"));
        QCOMPARE(canonical(QStringLiteral("zh_TW")), QStringLiteral("zh-Hant"));
        QCOMPARE(canonical(QStringLiteral("zh-hant")), QStringLiteral("zh-Hant"));
        QCOMPARE(canonical(QStringLiteral("es-419")), QStringLiteral("es"));
        QCOMPARE(canonical(QStringLiteral("EN")), QStringLiteral("en"));
        QCOMPARE(canonical(QStringLiteral("tl")), QStringLiteral("fil"));
        QCOMPARE(canonical(QStringLiteral("in")), QStringLiteral("id"));
        // What names no one language.
        for (const auto *none : {"", "*", "all", "multi", "mul", "und", "C", "auto"})
            QCOMPARE(canonical(QLatin1String(none)), QString());
        QVERIFY(sameLanguage(QStringLiteral("pt_BR"), QStringLiteral("pt")));
        QVERIFY(!sameLanguage(QStringLiteral("zh_CN"), QStringLiteral("zh_TW")));
        QVERIFY(!sameLanguage(QStringLiteral("all"), QStringLiteral("all")));
    }

    void serviceCodes() {
        QCOMPARE(googleCode(QStringLiteral("zh_CN")), QStringLiteral("zh-CN"));
        QCOMPARE(googleCode(QStringLiteral("zh_TW")), QStringLiteral("zh-TW"));
        QCOMPARE(googleCode(QStringLiteral("pt_BR")), QStringLiteral("pt"));
        QCOMPARE(googleCode(QStringLiteral("pt_PT")), QStringLiteral("pt-PT"));
        QCOMPARE(googleCode(QStringLiteral("fil")), QStringLiteral("tl"));
        QCOMPARE(googleCode(QStringLiteral("ja")), QStringLiteral("ja"));
        QCOMPARE(deeplTarget(QStringLiteral("en")), QStringLiteral("EN-US"));
        QCOMPARE(deeplTarget(QStringLiteral("pt_PT")), QStringLiteral("PT-PT"));
        QCOMPARE(deeplTarget(QStringLiteral("pt_BR")), QStringLiteral("PT-BR"));
        QCOMPARE(deeplTarget(QStringLiteral("zh_CN")), QStringLiteral("ZH-HANS"));
        QCOMPARE(deeplTarget(QStringLiteral("zh_TW")), QStringLiteral("ZH-HANT"));
        QCOMPARE(deeplTarget(QStringLiteral("ja")), QStringLiteral("JA"));
        QCOMPARE(deeplSource(QStringLiteral("zh-Hant")), QStringLiteral("ZH"));
        QCOMPARE(nameForPrompt(QStringLiteral("zh_TW")), QStringLiteral("Traditional Chinese"));
        QCOMPARE(nameForPrompt(QStringLiteral("ja")), QStringLiteral("Japanese"));
    }

    void guessesLanguages() {
        QCOMPARE(guessLanguage(QStringLiteral("어디 가는 거야? 도망쳐!")).language, QStringLiteral("ko"));
        QCOMPARE(guessLanguage(QStringLiteral("どこへ行くの？逃げろ！")).language, QStringLiteral("ja"));
        QCOMPARE(guessLanguage(QStringLiteral("你要去哪里？快跑！")).language, QStringLiteral("zh"));
        QCOMPARE(guessLanguage(QStringLiteral("Куда ты идёшь? Беги!")).language, QStringLiteral("ru"));
        QCOMPARE(guessLanguage(QStringLiteral("Bạn đang đi đâu vậy? Chạy đi!")).language, QStringLiteral("vi"));
        const auto english = guessLanguage(QStringLiteral("Where are you going? I told you to run, and you just stood there."));
        QCOMPARE(english.language, QStringLiteral("en"));
        QVERIFY(english.sure);
        const auto spanish = guessLanguage(QStringLiteral("¿A dónde vas? Te dije que corrieras y no te moviste de ahí."));
        QCOMPARE(spanish.language, QStringLiteral("es"));
        QVERIFY(spanish.sure);
        const auto french = guessLanguage(QStringLiteral("Où vas-tu ? Je t’ai dit de courir et tu es resté là."));
        QCOMPARE(french.language, QStringLiteral("fr"));
        // Too little to tell.
        QVERIFY(!guessLanguage(QStringLiteral("RUN!")).sure);
        QVERIFY(guessLanguage(QStringLiteral("!!! 123")).language.isEmpty());
    }

    void sourceOfText() {
        // A source's language unless the text is plainly in another script.
        const auto korean = sourceFor(QStringLiteral("en"), {QStringLiteral("어디 가?"), QStringLiteral("도망쳐!")});
        QCOMPARE(korean.language, QStringLiteral("ko"));
        QVERIFY(korean.trusted);
        const auto english = sourceFor(QStringLiteral("en"), {QStringLiteral("RUN!")});
        QCOMPARE(english.language, QStringLiteral("en"));
        QVERIFY(english.trusted);
        // Kanji alone from a Japanese source stays Japanese.
        QCOMPARE(sourceFor(QStringLiteral("ja"), {QStringLiteral("東京駅")}).language, QStringLiteral("ja"));
        // "All languages": the guess, trusted only when sure.
        QCOMPARE(sourceFor(QStringLiteral("all"), {QStringLiteral("逃げろ！")}).language, QStringLiteral("ja"));
        QVERIFY(!sourceFor(QStringLiteral("*"), {QStringLiteral("RUN!")}).trusted);
        QCOMPARE(sourceFor(QStringLiteral("es-419"), {QStringLiteral("¡Corre!")}).language, QStringLiteral("es"));
    }

    void leavesMarksAlone() {
        // Page numbers, arrows, dots and what the reader is unsure of
        // (marks of the drawing) are not translated.
        QVERIFY(worthTranslating(QStringLiteral("어디 가?"), 0.97));
        QVERIFY(worthTranslating(QStringLiteral("TV"), 0.9));
        QVERIFY(!worthTranslating(QStringLiteral("2"), 0.95));
        QVERIFY(!worthTranslating(QStringLiteral("→"), 0.95));
        QVERIFY(!worthTranslating(QStringLiteral("……"), 0.95));
        QVERIFY(!worthTranslating(QStringLiteral("在"), 0.16));
        QVERIFY(!worthTranslating(QStringLiteral("V17.c创源画"), 0.54));
    }

    void googleIsAskedInItsCodes() {
        answerLikeGoogle();
        const auto out = google({QStringLiteral("Hello")}, QStringLiteral("en"), QStringLiteral("zh_TW"), QStringLiteral("key"));
        QCOMPARE(out, QStringList{QStringLiteral("Hello!")});
        QCOMPARE(m_asked.last().value(QStringLiteral("target")).toString(), QStringLiteral("zh-TW"));
        QCOMPARE(m_asked.last().value(QStringLiteral("source")).toString(), QStringLiteral("en"));
        // No one language: Google finds out itself.
        google({QStringLiteral("Hola")}, QStringLiteral("all"), QStringLiteral("pt_BR"), QStringLiteral("key"));
        QVERIFY(!m_asked.last().contains(QStringLiteral("source")));
        QCOMPARE(m_asked.last().value(QStringLiteral("target")).toString(), QStringLiteral("pt"));
        google({QStringLiteral("Hola")}, QStringLiteral("es-419"), QStringLiteral("ja"), QStringLiteral("key"));
        QCOMPARE(m_asked.last().value(QStringLiteral("source")).toString(), QStringLiteral("es"));
        QCOMPARE(m_asked.last().value(QStringLiteral("target")).toString(), QStringLiteral("ja"));
    }

    void deeplIsAskedInItsCodes() {
        answerLikeGoogle();
        deepl({QStringLiteral("Hello")}, QStringLiteral("*"), QStringLiteral("zh_CN"), QStringLiteral("k:fx"));
        QCOMPARE(m_asked.last().value(QStringLiteral("target_lang")).toString(), QStringLiteral("ZH-HANS"));
        QVERIFY(!m_asked.last().contains(QStringLiteral("source_lang")));
        deepl({QStringLiteral("Olá")}, QStringLiteral("pt-BR"), QStringLiteral("en"), QStringLiteral("k:fx"));
        QCOMPARE(m_asked.last().value(QStringLiteral("source_lang")).toString(), QStringLiteral("PT"));
        QCOMPARE(m_asked.last().value(QStringLiteral("target_lang")).toString(), QStringLiteral("EN-US"));
    }

    void visionHintsOnlyOneLanguage() {
        m_asked.clear();
        Http::setTestHandler([this](const Request &request) -> std::optional<Response> {
            m_asked.append(QJsonDocument::fromJson(request.body).object());
            Response response;
            response.status = 200;
            response.body = R"({"responses":[{}]})";
            return response;
        });
        googleVision("jpeg", QStringLiteral("*"), QStringLiteral("key"));
        QVERIFY(!m_asked.last().value(QStringLiteral("requests")).toArray().first().toObject().contains(QStringLiteral("imageContext")));
        googleVision("jpeg", QStringLiteral("ja"), QStringLiteral("key"));
        QCOMPARE(m_asked.last()
                     .value(QStringLiteral("requests")).toArray().first().toObject()
                     .value(QStringLiteral("imageContext")).toObject()
                     .value(QStringLiteral("languageHints")).toArray().first().toString(),
                 QStringLiteral("ja"));
    }
};

QTEST_MAIN(TranslationTests)
#include "tst_translation.moc"
