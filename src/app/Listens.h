#pragma once

#include <QByteArray>
#include <QList>
#include <QPair>
#include <QString>
#include <QVariantList>
#include <QVariantMap>

// What Scrobbler sends, in the forms the services want it.
namespace sc::listens {

// {artist, artists, title, album, length}, or empty when a song says too
// little.
QVariantMap lineOf(const QVariantMap &song, double length);
QByteArray listenBrainzBody(const QString &type, const QVariantList &lines);
// Last.fm's form with its signature (md5 of the sorted fields and the secret).
QList<QPair<QString, QString>> signedForm(QList<QPair<QString, QString>> fields, const QString &secret);

} // namespace sc::listens
