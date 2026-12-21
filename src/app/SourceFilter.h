#pragma once

#include "core/Database.h"
#include "core/Text.h"
#include "core/Profiles.h"

#include <QJsonArray>
#include <QJsonDocument>

namespace sc {

// Take a snapshot for each query. A hidden source stays installed so that
// existing library entries and downloads can still open.
struct SourceFilter {
    QVariantMap hidden = Database::pref(QStringLiteral("setting.hiddenSources")).toMap();
    bool english = Database::pref(QStringLiteral("setting.englishOnlySources")).toBool();

    bool adult = profiles::maturity() == profiles::All && Database::pref(QStringLiteral("setting.showNsfwSources")).toBool();

    QString searchKey(const QString &term, const QString &scope, const QString &language, const QString &content,
                      int revision, int maturity) const {
        const QJsonArray fields{term.toLower(), scope, language, content, revision, maturity, adult, english,
                                QJsonArray::fromStringList(hidden.keys())};
        return QString::fromUtf8(QJsonDocument(fields).toJson(QJsonDocument::Compact));
    }

    bool allows(const QString &key, const QString &language, bool nsfw = false) const {
        if (nsfw && !adult)
            return false;
        if (key == QLatin1String("local"))
            return true;
        const auto base = baseLanguage(language);
        return !hidden.contains(key) && (!english || base == QLatin1String("en") || base == QLatin1String("english"));
    }
};

} // namespace sc
