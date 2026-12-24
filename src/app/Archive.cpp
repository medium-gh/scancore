#include "Archive.h"

#include "core/Http.h"

#include <QObject>
#include <QBuffer>
#include <QDir>
#include <QFile>
#include <QFileInfo>

#if !defined(Q_OS_ANDROID)
#include <QtCore/private/qzipreader_p.h>
#endif
#if defined(SCANCORE_HAVE_ZLIB) || defined(Q_OS_ANDROID)
#include <zlib.h>
#endif

namespace sc::archive {

namespace {

[[noreturn]] void damaged() { throw Error(QObject::tr("The download was damaged. Try again.")); }

QByteArray gunzip(const QByteArray &data) {
#ifdef SCANCORE_HAVE_ZLIB
    z_stream stream{};
    if (inflateInit2(&stream, 16 + MAX_WBITS) != Z_OK)
        damaged();
    QByteArray out;
    stream.next_in = reinterpret_cast<Bytef *>(const_cast<char *>(data.constData()));
    stream.avail_in = uInt(data.size());
    static thread_local char buffer[256 * 1024];
    int result = Z_OK;
    while (result == Z_OK) {
        stream.next_out = reinterpret_cast<Bytef *>(buffer);
        stream.avail_out = sizeof buffer;
        result = inflate(&stream, Z_NO_FLUSH);
        out.append(buffer, qsizetype(sizeof buffer - stream.avail_out));
    }
    inflateEnd(&stream);
    if (result != Z_STREAM_END)
        damaged();
    return out;
#else
    Q_UNUSED(data)
    throw Error(QStringLiteral("This build cannot unpack the download."));
#endif
}

// The entry's path without the archive's top folder, if it is safe and wanted.
QString inside(const QString &name, const Keep &keep) {
    const auto relative = name.section(QLatin1Char('/'), 1);
    if (relative.isEmpty() || relative.contains(QLatin1String("..")) || relative.startsWith(QLatin1Char('/')))
        return {};
    if (keep && !keep(relative))
        return {};
    return relative;
}

void write(const QString &path, const char *data, qint64 size) {
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile out(path);
    if (!out.open(QIODevice::WriteOnly) || out.write(data, size) != size)
        throw Error(QStringLiteral("Could not write to the app data folder."));
}

} // namespace

void untarGz(const QByteArray &data, const QString &to, const Keep &keep) {
    const auto tar = gunzip(data);
    const auto octal = [&](qsizetype at, int size) {
        auto field = QByteArray(tar.constData() + at, size);
        field.truncate(field.indexOf('\0') < 0 ? size : field.indexOf('\0'));
        return field.trimmed().toLongLong(nullptr, 8);
    };
    const auto text = [&](qsizetype at, int size) {
        const auto field = QByteArray(tar.constData() + at, size);
        return QString::fromUtf8(field.left(field.indexOf('\0') < 0 ? size : field.indexOf('\0')));
    };
    for (qsizetype at = 0; at + 512 <= tar.size();) {
        if (tar.at(at) == 0)
            break; // the end: blocks of zeros
        auto name = text(at, 100);
        // ustar keeps long names' start in a prefix.
        if (QByteArray(tar.constData() + at + 257, 5) == "ustar") {
            const auto prefix = text(at + 345, 155);
            if (!prefix.isEmpty())
                name = prefix + QLatin1Char('/') + name;
        }
        const auto size = octal(at + 124, 12);
        const auto mode = octal(at + 100, 8);
        const char type = tar.at(at + 156);
        const auto link = text(at + 157, 100);
        const qsizetype start = at + 512;
        at = start + (size + 511) / 512 * 512;
        const auto relative = inside(name, keep);
        if (relative.isEmpty())
            continue;
        const auto path = to + QLatin1Char('/') + relative;
        if (type == '5') {
            QDir().mkpath(path);
        } else if (type == '2') {
            // Only links to a file beside them (libfoo.so -> libfoo.so.1);
            // never to the folder itself or above it.
            if (link.isEmpty() || link.contains(QLatin1Char('/')) || link == QLatin1String(".") || link == QLatin1String(".."))
                continue;
            QDir().mkpath(QFileInfo(path).absolutePath());
            QFile::remove(path);
            QFile::link(link, path);
        } else if (type == '0' || type == 0) {
            if (start + size > tar.size())
                damaged();
            write(path, tar.constData() + start, size);
            if (mode & 0111) {
                QFile file(path);
                file.setPermissions(file.permissions() | QFile::ExeOwner | QFile::ExeGroup | QFile::ExeOther);
            }
        }
    }
}

void unzip(const QByteArray &data, const QString &to, const Keep &keep) {
#if !defined(Q_OS_ANDROID)
    QByteArray copy = data;
    QBuffer buffer(&copy);
    buffer.open(QIODevice::ReadOnly);
    QZipReader zip(&buffer);
    if (!zip.isReadable())
        damaged();
    for (const auto &entry : zip.fileInfoList()) {
        const auto relative = inside(entry.filePath, keep);
        if (relative.isEmpty())
            continue;
        const auto path = to + QLatin1Char('/') + relative;
        if (entry.isDir) {
            QDir().mkpath(path);
            continue;
        }
        const auto bytes = zip.fileData(entry.filePath);
        write(path, bytes.constData(), bytes.size());
    }
#else
    Q_UNUSED(data)
    Q_UNUSED(to)
    Q_UNUSED(keep)
    damaged();
#endif
}

QByteArray zipEntry(const QByteArray &local, const QByteArray &name, qint64 compressed, qint64 size) {
    const auto u16 = [&](int at) { return int(uchar(local[at])) | int(uchar(local[at + 1])) << 8; };
    if (local.size() < 30 || uchar(local[0]) != 0x50 || uchar(local[1]) != 0x4b || uchar(local[2]) != 0x03 || uchar(local[3]) != 0x04)
        damaged();
    const int method = u16(8), nameLength = u16(26), extra = u16(28);
    const qint64 start = 30 + nameLength + extra;
    if (local.mid(30, nameLength) != name || local.size() < start + compressed || (method != 8 && method != 0))
        damaged();
    if (method == 0) {
        if (compressed != size)
            damaged();
        return local.mid(start, size);
    }
#if defined(Q_OS_ANDROID)
    // The deflated data, inflated with the NDK's zlib.
    z_stream z{};
    if (inflateInit2(&z, -MAX_WBITS) != Z_OK)
        damaged();
    // `size` may be unknown (0): the buffer grows as it fills.
    QByteArray out;
    out.resize(size > 0 ? size : 48 * 1024 * 1024);
    z.next_in = reinterpret_cast<Bytef *>(const_cast<char *>(local.constData() + start));
    z.avail_in = uInt(compressed);
    int status = Z_OK;
    while (status == Z_OK) {
        if (z.total_out >= uLong(out.size()))
            out.resize(out.size() * 2);
        z.next_out = reinterpret_cast<Bytef *>(out.data()) + z.total_out;
        z.avail_out = uInt(out.size() - z.total_out);
        status = inflate(&z, Z_NO_FLUSH);
    }
    const auto produced = qint64(z.total_out);
    inflateEnd(&z);
    if (status != Z_STREAM_END || (size > 0 && produced != size))
        damaged();
    out.resize(produced);
    return out;
#else
    // Qt's zip reader, given the entry as a zip of its own: the local entry
    // as it came, then a central directory naming it.
    QByteArray zip = local.left(start + compressed);
    const auto put16 = [&](int v) {
        zip.append(char(v & 0xff));
        zip.append(char((v >> 8) & 0xff));
    };
    const auto put32 = [&](quint32 v) {
        for (int i = 0; i < 4; ++i)
            zip.append(char((v >> (8 * i)) & 0xff));
    };
    const auto at = quint32(zip.size());
    put32(0x02014b50);
    put16(20);
    put16(20);
    put16(u16(6) & ~0x8); // no data descriptor: the sizes are here
    put16(method);
    put16(u16(10));
    put16(u16(12));
    zip.append(local.mid(14, 4)); // the CRC, as the local header has it
    put32(quint32(compressed));
    put32(quint32(size));
    put16(nameLength);
    put16(0);
    put16(0);
    put16(0);
    put16(0);
    put32(0);
    put32(0);
    zip.append(name);
    const auto directory = quint32(zip.size()) - at;
    put32(0x06054b50);
    put16(0);
    put16(0);
    put16(1);
    put16(1);
    put32(directory);
    put32(at);
    put16(0);
    QBuffer buffer(&zip);
    buffer.open(QIODevice::ReadOnly);
    QZipReader reader(&buffer);
    const auto data = reader.fileData(QString::fromUtf8(name));
    if (data.size() != size)
        damaged();
    return data;
#endif
}

} // namespace sc::archive
