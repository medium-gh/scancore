#include "Archives.h"

#include "core/Http.h"

#include <QFile>
#include <QFileInfo>
#include <QObject>

#include <algorithm>
#include <cerrno>
#include <memory>

#include <archive.h>
#include <archive_entry.h>

namespace sc::local {

namespace {

// Read through QFile: names outside the system's code page on Windows, and
// Android's content:// addresses.
struct Input {
    QFile file;
    QByteArray buffer;
};

la_ssize_t readSome(struct archive *a, void *data, const void **out) {
    auto *input = static_cast<Input *>(data);
    const auto got = input->file.read(input->buffer.data(), input->buffer.size());
    if (got < 0)
        archive_set_error(a, EIO, "%s", qPrintable(input->file.errorString()));
    *out = input->buffer.constData();
    return got;
}

la_int64_t skipSome(struct archive *, void *data, la_int64_t by) {
    auto *input = static_cast<Input *>(data);
    if (input->file.isSequential())
        return 0;
    const auto from = input->file.pos();
    const auto to = std::min<qint64>(from + by, input->file.size());
    return input->file.seek(to) ? to - from : 0;
}

la_int64_t seekTo(struct archive *, void *data, la_int64_t offset, int whence) {
    auto *input = static_cast<Input *>(data);
    const auto to = offset + (whence == SEEK_CUR ? input->file.pos() : whence == SEEK_END ? input->file.size() : 0);
    return to >= 0 && input->file.seek(to) ? to : ARCHIVE_FATAL;
}

struct Closer {
    void operator()(struct archive *a) const { archive_read_free(a); }
};
using Reader = std::unique_ptr<struct archive, Closer>;

[[noreturn]] void refuse(const QString &path, struct archive *a) {
    const auto why = a ? QString::fromUtf8(archive_error_string(a)) : QString();
    if (why.contains(QLatin1String("assphrase")) || why.contains(QLatin1String("ncrypt")))
        throw Error(QObject::tr("%1 is locked with a password.").arg(QFileInfo(path).fileName()));
    if (!why.isEmpty())
        qWarning().noquote() << "Archive:" << why;
    throw Error(QObject::tr("%1 could not be opened.").arg(QFileInfo(path).fileName()));
}

Reader open(const QString &path, Input &input) {
    input.file.setFileName(path);
    input.buffer.resize(256 * 1024);
    Reader reader(archive_read_new());
    if (!reader || !input.file.open(QIODevice::ReadOnly))
        refuse(path, nullptr);
    archive_read_support_format_rar5(reader.get());
    archive_read_support_format_rar(reader.get());
    archive_read_support_format_7zip(reader.get());
    archive_read_support_format_tar(reader.get());
    archive_read_set_read_callback(reader.get(), readSome);
    archive_read_set_skip_callback(reader.get(), skipSome);
    if (!input.file.isSequential())
        archive_read_set_seek_callback(reader.get(), seekTo);
    archive_read_set_callback_data(reader.get(), &input);
    if (archive_read_open1(reader.get()) != ARCHIVE_OK)
        refuse(path, reader.get());
    return reader;
}

QString nameOf(struct archive_entry *entry) {
    QString name;
    // Older RAR files made on Linux hold plain UTF-8 without saying so.
    if (const QByteArray raw = archive_entry_pathname(entry); !raw.isEmpty() && raw.isValidUtf8())
        name = QString::fromUtf8(raw);
#ifdef Q_OS_WIN
    if (const auto *wide = name.isEmpty() ? archive_entry_pathname_w(entry) : nullptr)
        name = QString::fromWCharArray(wide);
#else
    if (const auto *utf8 = name.isEmpty() ? archive_entry_pathname_utf8(entry) : nullptr)
        name = QString::fromUtf8(utf8);
#endif
    if (name.isEmpty())
        name = QString::fromUtf8(archive_entry_pathname(entry));
    return name.replace(QLatin1Char('\\'), QLatin1Char('/'));
}

} // namespace

void readArchive(const QString &path, const std::function<bool(const QString &)> &wanted,
                 const std::function<bool(const QString &, const QByteArray &)> &got) {
    Input input;
    const auto reader = open(path, input);
    auto *a = reader.get();
    bool any = false;
    for (;;) {
        struct archive_entry *entry = nullptr;
        const int next = archive_read_next_header(a, &entry);
        if (next == ARCHIVE_EOF)
            break;
        if (next < ARCHIVE_WARN) {
            if (any)
                break;
            refuse(path, a);
        }
        if (archive_entry_filetype(entry) == AE_IFDIR)
            continue;
        const auto name = nameOf(entry);
        if (!wanted(name))
            continue;
        if (archive_entry_is_encrypted(entry))
            throw Error(QObject::tr("%1 is locked with a password.").arg(QFileInfo(path).fileName()));
        QByteArray data;
        if (archive_entry_size_is_set(entry))
            data.reserve(qsizetype(std::min<la_int64_t>(archive_entry_size(entry), 64 * 1024 * 1024)));
        const void *block = nullptr;
        size_t size = 0;
        la_int64_t offset = 0;
        int state = ARCHIVE_OK;
        while ((state = archive_read_data_block(a, &block, &size, &offset)) == ARCHIVE_OK || state == ARCHIVE_WARN) {
            // A page is never this large: a damaged or hostile file.
            if (offset < 0 || offset + la_int64_t(size) > 512LL * 1024 * 1024)
                refuse(path, a);
            if (offset > data.size())
                data.append(qsizetype(offset - data.size()), '\0');
            data.append(static_cast<const char *>(block), qsizetype(size));
        }
        if (state < ARCHIVE_WARN) {
            if (any)
                break;
            refuse(path, a);
        }
        any = true;
        if (!got(name, data))
            break;
    }
}

QStringList archiveEntries(const QString &path) {
    QStringList names;
    readArchive(path, [&](const QString &name) { names.append(name); return false; }, [](const QString &, const QByteArray &) { return true; });
    return names;
}

} // namespace sc::local
