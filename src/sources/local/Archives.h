#pragma once

#include <QByteArray>
#include <QString>
#include <QStringList>

#include <functional>

namespace sc::local {

// RAR (4 and 5), 7z and tar files, read in the app by libarchive
// (third_party), so comics in them open on phones and wherever no 7-Zip or
// unrar is installed. Each throws sc::Error when the file cannot be read.

// The files inside, as the archive names them.
QStringList archiveEntries(const QString &archive);
// Goes through the archive once. `wanted` says which file's data to read;
// `got` receives it and returns false to stop there. An archive that breaks
// off after some files have been read keeps those.
void readArchive(const QString &archive, const std::function<bool(const QString &name)> &wanted,
                 const std::function<bool(const QString &name, const QByteArray &data)> &got);

} // namespace sc::local
