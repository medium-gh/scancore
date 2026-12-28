#include "Images.h"

#include "PageFilter.h"
#include "Platform.h"
#include "core/ImageCache.h"
#include "core/Parallel.h"

#include <QObject>
#include <QBuffer>
#include <QColor>
#include <QColorSpace>
#include <QCache>
#include <QGuiApplication>
#include <QFile>
#include <QHash>
#include <QImageReader>
#include <QMutex>
#include <QSemaphore>
#include <QPainter>
#include <QQuickWindow>
#include <QSGGeometryNode>
#include <QSGMaterial>
#include <QSGMaterialShader>
#include <QSGRendererInterface>
#include <QSGTexture>
#include <QSvgRenderer>
#include <QThread>
#include <QThreadPool>
#include <QtEndian>
#include <QtMath>

#include <cmath>
#include <cstring>
#include <functional>
#include <array>
#include <memory>
#include <utility>
#include <vector>

#ifdef SCANCORE_HAVE_AVIF
#include <avif/avif.h>
#endif
#ifdef SCANCORE_QUICK_PRIVATE
#include <rhi/qrhi.h>
#endif

namespace sc {

namespace {

// Covers that are on the device: read and decoded, nothing to wait for.
QThreadPool &coverPool() {
    static QThreadPool *pool = makePool(std::clamp(QThread::idealThreadCount() - 2, 2, 6));
    return *pool;
}

// Covers still to be fetched. Each site (or extension) has a line of its
// own, and the lines take turns: in a search over many sources, one that is
// slow or down used to hold every thread, and the others' covers with it.
class CoverLines {
public:
    // (More at once brings nothing: measured on one connection.)
    static constexpr int kPerSite = 6;
    static constexpr int kAtOnce = 32;

    static CoverLines &instance() {
        static auto *lines = new CoverLines;
        return *lines;
    }

    void add(const QString &site, std::function<void()> job) {
        QMutexLocker lock(&m_mutex);
        if (!m_lines.contains(site))
            m_turns.append(site);
        m_lines[site].waiting.append(std::move(job));
        next();
    }

private:
    struct Line {
        QList<std::function<void()>> waiting;
        int running = 0;
    };

    // (With the mutex held.)
    void next() {
        for (int tried = 0; m_running < kAtOnce && tried < m_turns.size();) {
            const auto site = m_turns.takeFirst();
            m_turns.append(site);
            auto &line = m_lines[site];
            if (line.waiting.isEmpty() || line.running >= kPerSite) {
                ++tried;
                continue;
            }
            tried = 0;
            ++line.running;
            ++m_running;
            m_pool->start([this, site, job = line.waiting.takeFirst()] {
                job();
                QMutexLocker lock(&m_mutex);
                --m_running;
                if (auto &done = m_lines[site]; --done.running == 0 && done.waiting.isEmpty()) {
                    m_lines.remove(site);
                    m_turns.removeOne(site);
                }
                next();
            });
        }
    }

    QMutex m_mutex;
    QThreadPool *m_pool = makePool(kAtOnce);
    QHash<QString, Line> m_lines;
    QStringList m_turns;
    int m_running = 0;
};

// Many covers arrive at once, but only so many are decoded at a time: the
// interface needs the processor too.
QSemaphore &coverDecodes() {
    static auto *few = new QSemaphore(std::clamp(QThread::idealThreadCount() - 2, 2, 6));
    return *few;
}

QThreadPool &panelPool() {
    static QThreadPool *pool = makePool(6);
    return *pool;
}

QString b64(const QString &value) {
    return QString::fromLatin1(value.toUtf8().toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals));
}

QString unb64(const QString &value) {
    return QString::fromUtf8(QByteArray::fromBase64(value.toLatin1(), QByteArray::Base64UrlEncoding));
}

// AVIF (an ISO media file of brand avif or avis): Qt has no decoder of its
// own, so libavif (desktop) or the system (Android) decodes it.
bool isAvif(const QByteArray &data) {
    if (data.size() < 16 || data.mid(4, 4) != "ftyp")
        return false;
    const auto box = data.mid(8, std::min<qsizetype>(qFromBigEndian<quint32>(data.constData()) - 8, 64));
    return box.contains("avif") || box.contains("avis");
}

QImage decodeAvif(const QByteArray &data) {
#ifdef SCANCORE_HAVE_AVIF
    QImage out;
    avifDecoder *decoder = avifDecoderCreate();
    if (!decoder)
        return out;
    decoder->maxThreads = 2;
    decoder->strictFlags = AVIF_STRICT_DISABLED;
    if (avifDecoderSetIOMemory(decoder, reinterpret_cast<const uint8_t *>(data.constData()), size_t(data.size())) == AVIF_RESULT_OK &&
        avifDecoderParse(decoder) == AVIF_RESULT_OK && avifDecoderNextImage(decoder) == AVIF_RESULT_OK) {
        avifRGBImage rgb;
        avifRGBImageSetDefaults(&rgb, decoder->image);
        rgb.format = AVIF_RGB_FORMAT_RGBA;
        rgb.depth = 8;
        out = QImage(int(decoder->image->width), int(decoder->image->height), QImage::Format_RGBA8888);
        rgb.pixels = out.bits();
        rgb.rowBytes = uint32_t(out.bytesPerLine());
        if (out.isNull() || avifImageYUVToRGB(decoder->image, &rgb) != AVIF_RESULT_OK)
            out = QImage();
    }
    avifDecoderDestroy(decoder);
#ifdef Q_OS_ANDROID
    if (out.isNull())
        out = platform::decodeImage(data);
#endif
    return out;
#elif defined(Q_OS_ANDROID)
    return platform::decodeImage(data);
#else
    Q_UNUSED(data)
    return {};
#endif
}

// The size an image of `size` is decoded at: to cover `requested` (covers),
// or no wider than `maxWidth` (pages).
QSize decodedSize(const QSize &size, const QSize &requested, int maxWidth) {
    QSize target = size;
    if (requested.width() > 0 && requested.height() > 0)
        target = size.scaled(requested, Qt::KeepAspectRatioByExpanding);
    else if (requested.width() > 0 && size.width() > requested.width())
        target = QSize(requested.width(), size.height() * requested.width() / size.width());
    else if (requested.height() > 0 && size.height() > requested.height())
        target = QSize(size.width() * requested.height() / size.height(), requested.height());
    if (maxWidth > 0 && target.width() > maxWidth)
        target = QSize(maxWidth, target.height() * maxWidth / target.width());
    return target.width() < size.width() ? target : size;
}

// Keep both fetch pools parallel but share a working budget for decoding.
// Some codecs materialize the full source before resizing. Admit an oversized
// strip on its own so we never have to reduce its resolution or drop it.
QSemaphoreReleaser reserveDecode(const QSize &size, const CancelFlag &cancel) {
#if defined(Q_OS_ANDROID) || defined(Q_OS_IOS)
    if (cancel) {
        constexpr int capacity = 32;
        static auto *budget = new QSemaphore(capacity);
        constexpr qint64 pixelsPerMiB = 1024 * 1024 / 4;
        const qint64 pixels = qint64(size.width()) * size.height();
        const int units = size.isEmpty() ? capacity : int(std::min<qint64>(capacity, 1 + (pixels - 1) / pixelsPerMiB));
        while (!cancel->load()) {
            if (budget->tryAcquire(units, 50))
                return QSemaphoreReleaser(budget, units);
        }
    }
#else
    Q_UNUSED(size)
    Q_UNUSED(cancel)
#endif
    return {};
}

// `full`: set to whether the image came out at its own size (no sharper
// decode to be had). `widthFor`, when given, says the width to decode at
// once the image's own size is known.
QImage decode(const QByteArray &data, const QSize &requested, int maxWidth = 0, bool *full = nullptr,
              const std::function<int(const QSize &)> &widthFor = {}, const CancelFlag &cancel = {}) {
    QBuffer buffer;
    buffer.setData(data);
    buffer.open(QIODevice::ReadOnly);
    QImageReader reader(&buffer);
    reader.setAutoTransform(true);
    const auto reservation = reserveDecode(cancel ? reader.size() : QSize(), cancel);
    if (cancel && cancel->load())
        return {};
    // A Qt image plugin for AVIF (KDE's, in the Flatpak) goes first.
    if (isAvif(data) && !reader.canRead()) {
        auto image = decodeAvif(data);
        if (image.isNull())
            throw Error(QStringLiteral("This AVIF image could not be read."));
        if (widthFor)
            maxWidth = widthFor(image.size());
        const auto target = decodedSize(image.size(), requested, maxWidth);
        if (full)
            *full = target == image.size();
        return target == image.size() ? image : image.scaled(target, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
    }
    // A drawn logo (add-ons have them).
    if (data.size() < 256 * 1024 && data.left(2048).contains("<svg") && !reader.canRead()) {
        QSvgRenderer renderer(data);
        const auto own = renderer.defaultSize();
        if (!renderer.isValid() || own.isEmpty())
            throw Error(QStringLiteral("This picture could not be read."));
        QImage image(own.scaled(256, 256, Qt::KeepAspectRatio), QImage::Format_ARGB32_Premultiplied);
        image.fill(Qt::transparent);
        QPainter painter(&image);
        renderer.render(&painter);
        if (full)
            *full = true;
        return image;
    }
    auto size = reader.size();
    if (full)
        *full = true;
    if (size.isValid() && widthFor) {
        // As it will be shown: a turned photo's width is its height.
        const bool turned = reader.transformation() & QImageIOHandler::TransformationRotate90;
        maxWidth = widthFor(turned ? size.transposed() : size);
        if (turned)
            maxWidth = maxWidth * size.width() / std::max(1, size.height());
    }
    if (size.isValid()) {
        const auto target = decodedSize(size, requested, maxWidth);
        if (target != size)
            reader.setScaledSize(target);
        if (full)
            *full = target == size;
    }
    QImage image = reader.read();
    if (image.isNull())
        throw Error(QObject::tr("This image format could not be read."));
    return image;
}

// A cover being fetched. The engine deletes a response it no longer wants
// (the cover scrolled away) whenever it likes, also while the fetch runs or
// before it starts, so the fetch is a job of its own: it shares this state
// with the response and tells the response it is done only while the
// response is known to be alive. Signalling from the response itself, on the
// pool's thread, used a deleted object when a fast scroll dropped covers
// (crash at 0x20 on a slow phone).
struct RemoteState {
    QMutex mutex;
    QQuickImageResponse *response = nullptr; // null once it is deleted
    QImage image;
    std::function<QImage()> again;
    QString error;
};

// A backdrop: small, blurred until nothing in it can be made out, its colours
// a little stronger. Stretched over a page it looks as a live blur does.
constexpr int kSoftWidth = 96;
QImage soften(const QImage &picture) {
    if (picture.isNull())
        return picture;
    QImage image = picture.scaledToWidth(kSoftWidth, Qt::SmoothTransformation).convertToFormat(QImage::Format_RGB32);
    const int w = image.width();
    const int h = image.height();
    constexpr int radius = 6;
    // Three box blurs, each way: close to a Gaussian.
    const auto blur = [&](int lines, int length, const auto &at) {
        std::vector<QRgb> line(size_t(std::max(1, length)));
        for (int l = 0; l < lines; ++l) {
            int r = 0, g = 0, b = 0;
            const auto pixel = [&](int i) { return at(l, std::clamp(i, 0, length - 1)); };
            for (int i = -radius; i <= radius; ++i) {
                const QRgb p = *pixel(i);
                r += qRed(p), g += qGreen(p), b += qBlue(p);
            }
            for (int i = 0; i < length; ++i) {
                constexpr int n = 2 * radius + 1;
                line[size_t(i)] = qRgb(r / n, g / n, b / n);
                const QRgb in = *pixel(i + radius + 1), out = *pixel(i - radius);
                r += qRed(in) - qRed(out), g += qGreen(in) - qGreen(out), b += qBlue(in) - qBlue(out);
            }
            for (int i = 0; i < length; ++i)
                *at(l, i) = line[size_t(i)];
        }
    };
    auto *bits = reinterpret_cast<QRgb *>(image.bits());
    const auto stride = image.bytesPerLine() / 4;
    for (int pass = 0; pass < 3; ++pass) {
        blur(h, w, [&](int y, int x) { return bits + y * stride + x; });
        blur(w, h, [&](int x, int y) { return bits + y * stride + x; });
    }
    for (int y = 0; y < h; ++y)
        for (int x = 0; x < w; ++x) {
            QRgb &p = bits[y * stride + x];
            const int grey = qGray(p);
            const auto strong = [grey](int v) { return std::clamp(grey + (v - grey) * 6 / 5, 0, 255); };
            p = qRgb(strong(qRed(p)), strong(qGreen(p)), strong(qBlue(p)));
        }
    return image;
}

// Darker lines on whiter paper: what is nearly black becomes black, nearly
// white white, and the rest is spread between them. In place; grey or 32 bits
// a pixel.
static void stretchContrast(QImage &image, bool strong) {
    const int low = strong ? 44 : 18, high = strong ? 212 : 238;
    std::array<uchar, 256> to;
    for (int i = 0; i < 256; ++i)
        to[size_t(i)] = uchar(std::clamp((i - low) * 255 / (high - low), 0, 255));
    const bool grey = image.format() == QImage::Format_Grayscale8;
    for (int y = 0; y < image.height(); ++y) {
        auto *line = image.scanLine(y);
        if (grey) {
            for (int x = 0; x < image.width(); ++x)
                line[x] = to[line[x]];
            continue;
        }
        auto *pixels = reinterpret_cast<QRgb *>(line);
        for (int x = 0; x < image.width(); ++x) {
            const QRgb p = pixels[x];
            pixels[x] = qRgba(to[size_t(qRed(p))], to[size_t(qGreen(p))], to[size_t(qBlue(p))], qAlpha(p));
        }
    }
}

// A picture for the graphics chip that is not kept a second time: Qt's own
// factory holds the decoded image for as long as the picture is used, a
// third of a phone's memory for the app with covers on screen. Once uploaded
// it is let go. Should the chip's memory be lost, it is decoded again from
// the disk cache.
class UploadOnce : public QQuickTextureFactory {
public:
    // `again` decodes it anew; none when it could not (nothing on disk).
    UploadOnce(QImage image, std::function<QImage()> again, QQuickWindow::CreateTextureOptions options = {})
        : m_size(image.size()), m_bytes(int(image.sizeInBytes())), m_options(options), m_again(std::move(again)) {
        m_standIn.fill(Qt::transparent);
        m_standIn.setColorSpace(image.colorSpace());
        m_image = std::move(image);
    }

    QSGTexture *createTexture(QQuickWindow *window) const override {
        QImage image;
        {
            QMutexLocker lock(&m_mutex);
            image = m_image;
        }
        if (image.isNull() && m_again)
            image = m_again();
        auto *texture = window->createTextureFromImage(image.isNull() ? m_standIn : image, m_options);
        if (m_again && window->rendererInterface()->graphicsApi() != QSGRendererInterface::Software) {
            QMutexLocker lock(&m_mutex);
            m_image = {};
        }
        return texture;
    }
    QSize textureSize() const override { return m_size; }
    int textureByteCount() const override { return m_bytes; }
    // Qt asks for this on the interface's thread each time a picture it
    // still has is used again, only to learn its colour space: never decoded
    // for that (a cover is 15 to 50 ms of a standstill).
    QImage image() const override {
        QMutexLocker lock(&m_mutex);
        return m_image.isNull() ? m_standIn : m_image;
    }

private:
    const QSize m_size;
    const int m_bytes;
    // Covers are never in an atlas: every one is drawn by a shader or an
    // effect, which would copy it out again.
    const QQuickWindow::CreateTextureOptions m_options;
    mutable QMutex m_mutex;
    mutable QImage m_image;
    QImage m_standIn{1, 1, QImage::Format_ARGB32_Premultiplied};
    const std::function<QImage()> m_again;
};

class RemoteResponse : public QQuickImageResponse {
public:
    RemoteResponse(std::shared_ptr<RemoteState> state, CancelFlag cancel) : m_state(std::move(state)), m_cancel(std::move(cancel)) {
        m_state->response = this;
    }
    ~RemoteResponse() override {
        m_cancel->store(true);
        QMutexLocker lock(&m_state->mutex);
        m_state->response = nullptr;
    }

    QQuickTextureFactory *textureFactory() const override {
        QMutexLocker lock(&m_state->mutex);
        if (m_state->image.isNull())
            return nullptr;
        return new UploadOnce(std::exchange(m_state->image, {}), m_state->again);
    }
    QString errorString() const override {
        QMutexLocker lock(&m_state->mutex);
        return m_state->error;
    }
    void cancel() override { m_cancel->store(true); }

private:
    std::shared_ptr<RemoteState> m_state;
    CancelFlag m_cancel;
};

class RemoteJob {
public:
    RemoteJob(QString url, QString referer, QSize size, bool soft, std::shared_ptr<RemoteState> state, CancelFlag cancel)
        : m_url(std::move(url)), m_referer(std::move(referer)), m_size(soft ? QSize(2 * kSoftWidth, 0) : size), m_soft(soft),
          m_state(std::move(state)), m_cancel(std::move(cancel)) {}

    void run() {
        QImage image;
        QString error;
        CancelScope scope(m_cancel);
        // (Not wanted any more, or SCANCORE is closing.)
        if (CancelScope::cancelled()) {
            error = QStringLiteral("Cancelled");
        } else {
            // Kept but unreadable (a page a site sent instead): dropped and
            // downloaded once more, rather than failing for good.
            for (int attempt = 0; attempt < 2 && image.isNull() && !m_cancel->load(); ++attempt) {
                QByteArray data;
                error.clear();
                try {
                    data = ImageCache::fetch(m_url, m_referer);
                    if (m_cancel->load())
                        break;
                    coverDecodes().acquire();
                    const QSemaphoreReleaser done(coverDecodes());
                    image = decode(data, m_size, 0, nullptr, {}, m_cancel);
                } catch (const Error &e) {
                    error = e.message();
                } catch (const std::exception &e) {
                    error = QString::fromUtf8(e.what());
                }
                if (!image.isNull() || data.isEmpty() || m_cancel->load())
                    break;
                ImageCache::forget(m_url);
            }
        }
        if (m_soft)
            image = soften(image);
        std::function<QImage()> again;
        if (const auto path = ImageCache::cachedPath(m_url); !image.isNull() && !path.isEmpty() && QFile::exists(path))
            again = [path, size = m_size, soft = m_soft] {
                QFile file(path);
                const auto image = file.open(QIODevice::ReadOnly) ? decode(file.readAll(), size) : QImage();
                return soft ? soften(image) : image;
            };
#ifdef SCANCORE_TEST_HOOKS
        qInfo() << "LAB cover" << m_size << image.size() << m_url.right(40);
#endif
        QMutexLocker lock(&m_state->mutex);
        m_state->image = std::move(image);
        m_state->again = std::move(again);
        m_state->error = error;
        // Posted while the response cannot go away; a response deleted
        // later drops the event with it.
        if (auto *response = m_state->response)
            QMetaObject::invokeMethod(response, &QQuickImageResponse::finished, Qt::QueuedConnection);
    }

private:
    QString m_url;
    QString m_referer;
    QSize m_size;
    bool m_soft;
    std::shared_ptr<RemoteState> m_state;
    CancelFlag m_cancel;
};

constexpr int kTileHeight = 4096;

// An image's size from its header, turned as it is shown, without decoding
// it (unless no reader knows it, as AVIF without a plugin).
QSize measure(const QByteArray &data) {
    QBuffer buffer;
    buffer.setData(data);
    buffer.open(QIODevice::ReadOnly);
    QImageReader reader(&buffer);
    reader.setAutoTransform(true);
    auto size = reader.size();
    if (size.isValid() && (reader.transformation() & QImageIOHandler::TransformationRotate90))
        size.transpose();
    return size.isValid() ? size : decode(data, {}).size();
}

// `image` as tiles that share its pixels instead of copying them: the image
// lives as long as any tile does.
QList<QImage> tilesOf(QImage image) {
    if (image.height() <= kTileHeight)
        return {image};
    const auto whole = std::make_shared<const QImage>(std::move(image));
    QList<QImage> tiles;
    for (int y = 0; y < whole->height(); y += kTileHeight)
        tiles.append(QImage(
            whole->constScanLine(y), whole->width(), std::min(kTileHeight, whole->height() - y), whole->bytesPerLine(), whole->format(),
            [](void *hold) { delete static_cast<std::shared_ptr<const QImage> *>(hold); }, new std::shared_ptr<const QImage>(whole)));
    return tiles;
}

} // namespace

QImage decodeImage(const QByteArray &data) { return decode(data, {}); }

QImage coverWall(const QStringList &files, const QSize &size) {
    const int across = size.width() / 10;
    const int tall = across * 142 / 100;
    const int gap = across / 8;
    QList<QImage> covers;
    for (const auto &path : files) {
        QFile file(path);
        if (!file.open(QIODevice::ReadOnly))
            continue;
        try {
            const auto image = decode(file.readAll(), QSize(across, 0));
            covers.append(image.scaled(across, tall, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation).convertToFormat(QImage::Format_RGB32));
        } catch (const Error &) {
        }
        if (covers.size() >= 48)
            break;
    }
    if (covers.size() < 10)
        return {};
    QImage wall(size, QImage::Format_RGB32);
    wall.fill(QColor(12, 12, 13));
    QPainter painter(&wall);
    painter.setRenderHints(QPainter::Antialiasing | QPainter::SmoothPixmapTransform);
    painter.setPen(Qt::NoPen);
    painter.translate(size.width() / 2.0, size.height() / 2.0);
    painter.rotate(-9);
    // (Wide and tall enough for its corners once turned.)
    const int columns = size.width() * 12 / 10 / (across + gap) + 3;
    const int rows = (size.height() + size.width() / 5) / (tall + gap) + 3;
    for (int x = 0; x < columns; ++x)
        for (int y = 0; y < rows; ++y) {
            const auto &cover = covers.at((x * 5 + y * 7) % covers.size());
            const QPointF at((x - columns / 2.0) * (across + gap), (y - rows / 2.0) * (tall + gap) - (x % 2 ? tall * 0.55 : 0));
            QBrush brush(cover);
            brush.setTransform(QTransform::fromTranslate(at.x(), at.y()));
            painter.setBrush(brush);
            painter.drawRoundedRect(QRectF(at, QSizeF(across, tall)), across * 0.05, across * 0.05);
        }
    return wall;
}

QString RemoteImageProvider::encode(const QString &url, const QString &referer) {
    return QStringLiteral("image://remote/%1~%2").arg(b64(url), b64(referer));
}

QQuickImageResponse *RemoteImageProvider::requestImageResponse(const QString &id, const QSize &requestedSize) {
    const auto parts = id.split(QLatin1Char('~'));
    auto state = std::make_shared<RemoteState>();
    auto cancel = std::make_shared<std::atomic_bool>(false);
    auto *response = new RemoteResponse(state, cancel);
    const auto url = unb64(parts.value(0)), referer = unb64(parts.value(1));
    const auto job = std::make_shared<RemoteJob>(url, referer, requestedSize, parts.value(2) == QLatin1String("soft"), state, cancel);
    // SCANCORE is closing: answered here, with nothing.
    if (CancelScope::cancelled()) {
        job->run();
        return response;
    }
    const auto site = ImageCache::siteFor(url, referer);
    if (site.isEmpty())
        coverPool().start([job] { job->run(); });
    else
        CoverLines::instance().add(site, [job] { job->run(); });
    return response;
}

// ---------------------------------------------------------------- Icons

IconProvider::IconProvider() : QQuickImageProvider(QQuickImageProvider::Texture, ForceAsynchronousImageLoading) {}

namespace {

QImage drawIcon(const QString &id, const QSize &requestedSize) {
    static QMutex mutex;
    static QHash<QString, QByteArray> sources;
    const auto name = id.section(QLatin1Char('?'), 0, 0);
    const auto query = QUrlQuery(id.section(QLatin1Char('?'), 1));
    const auto color = query.queryItemValue(QStringLiteral("color"), QUrl::FullyDecoded);
    const auto stroke = query.queryItemValue(QStringLiteral("stroke"));
    QByteArray svg;
    {
        QMutexLocker lock(&mutex);
        if (!sources.contains(name)) {
            QFile file(QStringLiteral(":/icons/%1.svg").arg(name));
            sources.insert(name, file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray());
        }
        svg = sources.value(name);
    }
    // A colour with alpha (#AARRGGBB, a see-through grey) is not one SVG
    // reads (the icon came out blank): the icon is drawn in the colour
    // itself, at its opacity, as a whole (strokes that cross do not darken).
    const QColor parsed(color.isEmpty() ? QStringLiteral("#ffffff") : color);
    const qreal opacity = parsed.isValid() ? parsed.alphaF() : 1.0;
    svg.replace("currentColor", (parsed.isValid() ? parsed.name(QColor::HexRgb) : color).toUtf8());
    if (!stroke.isEmpty())
        svg.replace("stroke-width=\"2\"", QStringLiteral("stroke-width=\"%1\"").arg(stroke).toUtf8());
    QSvgRenderer renderer(svg);
    // A wide one (the mark) keeps its shape in a square, too.
    renderer.setAspectRatioMode(Qt::KeepAspectRatio);
    // One side asked for (sourceSize.width alone): the other from the
    // icon's own shape, so a wide one (the mark) is never squeezed square.
    const QSizeF own = renderer.viewBoxF().isEmpty() ? QSizeF(renderer.defaultSize()) : renderer.viewBoxF().size();
    QSize target(48, 48);
    if (requestedSize.width() > 0 && requestedSize.height() > 0)
        target = requestedSize;
    else if (requestedSize.width() > 0 && own.width() > 0)
        target = QSize(requestedSize.width(), qMax(1, qRound(requestedSize.width() * own.height() / own.width())));
    else if (requestedSize.height() > 0 && own.height() > 0)
        target = QSize(qMax(1, qRound(requestedSize.height() * own.width() / own.height())), requestedSize.height());
    QImage image(target, QImage::Format_ARGB32_Premultiplied);
    image.fill(Qt::transparent);
    QPainter painter(&image);
    painter.setRenderHint(QPainter::Antialiasing);
    if (opacity < 1.0) {
        QImage solid(target, QImage::Format_ARGB32_Premultiplied);
        solid.fill(Qt::transparent);
        QPainter inner(&solid);
        inner.setRenderHint(QPainter::Antialiasing);
        renderer.render(&inner);
        inner.end();
        painter.setOpacity(opacity);
        painter.drawImage(0, 0, solid);
    } else {
        renderer.render(&painter);
    }
    painter.end();
    return image;
}

} // namespace

QQuickTextureFactory *IconProvider::requestTexture(const QString &id, QSize *size, const QSize &requestedSize) {
    auto image = drawIcon(id, requestedSize);
#ifdef SCANCORE_TEST_HOOKS
    if (image.sizeInBytes() > 40000)
        qInfo() << "LAB icon" << id << image.size();
#endif
    if (size)
        *size = image.size();
    return new UploadOnce(std::move(image), [id, requestedSize] { return drawIcon(id, requestedSize); }, QQuickWindow::TextureCanUseAtlas);
}

// ---------------------------------------------------------------- PanelImage

namespace {

// A page's panels: split again and again along the plain gutters running
// right across it (rows first, then the columns within a row: how comics
// are read), on a small grey copy. Fractions of the picture, in reading
// order; none when fewer than two panels stand out (a splash page, art that
// bleeds to the edges) or too many (noise, not panels).
QList<QRectF> findPanels(const QImage &picture, bool rtl) {
    if (picture.width() < 64 || picture.height() < 64)
        return {};
    if (picture.height() > picture.width() * 3.2)
        return {}; // a long strip, not a page
    const int w = std::min(picture.width(), 360);
    const QImage g = (picture.width() > w ? picture.scaledToWidth(w, Qt::SmoothTransformation) : picture)
                         .convertToFormat(QImage::Format_Grayscale8);
    const int h = g.height();
    // The gutters' shade: the commonest around the edge.
    int hist[256] = {};
    for (int x = 0; x < w; ++x) {
        ++hist[g.constScanLine(0)[x]];
        ++hist[g.constScanLine(h - 1)[x]];
    }
    for (int y = 0; y < h; ++y) {
        ++hist[g.constScanLine(y)[0]];
        ++hist[g.constScanLine(y)[w - 1]];
    }
    int bg = 255;
    int best = -1;
    for (int v = 0; v < 256; ++v) {
        int around = 0;
        for (int d = -6; d <= 6; ++d)
            around += (v + d >= 0 && v + d < 256) ? hist[v + d] : 0;
        if (around > best) {
            best = around;
            bg = v;
        }
    }
    const auto plain = [&](int x, int y) { return std::abs(int(g.constScanLine(y)[x]) - bg) <= 30; };
    // A line across `r` that is (almost) all gutter.
    const auto emptyRow = [&](const QRect &r, int y) {
        int other = 0;
        const int allowed = r.width() / 25;
        for (int x = r.left(); x <= r.right(); ++x)
            if (!plain(x, y) && ++other > allowed)
                return false;
        return true;
    };
    const auto emptyColumn = [&](const QRect &r, int x) {
        int other = 0;
        const int allowed = r.height() / 25;
        for (int y = r.top(); y <= r.bottom(); ++y)
            if (!plain(x, y) && ++other > allowed)
                return false;
        return true;
    };
    const auto trim = [&](QRect r) {
        while (r.height() > 0 && emptyRow(r, r.top()))
            r.setTop(r.top() + 1);
        while (r.height() > 0 && emptyRow(r, r.bottom()))
            r.setBottom(r.bottom() - 1);
        while (r.width() > 0 && emptyColumn(r, r.left()))
            r.setLeft(r.left() + 1);
        while (r.width() > 0 && emptyColumn(r, r.right()))
            r.setRight(r.right() - 1);
        return r;
    };
    // The parts of `r` (already trimmed) between gutters at least `gap`
    // lines thick.
    const int gap = std::max(2, qRound(w * 0.008));
    const auto bands = [&](const QRect &r, bool rows) {
        QList<QRect> out;
        const int from = rows ? r.top() : r.left();
        const int to = rows ? r.bottom() : r.right();
        const auto add = [&](int a, int b) {
            if (b - a >= 3)
                out.append(rows ? QRect(r.left(), a, r.width(), b - a + 1) : QRect(a, r.top(), b - a + 1, r.height()));
        };
        int start = from;
        int run = 0;
        for (int i = from; i <= to; ++i) {
            if (rows ? emptyRow(r, i) : emptyColumn(r, i)) {
                ++run;
                continue;
            }
            if (run >= gap) {
                add(start, i - run - 1);
                start = i;
            }
            run = 0;
        }
        add(start, to);
        return out;
    };
    QList<QRect> found;
    std::function<void(QRect, int)> cut = [&](QRect r, int depth) {
        r = trim(r);
        if (r.width() < 4 || r.height() < 4)
            return;
        if (depth < 8 && found.size() < 40)
            for (const bool rows : {true, false}) {
                auto parts = bands(r, rows);
                if (parts.size() < 2)
                    continue;
                if (!rows && rtl)
                    std::reverse(parts.begin(), parts.end());
                for (const auto &part : parts)
                    cut(part, depth + 1);
                return;
            }
        found.append(r);
    };
    cut(g.rect(), 0);
    // Specks (a sound effect, a caption between panels) are no panels.
    QList<QRectF> out;
    const double area = double(w) * h;
    const int pad = std::max(2, qRound(w * 0.012));
    for (const auto &r : found) {
        if (double(r.width()) * r.height() < area * 0.012 || r.width() < w * 0.08 || r.height() < h * 0.04)
            continue;
        const QRect padded = r.adjusted(-pad, -pad, pad, pad).intersected(g.rect());
        out.append(QRectF(double(padded.x()) / w, double(padded.y()) / h, double(padded.width()) / w, double(padded.height()) / h));
    }
    if (out.size() < 2 || out.size() > 16)
        return {};
    return out;
}

// The page inside a scan's plain margin: the box around everything that
// differs from its corners, when they share a near-white or near-black
// colour. Pages without such a margin, or where trimming would take most
// of the page, stay whole.
QRect contentRect(const QImage &image) {
    const int w = image.width();
    const int h = image.height();
    if (w < 64 || h < 64)
        return image.rect();
    const QRgb corners[] = {image.pixel(1, 1), image.pixel(w - 2, 1), image.pixel(1, h - 2), image.pixel(w - 2, h - 2)};
    const auto close = [](QRgb a, QRgb b, int tolerance) {
        return std::abs(qRed(a) - qRed(b)) <= tolerance && std::abs(qGreen(a) - qGreen(b)) <= tolerance &&
               std::abs(qBlue(a) - qBlue(b)) <= tolerance;
    };
    const QRgb margin = corners[0];
    for (const auto corner : corners)
        if (!close(corner, margin, 24))
            return image.rect();
    const int level = qGray(margin);
    if (level > 30 && level < 225)
        return image.rect();
    // A line counts as content when more than a few of its pixels differ.
    const auto busyRow = [&](int y) {
        int count = 0;
        for (int x = 0; x < w; x += 2)
            if (!close(image.pixel(x, y), margin, 40) && ++count > w / 400 + 2)
                return true;
        return false;
    };
    const auto busyColumn = [&](int x, int top, int bottom) {
        int count = 0;
        for (int y = top; y <= bottom; y += 2)
            if (!close(image.pixel(x, y), margin, 40) && ++count > h / 400 + 2)
                return true;
        return false;
    };
    int top = 0;
    while (top < h - 1 && !busyRow(top))
        ++top;
    int bottom = h - 1;
    while (bottom > top && !busyRow(bottom))
        --bottom;
    int left = 0;
    while (left < w - 1 && !busyColumn(left, top, bottom))
        ++left;
    int right = w - 1;
    while (right > left && !busyColumn(right, top, bottom))
        --right;
    // A little air around the art.
    const int pad = std::max(2, w / 200);
    const QRect box = QRect(QPoint(left, top), QPoint(right, bottom)).adjusted(-pad, -pad, pad, pad) & image.rect();
    if (box.width() < w * 0.6 || box.height() < h * 0.6)
        return image.rect();
    return box;
}

} // namespace

// A page's tile on the GPU, drawn by resources/shaders/panel.* : as decoded
// (the sampler's filtering) or, shown larger than decoded, with Catmull-Rom.
class PanelMaterial : public QSGMaterial {
public:
    explicit PanelMaterial(QSGTexture *texture, bool blend) : texture(texture) { setFlag(Blending, blend); }

    QSGMaterialType *type() const override {
        static QSGMaterialType type;
        return &type;
    }
    QSGMaterialShader *createShader(QSGRendererInterface::RenderMode) const override;
    int compare(const QSGMaterial *other) const override {
        const auto *o = static_cast<const PanelMaterial *>(other);
        if (o->texture != texture)
            return texture < o->texture ? -1 : 1;
        if (bicubic != o->bicubic)
            return int(bicubic) - int(o->bicubic);
        return sharpen < o->sharpen ? -1 : sharpen > o->sharpen ? 1 : 0;
    }

    QSGTexture *texture;
    bool bicubic = false;
    float sharpen = 0;
};

class PanelShader : public QSGMaterialShader {
public:
    PanelShader() {
        setShaderFileName(VertexStage, QStringLiteral(":/shaders/panel.vert.qsb"));
        setShaderFileName(FragmentStage, QStringLiteral(":/shaders/panel.frag.qsb"));
    }

    // std140: mat4 qt_Matrix, float qt_Opacity, float bicubic, vec2 texSize,
    // float sharpen.
    bool updateUniformData(RenderState &state, QSGMaterial *newMaterial, QSGMaterial *) override {
        auto *data = state.uniformData()->data();
        if (state.isMatrixDirty())
            std::memcpy(data, state.combinedMatrix().constData(), 64);
        if (state.isOpacityDirty()) {
            const float opacity = state.opacity();
            std::memcpy(data + 64, &opacity, 4);
        }
        const auto *material = static_cast<PanelMaterial *>(newMaterial);
        const auto size = material->texture->textureSize();
        const float values[4] = {material->bicubic ? 1.f : 0.f, float(size.width()), float(size.height()), material->sharpen};
        std::memcpy(data + 68, values, sizeof values);
        return true;
    }

    void updateSampledImage(RenderState &state, int, QSGTexture **texture, QSGMaterial *newMaterial, QSGMaterial *) override {
        auto *t = static_cast<PanelMaterial *>(newMaterial)->texture;
        t->commitTextureOperations(state.rhi(), state.resourceUpdateBatch());
        *texture = t;
    }
};

QSGMaterialShader *PanelMaterial::createShader(QSGRendererInterface::RenderMode) const { return new PanelShader; }

#ifdef SCANCORE_QUICK_PRIVATE
// A tile's texture, sent to the graphics chip in parts while its page is
// still off screen. A page as wide as a phone held sideways is 30 MB and
// more: sent whole, in the frame that first showed it, it held that frame
// up, and with it the scrolling. Lives on the render thread.
class PageTexture : public QSGTexture {
public:
    // The textures of one window that are not complete yet.
    using Waiting = QList<PageTexture *>;

    PageTexture(const QImage &image, std::shared_ptr<Waiting> waiting)
        : m_image(image), m_size(image.size()), m_alpha(image.hasAlphaChannel()), m_waiting(std::move(waiting)) {
        m_waiting->append(this);
    }
    ~PageTexture() override { m_waiting->removeOne(this); }

    qint64 comparisonKey() const override { return m_texture ? qint64(m_texture.get()) : qint64(this); }
    QRhiTexture *rhiTexture() const override { return m_texture.get(); }
    QSize textureSize() const override { return m_size; }
    bool hasAlphaChannel() const override { return m_alpha; }
    bool hasMipmaps() const override { return false; }
    // About to be drawn: whatever is missing, now.
    void commitTextureOperations(QRhi *rhi, QRhiResourceUpdateBatch *batch) override { send(rhi, batch, m_image.sizeInBytes()); }

    // Up to `budget` bytes more (whole rows); how many it were.
    qint64 send(QRhi *rhi, QRhiResourceUpdateBatch *batch, qint64 budget) {
        if (m_image.isNull())
            return 0;
        if (!m_texture) {
            m_texture.reset(rhi->newTexture(QRhiTexture::RGBA8, m_size));
            if (!m_texture->create()) {
                m_texture.reset();
                m_image = QImage();
                m_waiting->removeOne(this);
                return 0;
            }
        }
        const int rows = int(std::clamp<qint64>(budget / m_image.bytesPerLine(), 1, m_size.height() - m_sent));
        QRhiTextureSubresourceUploadDescription part(m_image);
        part.setSourceTopLeft({0, m_sent});
        part.setSourceSize({m_size.width(), rows});
        part.setDestinationTopLeft({0, m_sent});
        batch->uploadTexture(m_texture.get(), QRhiTextureUploadEntry(0, 0, part));
        m_sent += rows;
        if (m_sent >= m_size.height()) {
            // On the GPU: the copy in memory goes.
            m_image = QImage();
            m_waiting->removeOne(this);
        }
        return qint64(rows) * m_size.width() * 4;
    }

    // Every frame of `window` takes a part, until none is left.
    static std::shared_ptr<Waiting> waitingIn(QQuickWindow *window) {
        static QMutex lock;
        static QHash<QQuickWindow *, std::shared_ptr<Waiting>> windows;
        QMutexLocker locker(&lock);
        auto &waiting = windows[window];
        if (!waiting) {
            waiting = std::make_shared<Waiting>();
            QObject::connect(window, &QQuickWindow::beforeRendering, window, [window, waiting = waiting] { sendSome(window, *waiting); },
                             Qt::DirectConnection);
            QObject::connect(window, &QObject::destroyed, window, [window] {
                QMutexLocker locker(&lock);
                windows.remove(window);
            }, Qt::DirectConnection);
        }
        return waiting;
    }

private:
    static void sendSome(QQuickWindow *window, const Waiting &waiting) {
        if (waiting.isEmpty())
            return;
        auto *rhi = window->rhi();
        auto *chain = window->swapChain();
        if (!rhi || !chain || !rhi->isRecordingFrame())
            return;
        // A few milliseconds of a phone's frame at most.
        qint64 budget = 4 * 1024 * 1024;
        auto *batch = rhi->nextResourceUpdateBatch();
        while (budget > 0 && !waiting.isEmpty())
            budget -= std::max<qint64>(1, waiting.first()->send(rhi, batch, budget));
        chain->currentFrameCommandBuffer()->resourceUpdate(batch);
        if (!waiting.isEmpty())
            window->update();
    }

    QImage m_image;
    QSize m_size;
    bool m_alpha;
    int m_sent = 0;
    std::shared_ptr<Waiting> m_waiting;
    std::unique_ptr<QRhiTexture> m_texture;
};
#endif

// The texture of a page's tile. One with mipmaps goes to the GPU whole.
QSGTexture *tileTexture(QQuickWindow *window, const QImage &tile, bool mipmaps) {
#ifdef SCANCORE_QUICK_PRIVATE
    if (auto *rhi = window->rhi(); rhi && !mipmaps && !tile.isNull() &&
                                   std::max(tile.width(), tile.height()) <= rhi->resourceLimit(QRhi::TextureSizeMax) &&
                                   (tile.format() == QImage::Format_RGBX8888 || tile.format() == QImage::Format_RGBA8888_Premultiplied))
        return new PageTexture(tile, PageTexture::waitingIn(window));
#endif
    return window->createTextureFromImage(tile, mipmaps ? QQuickWindow::TextureHasMipmaps : QQuickWindow::CreateTextureOptions());
}

// One tile: its texture (owned), a blending material for when the page
// fades and an opaque one for the rest of the time.
class PanelTile : public QSGGeometryNode {
public:
    explicit PanelTile(QSGTexture *texture)
        : m_texture(texture), m_geometry(QSGGeometry::defaultAttributes_TexturedPoint2D(), 4),
          m_blending(texture, true), m_opaque(texture, texture->hasAlphaChannel()) {
        setGeometry(&m_geometry);
        setMaterial(&m_blending);
        setOpaqueMaterial(&m_opaque);
    }

    QSGTexture *texture() const { return m_texture.get(); }

    void place(const QRectF &rect, QSGTexture::Filtering filtering, bool mipmaps, bool bicubic, float sharpen) {
        // Bicubic sampling builds on bilinear samples.
        m_texture->setFiltering(bicubic ? QSGTexture::Linear : filtering);
        m_texture->setMipmapFiltering(mipmaps ? QSGTexture::Linear : QSGTexture::None);
        if (m_blending.bicubic != bicubic || m_blending.sharpen != sharpen) {
            m_blending.bicubic = m_opaque.bicubic = bicubic;
            m_blending.sharpen = m_opaque.sharpen = sharpen;
            markDirty(DirtyMaterial);
        }
        if (rect != m_rect) {
            m_rect = rect;
            QSGGeometry::updateTexturedRectGeometry(&m_geometry, rect, m_texture->normalizedTextureSubRect());
            markDirty(DirtyGeometry);
        }
        markDirty(DirtyMaterial);
    }

private:
    std::unique_ptr<QSGTexture> m_texture;
    QSGGeometry m_geometry;
    PanelMaterial m_blending;
    PanelMaterial m_opaque;
    QRectF m_rect;
};

PanelImage::PanelImage(QQuickItem *parent) : QQuickItem(parent) {
    setFlag(ItemHasContents, true);
    connect(PageFilter::instance(), &PageFilter::changed, this, &PanelImage::refilter);
}

// The reader hid or erased a picture (this one, or one like it).
void PanelImage::refilter() {
    if (!m_hash)
        return;
    const auto match = PageFilter::match(m_hash, m_ratio);
    if (match.hidden != m_hidden) {
        m_hidden = match.hidden;
        emit hiddenChanged();
    }
    if (match.erase != m_erase)
        start(true);
}

// The next frame of an animated page, when it is on screen (off screen it
// waits, drawing nothing).
void PanelImage::nextFrame() {
    if (m_frames.size() < 2)
        return;
    bool shown = isVisible() && window() && window()->isExposed();
    if (shown) {
        const QRectF onScreen = mapRectToScene(boundingRect());
        shown = onScreen.intersects(QRectF(0, 0, window()->width(), window()->height()));
    }
    if (shown) {
        m_frame = (m_frame + 1) % int(m_frames.size());
        m_pendingTiles = tilesOf(m_frames.at(m_frame));
        m_tilesDirty = true;
        update();
    }
    m_animation->start(shown ? m_delays.value(m_frame, 100) : 250);
}

PanelImage::~PanelImage() {
    if (m_cancel)
        m_cancel->store(true);
}

// Pages bind source and referer to the same chapter result, and QML updates
// the two in no particular order. Starting on the source alone could request
// the page without its referer, which sites that protect their images answer
// with 403 (the first page in page mode stayed black), so both wait for the
// end of the update.
void PanelImage::setSource(const QString &source) {
    if (source == m_source)
        return;
    m_source = source;
    emit sourceChanged();
    if (isComponentComplete())
        startSoon();
}

void PanelImage::setReferer(const QString &referer) {
    if (referer == m_referer)
        return;
    m_referer = referer;
    emit sourceChanged();
    if (isComponentComplete() && !m_source.isEmpty() && m_status != Ready)
        startSoon();
}

void PanelImage::startSoon() {
    if (m_startQueued)
        return;
    m_startQueued = true;
    QMetaObject::invokeMethod(
        this,
        [this] {
            m_startQueued = false;
            start();
        },
        Qt::QueuedConnection);
}

void PanelImage::setMaxDecodeWidth(int width) {
    if (width == m_maxDecodeWidth)
        return;
    m_maxDecodeWidth = width;
    emit sourceChanged();
    checkSize();
}

void PanelImage::setZoom(qreal zoom) {
    if (qFuzzyCompare(zoom, m_zoom))
        return;
    m_zoom = zoom;
    emit zoomChanged();
    update();
    checkSize();
}

void PanelImage::setFitIn(const QSizeF &box) {
    if (box == m_fitIn)
        return;
    m_fitIn = box;
    emit fitInChanged();
}

void PanelImage::setPreload(bool preload) {
    if (preload == m_preload)
        return;
    m_preload = preload;
    emit sourceChanged();
    if (isComponentComplete())
        startSoon();
}

void PanelImage::setCropBorders(bool crop) {
    if (crop == m_cropBorders)
        return;
    m_cropBorders = crop;
    emit sourceChanged();
    startSoon();
}

void PanelImage::setSharpen(qreal sharpen) {
    sharpen = std::clamp<qreal>(sharpen, 0, 1);
    if (qFuzzyCompare(sharpen + 1, m_sharpen + 1))
        return;
    m_sharpen = sharpen;
    emit sharpenChanged();
    update();
}

void PanelImage::setFilter(const QString &filter) {
    if (filter == m_filter)
        return;
    m_filter = filter;
    emit sourceChanged();
    startSoon();
}

void PanelImage::setHalf(const QString &half) {
    if (half == m_half)
        return;
    m_half = half;
    emit sourceChanged();
    startSoon();
}

void PanelImage::setPanelOrder(const QString &order) {
    if (order == m_panelOrder)
        return;
    m_panelOrder = order;
    emit sourceChanged();
    startSoon();
}

QVariantList PanelImage::panels() const {
    QVariantList out;
    for (const auto &r : m_panels)
        out.append(r);
    return out;
}

void PanelImage::setMipmap(bool mipmap) {
    if (mipmap == m_mipmap)
        return;
    m_mipmap = mipmap;
    emit mipmapChanged();
    // Textures already uploaded are rebuilt from the decoded image.
    if (m_status == Ready)
        start(true);
}

void PanelImage::componentComplete() {
    QQuickItem::componentComplete();
    start();
}

void PanelImage::reload() { start(); }

void PanelImage::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) {
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    if (newGeometry.size() != oldGeometry.size())
        update();
    if (newGeometry.width() != oldGeometry.width())
        checkSize();
}

void PanelImage::itemChange(ItemChange change, const ItemChangeData &value) {
    QQuickItem::itemChange(change, value);
    if (change == ItemDevicePixelRatioHasChanged)
        checkSize();
}

int PanelImage::targetWidth() const {
    const qreal ratio = window() ? window()->effectiveDevicePixelRatio() : qApp->devicePixelRatio();
    const int shown = qCeil(width() * ratio * std::max<qreal>(1, m_zoom) - 0.01);
    // Not laid out yet: as large as allowed.
    return shown > 0 ? std::min(shown, m_maxDecodeWidth) : m_maxDecodeWidth;
}

void PanelImage::checkSize() {
    if (m_preload || m_status != Ready || m_source.isEmpty() || m_decodedFor <= 0)
        return;
    // Sharper when drawn wider than decoded (unless the picture has nothing
    // more to give); lighter, and free of shimmer, when drawn much narrower.
    const auto worth = [this] {
        const int want = targetWidth();
        return (want > m_decodedFor * 21 / 20 && !m_full) || want < m_decodedFor * 7 / 10;
    };
    if (!worth()) {
        if (m_resize)
            m_resize->stop();
        return;
    }
    // Once a resize, a zoom or a window drag has settled.
    if (!m_resize) {
        m_resize = new QTimer(this);
        m_resize->setSingleShot(true);
        m_resize->setInterval(250);
        connect(m_resize, &QTimer::timeout, this, [this, worth] {
            if (m_status == Ready && worth())
                start(true);
        });
    }
    m_resize->start();
}

void PanelImage::setStatus(Status status, const QString &error) {
    if (status == m_status && error == m_error)
        return;
    m_status = status;
    m_error = error;
    emit statusChanged();
}

void PanelImage::start(bool keep) {
    if (m_resize)
        m_resize->stop();
    if (m_cancel)
        m_cancel->store(true);
    if (!keep) {
        m_pendingTiles.clear();
        m_tilesDirty = true;
        update();
        m_frames.clear();
        m_delays.clear();
        if (m_animation)
            m_animation->stop();
        if (m_hidden) {
            m_hidden = false;
            emit hiddenChanged();
        }
        m_hash = 0;
    }
    if (m_source.isEmpty()) {
        setStatus(Null);
        return;
    }
    if (!keep)
        setStatus(Loading);
    m_cancel = std::make_shared<std::atomic_bool>(false);
    const int generation = ++m_generation;
    int target = targetWidth();
    const qreal scale = (window() ? window()->effectiveDevicePixelRatio() : qApp->devicePixelRatio()) * std::max<qreal>(1, m_zoom);
    QPointer<PanelImage> self(this);
    panelPool().start([self, generation, keep, target, scale, box = m_fitIn, maxWidth = m_maxDecodeWidth, cancel = m_cancel,
                       source = m_source, referer = m_referer, preload = m_preload, zoomed = m_zoom > 1.01, crop = m_cropBorders,
                       filter = m_filter, half = m_half, panelOrder = m_panelOrder]() mutable {
        CancelScope scope(cancel);
        if (CancelScope::cancelled())
            return;
        QList<QImage> tiles;
        QList<QImage> frames;
        QList<int> delays;
        quint64 hash = 0;
        double ratio = 1;
        PageFilter::Match match;
        QRectF shownRect(0, 0, 1, 1);
        QList<QRectF> panels;
        QSize size;
        QString error;
        bool full = true;
        QByteArray data;
        try {
            data = ImageCache::fetch(source, referer);
            if (cancel->load())
                return;
            if (preload) {
                size = measure(data);
            } else {
                // The width a picture of `shape` is drawn at: fitted into
                // the box, or the item's own.
                const auto fitted = [&](const QSize &shape) {
                    if (box.isEmpty() || shape.isEmpty())
                        return target;
                    const double across = std::min(box.width(), box.height() * shape.width() / shape.height());
                    return std::clamp(qCeil(across * scale - 0.01), 1, maxWidth);
                };
                // Half of a spread decodes at twice the width, so each half
                // is as sharp as a single page; a page to trim a little
                // wider, as its margin goes.
                const auto widthFor = [&](const QSize &size) {
                    const int across = half.isEmpty() ? fitted(size) : fitted(QSize(size.width() / 2, size.height())) * 2;
                    return crop ? across * 5 / 4 : across;
                };
                // A GIF or an animated WebP: every frame (up to a budget of
                // memory), each made ready as a still page is below.
                QBuffer animatedData;
                animatedData.setData(data);
                animatedData.open(QIODevice::ReadOnly);
                QImageReader animation(&animatedData);
                const auto reservation = reserveDecode(animation.size(), cancel);
                if (cancel->load())
                    return;
                QList<QImage> raw;
                if (animation.supportsAnimation() && animation.imageCount() != 1) {
                    const QSize own = animation.size();
                    const int across = own.isValid() ? widthFor(own) : 0;
                    qint64 bytes = 0;
                    while (raw.size() < 400 && !cancel->load()) {
                        QImage f = animation.read();
                        if (f.isNull())
                            break;
                        if (across > 0 && f.width() > across)
                            f = f.scaledToWidth(across, Qt::SmoothTransformation);
                        const int delay = animation.nextImageDelay();
                        // As browsers do: a frame asking for (almost) no time shows for 0.1 s.
                        delays.append(delay < 20 ? 100 : delay);
                        bytes += f.sizeInBytes();
                        raw.append(std::move(f));
                        if (bytes > 160LL * 1024 * 1024 || !animation.canRead())
                            break;
                    }
                    if (raw.size() < 2) {
                        raw.clear();
                        delays.clear();
                    }
                }
                auto image = raw.isEmpty() ? decode(data, {}, 0, &full, widthFor) : raw.first();
                // What it looks like, before anything is taken from it.
                hash = PageFilter::hashOf(image);
                ratio = double(image.height()) / std::max(1, image.width());
                match = PageFilter::match(hash, ratio);
                const QSize whole = image.size();
                QRect box = image.rect();
                if (crop) {
                    PageFilter::paintOver(image, match.erase);
                    box = contentRect(image);
                }
                if (half == QLatin1String("left"))
                    box = QRect(box.x(), box.y(), box.width() / 2, box.height());
                else if (half == QLatin1String("right"))
                    box = QRect(box.x() + box.width() / 2, box.y(), box.width() - box.width() / 2, box.height());
                shownRect = QRectF(double(box.x()) / whole.width(), double(box.y()) / whole.height(), double(box.width()) / whole.width(),
                                   double(box.height()) / whole.height());
                // Each frame (or the one picture) as drawn: erased, cropped,
                // as many pixels across as it is drawn with, filtered.
                int drawn = 0;
                const auto ready = [&](QImage picture) {
                    PageFilter::paintOver(picture, match.erase);
                    if (box != picture.rect())
                        picture = picture.copy(box);
                    if (!drawn)
                        drawn = fitted(picture.size());
                    if (picture.width() > drawn)
                        picture = picture.scaledToWidth(drawn, Qt::SmoothTransformation);
                    if (filter.contains(QLatin1String("grey")))
                        picture = picture.convertToFormat(QImage::Format_Grayscale8);
                    if (filter.contains(QLatin1String("contrast"))) {
                        if (picture.format() != QImage::Format_Grayscale8)
                            picture.convertTo(picture.hasAlphaChannel() ? QImage::Format_ARGB32 : QImage::Format_RGB32);
                        stretchContrast(picture, filter.contains(QLatin1String("contrast2")));
                    }
                    if (filter.contains(QLatin1String("invert"))) {
                        if (picture.format() != QImage::Format_Grayscale8)
                            picture.convertTo(QImage::Format_RGB32);
                        picture.invertPixels();
                    }
                    // In place where it can be (a decoded JPEG is), not a copy.
                    picture.convertTo(picture.hasAlphaChannel() ? QImage::Format_RGBA8888_Premultiplied : QImage::Format_RGBX8888);
                    return picture;
                };
                if (raw.isEmpty()) {
                    image = ready(std::move(image));
                    if (!panelOrder.isEmpty() && !keep)
                        panels = findPanels(image, panelOrder == QLatin1String("rtl"));
                } else {
                    image = QImage();
                    for (auto &f : raw)
                        frames.append(ready(std::move(f)));
                    raw.clear();
                    image = frames.first();
                    full = true;
                }
                target = drawn;
                size = image.size();
                tiles = tilesOf(std::move(image));
            }
        } catch (const sc::Error &e) {
            error = e.message();
        } catch (const std::exception &e) {
            error = QString::fromUtf8(e.what());
        }
        if (cancel->load())
            return;
        // As for covers: an unreadable page is downloaded again next time.
        if (!error.isEmpty() && !data.isEmpty())
            ImageCache::forget(source);
        QMetaObject::invokeMethod(
            QCoreApplication::instance(),
            [self, generation, keep, target, full, zoomed, tiles, size, error, frames, delays, hash, ratio, match, shownRect, panels] {
                if (!self || self->m_generation != generation)
                    return;
                if (!error.isEmpty()) {
                    // A sharper copy that failed leaves the one on screen.
                    if (!keep)
                        self->setStatus(Error, error);
                    return;
                }
                self->m_size = size;
                self->m_decodedFor = target;
                self->m_full = full;
                self->m_zoomedTiles = zoomed;
                self->m_pendingTiles = tiles;
                self->m_tilesDirty = !tiles.isEmpty() || !keep;
                if (hash) {
                    self->m_hash = hash;
                    self->m_ratio = ratio;
                    self->m_erase = match.erase;
                    self->m_shownRect = shownRect;
                    if (match.hidden != self->m_hidden) {
                        self->m_hidden = match.hidden;
                        emit self->hiddenChanged();
                    }
                }
                // Found once a page: a sharper copy keeps them, so they do
                // not shift while read.
                if (!keep)
                    self->m_panels = panels;
                self->m_frames = frames;
                self->m_delays = delays;
                self->m_frame = 0;
                if (frames.size() > 1) {
                    if (!self->m_animation) {
                        self->m_animation = new QTimer(self);
                        self->m_animation->setSingleShot(true);
                        QObject::connect(self->m_animation, &QTimer::timeout, self, &PanelImage::nextFrame);
                    }
                    self->m_animation->start(delays.value(0, 100));
                } else if (self->m_animation) {
                    self->m_animation->stop();
                }
                emit self->loaded();
                self->setStatus(Ready);
                self->update();
                // The drawn size may have moved on while this decoded.
                self->checkSize();
            },
            Qt::QueuedConnection);
    }, m_preload ? -1 : 0);
}

QSGNode *PanelImage::updatePaintNode(QSGNode *old, UpdatePaintNodeData *) {
    auto *root = old ? old : new QSGNode;
    if (m_tilesDirty) {
        while (auto *child = root->firstChild()) {
            root->removeChildNode(child);
            delete child;
        }
        const bool mipmaps = m_mipmap || m_zoomedTiles;
        for (const auto &tile : std::as_const(m_pendingTiles))
            root->appendChildNode(new PanelTile(tileTexture(window(), tile, mipmaps)));
        m_textureMipmaps = mipmaps;
        // The textures have them now; no copies stay here.
        m_pendingTiles.clear();
        m_tilesDirty = false;
    }
    if (m_size.isEmpty() || !root->childCount())
        return root;
    const double scale = width() / m_size.width();
    // Drawn pixel for pixel (decoded for this size, not zoomed past it), each
    // screen pixel takes one picture pixel: smoothing would blur a page that
    // sits between two screen pixels by half a pixel, as pages in a
    // scrolling strip mostly do. Larger than decoded (a picture smaller than
    // the strip, or zoomed in before the sharper one is there): Catmull-Rom.
    // Smaller: smoothed, with mipmaps if it has them.
    const auto texWidth = static_cast<PanelTile *>(root->firstChild())->texture()->textureSize().width();
    const double shown = width() * window()->effectiveDevicePixelRatio() * std::max<qreal>(1, m_zoom);
    const bool exact = std::abs(shown - texWidth) < 1;
    const bool larger = !exact && shown > texWidth;
    double y = 0;
    for (auto *child = root->firstChild(); child; child = child->nextSibling()) {
        auto *tile = static_cast<PanelTile *>(child);
        const auto texSize = tile->texture()->textureSize();
        const double h = texSize.height() * (m_size.width() / double(texSize.width())) * scale;
        tile->place(QRectF(0, y, width(), h), exact ? QSGTexture::Nearest : QSGTexture::Linear, m_textureMipmaps && !exact && !larger,
                    larger, float(m_sharpen));
        y += h;
    }
    return root;
}

} // namespace sc
