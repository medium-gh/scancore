#pragma once

#include <QString>
#include <QStringList>

namespace sc::translation {

// Languages as the translator passes them around. Sources, settings and
// services spell them differently ("pt_BR", "zh-Hans", "es-419", "all",
// "*"); everything inside the translator uses one form, canonical():
// "" for no one language, else the base code in lower case, except
// Traditional Chinese ("zh-Hant") and Portuguese with its country
// ("pt-BR", "pt-PT"), which services tell apart.
QString canonical(const QString &code);
// The base language of a canonical code ("zh-Hant" → "zh").
QString baseOf(const QString &code);
// Whether two codes are the same language for translating (zh and zh-Hant
// are not; pt and pt-BR are).
bool sameLanguage(const QString &a, const QString &b);

// The writing system of a canonical code: "latin", "hangul", "kana" (and
// Han), "han", "cyrillic", "arabic", "thai", "devanagari", "greek",
// "hebrew", or "" when unknown.
QString scriptOfLanguage(const QString &code);

// The language a text is written in, guessed from its letters: the script
// first (Hangul is Korean, kana Japanese, …), then for the Latin script the
// commonest short words of the languages SCANCORE translates. `sure` is set
// when the guess is clear (a script only one language here uses, or
// enough words that only one language has).
struct Guess {
    QString language;
    QString script;
    bool sure = false;
};
Guess guessLanguage(const QString &text);

// The language to translate `texts` from: the one declared (a source's
// language) unless the text is plainly in another script (a Korean raw on a
// source said to be English), else the guess ("" when there is no
// telling). `trusted` is false for a mere guess: services that find the
// language themselves are better not told it then.
struct Source {
    QString language;
    bool trusted = false;
};
Source sourceFor(const QString &declared, const QStringList &texts);

// The codes each service wants.
QString deeplTarget(const QString &code);
QString deeplSource(const QString &code);
QString googleCode(const QString &code);
// A language's name in English, for a model's prompt ("Traditional Chinese").
QString nameForPrompt(const QString &code);

} // namespace sc::translation
