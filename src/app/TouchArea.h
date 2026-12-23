#pragma once

#include <QHash>
#include <QObject>
#include <QPointF>
#include <QQmlEngine>
#include <QRectF>
#include <QSize>

namespace sc {

// What a finger may hit: a rectangle around a control, larger than its picture.
class TouchMask : public QObject {
    Q_OBJECT

public:
    TouchMask(const QRectF &area, QObject *parent) : QObject(parent), m_area(area) {}
    Q_INVOKABLE bool contains(const QPointF &point) const { return m_area.contains(point); }

private:
    QRectF m_area;
};

// The controls are drawn 26 to 38 px tall; a finger needs 44. Their
// containmentMask is one of these, which leaves what is drawn, and where, as
// it is. Controls of a size share one (a chapter list has hundreds).
class TouchArea : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    using QObject::QObject;

    static constexpr int Finger = 44;

    // None (null) for one that is large enough already.
    Q_INVOKABLE QObject *around(qreal width, qreal height) {
        const QSize size(qRound(width), qRound(height));
        if (size.isEmpty() || (size.width() >= Finger && size.height() >= Finger))
            return nullptr;
        auto &mask = m_masks[(quint64(size.width()) << 32) | quint32(size.height())];
        if (!mask) {
            const qreal x = qMax(0, Finger - size.width()) / 2.0, y = qMax(0, Finger - size.height()) / 2.0;
            mask = new TouchMask(QRectF(-x, -y, size.width() + 2 * x, size.height() + 2 * y), this);
        }
        return mask;
    }

private:
    QHash<quint64, TouchMask *> m_masks;
};

} // namespace sc
