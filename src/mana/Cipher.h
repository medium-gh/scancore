#pragma once

#include <QByteArray>
#include <QJsonObject>

namespace sc::mana {

// What Mana sources have their host decrypt: `spec` is their description of
// a cipher ({algorithm: 0 AES-CTR, 1 AES-CBC, 2 AES-GCM, 3 XOR, key, iv or
// counter, …}, bytes as Base64). Throws Error when the key does not fit.
QByteArray decrypt(const QJsonObject &spec, QByteArray data);

// Keys made from a password: {algorithm: 4 EVP_BytesToKey (MD5), 5 PBKDF2, …}.
QByteArray deriveKey(const QJsonObject &spec);

} // namespace sc::mana
