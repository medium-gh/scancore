#pragma once

#include <QString>
#include <QVariantList>

// Profiles: several people on one device, each with their own library,
// progress, history, settings, account and site sign-ins. Each profile is
// its own database (and cookies and own covers) in its own folder; the
// first profile keeps the app's data folder itself, so a device that never
// adds one is laid out as before. Extensions (their files and the list of
// what is installed) are shared: the list is copied into the profile being
// switched to. A switch takes effect at the next start.
//
// profiles.json in the data folder: {"active": id, "profiles": [{id, name,
// color, avatar, maturity, pinSalt, pinHash}], "extensionsFrom": database
// path, "ask": bool}.
namespace sc::profiles {

// Reads profiles.json; call once, before the database opens.
void load(const QString &dataDir);

// The profile in use ("default" for the first).
QString active();
// Its folder: the data folder for the first, profiles/<id> for the others.
QString ownDir(const QString &id = {});
QString databasePath(const QString &id = {});
QString cookiesPath(const QString &id = {});

// What a profile may see: all titles, nothing for adults only, or kids'
// titles alone.
enum Maturity { All = 0, NoAdult = 1, Kids = 2 };

// [{id, name, color, avatar, maturity, locked, active}], the first profile
// first. PINs never leave this file.
QVariantList list();
QString add(const QString &name, const QString &color);
void rename(const QString &id, const QString &name, const QString &color);
// Avatar (a glyph name, empty for the initial) and maturity (Maturity).
void setLook(const QString &id, const QString &avatar);
void setMaturity(const QString &id, int maturity);
// The active profile's when id is empty.
int maturity(const QString &id = {});
// Remote data can arrive without a rating. Do not introduce unclassified
// titles into a restricted profile.
bool allowsSeries(const QVariantMap &series, int level, bool incoming = false);
// A four-digit PIN asked before opening a profile; empty removes it.
bool setPin(const QString &id, const QString &pin);
bool locked(const QString &id);
bool checkPin(const QString &id, const QString &pin);
// Deletes a profile's folder (not the active one's, nor the first's).
bool remove(const QString &id);
// Used from the next start; the extensions installed now go with it.
void switchTo(const QString &id);
// Ask who is reading when the app starts (it starts on the last profile).
bool askOnStart();
void setAskOnStart(bool on);
// What askOnStart is until set: on for TVs.
void setAskByDefault(bool on);
// Whether to ask now: this start did not come from picking one, and either
// the profile is locked or asking is on with more than one profile.
bool askNow();

// Once the database is open: brings in the extensions list from the
// profile switched from (switchTo).
void carryExtensions();
// After a backup took the library's place (`previous` is the database it
// replaced): the extensions of this device stay, beside the backup's.
void keepExtensions(const QString &previous);

} // namespace sc::profiles
