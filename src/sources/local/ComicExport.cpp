#include "ComicExport.h"
#include "Local.h"
#include "core/Http.h"

#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QMutex>
#include <QRegularExpression>
#include <QTemporaryFile>
#include <QtCore/private/qzipwriter_p.h>
#ifdef Q_OS_ANDROID
#include <QCoreApplication>
#include <QJniObject>
#endif

namespace sc::local {

QString comicFolderName(QString title) {
    title.replace(QRegularExpression(QStringLiteral(R"([\\/:*?"<>|\x00-\x1f]+)")), QStringLiteral(" "));
    title = title.simplified().left(80);
    while (!title.isEmpty() && (title.back() == '.' || title.back() == ' ' || title.back().isHighSurrogate()))
        title.chop(1);
    static const QRegularExpression device(QStringLiteral("^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\\.|$)"),
                                           QRegularExpression::CaseInsensitiveOption);
    if (device.match(title).hasMatch()) title.prepend('_');
    return title.isEmpty() ? QStringLiteral("Comic") : title;
}

QString chapterName(const QString &number, const QString &title) {
    static const QRegularExpression numeric(QStringLiteral(R"((\d+)(\.\d+)?)"));
    auto match = numeric.match(number);
    if (!match.hasMatch()) match = numeric.match(title);
    if (!match.hasMatch()) return title.isEmpty() ? QStringLiteral("Chapter") : comicFolderName(title);
    auto whole = match.captured(1);
    while (whole.size() > 3 && whole.startsWith('0')) whole.remove(0, 1);
    return QStringLiteral("Chapter ") + whole.rightJustified(3, '0') + match.captured(2);
}

namespace {

#ifdef Q_OS_ANDROID
constexpr auto kFoldersClass = "com/mediumdev/scancore/Folders";
using Android = QNativeInterface::QAndroidApplication;
#endif

QString create(const QString &parent, const QString &name, const QString &file = {}) {
#ifdef Q_OS_ANDROID
    if (parent.startsWith("content://")) {
        const auto result = QJniObject::callStaticObjectMethod(kFoldersClass, "create",
            "(Landroid/content/Context;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;",
            Android::context().object(), QJniObject::fromString(parent).object<jstring>(),
            QJniObject::fromString(name).object<jstring>(), QJniObject::fromString(file).object<jstring>());
        if (result.isValid()) return result.toString();
    } else
#endif
    {
        const auto path = QDir(parent).filePath(name);
        if (file.isEmpty() ? QDir(parent).mkdir(name) : QFile::copy(file, path)) return path;
    }
    throw Error(QObject::tr("Could not write to the download folder."));
}

QString subfolder(const QString &parent, const QString &name) {
    for (const auto &item : entries(parent))
        if (item.dir && item.name == name) {
            if (!item.path.startsWith("content://") && QFileInfo(item.path).isSymLink())
                throw Error(QObject::tr("Choose a different download folder."));
            return item.path;
        }
    return create(parent, name);
}

bool erase(const QString &path, bool dir = false) {
#ifdef Q_OS_ANDROID
    if (path.startsWith("content://"))
        return QJniObject::callStaticMethod<jboolean>(kFoldersClass, "remove",
            "(Landroid/content/Context;Ljava/lang/String;Z)Z", Android::context().object(),
            QJniObject::fromString(path).object<jstring>(), jboolean(dir));
#endif
    return !QFileInfo::exists(path) || (dir ? QDir().rmdir(path) : QFile::remove(path));
}

void writeCbz(QTemporaryFile &output, const QStringList &pages, const QStringList &names) {
    if (!output.open()) throw Error(QObject::tr("Could not create CBZ."));
    QZipWriter zip(&output);
    zip.setCompressionPolicy(QZipWriter::NeverCompress);
    for (int i = 0; i < pages.size(); ++i) {
        if (CancelScope::cancelled()) throw Error(QStringLiteral("Cancelled"), 499);
        QFile page(pages[i]);
        if (!page.open(QIODevice::ReadOnly) || page.size() <= 0 || output.pos() + page.size() > 0xffffffffLL - 10000000)
            throw Error(QObject::tr("Could not add a page to the CBZ."));
        const auto data = page.readAll();
        if (data.size() != page.size()) throw Error(QObject::tr("Could not read a page."));
        zip.addFile(names[i], data);
    }
    zip.close();
    if (zip.status() != QZipWriter::NoError || output.error() != QFileDevice::NoError)
        throw Error(QObject::tr("Could not finish CBZ."));
}

} // namespace

bool writableFolder(const QString &root) {
#ifdef Q_OS_ANDROID
    return root.startsWith("content://") && QJniObject::callStaticMethod<jboolean>(kFoldersClass, "writable",
        "(Landroid/content/Context;Ljava/lang/String;)Z", Android::context().object(), QJniObject::fromString(root).object<jstring>());
#else
    const QFileInfo info(root);
    return info.isAbsolute() && info.isDir() && info.isWritable();
#endif
}

bool removeComic(const QJsonObject &record) {
    if (record.contains("cbz")) return erase(record.value("cbz").toString());
    bool removed = true;
    for (const auto &file : record.value("images").toArray())
        if (!erase(file.toString())) removed = false;
    if (removed && record.contains("directory")) erase(record.value("directory").toString(), true);
    return removed;
}

QJsonObject exportComic(const QString &root, const QString &title, const QString &chapter,
                        const QStringList &pages, bool images) {
    if (pages.isEmpty() || pages.size() >= 65535) throw Error(QObject::tr("Invalid page count."));
    QStringList names;
    for (const auto &page : pages) {
        if (!isImage(page)) throw Error(QObject::tr("Unknown image format."));
        names.append(QStringLiteral("%1.%2").arg(names.size() + 1, 3, 10, QLatin1Char('0')).arg(QFileInfo(page).suffix().toLower()));
    }
    QTemporaryFile temp(QFileInfo(pages.first()).absolutePath() + QStringLiteral("/.chapter-XXXXXX"));
    if (!images) writeCbz(temp, pages, names);

    // Reserve a fresh name even when two sources use the same title and number.
    static QMutex mutex;
    QJsonObject record;
    {
        QMutexLocker lock(&mutex);
        const auto series = subfolder(subfolder(root, QStringLiteral("SCANCORE")), comicFolderName(title));
        const auto suffix = images ? QString() : QStringLiteral(".cbz");
        QStringList used;
        for (const auto &item : entries(series)) used.append(item.name);
        auto name = chapter + suffix;
        for (int n = 2; used.contains(name, Qt::CaseInsensitive); ++n)
            name = chapter + QStringLiteral(" (%1)").arg(n) + suffix;
        if (!images) return {{"cbz", create(series, name, temp.fileName())}};
        record.insert("directory", create(series, name));
    }
    QJsonArray files;
    try {
        for (int i = 0; i < names.size(); ++i) {
            if (CancelScope::cancelled()) throw Error(QStringLiteral("Cancelled"), 499);
            files.append(create(record.value("directory").toString(), names[i], pages[i]));
        }
    } catch (...) {
        record.insert("images", files);
        removeComic(record);
        throw;
    }
    record.insert("images", files);
    return record;
}

} // namespace sc::local
