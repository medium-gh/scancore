// Adapted from darkshadows34391/scancore e89d887 (GPL-3.0).
#include "SubtitleConvert.h"

#include "OldText.h"

#include <QRegularExpression>
#include <QStringList>

namespace sc::subs {

namespace {

QString stamp(QString time, double offset, bool end) {
    time = time.trimmed();
    if (time.count(QLatin1Char(':')) == 1)
        time.prepend(QLatin1String("00:"));
    time.replace(QLatin1Char('.'), QLatin1Char(','));
    // ASS uses H:MM:SS.cc
    static const QRegularExpression ass(QStringLiteral(R"(^(\d{1,4}):(\d{2}):(\d{2})[,.](\d{1,3})$)"));
    const auto m = ass.match(time);
    if (!m.hasMatch() || m.captured(2).toInt() >= 60 || m.captured(3).toInt() >= 60)
        return {};
    auto frac = m.captured(4);
    while (frac.size() < 3)
        frac.append(QLatin1Char('0'));
    const auto ms = ((m.captured(1).toLongLong() * 60 + m.captured(2).toInt()) * 60 +
                     m.captured(3).toInt()) * 1000 + frac.toInt() - qRound64(offset * 1000);
    if (end && ms <= 0)
        return {};
    const auto at = std::max<qint64>(0, ms);
    return QStringLiteral("%1:%2:%3,%4")
        .arg(at / 3600000, 2, 10, QLatin1Char('0'))
        .arg(at / 60000 % 60, 2, 10, QLatin1Char('0'))
        .arg(at / 1000 % 60, 2, 10, QLatin1Char('0'))
        .arg(at % 1000, 3, 10, QLatin1Char('0'));
}

QString stripAss(QString text) {
    text.replace(QLatin1String("\\N"), QLatin1String("\n"));
    text.replace(QLatin1String("\\n"), QLatin1String("\n"));
    static const QRegularExpression tags(QStringLiteral(R"(\{[^}]*\})"));
    text.remove(tags);
    return text.trimmed();
}

QByteArray vttOrSrt(const QString &text, double offset) {
    QStringList out;
    QString previous;
    int index = 1;
    const auto lines = text.split(QLatin1Char('\n'));
    for (int i = 0; i < lines.size(); ++i) {
        const auto line = lines[i].trimmed();
        const int arrow = line.indexOf(QLatin1String("-->"));
        if (arrow < 0)
            continue;
        const auto start = stamp(line.left(arrow), offset, false);
        const auto end = stamp(line.mid(arrow + 3).trimmed().section(QLatin1Char(' '), 0, 0), offset, true);
        if (start.isEmpty() || end.isEmpty())
            continue;
        QStringList cue;
        for (int j = i + 1; j < lines.size(); ++j) {
            const auto next = lines[j].trimmed();
            if (next.isEmpty())
                break;
            if (next.contains(QLatin1String("-->")))
                break;
            cue.append(next);
        }
        if (cue.isEmpty())
            continue;
        const auto block = start + QStringLiteral(" --> ") + end + '\n' + cue.join('\n');
        // WebVTT repeats a cue when it straddles a segment boundary.
        if (block != previous)
            out << QString::number(index++) << block << QString();
        previous = block;
    }
    return out.join(QLatin1Char('\n')).toUtf8();
}

QByteArray assToSrt(const QString &text, double offset) {
    QStringList out;
    int index = 1;
    int startField = 1, endField = 2, textField = 9, fields = 10;
    for (const auto &raw : text.split(QLatin1Char('\n'))) {
        const auto line = raw.trimmed();
        if (line.startsWith(QLatin1String("Format:"), Qt::CaseInsensitive)) {
            const auto names = line.mid(7).split(QLatin1Char(','));
            fields = names.size();
            for (int i = 0; i < names.size(); ++i) {
                const auto name = names[i].trimmed().toLower();
                if (name == QLatin1String("start"))
                    startField = i;
                else if (name == QLatin1String("end"))
                    endField = i;
                else if (name == QLatin1String("text"))
                    textField = i;
            }
            continue;
        }
        if (!line.startsWith(QLatin1String("Dialogue:"), Qt::CaseInsensitive))
            continue;
        const auto parts = line.mid(9).split(QLatin1Char(','));
        if (parts.size() < fields || startField >= fields || endField >= fields || textField >= fields)
            continue;
        const auto start = stamp(parts[startField], offset, false);
        const auto end = stamp(parts[endField], offset, true);
        QString cue = parts.mid(textField).join(QLatin1Char(','));
        cue = stripAss(cue);
        if (start.isEmpty() || end.isEmpty() || cue.isEmpty())
            continue;
        out << QString::number(index++) << start + QStringLiteral(" --> ") + end << cue << QString();
    }
    return out.join(QLatin1Char('\n')).toUtf8();
}

} // namespace

QByteArray toSrt(const QByteArray &body, double offset) {
    auto text = readableText(body);
    text.remove(QChar(0xFEFF));
    if (text.contains(QLatin1String("[Events]")) || text.contains(QLatin1String("Dialogue:")))
        return assToSrt(text, offset);
    return vttOrSrt(text, offset);
}

} // namespace sc::subs
