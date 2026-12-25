#pragma once

#include <QByteArray>
#include <QByteArrayView>
#include <QHash>
#include <QList>
#include <QString>
#include <QStringList>

#include <utility>

// Android's own record of a crash (its "tombstone", a protocol buffer that
// an app can read back about itself), as the few lines a report needs: the
// signal, the thread that crashed and where it was, inside Android's code
// too, and which code its registers led to. Field numbers: system/core/debuggerd/proto/tombstone.proto.
namespace sc::tombstone {

// One message's fields, in order; stops at the first that makes no sense.
class Fields {
public:
    explicit Fields(QByteArrayView data) : m_data(data) {}
    int number = 0;
    quint64 value = 0;   // a number
    QByteArrayView bytes; // a text or a message
    bool next() {
        quint64 key = 0;
        if (m_data.isEmpty() || !varint(&key))
            return false;
        number = int(key >> 3);
        value = 0;
        bytes = {};
        quint64 size = 0;
        switch (key & 7) {
        case 0: return varint(&value);
        case 1: size = 8; break;
        case 2:
            if (!varint(&size))
                return false;
            break;
        case 5: size = 4; break;
        default: return false;
        }
        if (size > quint64(m_data.size()))
            return false;
        bytes = m_data.first(qsizetype(size));
        m_data = m_data.sliced(qsizetype(size));
        return true;
    }

private:
    bool varint(quint64 *out) {
        *out = 0;
        for (int i = 0; i < 10 && i < m_data.size(); ++i) {
            const auto byte = quint8(m_data[i]);
            *out |= quint64(byte & 0x7f) << (7 * i);
            if (!(byte & 0x80)) {
                m_data = m_data.sliced(i + 1);
                return true;
            }
        }
        return false;
    }
    QByteArrayView m_data;
};

inline QString hex(quint64 value) { return QStringLiteral("0x") + QString::number(value, 16); }

inline QString frame(QByteArrayView message, int index) {
    Fields f(message);
    quint64 at = 0, offset = 0;
    QString function, file;
    while (f.next()) {
        if (f.number == 1) at = f.value;
        else if (f.number == 4) function = QString::fromUtf8(f.bytes);
        else if (f.number == 5) offset = f.value;
        else if (f.number == 6) file = QString::fromUtf8(f.bytes);
    }
    // (The folder of an installed app holds random names.)
    return QStringLiteral("#%1 %2 %3").arg(index).arg(file.section(QLatin1Char('/'), -1), hex(at)) +
           (function.isEmpty() ? QString() : QStringLiteral(" (%1+%2)").arg(function.left(160)).arg(offset));
}

// A library's part in memory.
struct Mapping {
    quint64 from = 0, to = 0, offset = 0;
    QString name;
};

// "libQt6Core.so+0x1234", as our own backtraces count (from where the
// library starts), or nothing outside of libraries.
inline QString place(const QList<Mapping> &maps, quint64 address) {
    for (qsizetype i = 0; i < maps.size(); ++i) {
        const auto &m = maps[i];
        if (address < m.from || address >= m.to)
            continue;
        if (!m.name.contains(QLatin1String(".so")))
            return {};
        auto start = i;
        for (auto j = i - 1; j >= 0 && j >= i - 12; --j)
            if (maps[j].name == m.name && maps[j].offset < maps[start].offset)
                start = j;
        return m.name.section(QLatin1Char('/'), -1).section(QLatin1Char('!'), -1) + QLatin1Char('+') + hex(address - maps[start].from);
    }
    return {};
}

// What a thread's registers lead to: a library, or an object that points
// into one (its class, the function a queued call holds). A call on an
// object that is gone leaves nothing else behind that names it. Only places
// in libraries, never what the memory holds.
inline QString registers(QByteArrayView thread, const QList<Mapping> &maps, int most = 14) {
    const auto plain = [](quint64 address) { return address & 0x00ffffffffffffffull; }; // (Heap addresses carry a tag.)
    QList<std::pair<QString, quint64>> values;
    QHash<QString, QString> objects;
    for (Fields t(thread); t.next();) {
        if (t.number != 3 && t.number != 5)
            continue;
        QString name;
        quint64 value = 0;
        QByteArrayView memory;
        for (Fields r(t.bytes); r.next();) {
            if (r.number == 1) name = QString::fromUtf8(r.bytes);
            else if (r.number == (t.number == 3 ? 2 : 3)) value = plain(r.value);
            else if (t.number == 5 && r.number == 4) memory = r.bytes;
        }
        if (t.number == 3) {
            values.append({name, value});
            continue;
        }
        // (The registers come first.)
        quint64 at = 0;
        for (const auto &v : std::as_const(values))
            if (v.first == name)
                at = v.second;
        QStringList parts;
        for (qsizetype i = 0; i + 8 <= memory.size() && parts.size() < 4; i += 8) {
            quint64 word = 0;
            for (int b = 7; b >= 0; --b)
                word = word << 8 | quint8(memory[i + b]);
            if (value + quint64(i) < at)
                continue;
            const auto to = place(maps, plain(word));
            if (!to.isEmpty())
                parts.append(QStringLiteral("[%1] %2").arg(value + quint64(i) - at).arg(to));
        }
        objects.insert(name, parts.join(QLatin1Char(' ')));
    }
    QStringList lines;
    for (const auto &[name, value] : std::as_const(values)) {
        if (name == QLatin1String("pc") || name == QLatin1String("sp") || lines.size() >= most)
            continue;
        const auto direct = place(maps, value);
        const auto &line = direct.isEmpty() ? objects.value(name) : direct;
        if (!line.isEmpty())
            lines.append(name + QLatin1Char(' ') + line);
    }
    return lines.join(QLatin1Char('\n'));
}

// The lines, or nothing when it is no such record.
inline QString crashedThread(QByteArrayView record, int frames = 40) {
    quint64 tid = 0;
    QString signal, address, message;
    QStringList causes, stack;
    QString name, held;
    QList<Mapping> maps;
    // The thread is named before the threads come, but nothing promises it.
    for (Fields f(record); f.next();) {
        if (f.number == 6) {
            tid = f.value;
        } else if (f.number == 10) {
            quint64 number = 0;
            QString code;
            for (Fields s(f.bytes); s.next();) {
                if (s.number == 1) number = s.value;
                else if (s.number == 2) signal = QString::fromUtf8(s.bytes);
                else if (s.number == 4) code = QString::fromUtf8(s.bytes);
                else if (s.number == 8 && s.value && address.isEmpty()) address = hex(0);
                else if (s.number == 9) address = hex(s.value);
            }
            signal = QStringLiteral("signal %1 (%2), %3").arg(number).arg(signal, code);
        } else if (f.number == 14) {
            message = QString::fromUtf8(f.bytes).left(400);
        } else if (f.number == 15) {
            for (Fields c(f.bytes); c.next();)
                if (c.number == 1)
                    causes.append(QString::fromUtf8(c.bytes).left(400));
        } else if (f.number == 17) {
            Mapping m;
            for (Fields c(f.bytes); c.next();) {
                if (c.number == 1) m.from = c.value;
                else if (c.number == 2) m.to = c.value;
                else if (c.number == 3) m.offset = c.value;
                else if (c.number == 7) m.name = QString::fromUtf8(c.bytes);
            }
            maps.append(m);
        }
    }
    for (Fields f(record); f.next();) {
        // 25: an app's own threads where its code is translated (an emulator).
        if (f.number != 16 && f.number != 25)
            continue;
        quint64 key = 0;
        QByteArrayView thread;
        for (Fields e(f.bytes); e.next();) {
            if (e.number == 1) key = e.value;
            else if (e.number == 2) thread = e.bytes;
        }
        if (key != tid)
            continue;
        QStringList lines;
        int index = 0;
        for (Fields t(thread); t.next();) {
            if (t.number == 2) name = QString::fromUtf8(t.bytes);
            else if (t.number == 4 && index < frames) lines.append(frame(t.bytes, index++));
        }
        if (!lines.isEmpty() && (stack.isEmpty() || f.number == 25)) {
            stack = lines;
            held = registers(thread, maps);
        }
    }
    if (!tid || signal.isEmpty())
        return {};
    QString out = signal + (address.isEmpty() ? QString() : QStringLiteral(" at ") + address) + QStringLiteral(", thread ") + (name.isEmpty() ? QStringLiteral("?") : name);
    for (const auto &line : {message, causes.join(QStringLiteral("; "))})
        if (!line.isEmpty())
            out += QLatin1Char('\n') + line;
    out += QLatin1Char('\n') + stack.join(QLatin1Char('\n'));
    return held.isEmpty() ? out : out + QStringLiteral("\nRegisters:\n") + held;
}

} // namespace sc::tombstone
