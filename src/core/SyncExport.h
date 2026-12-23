#pragma once

#include <QJsonObject>
#include <functional>

class QIODevice;

namespace sc::syncexport {

// Each device's copy in a file of synced data, one after the other (a whole
// file can be 100 MB): what an account downloads ({"format":
// "scancore-sync-export", "devices": [...]}), or one device's own file, as
// WebDAV and folder sync write it. The number of copies; throws when the
// file is neither, or cut short.
int each(QIODevice &file, const std::function<void(const QJsonObject &)> &take);

} // namespace sc::syncexport
