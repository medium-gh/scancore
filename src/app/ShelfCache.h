#pragma once

#include "core/Database.h"
#include "core/Task.h"

#include <QJsonDocument>
#include <optional>

namespace sc {

// A fresh hit completes the task. While an expired entry is being refreshed,
// a shelf can already display its last response through Task::partial.
inline std::optional<QVariant> cachedShelf(const QString &key, bool refresh) {
    if (!refresh) {
        if (const auto hit = Database::cacheGet(key))
            return QJsonDocument::fromJson(*hit).toVariant();
    }
    if (const auto stale = Database::cacheGet(key, true))
        Task::report(QJsonDocument::fromJson(*stale).toVariant());
    return std::nullopt;
}

} // namespace sc
