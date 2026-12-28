#include "LiveLines.h"

#include <algorithm>

namespace sc {

void LiveLines::clear() {
    m_lines.clear();
    m_covered.clear();
    m_said.clear();
}

QString LiveLines::tidy(const QString &text) {
    QStringList out;
    for (const auto &line : text.split(QLatin1Char('\n')))
        if (const auto t = line.simplified(); !t.isEmpty() && !out.contains(t))
            out.append(t);
    // (More than that is a sign or a song in pieces, not speech.)
    return out.mid(0, 5).join(QLatin1Char('\n'));
}

QString LiveLines::escaped(const QString &text) {
    QString out;
    for (const auto c : text) {
        if (c == QLatin1Char('\n'))
            out += QLatin1String("\\N");
        else if (c == QLatin1Char('{'))
            out += QLatin1String("\\{");
        else if (c == QLatin1Char('\\'))
            out += QStringLiteral("\\\u2060");
        else if (c != QLatin1Char('\r'))
            out += c;
    }
    return out;
}

void LiveLines::heard(double time, double step, const QString &raw, double start, double end) {
    const auto text = tidy(raw);
    if (text.isEmpty())
        return;
    const double from = start >= 0 && start <= time ? start : time, to = end > time ? end : time + step;
    for (auto &line : m_lines)
        if (line.text == text && time >= line.first - step * 1.5 && time <= line.last + step * 1.5) {
            line.from = std::min(line.from, from);
            line.to = std::max(line.to, to);
            line.first = std::min(line.first, time);
            line.last = std::max(line.last, time);
            return;
        }
    m_lines.append({from, to, time, time, text});
}

void LiveLines::covered(double from, double to) {
    if (to <= from)
        return;
    QList<std::pair<double, double>> out;
    for (const auto &part : std::as_const(m_covered)) {
        if (part.second < from - 0.5 || part.first > to + 0.5) {
            out.append(part);
            continue;
        }
        from = std::min(from, part.first);
        to = std::max(to, part.second);
    }
    out.append({from, to});
    m_covered = out;
}

double LiveLines::knownUntil(double time) const {
    for (const auto &part : m_covered)
        if (time >= part.first - 0.5 && time < part.second)
            return part.second;
    return time;
}

QStringList LiveLines::ask(double time, int most, int few, double soon) {
    QList<const Line *> next;
    for (const auto &line : std::as_const(m_lines))
        if (line.to > time && !m_said.contains(line.text))
            next.append(&line);
    if (next.isEmpty())
        return {};
    std::sort(next.begin(), next.end(), [](const Line *a, const Line *b) { return a->from < b->from; });
    if (next.size() < few && next.first()->from - time > soon)
        return {};
    QStringList out;
    for (const auto *line : std::as_const(next))
        if (out.size() < most && !out.contains(line->text))
            out.append(line->text);
    for (const auto &text : std::as_const(out))
        m_said.insert(text, QString());
    return out;
}

void LiveLines::told(const QStringList &lines, const QStringList &said) {
    for (qsizetype i = 0; i < lines.size(); ++i) {
        const auto text = tidy(said.value(i));
        m_said.insert(lines.at(i), text.isEmpty() ? lines.at(i) : text);
    }
}

void LiveLines::forget(const QStringList &lines) {
    for (const auto &line : lines)
        if (m_said.value(line).isEmpty())
            m_said.remove(line);
}

QString LiveLines::at(double time) const {
    // Two people at once are a line of their own while both are heard: what
    // was seen nearest to now.
    const Line *best = nullptr;
    double nearest = 0;
    for (const auto &line : m_lines) {
        if (time < line.from || time >= line.to)
            continue;
        const double away = std::max({0.0, line.first - time, time - line.last});
        if (!best || away < nearest) {
            best = &line;
            nearest = away;
        }
    }
    if (!best)
        return {};
    const auto said = m_said.value(best->text);
    return said.isEmpty() ? best->text : said;
}

} // namespace sc
