#pragma once

#include <QByteArray>
#include <QHostAddress>
#include <QList>
#include <QString>
#include <QStringList>
#include <QUrl>
#include <QVariantMap>

namespace sc::roku {

constexpr int kEcpPort = 8060;
inline const QString kPlayOnRokuId = QStringLiteral("15985");
// Alternative receiver for devices without Play on Roku.
inline const QString kMediaAssistantId = QStringLiteral("782875");

// One SSDP reply: ST, LOCATION and USN, header names matched without case.
struct SsdpHit {
    QString st;
    QUrl location;
    QString usn;
};

SsdpHit parseSsdp(const QByteArray &datagram);
bool isRokuHit(const SsdpHit &hit);

// /query/device-info: name, model, serial. Empty when the body is not a Roku.
QVariantMap parseDeviceInfo(const QByteArray &xml);

// /query/media-player: state (play, pause, buffer, …), position and duration
// in seconds. Empty when the body is not a player document.
QVariantMap parseMediaPlayer(const QByteArray &xml);

struct AppInfo {
    QString id;
    QString name;
};

// /query/apps. Empty when the body is not an apps document.
QList<AppInfo> parseApps(const QByteArray &xml);
// Prefer Play on Roku when it is still installed, else Media Assistant
// by its known receiver id.
QString pickReceiver(const QList<AppInfo> &apps);
// /query/active-app id, or empty on the home screen.
QString parseActiveAppId(const QByteArray &xml);
bool ecpSuccess(int status);
// Media Assistant videoSubs accepts .srt, .ttml and .dfxp. The cast proxy
// converts WebVTT, ASS and HLS subtitle playlists to .srt before this check.
bool subtitleUrlForRoku(const QString &url);

QString videoFormat(bool hls, const QUrl &url);
// True for HLS even when the address has no .m3u8 (common for anime CDNs).
bool looksLikeHls(const QUrl &url, bool demuxerHint = false);
// Play on Roku: /launch starts the channel; /input only talks to it if it
// is already running. Newer Roku OS needs launch.
QUrl playOnRokuUrl(const QHostAddress &host, int port, const QString &mediaUrl, const QString &title, const QString &format,
                   bool launch = true, const QString &appId = kPlayOnRokuId, const QString &subsUrl = {});
// A song, in the same two channels.
struct Song {
    QString url, title, artist, cover;
    QString type; // its MIME type
};
QUrl songOnRokuUrl(const QHostAddress &host, int port, const Song &song, bool launch, const QString &appId);
QUrl ecpUrl(const QHostAddress &host, int port, const QString &pathAndQuery);
// The IPv4 this device would use to reach `device`: a connected UDP socket,
// then a Wi-Fi/LAN interface. Never loopback, cellular (rmnet) or VPN.
QHostAddress lanAddressFor(const QHostAddress &device);
bool lanInterfaceName(const QString &name);

// A VOD media playlist that starts at `startAt` seconds, so a Roku (which
// cannot seek Play on Roku) begins near the phone's position. Master
// playlists and a start of 0 are returned unchanged.
QByteArray playlistFrom(const QByteArray &playlist, double startAt);

QString limitedControlMessage();
QString playFailedMessage(int status);

} // namespace sc::roku
