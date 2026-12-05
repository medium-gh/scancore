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
// color}], "extensionsFrom": database path, "ask": bool}.
namespace sc::profiles {

// Reads profiles.json; call once, before the database opens.
void load(const QString &dataDir);

// The profile in use ("default" for the first).
QString active();
// Its folder: the data folder for the first, profiles/<id> for the others.
QString ownDir(const QString &id = {});
QString databasePath(const QString &id = {});
QString cookiesPath(const QString &id = {});

// [{id, name, color, active}], the first profile first.
QVariantList list();
QString add(const QString &name, const QString &color);
void rename(const QString &id, const QString &name, const QString &color);
// Deletes a profile's folder (not the active one's, nor the first's).
bool remove(const QString &id);
// Used from the next start; the extensions installed now go with it.
void switchTo(const QString &id);
// Ask who is reading when the app starts (it starts on the last profile).
bool askOnStart();
void setAskOnStart(bool on);
// Whether to ask now: asking is on, there is more than one profile and
// this start did not come from picking one.
bool askNow();

// Once the database is open: brings in the extensions list from the
// profile switched from (switchTo).
void carryExtensions();

} // namespace sc::profiles
