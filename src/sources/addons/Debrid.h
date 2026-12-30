#pragma once

#include <QJsonObject>
#include <QVariantMap>

namespace sc::debrid {
// Only an identifier crosses the add-on boundary. Never forward tracker URLs,
// proxy headers, web seeds, names or other parameters from an untrusted magnet.
QString hashOf(const QJsonObject &stream);
QString magnet(const QString &hash);
bool connected();
bool disconnect();
void connectAccount(const QString &key);
QVariantMap resolve(const QVariantMap &source);
} // namespace sc::debrid
