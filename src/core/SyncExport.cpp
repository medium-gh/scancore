#include "SyncExport.h"

#include "Http.h"

#include <QCoreApplication>
#include <QIODevice>
#include <QJsonDocument>

namespace sc::syncexport {

namespace {
constexpr auto kOne = "scancore-sync";
constexpr auto kAll = "scancore-sync-export";

[[noreturn]] void damaged() {
    throw Error(QCoreApplication::translate("Backups", "That file is incomplete. Download it again."));
}

QJsonObject copyIn(const QByteArray &json) {
    QJsonParseError problem;
    const auto copy = QJsonDocument::fromJson(json, &problem).object();
    if (problem.error != QJsonParseError::NoError)
        damaged();
    return copy;
}
} // namespace

int each(QIODevice &file, const std::function<void(const QJsonObject &)> &take) {
    QByteArray format, word, before, piece;
    int depth = 0, count = 0;
    bool inString = false, escaped = false, inDevices = false, collecting = false, whole = false;
    while (!whole) {
        const auto chunk = file.read(256 * 1024);
        if (chunk.isEmpty())
            break;
        qsizetype from = 0; // where this chunk's part of the copy begins
        for (qsizetype i = 0; i < chunk.size() && !whole; ++i) {
            const char c = chunk[i];
            if (inString) {
                if (escaped)
                    escaped = false;
                else if (c == '\\')
                    escaped = true;
                else if (c == '"') {
                    inString = false;
                    if (depth == 1 && before == "format" && format.isEmpty())
                        format = word;
                } else if (depth == 1 && word.size() < 64)
                    word += c;
                continue;
            }
            switch (c) {
            case '"':
                inString = true;
                if (depth == 1) {
                    before = word;
                    word.clear();
                }
                break;
            case '{':
            case '[':
                ++depth;
                if (depth == 2 && c == '[' && word == "devices")
                    inDevices = true;
                else if (depth == 3 && c == '{' && inDevices) {
                    collecting = true;
                    from = i;
                }
                break;
            case '}':
            case ']':
                if (--depth < 0)
                    damaged();
                if (depth == 2 && collecting) {
                    piece += chunk.mid(from, i - from + 1);
                    const auto copy = copyIn(piece);
                    piece.clear();
                    collecting = false;
                    // (A copy taken away while the file was being written is {}.)
                    if (format == kAll && copy.value("format").toString() == QLatin1String(kOne)) {
                        take(copy);
                        ++count;
                    }
                } else if (depth == 1)
                    inDevices = false;
                whole = depth == 0;
                break;
            default:
                break;
            }
        }
        if (collecting)
            piece += chunk.mid(from);
    }
    if (format != kOne && format != kAll)
        throw Error(QCoreApplication::translate("Backups", "That file is not a SCANCORE backup."));
    if (!whole)
        damaged();
    if (format == kOne) {
        if (!file.seek(0))
            damaged();
        take(copyIn(file.readAll()));
        return 1;
    }
    return count;
}

} // namespace sc::syncexport
