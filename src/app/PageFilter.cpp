#include "PageFilter.h"

#include "Images.h"
#include "core/Database.h"
#include "core/Http.h"
#include "core/ImageCache.h"
#include "core/Task.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QJSEngine>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>
#include <QStandardPaths>
#include <QUrl>
#include <QUuid>
#include <QtMath>

#include <bit>
#include <cmath>
#include <utility>

namespace sc {

namespace {

struct Entry {
    QString id;
    quint64 hash = 0;
    double ratio = 1;
    bool hidden = false;
    QList<QRectF> erase;
    qint64 added = 0;
};

struct Store {
    QMutex mutex;
    QList<Entry> entries;
    bool loaded = false;
};

Store &store() {
    static Store s;
    return s;
}

const auto kPref = QStringLiteral("pageFilter");

QString thumbDir() { return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/hidden"); }
QString thumbPath(const QString &id) { return thumbDir() + QLatin1Char('/') + id + QStringLiteral(".jpg"); }

// Read before the store's lock is taken: every page being loaded asks here,
// and none of them should wait for another's look into the library.
void load(Store &s) {
    {
        QMutexLocker lock(&s.mutex);
        if (s.loaded)
            return;
    }
    QList<Entry> kept;
    const auto array = QJsonDocument::fromJson(Database::pref(kPref).toString().toUtf8()).array();
    for (const auto &value : array) {
        const auto o = value.toObject();
        Entry e;
        e.id = o.value(QStringLiteral("id")).toString();
        e.hash = o.value(QStringLiteral("hash")).toString().toULongLong(nullptr, 16);
        e.ratio = o.value(QStringLiteral("ratio")).toDouble(1);
        e.hidden = o.value(QStringLiteral("hidden")).toBool();
        e.added = qint64(o.value(QStringLiteral("added")).toDouble());
        for (const auto &r : o.value(QStringLiteral("erase")).toArray()) {
            const auto a = r.toArray();
            if (a.size() == 4)
                e.erase.append(QRectF(a[0].toDouble(), a[1].toDouble(), a[2].toDouble(), a[3].toDouble()));
        }
        if (!e.id.isEmpty())
            kept.append(e);
    }
    QMutexLocker lock(&s.mutex);
    if (!std::exchange(s.loaded, true))
        s.entries = kept;
}

// Under the store's lock.
void save(const Store &s) {
    QJsonArray array;
    for (const auto &e : s.entries) {
        QJsonArray erase;
        for (const auto &r : e.erase)
            erase.append(QJsonArray{r.x(), r.y(), r.width(), r.height()});
        array.append(QJsonObject{{"id", e.id},
                                 {"hash", QString::number(e.hash, 16)},
                                 {"ratio", e.ratio},
                                 {"hidden", e.hidden},
                                 {"erase", erase},
                                 {"added", double(e.added)}});
    }
    Database::setPref(kPref, QString::fromUtf8(QJsonDocument(array).toJson(QJsonDocument::Compact)));
}

bool same(const Entry &e, quint64 hash, double ratio) {
    // A few bits apart (re-encoded, scaled) and the same shape within 3%.
    return std::popcount(e.hash ^ hash) <= 5 && std::abs(e.ratio - ratio) <= 0.03 * std::max(e.ratio, ratio);
}

} // namespace

PageFilter *PageFilter::instance() {
    static auto *filter = [] {
        auto *created = new PageFilter;
        QJSEngine::setObjectOwnership(created, QJSEngine::CppOwnership);
        return created;
    }();
    return filter;
}

quint64 PageFilter::hashOf(const QImage &image) {
    if (image.isNull())
        return 0;
    // 9 by 8 shades of grey; each bit says whether a shade is lighter than
    // the one to its right.
    const auto small = image.convertToFormat(QImage::Format_Grayscale8).scaled(9, 8, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
    quint64 hash = 0;
    for (int y = 0; y < 8; ++y) {
        const auto *line = small.constScanLine(y);
        for (int x = 0; x < 8; ++x)
            hash = (hash << 1) | (line[x] > line[x + 1] ? 1 : 0);
    }
    return hash;
}

PageFilter::Match PageFilter::match(quint64 hash, double ratio) {
    Match out;
    if (!hash)
        return out;
    auto &s = store();
    try {
        load(s);
    } catch (const std::exception &) {
        // The page shows as it is; the next one asks again.
        return out;
    }
    QMutexLocker lock(&s.mutex);
    for (const auto &e : s.entries) {
        if (!same(e, hash, ratio))
            continue;
        out.hidden = out.hidden || e.hidden;
        out.erase += e.erase;
    }
    return out;
}

void PageFilter::paintOver(QImage &image, const QList<QRectF> &parts) {
    if (parts.isEmpty() || image.isNull())
        return;
    if (image.format() != QImage::Format_ARGB32 && image.format() != QImage::Format_RGB32 &&
        image.format() != QImage::Format_ARGB32_Premultiplied)
        image.convertTo(image.hasAlphaChannel() ? QImage::Format_ARGB32_Premultiplied : QImage::Format_RGB32);
    const QRect whole = image.rect();
    for (const auto &part : parts) {
        const QRect box = QRect(qFloor(part.x() * whole.width()), qFloor(part.y() * whole.height()), qCeil(part.width() * whole.width()),
                                qCeil(part.height() * whole.height())) & whole;
        if (box.isEmpty())
            continue;
        // The colour round the box: the average of a ring of pixels just
        // outside it (the page's background next to the banner).
        qint64 r = 0, g = 0, b = 0, n = 0;
        const auto add = [&](int x, int y) {
            if (!whole.contains(x, y) || box.contains(x, y))
                return;
            const QRgb c = image.pixel(x, y);
            r += qRed(c);
            g += qGreen(c);
            b += qBlue(c);
            ++n;
        };
        const int step = std::max(1, std::max(box.width(), box.height()) / 200);
        for (int x = box.left() - 2; x <= box.right() + 2; x += step) {
            add(x, box.top() - 2);
            add(x, box.bottom() + 2);
        }
        for (int y = box.top() - 2; y <= box.bottom() + 2; y += step) {
            add(box.left() - 2, y);
            add(box.right() + 2, y);
        }
        const QRgb fill = n ? qRgb(int(r / n), int(g / n), int(b / n)) : qRgb(255, 255, 255);
        for (int y = box.top(); y <= box.bottom(); ++y) {
            auto *line = reinterpret_cast<QRgb *>(image.scanLine(y));
            for (int x = box.left(); x <= box.right(); ++x)
                line[x] = fill;
        }
    }
}

QVariantList PageFilter::entries() const {
    auto &s = store();
    load(s);
    QMutexLocker lock(&s.mutex);
    QList<Entry> list = s.entries;
    std::sort(list.begin(), list.end(), [](const Entry &a, const Entry &b) { return a.added > b.added; });
    QVariantList out;
    for (const auto &e : list)
        out.append(QVariantMap{{"id", e.id},
                               {"thumb", QFile::exists(thumbPath(e.id)) ? QUrl::fromLocalFile(thumbPath(e.id)).toString() : QString()},
                               {"hidden", e.hidden},
                               {"erased", e.erase.size()},
                               {"added", double(e.added)}});
    return out;
}

int PageFilter::count() const {
    auto &s = store();
    load(s);
    QMutexLocker lock(&s.mutex);
    return int(s.entries.size());
}

Task *PageFilter::hide(const QString &url, const QString &referer) { return keep(url, referer, true, {}); }

Task *PageFilter::erase(const QString &url, const QString &referer, const QVariantList &parts) {
    QList<QRectF> rects;
    for (const auto &part : parts) {
        const auto m = part.toMap();
        const QRectF r(m.value("x").toDouble(), m.value("y").toDouble(), m.value("w").toDouble(), m.value("h").toDouble());
        const QRectF clipped = r.normalized() & QRectF(0, 0, 1, 1);
        if (clipped.width() > 0.002 && clipped.height() > 0.002)
            rects.append(clipped);
    }
    return keep(url, referer, false, rects);
}

Task *PageFilter::keep(const QString &url, const QString &referer, bool hide, const QList<QRectF> &parts) {
    auto *task = Task::run([url, referer, hide, parts]() -> QVariant {
        const auto data = ImageCache::fetch(url, referer);
        const QImage image = decodeImage(data);
        if (image.isNull())
            throw Error(QStringLiteral("This picture could not be read."));
        const quint64 hash = hashOf(image);
        const double ratio = double(image.height()) / std::max(1, image.width());
        auto &s = store();
        load(s);
        QMutexLocker lock(&s.mutex);
        Entry *entry = nullptr;
        for (auto &e : s.entries)
            if (same(e, hash, ratio))
                entry = &e;
        if (!entry) {
            Entry e;
            e.id = QUuid::createUuid().toString(QUuid::WithoutBraces).left(12);
            e.hash = hash;
            e.ratio = ratio;
            e.added = QDateTime::currentMSecsSinceEpoch();
            s.entries.append(e);
            entry = &s.entries.last();
            // A small copy for the list in Settings: the top of a tall strip.
            QDir().mkpath(thumbDir());
            QImage thumb = image.width() > 0 && image.height() > image.width() * 2
                               ? image.copy(0, 0, image.width(), image.width() * 2)
                               : image;
            thumb.scaledToWidth(std::min(240, thumb.width()), Qt::SmoothTransformation)
                .convertToFormat(QImage::Format_RGB32)
                .save(thumbPath(e.id), "JPG", 82);
        }
        if (hide)
            entry->hidden = true;
        entry->erase += parts;
        save(s);
        return QVariantMap{{"id", entry->id}};
    });
    connect(task, &Task::finished, this, [this] { emit changed(); });
    return task;
}

void PageFilter::forget(const QString &id) {
    {
        auto &s = store();
        load(s);
        QMutexLocker lock(&s.mutex);
        s.entries.removeIf([&](const Entry &e) { return e.id == id; });
        save(s);
    }
    QFile::remove(thumbPath(id));
    emit changed();
}

} // namespace sc
