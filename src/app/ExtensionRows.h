#pragma once

#include <QAbstractListModel>
#include <QQmlEngine>
#include <QVariantMap>

namespace sc {

// The Extensions page's list: Extensions::pageRows for what the page asks
// for. Asked again for the same (something was installed, or needs an update)
// only the rows that differ change, so the list stays where it is.
class ExtensionRows : public QAbstractListModel {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    using QAbstractListModel::QAbstractListModel;

    int count() const { return int(m_rows.size()); }
    int rowCount(const QModelIndex &parent = {}) const override { return parent.isValid() ? 0 : count(); }
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override { return {{Qt::UserRole, "row"}}; }

    // Another tab, kind, language, repository, search or width starts over.
    Q_INVOKABLE void show(const QVariantMap &filter);

signals:
    void countChanged();

private:
    QVariantList m_rows;
    QVariantMap m_filter;
};

} // namespace sc
