#pragma once

#include <QHash>
#include <QList>
#include <QStringList>

#include <utility>

namespace sc {

// A video's subtitles, read some seconds ahead of its picture (MpvPlayer),
// and what they say in the viewer's language. All times are the subtitles'
// own, in seconds.
class LiveLines {
public:
    void clear();

    // What they say at `time`, looked at every `step` seconds in order, and
    // from when to when (-1: not known).
    void heard(double time, double step, const QString &text, double start, double end);
    // Looked at all of it from `from` to `to`.
    void covered(double from, double to);
    // Up to where they are known from `time` on; `time` when they are not.
    double knownUntil(double time) const;

    // What to translate now, the next line first. While the next one is
    // still `soon` seconds away it waits until there are `few`: one question
    // for several lines. Not asked again until told() or forget().
    QStringList ask(double time, int most = 14, int few = 4, double soon = 9);
    void told(const QStringList &lines, const QStringList &said);
    void forget(const QStringList &lines);

    // What to show at `time`: translated, until then as it is.
    QString at(double time) const;

    // Without repeated lines (a caption's shadow is a line of its own).
    static QString tidy(const QString &text);
    // As the text of an ASS event, which shows all of it as it is.
    static QString escaped(const QString &text);

private:
    struct Line {
        double from, to;
        double first, last; // seen at
        QString text;
    };
    QList<Line> m_lines;
    QList<std::pair<double, double>> m_covered;
    QHash<QString, QString> m_said; // "" while it is asked for
};

} // namespace sc
