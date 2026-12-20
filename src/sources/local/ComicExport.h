#pragma once

#include <QJsonObject>
#include <QStringList>

namespace sc::local {

QString comicFolderName(QString title);
QString chapterName(const QString &number, const QString &title);
// The returned record stays in private app storage. Only the files it lists
// belong to this download, even after a change of destination or format.
QJsonObject exportComic(const QString &root, const QString &title, const QString &chapter,
                        const QStringList &pages, bool images);
bool removeComic(const QJsonObject &record);
bool writableFolder(const QString &root);
QStringList comicPages(const QJsonObject &record);

} // namespace sc::local
