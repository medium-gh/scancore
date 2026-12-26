#include "ZipParts.h"

#include "core/Http.h"

#include <QFileInfo>
#include <QObject>
#include <QRegularExpression>
#include <QStringDecoder>

#include <algorithm>

#ifdef SCANCORE_ZLIB_QT
#include <QtZlib/zlib.h>
#elif defined(SCANCORE_ZLIB)
#include <zlib.h>
#endif

namespace sc::zip {

namespace {

int u16(const QByteArray &d, qsizetype at) { return uchar(d[at]) | uchar(d[at + 1]) << 8; }
qint64 u32(const QByteArray &d, qsizetype at) { return qint64(u16(d, at)) | qint64(u16(d, at + 2)) << 16; }
qint64 u64(const QByteArray &d, qsizetype at) { return u32(d, at) | u32(d, at + 4) << 32; }
constexpr qint64 kFull = 0xffffffff;
// A list longer than this is no comic's.
constexpr qint64 kMostListed = 64 * 1024 * 1024;

[[noreturn]] void damaged() { throw Error(QObject::tr("Image unavailable."), 422); }

// Its name says whether it is in UTF-8; many are without saying so.
QString nameFrom(const QByteArray &raw) {
    QStringDecoder utf8(QStringDecoder::Utf8, QStringDecoder::Flag::Stateless);
    const QString text = utf8(raw);
    return utf8.hasError() ? QString::fromLatin1(raw) : text;
}

} // namespace

bool canInflate() {
#ifdef SCANCORE_ZLIB
    return true;
#else
    return false;
#endif
}

QByteArray inflated(const QByteArray &packed, qint64 expected, qint64 most, bool *tooLarge) {
#ifdef SCANCORE_ZLIB
    const auto refuse = [&] {
        if (tooLarge)
            *tooLarge = true;
        return QByteArray();
    };
    if (expected > most)
        return refuse();
    z_stream z{};
    if (inflateInit2(&z, -MAX_WBITS) != Z_OK)
        return {};
    // (Nothing larger than what it says, first: it is rarely more.)
    QByteArray out(std::max<qint64>(expected, 1), Qt::Uninitialized);
    z.next_in = reinterpret_cast<Bytef *>(const_cast<char *>(packed.constData()));
    z.avail_in = uInt(packed.size());
    qint64 have = 0;
    int state = Z_OK;
    while (state == Z_OK) {
        if (have == out.size()) {
            if (have > most)
                break;
            out.resize(std::min(have * 2, most + 1));
        }
        z.next_out = reinterpret_cast<Bytef *>(out.data()) + have;
        z.avail_out = uInt(out.size() - have);
        state = inflate(&z, Z_NO_FLUSH);
        have = out.size() - z.avail_out;
        // All of it read, and it does not end: cut off.
        if (state == Z_OK && z.avail_in == 0 && z.avail_out > 0)
            break;
    }
    inflateEnd(&z);
    if (have > most)
        return refuse();
    // (A damaged one: as much as could be read.)
    out.truncate(have);
    return out;
#else
    Q_UNUSED(packed)
    Q_UNUSED(expected)
    Q_UNUSED(most)
    Q_UNUSED(tooLarge)
    return {};
#endif
}

std::optional<QList<Part>> list(qint64 size, const Read &read) {
    if (size < 22)
        return std::nullopt;
    const auto tail = std::min(size, kTail);
    const auto end = read(size - tail, tail);
    const auto at = end.lastIndexOf("PK\5\6");
    if (at < 0 || at + 22 > end.size())
        return std::nullopt;
    // In several files.
    if (const int disk = u16(end, at + 4); disk != 0 && disk != 0xffff)
        return std::nullopt;
    qint64 count = u16(end, at + 10), length = u32(end, at + 12), start = u32(end, at + 16);
    // A large one (ZIP64) says it once more, before that.
    if (count == 0xffff || length == kFull || start == kFull) {
        if (at < 20 || end.mid(at - 20, 4) != "PK\6\7")
            return std::nullopt;
        const auto larger = u64(end, at - 12);
        if (larger < 0 || larger > size - 56)
            return std::nullopt;
        const auto more = read(larger, 56);
        if (more.size() < 56 || !more.startsWith("PK\6\6"))
            return std::nullopt;
        count = u64(more, 32);
        length = u64(more, 40);
        start = u64(more, 48);
    }
    if (length <= 0 || length > kMostListed || start < 0 || start > size - length)
        return std::nullopt;
    const auto all = start >= size - tail ? end.mid(start - (size - tail), length) : read(start, length);
    QList<Part> out;
    for (qsizetype p = 0; count-- > 0;) {
        if (p + 46 > all.size() || all.mid(p, 4) != "PK\1\2")
            return std::nullopt;
        const int name = u16(all, p + 28), extra = u16(all, p + 30), note = u16(all, p + 32);
        if (p + 46 + name + extra > all.size())
            return std::nullopt;
        Part part;
        part.name = nameFrom(all.mid(p + 46, name));
        part.method = u16(all, p + 10);
        part.packed = u32(all, p + 20);
        part.size = u32(all, p + 24);
        part.at = u32(all, p + 42);
        part.before = name + extra;
        if (part.packed == kFull || part.size == kFull || part.at == kFull) {
            // The ones that did not fit, in this order.
            for (qsizetype x = p + 46 + name; x + 4 <= p + 46 + name + extra;) {
                const int kind = u16(all, x), bytes = u16(all, x + 2);
                qsizetype v = x + 4;
                x += 4 + bytes;
                if (kind != 1 || x > p + 46 + name + extra)
                    continue;
                for (auto *value : {&part.size, &part.packed, &part.at})
                    if (*value == kFull && v + 8 <= x) {
                        *value = u64(all, v);
                        v += 8;
                    }
            }
        }
        // Locked, or packed in a way not known here.
        if (u16(all, p + 8) & 1 || (part.method != 0 && part.method != 8) || part.packed < 0 || part.size < 0 || part.at < 0 || part.at > size)
            return std::nullopt;
        if (!part.name.endsWith(QLatin1Char('/')))
            out.append(part);
        p += 46 + name + extra + note;
    }
    return out;
}

QByteArray unpack(const Part &part, const Read &read, qint64 most) {
    if (part.packed > most || part.size > most)
        damaged();
    // Its own header repeats the name; what follows that may be a little
    // longer or shorter there than the list says.
    auto data = read(part.at, 30 + part.before + 64 + part.packed);
    if (data.size() < 30 || !data.startsWith("PK\3\4"))
        damaged();
    const qint64 start = 30 + u16(data, 26) + u16(data, 28);
    if (const auto missing = start + part.packed - data.size(); missing > 0)
        data += read(part.at + data.size(), missing);
    if (data.size() < start + part.packed)
        damaged();
    const auto packed = data.mid(start, part.packed);
    if (part.method == 0)
        return packed;
    bool tooLarge = false;
    const auto out = inflated(packed, part.size, most, &tooLarge);
    if (tooLarge || out.isEmpty())
        damaged();
    return out;
}

QString mark(const Part &part) {
    return QStringLiteral("zip=%1-%2-%3-%4-%5.%6").arg(part.at).arg(part.packed).arg(part.size).arg(part.method).arg(part.before)
        .arg(QFileInfo(part.name).suffix().toLower());
}

std::optional<Part> marked(const QString &fragment) {
    static const QRegularExpression shape(QStringLiteral("^zip=(\\d{1,18})-(\\d{1,12})-(\\d{1,12})-(0|8)-(\\d{1,6})\\.(\\w*)$"));
    const auto m = shape.match(fragment);
    if (!m.hasMatch())
        return std::nullopt;
    Part part;
    part.at = m.captured(1).toLongLong();
    part.packed = m.captured(2).toLongLong();
    part.size = m.captured(3).toLongLong();
    part.method = m.captured(4).toInt();
    part.before = m.captured(5).toInt();
    part.name = QStringLiteral("page.") + m.captured(6);
    return part;
}

} // namespace sc::zip
