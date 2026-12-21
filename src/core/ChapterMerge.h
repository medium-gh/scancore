#pragma once
#include <QVariantMap>

namespace sc::chapters {
QString uniqueMatch(const QVariantMap &series, const QVariantList &results);
QVariantList merge(const QVariantList &lists);
}
