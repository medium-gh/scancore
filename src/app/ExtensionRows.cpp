#include "ExtensionRows.h"

#include "Extensions.h"

namespace sc {

QVariant ExtensionRows::data(const QModelIndex &index, int role) const {
    if (role != Qt::UserRole || index.row() < 0 || index.row() >= m_rows.size())
        return {};
    return m_rows.at(index.row());
}

void ExtensionRows::show(const QVariantMap &filter) {
    const auto next = Extensions::instance()->pageRows(filter);
    const int before = count();
    if (filter != m_filter || m_rows.isEmpty()) {
        beginResetModel();
        m_filter = filter;
        m_rows = next;
        endResetModel();
    } else {
        const auto key = [](const QVariant &row) { return row.toMap().value(QStringLiteral("key")).toString(); };
        const int most = int(qMin(m_rows.size(), next.size()));
        int head = 0, tail = 0;
        while (head < most && key(m_rows.at(head)) == key(next.at(head)))
            ++head;
        while (tail < most - head && key(m_rows.at(m_rows.size() - 1 - tail)) == key(next.at(next.size() - 1 - tail)))
            ++tail;
        if (const int gone = int(m_rows.size()) - head - tail; gone > 0) {
            beginRemoveRows({}, head, head + gone - 1);
            m_rows.remove(head, gone);
            endRemoveRows();
        }
        if (const int come = int(next.size()) - head - tail; come > 0) {
            beginInsertRows({}, head, head + come - 1);
            for (int i = 0; i < come; ++i)
                m_rows.insert(head + i, next.at(head + i));
            endInsertRows();
        }
        for (int i = 0; i < m_rows.size(); ++i)
            if (m_rows.at(i) != next.at(i)) {
                m_rows[i] = next.at(i);
                emit dataChanged(index(i), index(i));
            }
    }
    if (before != count())
        emit countChanged();
}

} // namespace sc
