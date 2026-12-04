#pragma once

#include <QImage>
#include <QObject>
#include <QQmlEngine>
#include <QRectF>
#include <QVariantList>

namespace sc {

class Task;

// Pictures the reader hid or erased parts of (a scanlation group's ad page,
// a banner at the end of every chapter): kept by what the picture looks
// like (a 64-bit difference hash and its shape), so the same picture is
// hidden or erased in every chapter and series, also when a site sends it
// again under another address or re-encoded. Pages (PanelImage) ask match()
// while decoding.
// Kept in the database (pref "pageFilter"), with a small picture of each in
// the app's data folder for Settings → Reading → Hidden and erased pictures.
class PageFilter : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // [{id, thumb (file URL), hidden, erased (how many parts), added (ms)}],
    // newest first.
    Q_PROPERTY(QVariantList entries READ entries NOTIFY changed)
    Q_PROPERTY(int count READ count NOTIFY changed)

public:
    struct Match {
        bool hidden = false;
        // Parts to erase, as fractions of the whole picture.
        QList<QRectF> erase;
        bool operator==(const Match &other) const { return hidden == other.hidden && erase == other.erase; }
    };

    static PageFilter *instance();
    static PageFilter *create(QQmlEngine *, QJSEngine *) { return instance(); }

    // What looks like a picture: its difference hash (from any copy of it,
    // small or large) and height over width.
    static quint64 hashOf(const QImage &image);
    // Thread-safe: what is kept for a picture with this hash and shape.
    static Match match(quint64 hash, double ratio);
    // Paints over `parts` (fractions of the image) with the colour round
    // each, so an erased banner leaves the page's own background.
    static void paintOver(QImage &image, const QList<QRectF> &parts);

    QVariantList entries() const;
    int count() const;

    // Hides the picture at `url` everywhere (it is in the image cache: the
    // page was just shown).
    Q_INVOKABLE sc::Task *hide(const QString &url, const QString &referer);
    // Erases `parts` ([{x, y, w, h}], fractions of the whole picture) from
    // the picture at `url`, wherever it is shown.
    Q_INVOKABLE sc::Task *erase(const QString &url, const QString &referer, const QVariantList &parts);
    // Shows a kept picture again, whole.
    Q_INVOKABLE void forget(const QString &id);

signals:
    void changed();

private:
    PageFilter() = default;
    Task *keep(const QString &url, const QString &referer, bool hide, const QList<QRectF> &parts);
};

} // namespace sc
