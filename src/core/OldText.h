#pragma once

#include <QByteArray>
#include <QString>

// Text in the encodings of before UTF-8 (Windows' code pages): subtitle files
// and some sites still come in them, and Qt itself reads none on a phone.
namespace sc {

// `bytes` in a Windows code page (1251), by what the system has for it.
QString fromCodepage(const QByteArray &bytes, int codepage);
// …by its name ("gbk", "windows-1251", "shift_jis"); 0 for one not known.
int codepageOf(const QString &label);
// The code page text that is no UTF-8 is most likely in: by its bytes, and
// by its language ("ru") where they fit several.
int guessCodepage(const QByteArray &bytes, const QString &language = {});
// Text in UTF-8, UTF-16 or one of those.
QString readableText(const QByteArray &bytes, const QString &language = {});
bool isUtf8(const QByteArray &bytes);

} // namespace sc
