#include "MpvPlayer.h"

#include "App.h"
#include "CrashLog.h"
#include "Platform.h"
#include "Refusals.h"
#include "SoundFocus.h"

#include "core/Http.h"
#include "core/OldText.h"
#include "core/ShaderPasses.h"
#include "core/StreamRelay.h"
#include "core/SubtitleSync.h"
#include "core/Swarm.h"
#include "core/Task.h"
#include "core/translation/Languages.h"
#include "extensions/Health.h"
#include "extensions/Host.h"
#include "sources/local/Local.h"

#include <QObject>
#include <QColor>
#include <QCryptographicHash>
#include <QDateTime>
#include <QElapsedTimer>
#include <algorithm>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QHash>
#include <QHostAddress>
#include <QLocale>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QStringConverter>
#include <QImage>
#include <QMutex>
#include <QOpenGLContext>
#include <QOpenGLExtraFunctions>
#include <QOpenGLFramebufferObject>
#include <QSaveFile>
#include <QQuickOpenGLUtils>
#include <QQuickWindow>
#include <QSGSimpleTextureNode>
#include <QSet>
#include <QTimer>
#include <QUrl>
#include <QWaitCondition>
#include <QtGui/qguiapplication_platform.h>

#include <algorithm>
#include <atomic>
#include <clocale>
#include <cmath>
#include <thread>
#include <tuple>
#include <utility>

#ifdef SCANCORE_HAVE_MPV
#include <mpv/client.h>
#include <mpv/render_gl.h>
#endif
#if defined(SCANCORE_HAVE_MPV) && defined(Q_OS_ANDROID)
#include <QDir>
#include <QFile>
#include <QJniEnvironment>
#include <QJniObject>
#include <QStandardPaths>
#include <QtCore/qcoreapplication_platform.h>
extern "C" {
#include <GLES3/gl3.h>
#include <libavcodec/jni.h>
}
#endif

namespace sc {

namespace {
std::atomic_bool g_sceneSupported{true};
std::atomic_bool g_sceneOpenGL{true};
} // namespace

struct MpvCore;

#ifdef SCANCORE_HAVE_MPV
// Where the scene has no OpenGL (many Windows PCs with an ARM processor):
// mpv's software renderer draws each picture on a thread of its own and the
// scene shows it as a texture. Slower, and without sharpening. mpv scales
// the picture itself; larger windows than kPixels get theirs enlarged.
class PlainPictures {
public:
    explicit PlainPictures(MpvCore *core) : m_core(core), m_thread([this] { run(); }) {}
    ~PlainPictures() {
        {
            QMutexLocker lock(&m_mutex);
            m_stop = true;
        }
        m_wake.wakeOne();
        m_thread.join();
    }

    // The newest picture and its number, for an area of this many pixels.
    // On the scene's thread while the interface waits: a swap is the longest
    // the lock is held. The next picture is drawn once this one was taken,
    // so none are while nothing shows them.
    QImage picture(QSizeF area, quint64 *number) {
        const double pixels = area.width() * area.height();
        if (pixels > kPixels)
            area *= std::sqrt(kPixels / pixels);
        QMutexLocker lock(&m_mutex);
        m_size = area.toSize();
        m_wanted = true;
        m_wake.wakeOne();
        *number = m_number;
        return m_front;
    }

private:
    static constexpr double kPixels = 1920.0 * 1200.0;

    // Rows and start on 64 bytes, as mpv's fast paths want them.
    static QImage blank(QSize size) {
        const qsizetype stride = (qsizetype(size.width()) * 4 + 63) / 64 * 64;
        auto *data = static_cast<uchar *>(qMallocAligned(size_t(stride) * size_t(size.height()), 64));
        return data ? QImage(data, size.width(), size.height(), stride, QImage::Format_RGB32, qFreeAligned, data) : QImage();
    }

    void run();

    MpvCore *m_core;
    QMutex m_mutex;
    QWaitCondition m_wake;
    QImage m_front;
    quint64 m_number = 0;
    QSize m_size;
    bool m_fresh = false;
    bool m_wanted = false;
    bool m_stop = false;
    // Last: it starts using the others at once.
    std::thread m_thread;
};
#endif

// The mpv instance, shared by the item and its renderer (which lives on the
// scene graph's thread and may outlast the item for a moment), and the way
// mpv's threads reach the item while it exists.
struct MpvCore {
#ifdef SCANCORE_HAVE_MPV
    mpv_handle *mpv = nullptr;
    bool tv = false;
    std::atomic<bool> drewPicture{false};
    // The scene was thrown away with mpv's part in it, and the picture with
    // both.
    std::atomic<bool> pictureLost{false};
    // A blocked draw cannot answer a property query. Publish the last
    // observed decoder using only static strings safe for the watchdog.
    std::atomic<const char *> drawLabel{"mpv drawing the video (decoder unknown)"};
    // …and what was asked for, until then.
    const char *firstLabel = "mpv drawing the first picture";
    // While sharpening is switched on in steps: pictures drawn since the last
    // step, and the longest one took (ms).
    std::atomic<bool> sharpening{false};
    std::atomic<int> draws{0};
    std::atomic<int> slowestDraw{0};
    // mpv 0.38+ names subtitle borders "sub-outline-*" (older: "sub-border-*").
    bool outlineNames = true;
    // Second subtitles have a delay of their own (0.38+).
    bool secondDelay = true;
    // mpv's own size and margin of subtitles, of a picture 720 high.
    double lineSize = 38, lineMargin = 34;
    std::unique_ptr<PlainPictures> plain;
#endif
    // The scene draws with OpenGL ES (phones; some computers): mpv's
    // renderer there garbles Anime4K's largest networks.
    std::atomic<bool> gles{false};
    QMutex mutex;
    MpvPlayer *item = nullptr;

    // From any thread: calls `method` on the item's thread, if the item is
    // still there then.
    void post(void (MpvPlayer::*method)()) {
        QMutexLocker lock(&mutex);
        if (item)
            QMetaObject::invokeMethod(item, [target = item, method] { (target->*method)(); }, Qt::QueuedConnection);
    }

    ~MpvCore() {
#ifdef SCANCORE_HAVE_MPV
        // Its render context has to go before mpv.
        plain.reset();
        if (mpv)
            mpv_terminate_destroy(mpv);
#endif
    }
};

#ifdef SCANCORE_HAVE_MPV

namespace {

enum Property : quint64 {
    TimePos = 1,
    Duration,
    Pause,
    PausedForCache,
    Seeking,
    EofReached,
    Volume,
    Mute,
    Speed,
    TrackList,
    CacheDuration,
    Hwdec,
    ChapterList,
    Aspect,
    Turn,
    FrameRate,
    CacheSpeed,
};

QVariant toVariant(const mpv_node &node) {
    switch (node.format) {
    case MPV_FORMAT_STRING: return QString::fromUtf8(node.u.string);
    case MPV_FORMAT_FLAG: return bool(node.u.flag);
    case MPV_FORMAT_INT64: return qint64(node.u.int64);
    case MPV_FORMAT_DOUBLE: return node.u.double_;
    case MPV_FORMAT_NODE_ARRAY: {
        QVariantList list;
        for (int i = 0; i < node.u.list->num; ++i)
            list.append(toVariant(node.u.list->values[i]));
        return list;
    }
    case MPV_FORMAT_NODE_MAP: {
        QVariantMap map;
        for (int i = 0; i < node.u.list->num; ++i)
            map.insert(QString::fromUtf8(node.u.list->keys[i]), toVariant(node.u.list->values[i]));
        return map;
    }
    default: return {};
    }
}

int command(mpv_handle *mpv, const QStringList &args, quint64 reply = 0) {
    QList<QByteArray> utf8;
    for (const auto &a : args)
        utf8.append(a.toUtf8());
    QList<const char *> argv;
    for (const auto &a : utf8)
        argv.append(a.constData());
    argv.append(nullptr);
    return mpv_command_async(mpv, reply, argv.data());
}

// Three replies per load. Each new source invalidates the previous replies.
constexpr int AudioAdded = 1;
constexpr int AudioTracks = 2;
constexpr int RepliesPerLoad = 3;

// Subtitles read ahead (readAhead): so many seconds, a look every so often,
// each with three questions.
constexpr quint64 AheadReplies = quint64(1) << 40;
// …and what is asked for askFacts().
constexpr quint64 FactReplies = quint64(1) << 60;
constexpr const char *kFacts[] = {"video-params", "container-fps", "frame-drop-count", "decoder-frame-drop-count",
                                  "video-bitrate", "audio-params", "audio-bitrate"};
constexpr double AheadSeconds = 20, AheadStep = 0.25;
constexpr quint64 LooksPerRun = 256;
enum { AheadText, AheadStart, AheadEnd, AheadParts };

// Never a synchronous call from the interface thread while a video is open:
// mpv may be waiting on the render thread (a new video size, another
// variant), which waits on the interface thread to sync the scene, and the
// picture freezes with the app while the sound plays on. Async requests run
// in the order they are made, so options still come before the loadfile.
void setString(mpv_handle *mpv, const char *name, const QString &value) {
    const auto utf8 = value.toUtf8();
    const char *data = utf8.constData();
    mpv_set_property_async(mpv, 0, name, MPV_FORMAT_STRING, &data);
}

void setNumber(mpv_handle *mpv, const char *name, double value) { mpv_set_property_async(mpv, 0, name, MPV_FORMAT_DOUBLE, &value); }

void setStrings(mpv_handle *mpv, const char *name, const QStringList &values) {
    QList<QByteArray> utf8;
    for (const auto &v : values)
        utf8.append(v.toUtf8());
    QList<mpv_node> nodes;
    for (auto &v : utf8) {
        mpv_node n;
        n.format = MPV_FORMAT_STRING;
        n.u.string = v.data();
        nodes.append(n);
    }
    mpv_node_list list{int(nodes.size()), nodes.data(), nullptr};
    mpv_node value;
    value.format = MPV_FORMAT_NODE_ARRAY;
    value.u.list = &list;
    mpv_set_property_async(mpv, 0, name, MPV_FORMAT_NODE, &value);
}

// Options a video's source may set: how to reach and read it, nothing that
// touches files, scripts or other programs.
const QSet<QString> &allowedOptions() {
    static const QSet<QString> allowed{
        "user-agent", "referrer", "http-header-fields", "network-timeout", "demuxer", "demuxer-lavf-format", "demuxer-lavf-o",
        "stream-lavf-o", "start", "aid", "sid", "vid", "sub-delay", "audio-delay", "cache-secs", "demuxer-readahead-secs"};
    return allowed;
}

#ifdef Q_OS_ANDROID
// Once per process. FFmpeg's MediaCodec decoders and mpv's audio reach
// Android's Java side through the VM and the app's context, and subtitles
// find Android's fonts through a fonts.conf in mpv's own folder (which
// holds nothing else). Returns that folder.
QString androidSetup() {
    static const QString dir = [] {
        av_jni_set_java_vm(QJniEnvironment::javaVM(), nullptr);
        const QJniObject context = QNativeInterface::QAndroidApplication::context();
        QJniEnvironment env;
        static jobject app = env->NewGlobalRef(context.object());
        av_jni_set_android_app_ctx(app, nullptr);
        const auto path = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/mpv");
        const auto cache = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/fontconfig");
        QDir().mkpath(path);
        QDir().mkpath(cache);
        QFile conf(path + QStringLiteral("/fonts.conf"));
        if (conf.open(QIODevice::WriteOnly | QIODevice::Truncate))
            conf.write(QStringLiteral("<fontconfig>\n<dir>/system/fonts/</dir>\n<dir>/product/fonts/</dir>\n"
                                      "<cachedir>%1</cachedir>\n"
                                      "<alias><family>serif</family><prefer><family>Noto Serif</family></prefer></alias>\n"
                                      "<alias><family>sans-serif</family><prefer><family>Roboto</family><family>Noto Sans</family></prefer></alias>\n"
                                      "<alias><family>monospace</family><prefer><family>Droid Sans Mono</family></prefer></alias>\n"
                                      "</fontconfig>\n")
                           .arg(cache)
                           .toUtf8());
        return path;
    }();
    return dir;
}

// Paused, and at the end, mpv shows its own copy of the picture, kept in a
// deeper format than the app draws in, by having OpenGL convert it. Some
// drivers refuse (Android's emulator is one) and the picture went black.
// Tried once, on two small textures, with the context current.
bool convertsPictures() {
    static const bool converts = [] {
        auto *context = QOpenGLContext::currentContext();
        if (!context || context->format().majorVersion() < 3)
            return true;
        auto *gl = context->extraFunctions();
        GLint read = 0, draw = 0, texture = 0;
        gl->glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &read);
        gl->glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &draw);
        gl->glGetIntegerv(GL_TEXTURE_BINDING_2D, &texture);
        // (A lost context answers with an error for ever.)
        const auto clear = [gl] { for (int i = 0; i < 16 && gl->glGetError() != GL_NO_ERROR; ++i) {} };
        clear();
        bool works = true;
        struct Kind { GLenum internal, type; };
        for (const auto deep : {Kind{GL_RGBA16F, GL_FLOAT}, Kind{GL_RGBA16F, GL_HALF_FLOAT},
                                Kind{GL_RGB10_A2, GL_UNSIGNED_INT_2_10_10_10_REV}}) {
            const Kind kinds[]{deep, {GL_RGBA8, GL_UNSIGNED_BYTE}};
            const GLenum targets[]{GL_READ_FRAMEBUFFER, GL_DRAW_FRAMEBUFFER};
            GLuint textures[2], buffers[2];
            gl->glGenTextures(2, textures);
            gl->glGenFramebuffers(2, buffers);
            bool complete = true;
            for (int i = 0; i < 2; ++i) {
                gl->glBindTexture(GL_TEXTURE_2D, textures[i]);
                gl->glTexImage2D(GL_TEXTURE_2D, 0, GLint(kinds[i].internal), 4, 4, 0, GL_RGBA, kinds[i].type, nullptr);
                gl->glBindFramebuffer(targets[i], buffers[i]);
                gl->glFramebufferTexture2D(targets[i], GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, textures[i], 0);
                complete = complete && gl->glCheckFramebufferStatus(targets[i]) == GL_FRAMEBUFFER_COMPLETE;
            }
            // (A format the device cannot draw to is one mpv passes over.)
            if (complete) {
                clear();
                gl->glBlitFramebuffer(0, 0, 4, 4, 0, 0, 4, 4, GL_COLOR_BUFFER_BIT, GL_NEAREST);
                works = works && gl->glGetError() == GL_NO_ERROR;
            }
            gl->glBindFramebuffer(GL_READ_FRAMEBUFFER, GLuint(read));
            gl->glBindFramebuffer(GL_DRAW_FRAMEBUFFER, GLuint(draw));
            gl->glDeleteFramebuffers(2, buffers);
            gl->glDeleteTextures(2, textures);
        }
        gl->glBindTexture(GL_TEXTURE_2D, GLuint(texture));
        clear();
        if (!works)
            qInfo("This OpenGL driver does not convert pictures: mpv keeps its own in 8 bits");
        return works;
    }();
    return converts;
}
#endif

// mpv 0.41 makes a fence after every frame, for swaps that are not its to do
// here, and never frees one: with some drivers a system handle each, 200,000
// an hour. The last one it made while drawing is that fence, and nothing of
// mpv's looks at it again.
using MakeFence = void *(QOPENGLF_APIENTRYP)(GLenum, GLbitfield);
using DropFence = void(QOPENGLF_APIENTRYP)(void *);
MakeFence g_makeFence = nullptr;
DropFence g_dropFence = nullptr;
thread_local void *t_fence = nullptr;
void *QOPENGLF_APIENTRY makeFence(GLenum condition, GLbitfield flags) { return t_fence = g_makeFence(condition, flags); }

void *procAddress(void *, const char *name) {
    auto *context = QOpenGLContext::currentContext();
    if (!context)
        return nullptr;
    const auto found = context->getProcAddress(QByteArray(name));
    if (found && qstrcmp(name, "glFenceSync") == 0) {
        g_dropFence = reinterpret_cast<DropFence>(context->getProcAddress("glDeleteSync"));
        if (g_dropFence) {
            g_makeFence = reinterpret_cast<MakeFence>(found);
            return reinterpret_cast<void *>(&makeFence);
        }
    }
    return reinterpret_cast<void *>(found);
}

class MpvRenderer : public QQuickFramebufferObject::Renderer {
public:
    explicit MpvRenderer(std::shared_ptr<MpvCore> core) : m_core(std::move(core)) {}

    // On the scene graph's thread, with its OpenGL context current, as
    // mpv requires.
    ~MpvRenderer() override {
        crashlog::Busy busy("closing mpv's renderer");
        if (m_context) {
            // (Known before mpv says what it makes of it.)
            m_core->pictureLost = true;
            m_core->post(&MpvPlayer::rendererGone);
            mpv_render_context_free(m_context);
        }
    }

    QOpenGLFramebufferObject *createFramebufferObject(const QSize &size) override {
        if (!m_context && m_core->mpv)
            init();
        QOpenGLFramebufferObjectFormat format;
        format.setAttachment(QOpenGLFramebufferObject::NoAttachment);
        return new QOpenGLFramebufferObject(size, format);
    }

    void render() override {
        if (!m_context)
            return;
        auto *fbo = framebufferObject();
        if (!fbo || !fbo->isValid()) {
            fail();
            return;
        }
        mpv_opengl_fbo target{int(fbo->handle()), fbo->width(), fbo->height(), 0};
        int flip = 0;
        // Never wait here for mpv's video thread to present the frame (mpv's
        // default, without a time limit): the interface waits on this thread
        // to sync, so any wait here holds the whole app to mpv's timing. The
        // scene draws again whenever mpv says a frame is ready.
        int block = 0;
        mpv_render_param params[]{{MPV_RENDER_PARAM_OPENGL_FBO, &target},
                                  {MPV_RENDER_PARAM_FLIP_Y, &flip},
                                  {MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, &block},
                                  {MPV_RENDER_PARAM_INVALID, nullptr}};
        // mpv expects nothing of the scene's to be on, its cut-out for the
        // last clipped item least of all.
        QQuickOpenGLUtils::resetOpenGLState();
        {
            const bool sharpening = m_core->sharpening.load(std::memory_order_relaxed);
            crashlog::Busy busy(!m_drew      ? m_core->firstLabel
                                : sharpening ? "mpv drawing the video (sharpening starts)"
                                             : m_core->drawLabel.load(std::memory_order_relaxed));
            mpv_render_frame_info frame{};
            if (m_core->tv || sharpening || !m_drew || !m_core->drewPicture)
                mpv_render_context_get_info(m_context, {MPV_RENDER_PARAM_NEXT_FRAME_INFO, &frame});
            const bool picture = frame.flags & MPV_RENDER_FRAME_INFO_PRESENT;
            QElapsedTimer took;
            took.start();
            t_fence = nullptr;
            const int drawn = mpv_render_context_render(m_context, params);
            if (void *fence = std::exchange(t_fence, nullptr); fence && drawn >= 0)
                g_dropFence(fence);
            if (drawn < 0)
                fail();
            else if (picture && !(frame.flags & MPV_RENDER_FRAME_INFO_REDRAW))
                m_core->drewPicture = true;
            const int ms = int(took.elapsed());
            if (ms >= 500)
                qInfo("mpv took %d ms to draw%s", ms, !m_drew ? " the first picture" : sharpening ? " (sharpening starts)" : "");
            if (picture) {
                m_drew = true;
                if (ms > m_core->slowestDraw.load(std::memory_order_relaxed))
                    m_core->slowestDraw = ms;
                ++m_core->draws;
            }
        }
        QQuickOpenGLUtils::resetOpenGLState();
    }

private:
    bool m_drew = false;
    bool m_failed = false;
    void fail() {
        if (!m_failed)
            m_core->post(&MpvPlayer::rendererFailed);
        m_failed = true;
    }

    void init() {
#ifdef Q_OS_ANDROID
        if (!convertsPictures())
            setString(m_core->mpv, "fbo-format", QStringLiteral("rgba8"));
#endif
        mpv_opengl_init_params gl{procAddress, nullptr};
        QList<mpv_render_param> params{{MPV_RENDER_PARAM_API_TYPE, const_cast<char *>(MPV_RENDER_API_TYPE_OPENGL)},
                                       {MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &gl}};
        // Hardware decoders hand frames to OpenGL through the windowing
        // system's display.
#if QT_CONFIG(wayland)
        if (auto *wayland = qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>())
            params.append({MPV_RENDER_PARAM_WL_DISPLAY, wayland->display()});
#endif
#if QT_CONFIG(xcb)
        if (auto *x11 = qGuiApp->nativeInterface<QNativeInterface::QX11Application>())
            params.append({MPV_RENDER_PARAM_X11_DISPLAY, x11->display()});
#endif
        params.append({MPV_RENDER_PARAM_INVALID, nullptr});
        if (mpv_render_context_create(&m_context, m_core->mpv, params.data()) < 0) {
            fail();
            qWarning("mpv: no render context");
            m_context = nullptr;
            return;
        }
        mpv_render_context_set_update_callback(
            m_context, [](void *core) { static_cast<MpvCore *>(core)->post(&MpvPlayer::update); }, m_core.get());
        if (auto *context = QOpenGLContext::currentContext())
            m_core->gles = context->isOpenGLES();
        m_core->post(&MpvPlayer::rendererReady);
    }

    std::shared_ptr<MpvCore> m_core;
    mpv_render_context *m_context = nullptr;
};

} // namespace

void PlainPictures::run() {
    mpv_render_context *context = nullptr;
    mpv_render_param software[]{{MPV_RENDER_PARAM_API_TYPE, const_cast<char *>(MPV_RENDER_API_TYPE_SW)}, {MPV_RENDER_PARAM_INVALID, nullptr}};
    if (mpv_render_context_create(&context, m_core->mpv, software) < 0) {
        qWarning("mpv: no software render context");
        m_core->post(&MpvPlayer::rendererFailed);
        return;
    }
    mpv_render_context_set_update_callback(
        context,
        [](void *self) {
            auto *pictures = static_cast<PlainPictures *>(self);
            QMutexLocker lock(&pictures->m_mutex);
            pictures->m_fresh = true;
            pictures->m_wake.wakeOne();
        },
        this);
    m_core->post(&MpvPlayer::rendererReady);

    QImage back;
    QSize drawn;
    bool failed = false;
    for (;;) {
        QSize size;
        {
            QMutexLocker lock(&m_mutex);
            while (!m_stop && (!m_wanted || m_size.isEmpty() || (!m_fresh && m_size == drawn)))
                m_wake.wait(&m_mutex);
            if (m_stop)
                break;
            size = m_size;
            m_fresh = false;
        }
        const bool news = mpv_render_context_update(context) & MPV_RENDER_UPDATE_FRAME;
        if (!news && size == drawn)
            continue;
        // The scene may still hold the picture before the last.
        if (!back.isDetached() || back.size() != size)
            back = blank(size);
        if (back.isNull()) {
            drawn = size;
            continue;
        }
        mpv_render_frame_info frame{};
        mpv_render_context_get_info(context, {MPV_RENDER_PARAM_NEXT_FRAME_INFO, &frame});
        int area[]{size.width(), size.height()};
        size_t stride = size_t(back.bytesPerLine());
        mpv_render_param params[]{{MPV_RENDER_PARAM_SW_SIZE, area},
                                  {MPV_RENDER_PARAM_SW_FORMAT, const_cast<char *>("bgr0")},
                                  {MPV_RENDER_PARAM_SW_STRIDE, &stride},
                                  {MPV_RENDER_PARAM_SW_POINTER, back.bits()},
                                  {MPV_RENDER_PARAM_INVALID, nullptr}};
        if (mpv_render_context_render(context, params) < 0) {
            if (!failed)
                m_core->post(&MpvPlayer::rendererFailed);
            failed = true;
            drawn = size;
            continue;
        }
        // The fourth byte is mpv's leftovers; Qt takes it for opacity.
        for (int y = 0; y < size.height(); ++y) {
            auto *line = reinterpret_cast<quint32 *>(back.scanLine(y));
            for (int x = 0; x < size.width(); ++x)
                line[x] |= 0xff000000u;
        }
        if ((frame.flags & MPV_RENDER_FRAME_INFO_PRESENT) && !(frame.flags & MPV_RENDER_FRAME_INFO_REDRAW))
            m_core->drewPicture = true;
        drawn = size;
        {
            QMutexLocker lock(&m_mutex);
            std::swap(m_front, back);
            ++m_number;
            m_wanted = false;
        }
        m_core->post(&MpvPlayer::update);
    }
    mpv_render_context_free(context);
}

namespace {
// The picture shown, and which one it is.
class PlainNode : public QSGSimpleTextureNode {
public:
    quint64 number = 0;
};
} // namespace

#else

namespace {
class MpvRenderer : public QQuickFramebufferObject::Renderer {
public:
    explicit MpvRenderer(std::shared_ptr<MpvCore>) {}
    QOpenGLFramebufferObject *createFramebufferObject(const QSize &size) override { return new QOpenGLFramebufferObject(size); }
    void render() override {}
};
} // namespace

#endif

bool MpvPlayer::supported() {
#ifdef SCANCORE_HAVE_MPV
    return g_sceneSupported;
#else
    return false;
#endif
}

void MpvPlayer::setSceneSupported(bool supported) { g_sceneSupported = supported; }
void MpvPlayer::setSceneOpenGL(bool openGL) { g_sceneOpenGL = openGL; }

QString MpvPlayer::prepareAndroid() {
#if defined(SCANCORE_HAVE_MPV) && defined(Q_OS_ANDROID)
    return androidSetup();
#else
    return {};
#endif
}

// No URL or identity is persisted. A process killed while opening a video
// gets a conservative decoder for its next session, without changing settings.
static QString tvStartupFile() {
    const auto path = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    return path.isEmpty() ? QString() : QDir(path).filePath(QStringLiteral("tv-video-starting"));
}

const char *MpvPlayer::hwdecOf(Decoding decoding) {
    switch (decoding) {
    case Decoding::Direct:
        return "mediacodec,mediacodec-copy";
    case Decoding::Copy:
        return "mediacodec-copy";
    default:
        return "no";
    }
}

MpvPlayer::Decoding MpvPlayer::firstDecoding(const QString &choice, bool tv, const QByteArray &interrupted) {
    const auto first = choice == QLatin1String("off")                                                 ? Decoding::Software
                       : choice == QLatin1String("direct") || (tv && choice != QLatin1String("copy")) ? Decoding::Direct
                                                                                                      : Decoding::Copy;
    if (!tv || interrupted.isEmpty())
        return first;
    return std::max(first, interrupted.startsWith(hwdecOf(Decoding::Direct)) ? Decoding::Copy : Decoding::Software);
}

void MpvPlayer::markTvStartup(bool pending) {
    if (!m_tv || pending == m_startupMarked)
        return;
    QFile marker(tvStartupFile());
    if (marker.fileName().isEmpty())
        return;
    if (pending) {
        QDir().mkpath(QFileInfo(marker).absolutePath());
        m_startupMarked = marker.open(QIODevice::WriteOnly);
        marker.write(hwdecOf(m_decoding));
    } else {
        marker.remove();
        m_startupMarked = false;
    }
}

MpvPlayer::MpvPlayer(QQuickItem *parent) : QQuickFramebufferObject(parent), m_core(std::make_shared<MpvCore>()) {
    m_core->item = this;
    for (const auto changed : {&MpvPlayer::bufferedChanged, &MpvPlayer::errorChanged, &MpvPlayer::endedChanged, &MpvPlayer::loadedChanged})
        connect(this, changed, this, [this] { leaveRoom(); });
#ifdef SCANCORE_HAVE_MPV
    if (!supported())
        return;
    // mpv reads numbers the C way and refuses to start otherwise.
    std::setlocale(LC_NUMERIC, "C");
#ifdef Q_OS_ANDROID
    const auto configDir = androidSetup().toUtf8();
#endif
    auto *mpv = mpv_create();
    if (!mpv) {
        m_error = QObject::tr("The video player could not start.");
        return;
    }
    const auto option = [mpv](const char *name, const char *value) { mpv_set_option_string(mpv, name, value); };
    option("vo", "libmpv");
#ifdef Q_OS_ANDROID
    m_tv = platform::isTv();
#else
    m_tv = qEnvironmentVariableIsSet("SCANCORE_TV");
#endif
    m_core->tv = m_tv;
    if (m_tv) {
        option("vd-lavc-threads", "2");
        option("vd-lavc-dr", "no");
        // The first pictures take longer there than the usual 0.2 seconds of
        // sound last: it dropped out just after every start and every jump.
        option("audio-buffer", "0.8");
    }
    // Hardware decoding where it is safe; SCANCORE_MPV_HWDEC overrides it
    // (e.g. "no" to compare). Android phones: MediaCodec with its frames
    // copied back. Handing them straight to OpenGL ("direct", playerHwdec)
    // could freeze the picture and the app after a new episode on some of
    // them (#30): drawing then waited on Android's buffer queue while the
    // interface waited on the drawing. A TV's processor is too slow to copy
    // 4K, so there it is the first choice, and what went wrong with it once
    // is not tried again: a TV that never came as far as ten seconds of
    // picture (tvStartupFile says how it decoded) goes one step down.
#ifdef Q_OS_ANDROID
    const auto choice = App::instance()->settings().value(QStringLiteral("playerHwdec")).toString();
    static const QByteArray interrupted = [] {
        QFile marker(tvStartupFile());
        return marker.open(QIODevice::ReadOnly) ? marker.readAll() + '.' : QByteArray();
    }();
    m_decoding = firstDecoding(choice, m_tv, interrupted);
    m_software = m_decoding == Decoding::Software;
    const char *hwdec = hwdecOf(m_decoding);
    m_core->firstLabel = m_software                       ? "mpv drawing the first picture (software)"
                         : m_decoding == Decoding::Direct ? "mpv drawing the first picture (MediaCodec direct)"
                                                          : "mpv drawing the first picture (MediaCodec copy)";
    option("hwdec-codecs", "h264,hevc,mpeg4,mpeg2video,vp8,vp9,av1");
#else
    const char *hwdec = "auto-safe";
#endif
    option("hwdec", m_software ? "no" : qEnvironmentVariableIsSet("SCANCORE_MPV_HWDEC") ? qgetenv("SCANCORE_MPV_HWDEC").constData() : hwdec);
    // Nothing of the user's own mpv setup, no scripts, no downloader. On
    // Android mpv's folder is SCANCORE's own, for fonts.conf.
#ifdef Q_OS_ANDROID
    option("config", "yes");
    option("config-dir", configDir.constData());
#else
    option("config", "no");
    // Without a folder of its own mpv keeps no compiled shaders, and
    // compiles them all again for each video.
    option("gpu-shader-cache-dir", (QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/mpv")).toUtf8().constData());
#endif
    option("load-scripts", "no");
    // Subtitles beside a file come with the video's own list (LocalVideos).
    option("sub-auto", "no");
    option("ytdl", "no");
    option("osc", "no");
    option("input-default-bindings", "no");
    option("input-vo-keyboard", "no");
    option("terminal", "no");
    option("keep-open", "yes");
    // Its end does not pause it: going back from there plays on.
    option("keep-open-pause", "no");
    option("audio-client-name", "SCANCORE");
    // A demuxer cache that holds HLS streams through slow patches; less on
    // phones.
    option("cache", "yes");
#ifdef Q_OS_ANDROID
    option("demuxer-max-bytes", m_tv ? "24MiB" : "64MiB");
    option("demuxer-max-back-bytes", m_tv ? "6MiB" : "16MiB");
#else
    option("demuxer-max-bytes", "150MiB");
    option("demuxer-max-back-bytes", "50MiB");
#endif
    option("network-timeout", "30");
    // Tests: more options as "name=value;name=value".
    for (const auto &pair : qEnvironmentVariable("SCANCORE_MPV_OPTIONS").split(QLatin1Char(';'), Qt::SkipEmptyParts)) {
        const auto at = pair.indexOf(QLatin1Char('='));
        if (at > 0)
            option(pair.left(at).toUtf8().constData(), pair.mid(at + 1).toUtf8().constData());
    }
    if (mpv_initialize(mpv) < 0) {
        mpv_terminate_destroy(mpv);
        m_error = QObject::tr("The video player could not start.");
        return;
    }
    m_core->mpv = mpv;
    // Asked once now, before any video: later calls are all async.
    if (char *name = mpv_get_property_string(mpv, "option-info/sub-outline-size/name"))
        mpv_free(name);
    else
        m_core->outlineNames = false;
    if (char *name = mpv_get_property_string(mpv, "option-info/secondary-sub-delay/name"))
        mpv_free(name);
    else
        m_core->secondDelay = false;
    mpv_get_property(mpv, "sub-font-size", MPV_FORMAT_DOUBLE, &m_core->lineSize);
    if (qint64 margin = 0; mpv_get_property(mpv, "sub-margin-y", MPV_FORMAT_INT64, &margin) >= 0)
        m_core->lineMargin = double(margin);
    // Tests: a chattier log (SCANCORE_MPV_LOG=v).
    mpv_request_log_messages(mpv, qEnvironmentVariableIsSet("SCANCORE_MPV_LOG") ? qgetenv("SCANCORE_MPV_LOG").constData() : "warn");
    mpv_observe_property(mpv, TimePos, "time-pos", MPV_FORMAT_DOUBLE);
    mpv_observe_property(mpv, Duration, "duration", MPV_FORMAT_DOUBLE);
    mpv_observe_property(mpv, Pause, "pause", MPV_FORMAT_FLAG);
    mpv_observe_property(mpv, PausedForCache, "paused-for-cache", MPV_FORMAT_FLAG);
    mpv_observe_property(mpv, Seeking, "seeking", MPV_FORMAT_FLAG);
    mpv_observe_property(mpv, EofReached, "eof-reached", MPV_FORMAT_FLAG);
    mpv_observe_property(mpv, Volume, "volume", MPV_FORMAT_DOUBLE);
    mpv_observe_property(mpv, Mute, "mute", MPV_FORMAT_FLAG);
    mpv_observe_property(mpv, Speed, "speed", MPV_FORMAT_DOUBLE);
    mpv_observe_property(mpv, TrackList, "track-list", MPV_FORMAT_NODE);
    mpv_observe_property(mpv, CacheDuration, "demuxer-cache-duration", MPV_FORMAT_DOUBLE);
    mpv_observe_property(mpv, CacheSpeed, "cache-speed", MPV_FORMAT_DOUBLE);
    m_aheadTimer = new QTimer(this);
    m_aheadTimer->setInterval(700);
    connect(m_aheadTimer, &QTimer::timeout, this, [this] {
        readAhead();
        askInterpreter();
    });
    for (const auto signal : {&MpvPlayer::loadedChanged, &MpvPlayer::tracksChanged, &MpvPlayer::translateSubtitlesChanged})
        connect(this, signal, this, &MpvPlayer::interpret);
    for (const auto signal : {&MpvPlayer::lookChanged, &MpvPlayer::subtitlePositionChanged})
        connect(this, signal, this, &MpvPlayer::showLine);
    for (const auto signal : {&QQuickItem::widthChanged, &QQuickItem::heightChanged})
        connect(this, signal, this, &MpvPlayer::showLine);
    m_waitTimer = new QTimer(this);
    m_waitTimer->setInterval(1000);
    connect(m_waitTimer, &QTimer::timeout, this, &MpvPlayer::watchWait);
    mpv_observe_property(mpv, Hwdec, "hwdec-current", MPV_FORMAT_STRING);
    mpv_observe_property(mpv, ChapterList, "chapter-list", MPV_FORMAT_NODE);
    mpv_observe_property(mpv, Aspect, "video-params/aspect", MPV_FORMAT_DOUBLE);
    mpv_observe_property(mpv, Turn, "video-params/rotate", MPV_FORMAT_INT64);
    if (m_tv)
        mpv_observe_property(mpv, FrameRate, "container-fps", MPV_FORMAT_DOUBLE);
    mpv_set_wakeup_callback(
        mpv, [](void *core) { static_cast<MpvCore *>(core)->post(&MpvPlayer::drainEvents); }, m_core.get());
    if (!g_sceneOpenGL)
        m_core->plain = std::make_unique<PlainPictures>(m_core.get());
    for (const auto signal : {&MpvPlayer::pausedChanged, &MpvPlayer::loadedChanged, &MpvPlayer::endedChanged,
                              &MpvPlayer::mutedChanged, &MpvPlayer::volumeChanged})
        connect(this, signal, this, &MpvPlayer::tellFocus);
#if defined(Q_OS_ANDROID) || defined(Q_OS_IOS)
    constexpr bool leaves = true;
#else
    // Tests: as on a phone.
    const bool leaves = qEnvironmentVariableIsSet("SCANCORE_LEAVES");
#endif
    if (leaves) {
        connect(qGuiApp, &QGuiApplication::applicationStateChanged, this, &MpvPlayer::followScreen);
        followScreen();
    }
#endif
}

// A video goes quiet when SCANCORE leaves the screen, and waits for Play
// (sound went on over a TV's home screen, with the TV's own check then
// taking the missing picture for a broken video). What had not begun yet
// begins once SCANCORE is back, and so does one that was only covered for a
// moment. An episode's small window is SCANCORE's own.
void MpvPlayer::followScreen() {
    const auto state = QGuiApplication::applicationState();
    const bool gone = state == Qt::ApplicationSuspended || state == Qt::ApplicationHidden;
#ifdef Q_OS_ANDROID
    // (Its windows are hidden from the pause on: see main.cpp.)
    const bool away = gone || (state == Qt::ApplicationInactive && !App::instance()->pipReady());
#else
    const bool away = gone;
#endif
    if (away && !m_away) {
        // Ended from here on, it was not the decoder.
        markTvStartup(false);
        m_playsWhenBack = !m_pauseAsked;
        if (!m_pauseAsked)
            setPaused(true);
        m_away = true;
    }
    if (gone && m_loaded)
        m_playsWhenBack = false;
    if (!away && std::exchange(m_away, false) && std::exchange(m_playsWhenBack, false))
        setPaused(false);
}

void MpvPlayer::tellFocus() {
    SoundFocus::instance()->set(this, SoundFocus::Video, m_loaded && !m_paused && !m_ended && !m_muted && m_volume > 0,
                                [this] { setPaused(true); }, [this] { setPaused(false); });
}

MpvPlayer::~MpvPlayer() {
    leaveRoom(true);
    markTvStartup(false);
    SoundFocus::instance()->gone(this);
#ifdef Q_OS_ANDROID
    if (m_matchedScreen)
        platform::matchVideo(0);
#endif
    if (m_holdsHost)
        ext::holdHost(false);
    {
        QMutexLocker lock(&m_core->mutex);
        m_core->item = nullptr;
    }
#ifdef SCANCORE_HAVE_MPV
    // Quiet at once; the renderer may hold mpv a moment longer.
    if (m_core->mpv)
        command(m_core->mpv, {QStringLiteral("stop")});
#endif
    // Closing mpv waits for its threads: not on the interface's thread.
    runInBackground([core = std::move(m_core)]() mutable { core.reset(); });
}

QQuickFramebufferObject::Renderer *MpvPlayer::createRenderer() const { return new MpvRenderer(m_core); }

QSGNode *MpvPlayer::updatePaintNode(QSGNode *old, UpdatePaintNodeData *data) {
#ifdef SCANCORE_HAVE_MPV
    if (m_core->plain) {
        quint64 number = 0;
        const auto picture = m_core->plain->picture(size() * window()->effectiveDevicePixelRatio(), &number);
        auto *node = static_cast<PlainNode *>(old);
        if (picture.isNull()) {
            delete node;
            return nullptr;
        }
        if (!node) {
            node = new PlainNode;
            node->setOwnsTexture(true);
            node->setFiltering(QSGTexture::Linear);
        }
        if (node->number != number) {
            node->setTexture(window()->createTextureFromImage(picture, QQuickWindow::TextureIsOpaque));
            node->number = number;
        }
        node->setRect(boundingRect());
        return node;
    }
#endif
    return QQuickFramebufferObject::updatePaintNode(old, data);
}

void MpvPlayer::setSource(const QString &source) {
    if (source == m_source)
        return;
    m_source = source;
    markTvStartup(!source.isEmpty());
    m_reopen = false;
    m_openingAgain.clear();
    m_cutAt = -1;
#ifdef SCANCORE_HAVE_MPV
    m_loadRequest += RepliesPerLoad;
    m_requestedEntry = 0;
    m_fileReady = false;
    m_pendingAudioAdds = 0;
#endif
    emit sourceChanged();
    // Headers and options usually change with it: load once they all have.
    if (!m_loadQueued) {
        m_loadQueued = true;
        QMetaObject::invokeMethod(this, &MpvPlayer::load, Qt::QueuedConnection);
    }
}

void MpvPlayer::setHeaders(const QVariantMap &headers) {
    if (headers == m_headers)
        return;
    m_headers = headers;
    emit headersChanged();
}

void MpvPlayer::setOptions(const QVariantMap &options) {
    if (options == m_options)
        return;
    m_options = options;
    emit optionsChanged();
}

void MpvPlayer::setSubtitles(const QVariantList &subtitles) {
    if (subtitles == m_subtitles)
        return;
    m_subtitles = subtitles;
    emit subtitlesChanged();
    // More for the video that plays. (A moment later, as another video's own
    // come just before its address.)
    if (m_loaded)
        QMetaObject::invokeMethod(this, &MpvPlayer::addLateSubtitles, Qt::QueuedConnection);
}

void MpvPlayer::setAudio(const QVariantList &audio) {
    if (audio == m_audio)
        return;
    m_audio = audio;
    emit audioChanged();
}

void MpvPlayer::setStartAt(double seconds) {
    if (seconds == m_startAt)
        return;
    m_startAt = seconds;
    emit startAtChanged();
}

void MpvPlayer::setError(const QString &error, const QString &fault) {
    if (error == m_error)
        return;
    m_error = error;
    m_fault = fault;
    emit errorChanged();
    if (!error.isEmpty() && m_buffering) {
        m_buffering = false;
        emit bufferingChanged();
    }
}

void MpvPlayer::rendererFailed() {
    if (!m_source.isEmpty())
        setError(QObject::tr("This device could not show the picture."), QStringLiteral("device"));
}

void MpvPlayer::rendererReady() {
    m_rendererReady = true;
    applySharpen(true);
#ifdef SCANCORE_HAVE_MPV
    const bool lost = m_core->pictureLost.exchange(false);
#endif
    if (m_loadWaiting || m_reopen) {
        load();
        return;
    }
#ifdef SCANCORE_HAVE_MPV
    // mpv switched the picture off as its place went: on again.
    if (lost && m_videoTrack > 0) {
        m_withoutPicture = 0;
        m_pictureBack.start();
        setString(m_core->mpv, "vid", QString::number(m_videoTrack));
    }
#endif
}

// The scene is made anew when the device was short of memory while SCANCORE
// was away.
void MpvPlayer::rendererGone() {
    m_rendererReady = false;
    m_lostAt = m_position;
}

// A file in a folder chosen on Android has an address only its provider
// knows; mpv reads it through a descriptor, which it closes when done.
static bool isDocument(const QString &address) {
#ifdef Q_OS_ANDROID
    return address.startsWith(QLatin1String("content://"));
#else
    Q_UNUSED(address)
    return false;
#endif
}

// Downloads keep to a few connections while a video from the internet has
// less than half a minute ahead, and go on in full once it has a minute.
void MpvPlayer::leaveRoom(bool gone) {
    static int waiting = 0;
    const bool online = !gone && !m_source.isEmpty() && m_error.isEmpty() && !m_ended && !QUrl(m_source).isLocalFile() && !isDocument(m_source);
    double enough = m_needsRoom ? 60 : 30;
    if (m_duration > 0)
        enough = std::min(enough, m_duration - m_position - 5);
    const bool needs = online && m_buffered < enough;
    if (needs == m_needsRoom)
        return;
    m_needsRoom = needs;
    waiting += needs ? 1 : -1;
    swarm::setGentle(waiting > 0);
}
static QString opened(const QString &address) {
#ifdef Q_OS_ANDROID
    if (isDocument(address)) {
        const int fd = QJniObject::callStaticMethod<jint>("com/mediumdev/scancore/Folders", "open", "(Landroid/content/Context;Ljava/lang/String;)I",
                                                          QNativeInterface::QAndroidApplication::context().object(),
                                                          QJniObject::fromString(address).object<jstring>());
        return fd < 0 ? QString() : QStringLiteral("fdclose://%1").arg(fd);
    }
#endif
    return address;
}

// A subtitle file on this device in an old encoding, as a copy in UTF-8: mpv
// reads no other here. Any other address as it is.
QString contentLanguage(); // (core/Text.h)
static QString inUtf8(const QString &address, const QString &language) {
    const QUrl url(address);
    const auto path = isDocument(address) ? address : url.isLocalFile() ? url.toLocalFile() : QFileInfo(address).isAbsolute() ? address : QString();
    QFile file(path);
    if (path.isEmpty() || !file.open(QIODevice::ReadOnly) || file.size() > 8 * 1024 * 1024)
        return address;
    const auto bytes = file.readAll();
    // (One with zeros is pictures, or in UTF-16, which mpv knows.)
    if (bytes.isEmpty() || bytes.left(4096).contains('\0') || QStringConverter::encodingForData(bytes) || isUtf8(bytes))
        return address;
    const auto folder = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/subtitles/");
    const auto suffix = QFileInfo(isDocument(address) ? local::nameOf(address) : path).suffix().toLower();
    QSaveFile copy(folder + QString::fromLatin1(QCryptographicHash::hash(bytes, QCryptographicHash::Md5).toHex()) + QLatin1Char('.') + (suffix.isEmpty() ? QStringLiteral("srt") : suffix));
    if (!QDir().mkpath(folder) || !copy.open(QIODevice::WriteOnly) || copy.write(readableText(bytes, language).toUtf8()) <= 0 || !copy.commit())
        return address;
    return copy.fileName();
}

void MpvPlayer::load() {
    m_loadQueued = false;
    // mpv opens its video output with the file, which needs the render
    // context: until the scene has drawn this item once, the file waits.
    m_loadWaiting = !m_rendererReady && !m_source.isEmpty();
    if (m_loadWaiting) {
        update();
        return;
    }
    // The same video once more, from where its picture went.
    const bool again = std::exchange(m_reopen, false);
    m_position = again ? m_lostAt : 0;
    m_reportedPosition = -1;
    m_withoutPicture = m_withPicture = 0;
    m_lastSample = -1;
    m_videoTrack = 0;
    m_duration = 0;
    m_buffered = 0;
    m_loaded = false;
    m_ended = false;
    m_cachePause = false;
    m_seeking = false;
    m_openedAt = QDateTime::currentMSecsSinceEpoch();
    m_failedWith = 0;
    m_hadVideo = false;
    m_videoName.clear();
    m_aheadThen = -1;
    m_nothingFor = 0;
    m_tracks.clear();
    m_variantPending = true;
    m_subtitlePending = true;
    m_secondPending = true;
    m_lateSubtitles.clear();
    m_subtitleByHand = false;
    if (!again)
        m_variantByHand = false;
    m_stalledAt.invalidate();
    if (!m_facts.isEmpty()) {
        m_facts.clear();
        emit factsChanged();
    }
    emit positionChanged();
    emit durationChanged();
    emit bufferedChanged();
    emit loadedChanged();
    emit endedChanged();
    emit tracksChanged();
    setError({});
#ifdef SCANCORE_HAVE_MPV
    const QUrl url(m_source);
    // A server on this device is one an extension runs in the host.
    const bool fromHost =
        !url.isLocalFile() && (QHostAddress(url.host()).isLoopback() || url.host() == QLatin1String("localhost"));
    if (fromHost != m_holdsHost) {
        m_holdsHost = fromHost;
        ext::holdHost(fromHost);
    }
    auto *mpv = m_core->mpv;
    if (!mpv)
        return;
    if (m_source.isEmpty()) {
        command(mpv, {QStringLiteral("stop")});
        return;
    }
    if (url.scheme() != QLatin1String("https") && url.scheme() != QLatin1String("http") && !url.isLocalFile() && !isDocument(m_source)) {
        setError(QObject::tr("This video's address cannot be played."));
        return;
    }
    // The headers its site wants, User-Agent and Referer in mpv's own
    // options.
    QString agent = QString::fromUtf8(Http::userAgent());
    QString referer;
    QStringList fields;
    for (auto it = m_headers.begin(); it != m_headers.end(); ++it) {
        const auto name = it.key().toLower();
        if (name == QLatin1String("user-agent"))
            agent = it.value().toString();
        else if (name == QLatin1String("referer"))
            referer = it.value().toString();
        else
            fields.append(it.key() + QStringLiteral(": ") + it.value().toString());
    }
    setString(mpv, "user-agent", agent);
    setString(mpv, "referrer", referer);
    setStrings(mpv, "http-header-fields", fields);
    // mpv keeps options from one file to the next: the last video's go back
    // to their defaults first (a downloaded episode's HLS demuxer must not
    // reach the next stream). An empty demuxer is mpv's own choice; there is
    // no demuxer named "auto", and asking for it fails every file.
    static const QList<QPair<const char *, const char *>> defaults{
        {"demuxer", ""}, {"demuxer-lavf-format", ""}, {"demuxer-lavf-o", ""}, {"stream-lavf-o", ""}, {"aid", "auto"}, {"sid", "auto"},
        {"vid", "auto"}, {"secondary-sid", "no"}, {"sub-delay", "0"}, {"audio-delay", "0"}, {"sub-speed", "1"}};
    for (const auto &[name, value] : defaults)
        if (!m_options.contains(QLatin1String(name)))
            setString(mpv, name, QString::fromLatin1(value));
    m_subtitleDelay = m_options.value(QStringLiteral("sub-delay")).toDouble();
    m_subtitleSpeed = 1;
    // Subtitles turned off stay off, the file's own tracks too.
    if (m_subtitleChoice == QLatin1String("off") && m_ownSubtitle.isEmpty() && !m_options.contains(QLatin1String("sid")))
        setString(mpv, "sid", QStringLiteral("no"));
    for (auto it = m_options.begin(); it != m_options.end(); ++it) {
        if (allowedOptions().contains(it.key()))
            setString(mpv, it.key().toUtf8().constData(), it.value().toString());
        else
            qInfo("mpv: the source's option %s is not used", qPrintable(it.key()));
    }
    const double from = again ? m_lostAt : m_startAt;
    setString(mpv, "start", from > 0 ? QString::number(from) : QStringLiteral("none"));
    // Audio in the language asked for (a dub, or the original), when the
    // stream has several; the source's own aid still wins.
    const auto sourceAudio = m_options.value(QStringLiteral("aid"), QStringLiteral("auto")).toString();
    m_allowAudioFallback = !m_audioOff && sourceAudio == QLatin1String("auto");
    if (m_audioOff)
        setString(mpv, "aid", QStringLiteral("no"));
    setString(mpv, "alang", m_manualAudioLanguage.isEmpty() ? m_audioLanguages : m_manualAudioLanguage);
    // The last video may have been left paused; the next one plays, once
    // SCANCORE is on the screen.
    if (!again) {
        m_pauseAsked = m_away;
        m_playsWhenBack = m_away;
    }
    setString(mpv, "pause", m_pauseAsked ? QStringLiteral("yes") : QStringLiteral("no"));
    m_buffering = true;
    emit bufferingChanged();
    tellWaiting();
    // Streams go through SCANCORE's relay, which undoes what anime CDNs
    // dress HLS streams in (core/StreamRelay.h); SCANCORE_STREAM_RELAY=0
    // plays them direct (e.g. to compare).
    QStringList addresses{m_source};
    for (const auto &track : std::as_const(m_audio))
        addresses.append(track.toMap().value("url").toString());
    if (qgetenv("SCANCORE_STREAM_RELAY") != "0") {
        Headers headers;
        for (auto it = m_headers.begin(); it != m_headers.end(); ++it)
            headers.append({it.key().toUtf8(), it.value().toString().toUtf8()});
        addresses = video::StreamRelay::playbackUrls(addresses, headers);
    }
    const auto target = opened(addresses.takeFirst());
    if (target.isEmpty()) {
        setError(QObject::tr("The video could not be opened."));
        return;
    }
    m_audioTargets = addresses;
    if (command(mpv, {QStringLiteral("loadfile"), target, QStringLiteral("replace")}, m_loadRequest) < 0)
        setError(QObject::tr("The video could not be opened."));
#endif
}

static bool ofAddon(const QVariant &subtitle) { return subtitle.toMap().value(QStringLiteral("addon")).toBool(); }

void MpvPlayer::fileLoaded() {
#ifdef SCANCORE_HAVE_MPV
    if (!m_fileReady || !m_requestedEntry || m_startedEntry != m_requestedEntry || m_loaded)
        return;

    auto *mpv = m_core->mpv;
    const int shown = !m_ownSubtitle.isEmpty() ? -1 : m_options.contains(QLatin1String("sid")) ? 0 : subtitleIndex();
    for (int i = 0; i < m_subtitles.size(); ++i) {
        const auto t = m_subtitles[i].toMap();
        // (Those of add-ons once it is known what the video itself has.)
        if (ofAddon(t))
            continue;
        const auto lang = t.value("lang").toString();
        command(mpv, {QStringLiteral("sub-add"), opened(inUtf8(t.value("url").toString(), lang)), i == shown ? QStringLiteral("select") : QStringLiteral("auto"),
                      lang, lang});
    }
    addOwnSubtitle();
    for (qsizetype i = 0; i < std::min(m_audio.size(), m_audioTargets.size()); ++i) {
        const auto t = m_audio[i].toMap();
        const auto lang = t.value("lang").toString();
        if (command(mpv, {QStringLiteral("audio-add"), m_audioTargets[i], QStringLiteral("auto"), lang, lang},
                    m_loadRequest + AudioAdded) >= 0)
            ++m_pendingAudioAdds;
    }
    m_core->drewPicture = false;
    m_loaded = true;
    m_calm.start();
    m_openingAgain.clear();
    emit loadedChanged();
#endif
}

void MpvPlayer::selectExternalAudio(const QVariantList &tracks) {
#ifdef SCANCORE_HAVE_MPV
    if (!m_allowAudioFallback || !m_requestedEntry || m_startedEntry != m_requestedEntry)
        return;
    m_allowAudioFallback = false;
    QVariantList candidates;
    for (const auto &item : tracks) {
        const auto track = item.toMap();
        if (track.value("type") != QLatin1String("audio"))
            continue;
        // Leave the file's existing selection in place.
        if (track.value("selected").toBool())
            return;
        if (track.value("external").toBool() && track.value("id").toInt() > 0 && !track.value("codec").toString().isEmpty())
            candidates.append(track);
    }
    if (candidates.isEmpty())
        return;
    const auto preferredLanguages = m_manualAudioLanguage.isEmpty() ? m_audioLanguages : m_manualAudioLanguage;
    const auto preferences = preferredLanguages.toLower().split(QLatin1Char(','), Qt::SkipEmptyParts);
    const auto rank = [&](const QVariant &item) {
        const auto track = item.toMap();
        const auto lang = track.value("lang").toString().toLower();
        const auto match = preferences.indexOf(lang);
        const auto filename = track.value("external-filename").toString();
        qsizetype sourceOrder = m_audio.size();
        for (qsizetype i = 0; i < m_audio.size(); ++i) {
            if (m_audioTargets.value(i) == filename) {
                sourceOrder = i;
                break;
            }
        }
        return std::tuple{match < 0 ? preferences.size() : match, sourceOrder, track.value("id").toInt()};
    };
    const auto best = std::min_element(candidates.cbegin(), candidates.cend(),
                                       [&](const QVariant &a, const QVariant &b) { return rank(a) < rank(b); });
    setString(m_core->mpv, "aid", best->toMap().value("id").toString());
#else
    Q_UNUSED(tracks)
#endif
}

// The audio clock can run normally with no decoded video. Do not report
// that time as watched. Ignore pauses, buffering, seeks and old load events.
bool MpvPlayer::checkTvPicture(double time) {
#ifdef SCANCORE_HAVE_MPV
    if (!m_loaded || m_startedEntry != m_requestedEntry || !m_error.isEmpty() || m_loadQueued)
        return false;
    const double delta = time - m_lastSample;
    const bool advancing = m_lastSample >= 0 && delta > 0 && delta < 2 && !m_paused && !m_seeking && !m_cachePause;
    m_lastSample = time;
    if (m_core->drewPicture.exchange(false)) {
        m_withoutPicture = 0;
        if (advancing)
            m_withPicture += delta;
        if (m_withPicture >= 10)
            markTvStartup(false);
        return true;
    }
    if (advancing)
        m_withoutPicture += delta;
    if (m_withoutPicture < 6)
        return m_withPicture > 0 && m_withoutPicture < 1;
    if (m_software) {
        command(m_core->mpv, {QStringLiteral("stop")});
        setError(QObject::tr("No picture received. Try a different stream."), QStringLiteral("device"));
        return false;
    }
    stepDown();
#else
    Q_UNUSED(time)
#endif
    return false;
}

void MpvPlayer::checkFirstPicture(double time) {
#if defined(SCANCORE_HAVE_MPV) && defined(Q_OS_ANDROID)
    if (!m_loaded || m_startedEntry != m_requestedEntry || !m_error.isEmpty() || m_loadQueued || m_withPicture > 0)
        return;
    const double delta = time - m_lastSample;
    const bool advancing = m_lastSample >= 0 && delta > 0 && delta < 2 && !m_paused && !m_seeking && !m_cachePause;
    m_lastSample = time;
    if (m_core->drewPicture.exchange(false)) {
        m_withPicture = 1;
        return;
    }
    // (Only while there is somewhere to draw it.)
    const bool seen = !m_away && m_rendererReady && isVisible() && width() > 0 && height() > 0 && window() && window()->isExposed() &&
                      QGuiApplication::applicationState() == Qt::ApplicationActive;
    if (!seen || !m_hadVideo)
        m_withoutPicture = 0;
    else if (advancing)
        m_withoutPicture += delta;
    if (m_withoutPicture < 6 || m_software)
        return;
    stepDown();
#else
    Q_UNUSED(time)
#endif
}

void MpvPlayer::tellFailure(int failed) {
    const auto [error, fault] = reasonOf(failed, refusals::since(m_openedAt), videoName(), !m_source.startsWith(QLatin1String("http")));
#ifdef Q_OS_ANDROID
    // Its decoder, not the video: the next one down, first.
    if (fault == QLatin1String("device") && !m_software && !m_loadQueued)
        return stepDown();
#endif
    setError(error, fault);
}

void MpvPlayer::stepDown() {
#ifdef SCANCORE_HAVE_MPV
    m_decoding = m_decoding == Decoding::Direct ? Decoding::Copy : Decoding::Software;
    m_software = m_decoding == Decoding::Software;
    qInfo("mpv: no picture, decoding with %s now", hwdecOf(m_decoding));
    setString(m_core->mpv, "hwdec", QString::fromLatin1(hwdecOf(m_decoding)));
    applySharpen();
    openAgain(QStringLiteral("decoder"));
#endif
}

void MpvPlayer::openAgain(const QString &why) {
#ifdef SCANCORE_HAVE_MPV
    m_lostAt = m_position > 0 ? m_position : m_startAt;
    m_reopen = true;
    m_openingAgain = why;
    m_loadQueued = true;
    m_loadRequest += RepliesPerLoad;
    m_requestedEntry = 0;
    m_fileReady = false;
    m_pendingAudioAdds = 0;
    // (Unless the picture's place came back first, and loaded it.)
    QMetaObject::invokeMethod(this, [this] { if (m_loadQueued) load(); }, Qt::QueuedConnection);
#else
    Q_UNUSED(why)
#endif
}

// A server that goes away in the middle of a file looks like the file's end.
bool MpvPlayer::cutShort() const {
    return m_source.startsWith(QLatin1String("http")) && m_loaded && m_duration > 60 && m_position > 0 &&
           m_duration - m_position > std::max(30.0, m_duration * 0.05);
}

void MpvPlayer::watchWait() {
#ifdef SCANCORE_HAVE_MPV
    // Something came since the last look?
    const bool grew = m_aheadThen >= 0 && m_buffered > m_aheadThen + 0.02;
    m_nothingFor = grew || m_aheadThen < 0 ? 0 : m_nothingFor + 1;
    m_aheadThen = m_buffered;
    const double arriving = m_nothingFor < 4 ? m_speedNow : 0;
    if (arriving != m_arriving) {
        m_arriving = arriving;
        emit arrivingChanged();
    }
    // (Nothing at all coming in is no matter of the picture's height.)
    if (m_loaded && m_cachePause && ++m_stalledFor == 10 && arriving > 0)
        goLower();
    // In the middle of a video nothing has come for a while: its server is
    // asked anew, once at this place. (Without a network it can only wait.)
    if (m_nothingFor < lostAfter || !m_loaded || m_paused || m_loadQueued || ext::health::offline() || !m_source.startsWith(QLatin1String("http")))
        return;
    m_nothingFor = 0;
    if (m_cutAt >= 0 && std::abs(m_position - m_cutAt) < 5) {
        command(m_core->mpv, {QStringLiteral("stop")});
        setError(QObject::tr("The video's server stopped sending."), QStringLiteral("source"));
        return;
    }
    m_cutAt = m_position;
    qInfo("mpv: nothing came for a while, opening the stream again");
    openAgain(QStringLiteral("again"));
#endif
}

void MpvPlayer::tellWaiting() {
    const auto waiting = !m_buffering               ? QString()
                         : !m_openingAgain.isEmpty() ? m_openingAgain
                         : !m_loaded                 ? QStringLiteral("connecting")
                         : m_seeking && !m_cachePause ? QStringLiteral("seeking")
                                                      : QStringLiteral("network");
    if (m_waitTimer && m_buffering != m_waitTimer->isActive()) {
        m_aheadThen = -1;
        m_nothingFor = 0;
        m_stalledFor = 0;
        if (m_buffering)
            m_waitTimer->start();
        else
            m_waitTimer->stop();
    }
    if (waiting == m_waiting)
        return;
    m_waiting = waiting;
    emit waitingChanged();
}

// mpv drops a video track it cannot decode, and plays the sound alone.
void MpvPlayer::videoTrackLost() {
#ifdef SCANCORE_HAVE_MPV
    // (Or as the scene was thrown away: that one comes back by itself.)
    if (m_core->pictureLost || !m_rendererReady || (m_pictureBack.isValid() && m_pictureBack.elapsed() < 4000))
        return;
    const auto entry = m_requestedEntry;
    QTimer::singleShot(700, this, [this, entry] {
        if (entry != m_requestedEntry || m_hadVideo || m_loadQueued || m_ended || !m_error.isEmpty() || m_core->pictureLost || !m_rendererReady)
            return;
#ifdef Q_OS_ANDROID
        if (!m_software)
            return stepDown();
#endif
        command(m_core->mpv, {QStringLiteral("stop")});
        const auto [error, fault] = reasonOf(MPV_ERROR_NOTHING_TO_PLAY, 0, videoName(), false);
        setError(error, fault);
    });
#endif
}

QString MpvPlayer::videoName() const { return m_videoName; }

std::pair<QString, QString> MpvPlayer::reasonOf(int error, int status, const QString &video, bool local) {
    const auto source = QStringLiteral("source"), device = QStringLiteral("device");
#ifdef SCANCORE_HAVE_MPV
    switch (error) {
    case MPV_ERROR_VO_INIT_FAILED: return {QObject::tr("This device could not show the picture."), device};
    case MPV_ERROR_AO_INIT_FAILED: return {QObject::tr("This device could not play the sound."), device};
    case MPV_ERROR_NOTHING_TO_PLAY:
        if (!video.isEmpty())
            return {QObject::tr("This device cannot decode this video (%1).").arg(video), device};
        break;
    default: break;
    }
    if (local)
        return {QObject::tr("The video could not be opened."), QString()};
    // 502 is also what the relay says for a server that gave no answer.
    if (status == 401 || status == 403)
        return {QObject::tr("The video's server refused it (%1).").arg(status), source};
    if (status == 404 || status == 410)
        return {QObject::tr("The video is gone from its server (%1).").arg(status), source};
    if (status == 429)
        return {QObject::tr("The video's server had too many requests (%1).").arg(status), source};
    if (status >= 400 && status != 502)
        return {QObject::tr("The video's server has a problem (%1).").arg(status), source};
    if (error == MPV_ERROR_UNKNOWN_FORMAT && status == 0)
        return {QObject::tr("What the video's server sent is not a video."), source};
    if (error == MPV_ERROR_LOADING_FAILED || status == 502)
        return {QObject::tr("The video's server does not answer."), source};
    return {QObject::tr("The video could not be played (%1).").arg(QString::fromUtf8(mpv_error_string(error))), QString()};
#else
    Q_UNUSED(error) Q_UNUSED(status) Q_UNUSED(video) Q_UNUSED(local)
    return {};
#endif
}

void MpvPlayer::drainEvents() {
#ifdef SCANCORE_HAVE_MPV
    auto *mpv = m_core->mpv;
    if (!mpv)
        return;
    while (true) {
        auto *event = mpv_wait_event(mpv, 0);
        if (event->event_id == MPV_EVENT_NONE)
            break;
        switch (event->event_id) {
        case MPV_EVENT_PROPERTY_CHANGE: {
            const auto *p = static_cast<mpv_event_property *>(event->data);
            const bool has = p->format != MPV_FORMAT_NONE && p->data;
            const auto number = [&] { return has && p->format == MPV_FORMAT_DOUBLE ? *static_cast<double *>(p->data) : 0.0; };
            const auto flag = [&] { return has && p->format == MPV_FORMAT_FLAG && *static_cast<int *>(p->data) != 0; };
            switch (event->reply_userdata) {
            case TimePos:
                if (!has || (m_tv && !checkTvPicture(number())))
                    break;
                if (!m_tv)
                    checkFirstPicture(number());
                m_position = number();
                // QML hears about it a few times a second, and at once after a seek.
                if (std::abs(m_position - m_reportedPosition) >= 0.25) {
                    m_reportedPosition = m_position;
                    emit positionChanged();
                }
                if (m_interpreting)
                    showLine();
                break;
            case Duration:
                if (!has && m_core->pictureLost)
                    break;
                m_duration = number();
                emit durationChanged();
                break;
            case Pause:
                if (m_heldForScreen && flag())
                    break;
                m_paused = flag();
                emit pausedChanged();
                break;
            case PausedForCache:
                if (!std::exchange(m_cachePause, flag()) && m_cachePause)
                    stalled();
                break;
            case Seeking:
                // (What is on from there is known a moment later.)
                if (std::exchange(m_seeking, flag()) && !m_seeking && m_interpreting)
                    QTimer::singleShot(200, this, &MpvPlayer::readAhead);
                m_calm.start();
                break;
            case EofReached:
                // (Nothing left to play as the picture went is not its end.)
                if (flag() && !m_ended && !m_core->pictureLost && (!m_tv || (m_loaded && m_withPicture > 0 && !m_loadQueued))) {
                    // Cut short: from there once more. Again at the same
                    // place it is as long as that, or its server is gone.
                    if (cutShort() && !m_loadQueued) {
                        const bool again = m_cutAt >= 0 && std::abs(m_position - m_cutAt) < 5;
                        if (!again) {
                            m_cutAt = m_position;
                            qInfo("mpv: the stream ended before the video did, opening it again");
                            openAgain(QStringLiteral("again"));
                            break;
                        }
                        if (const int status = refusals::since(m_openedAt)) {
                            const auto [error, fault] = reasonOf(MPV_ERROR_LOADING_FAILED, status, {}, false);
                            setError(error, fault);
                            break;
                        }
                    }
                    m_ended = true;
                    emit endedChanged();
                    emit finished();
                } else if (m_ended && !flag()) {
                    // Gone back from its end.
                    m_ended = false;
                    emit endedChanged();
                }
                break;
            case Volume:
                m_volume = number();
                emit volumeChanged();
                break;
            case Mute:
                m_muted = flag();
                emit mutedChanged();
                break;
            case Speed:
                m_speed = number();
                emit speedChanged();
                break;
            case TrackList: {
                QVariantList tracks;
                if (has && p->format == MPV_FORMAT_NODE)
                    for (const auto &t : toVariant(*static_cast<mpv_node *>(p->data)).toList()) {
                        const auto m = t.toMap();
                        tracks.append(QVariantMap{{"id", m.value("id")},
                                                  {"type", m.value("type")},
                                                  {"title", m.value("title")},
                                                  {"lang", m.value("lang")},
                                                  {"selected", m.value("selected").toBool() && m.value("main-selection").toInt() != 1},
                                                  {"second", m.value("selected").toBool() && m.value("main-selection").toInt() == 1},
                                                  {"external", m.value("external")},
                                                  {"file", m.value("external-filename")},
                                                  {"height", m.value("demux-h")},
                                                  {"codec", m.value("codec")},
                                                  {"bitrate", m.value("hls-bitrate", m.value("demux-bitrate"))}});
                    }
                m_tracks = tracks;
                bool shown = false;
                for (const auto &item : std::as_const(m_tracks))
                    if (const auto track = item.toMap(); track.value("type") == QLatin1String("video") && track.value("selected").toBool()) {
                        m_videoTrack = track.value("id").toLongLong();
                        shown = true;
                        const int height = track.value("height").toInt();
                        m_videoName = track.value("codec").toString().toUpper() + (height > 0 ? QStringLiteral(" %1p").arg(height) : QString());
                    }
                if (std::exchange(m_hadVideo, shown) && !shown && m_loaded && !m_loadQueued)
                    videoTrackLost();
                emit tracksChanged();
                pickVariant();
                pickSubtitle();
                addLateSubtitles();
                pickSecondSubtitle();
                break;
            }
            case ChapterList: {
                QVariantList chapters;
                if (has && p->format == MPV_FORMAT_NODE)
                    for (const auto &c : toVariant(*static_cast<mpv_node *>(p->data)).toList()) {
                        const auto m = c.toMap();
                        const auto title = m.value("title").toString().trimmed();
                        chapters.append(QVariantMap{{"title", title.isEmpty() ? tr("Chapter %1").arg(chapters.size() + 1) : title},
                                                    {"start", m.value("time").toDouble()}});
                    }
                if (chapters != m_chapters) {
                    m_chapters = chapters;
                    emit chaptersChanged();
                }
                break;
            }
            case Aspect:
                // (Gone between two videos: the last one's until the next.)
                if (has && number() > 0)
                    setShape(number(), m_onSide);
                break;
            // Turned by the file itself (a phone's own video) or the viewer.
            case Turn:
                if (has)
                    setShape(m_uprightAspect, p->format == MPV_FORMAT_INT64 && *static_cast<qint64 *>(p->data) % 180 != 0);
                break;
            case FrameRate:
                if (has)
                    matchScreen(number());
                break;
            case CacheDuration:
                m_buffered = number();
                emit bufferedChanged();
                break;
            case CacheSpeed:
                m_speedNow = number();
                break;
            case Hwdec:
                m_hwdec = has && p->format == MPV_FORMAT_STRING ? QString::fromUtf8(*static_cast<char **>(p->data)) : QString();
                m_core->drawLabel.store(
                    m_hwdec == QLatin1String("mediacodec-copy") ? "mpv drawing the video (MediaCodec copy)"
                    : m_hwdec == QLatin1String("mediacodec")   ? "mpv drawing the video (MediaCodec direct)"
                    : m_hwdec == QLatin1String("no")           ? "mpv drawing the video (software)"
                    : m_hwdec.isEmpty()                        ? "mpv drawing the video (decoder unknown)"
                                                               : "mpv drawing the video (other hardware)",
                    std::memory_order_relaxed);
                if (m_hwdec == QLatin1String("no"))
                    m_hwdec.clear();
                emit hwdecChanged();
                break;
            }
            break;
        }
        case MPV_EVENT_START_FILE:
            m_startedEntry = static_cast<mpv_event_start_file *>(event->data)->playlist_entry_id;
            m_fileReady = false;
            break;
        case MPV_EVENT_FILE_LOADED:
            m_fileReady = true;
            fileLoaded();
            break;
        case MPV_EVENT_COMMAND_REPLY:
            if (event->reply_userdata == m_loadRequest) {
                if (event->error < 0) {
                    setError(QObject::tr("The video could not be opened."));
                    break;
                }
                const auto result = toVariant(static_cast<mpv_event_command *>(event->data)->result).toMap();
                m_requestedEntry = result.value("playlist_entry_id").toLongLong();
                fileLoaded();
            } else if (event->reply_userdata == m_loadRequest + AudioAdded && m_pendingAudioAdds > 0) {
                if (event->error < 0)
                    qWarning("mpv: external audio track could not be opened (%s)", mpv_error_string(event->error));
                // mpv's auto flag adds a track without selecting it. Resolve once
                // all additions have settled, using a fresh snapshot of the tracks.
                if (--m_pendingAudioAdds == 0 && m_allowAudioFallback)
                    mpv_get_property_async(mpv, m_loadRequest + AudioTracks, "track-list", MPV_FORMAT_NODE);
            }
            break;
        case MPV_EVENT_GET_PROPERTY_REPLY: {
            if (event->reply_userdata >= FactReplies) {
                const auto *p = static_cast<mpv_event_property *>(event->data);
                heardFact(int(event->reply_userdata - FactReplies),
                          event->error >= 0 && p->data && p->format == MPV_FORMAT_NODE ? toVariant(*static_cast<mpv_node *>(p->data)) : QVariant());
                break;
            }
            if (event->reply_userdata >= AheadReplies) {
                const auto *p = static_cast<mpv_event_property *>(event->data);
                QVariant value;
                if (event->error >= 0 && p->data && p->format == MPV_FORMAT_STRING)
                    value = QString::fromUtf8(*static_cast<char **>(p->data));
                else if (event->error >= 0 && p->data && p->format == MPV_FORMAT_DOUBLE)
                    value = *static_cast<double *>(p->data);
                heardAhead(event->reply_userdata - AheadReplies, value);
                break;
            }
            if (event->reply_userdata != m_loadRequest + AudioTracks || event->error < 0)
                break;
            const auto *p = static_cast<mpv_event_property *>(event->data);
            if (p->format == MPV_FORMAT_NODE && p->data)
                selectExternalAudio(toVariant(*static_cast<mpv_node *>(p->data)).toList());
            break;
        }
        case MPV_EVENT_END_FILE: {
            const auto *end = static_cast<mpv_event_end_file *>(event->data);
            if (end->playlist_entry_id != m_requestedEntry)
                break;
            if (end->reason == MPV_END_FILE_REASON_REDIRECT) {
                m_requestedEntry = end->playlist_insert_id;
                break;
            }
            m_allowAudioFallback = false;
            if (end->reason == MPV_END_FILE_REASON_ERROR) {
                // Without sound of its own there is nothing left of it when
                // its picture goes.
                if (m_core->pictureLost && end->error == MPV_ERROR_VO_INIT_FAILED) {
                    m_reopen = !m_ended;
                    break;
                }
                m_failedWith = end->error;
            }
            break;
        }
        case MPV_EVENT_LOG_MESSAGE: {
            const auto *log = static_cast<mpv_event_log_message *>(event->data);
            refusals::hear(log->text);
            // mpv messages may contain media URLs or HTTP headers. Raw logs
            // are only useful for explicit diagnostics with local fixtures.
            const bool localAudio = std::all_of(m_audio.cbegin(), m_audio.cend(), [](const QVariant &track) {
                return QUrl(track.toMap().value("url").toString()).isLocalFile();
            });
            if (qEnvironmentVariableIsSet("SCANCORE_MPV_LOG") && QUrl(m_source).isLocalFile() && localAudio)
                qWarning("mpv [%s] %s", log->prefix, QByteArray(log->text).trimmed().constData());
            else
                qWarning("mpv [%s] %s", log->prefix, log->level);
            break;
        }
        default: break;
        }
    }
    // mpv hands out its log last, and the log says why a server gave nothing.
    // Another player may be the one to hear it, a moment later (Refusals.h).
    if (const int failed = std::exchange(m_failedWith, 0); failed != 0) {
        if (!m_source.startsWith(QLatin1String("http")) || refusals::since(m_openedAt))
            tellFailure(failed);
        else
            QTimer::singleShot(150, this, [this, failed, entry = m_requestedEntry] {
                if (entry == m_requestedEntry && !m_loadQueued)
                    tellFailure(failed);
            });
    }
    // Waiting: for the first frame, after a seek, or for the network.
    const bool buffering = !m_source.isEmpty() && m_error.isEmpty() && !m_ended && (!m_loaded || m_cachePause || m_seeking);
    if (buffering != m_buffering) {
        m_buffering = buffering;
        emit bufferingChanged();
    }
    tellWaiting();
#endif
}

void MpvPlayer::matchScreen(double framesPerSecond) {
    m_frameRate = framesPerSecond;
#if defined(SCANCORE_HAVE_MPV) && defined(Q_OS_ANDROID)
    if (!m_look.value(QStringLiteral("matchScreen")).toBool()) {
        // Turned off while it plays.
        if (std::exchange(m_matchedScreen, false))
            platform::matchVideo(0);
        return;
    }
    m_matchedScreen = true;
    if (!platform::matchVideo(framesPerSecond) || m_paused || m_heldForScreen)
        return;
    m_heldForScreen = true;
    int hold = 1;
    mpv_set_property_async(m_core->mpv, 0, "pause", MPV_FORMAT_FLAG, &hold);
    QTimer::singleShot(2000, this, [this] {
        if (std::exchange(m_heldForScreen, false))
            setPaused(false);
    });
#endif
}

void MpvPlayer::setPaused(bool paused) {
    // (A call that ends, a watch party: not while SCANCORE is away.)
    if (!paused && m_away)
        return;
    m_pauseAsked = paused;
#ifdef SCANCORE_HAVE_MPV
    m_heldForScreen = false;
    if (m_core->mpv) {
        int flag = paused;
        mpv_set_property_async(m_core->mpv, 0, "pause", MPV_FORMAT_FLAG, &flag);
    }
#else
    Q_UNUSED(paused)
#endif
}

void MpvPlayer::setVolume(double volume) {
#ifdef SCANCORE_HAVE_MPV
    if (m_core->mpv) {
        double value = std::clamp(volume, 0.0, 130.0);
        mpv_set_property_async(m_core->mpv, 0, "volume", MPV_FORMAT_DOUBLE, &value);
    }
#else
    Q_UNUSED(volume)
#endif
}

void MpvPlayer::setMuted(bool muted) {
#ifdef SCANCORE_HAVE_MPV
    if (m_core->mpv) {
        int flag = muted;
        mpv_set_property_async(m_core->mpv, 0, "mute", MPV_FORMAT_FLAG, &flag);
    }
#else
    Q_UNUSED(muted)
#endif
}

void MpvPlayer::setSpeed(double speed) {
#ifdef SCANCORE_HAVE_MPV
    if (m_core->mpv) {
        double value = std::clamp(speed, 0.25, 4.0);
        mpv_set_property_async(m_core->mpv, 0, "speed", MPV_FORMAT_DOUBLE, &value);
    }
#else
    Q_UNUSED(speed)
#endif
}

void MpvPlayer::setSubtitleSpeed(double speed) {
#ifdef SCANCORE_HAVE_MPV
    if (m_core->mpv) {
        double value = std::clamp(speed, 0.5, 2.0);
        mpv_set_property_async(m_core->mpv, 0, "sub-speed", MPV_FORMAT_DOUBLE, &value);
        m_subtitleSpeed = value;
        showLine();
    }
#else
    Q_UNUSED(speed)
#endif
}

namespace {

// `seconds` of the video's audio from `start`, as 16 kHz mono 16-bit
// samples: a second mpv with no picture and no sound, writing to a file as
// fast as it decodes. Blocking.
QByteArray audioSamples(const QString &source, const QVariantMap &headers, const QVariantMap &options, int audioTrack,
                        double start, double seconds) {
#ifdef SCANCORE_HAVE_MPV
    MpvPlayer::prepareAndroid();
    std::setlocale(LC_NUMERIC, "C");
    const auto dir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    QDir().mkpath(dir);
    const auto file = dir + QStringLiteral("/subsync-%1.pcm").arg(QDateTime::currentMSecsSinceEpoch());
    auto *mpv = mpv_create();
    if (!mpv)
        throw Error(QObject::tr("The video player could not start."));
    const auto option = [mpv](const char *name, const QString &value) { mpv_set_option_string(mpv, name, value.toUtf8().constData()); };
    for (const auto &[name, value] : {std::pair{"vo", "null"}, {"vid", "no"}, {"sid", "no"}, {"config", "no"}, {"load-scripts", "no"},
                                      {"ytdl", "no"}, {"terminal", "no"}, {"ao", "pcm"}, {"ao-pcm-waveheader", "no"},
                                      {"audio-format", "s16"}, {"audio-samplerate", "16000"}, {"audio-channels", "mono"},
                                      {"network-timeout", "20"}, {"cache", "yes"}})
        option(name, QString::fromLatin1(value));
    option("ao-pcm-file", file);
    option("start", QString::number(start, 'f', 2));
    option("length", QString::number(seconds, 'f', 2));
    if (audioTrack > 0)
        option("aid", QString::number(audioTrack));
    QString agent = QString::fromUtf8(Http::userAgent());
    QStringList fields;
    for (auto it = headers.begin(); it != headers.end(); ++it) {
        const auto name = it.key().toLower();
        if (name == QLatin1String("user-agent"))
            agent = it.value().toString();
        else if (name == QLatin1String("referer"))
            option("referrer", it.value().toString());
        else
            fields.append(it.key() + QStringLiteral(": ") + it.value().toString());
    }
    option("user-agent", agent);
    static const QSet<QString> skipped{QStringLiteral("start"), QStringLiteral("aid"), QStringLiteral("sid"), QStringLiteral("vid"),
                                       QStringLiteral("sub-delay"), QStringLiteral("audio-delay"), QStringLiteral("user-agent"),
                                       QStringLiteral("referrer"), QStringLiteral("http-header-fields")};
    for (auto it = options.begin(); it != options.end(); ++it)
        if (allowedOptions().contains(it.key()) && !skipped.contains(it.key()))
            option(it.key().toUtf8().constData(), it.value().toString());
    if (mpv_initialize(mpv) < 0) {
        mpv_terminate_destroy(mpv);
        throw Error(QObject::tr("The video player could not start."));
    }
    if (!fields.isEmpty()) {
        QList<QByteArray> utf8;
        for (const auto &f : fields)
            utf8.append(f.toUtf8());
        QList<mpv_node> nodes;
        for (auto &f : utf8) {
            mpv_node n;
            n.format = MPV_FORMAT_STRING;
            n.u.string = f.data();
            nodes.append(n);
        }
        mpv_node_list list{int(nodes.size()), nodes.data(), nullptr};
        mpv_node node;
        node.format = MPV_FORMAT_NODE_ARRAY;
        node.u.list = &list;
        mpv_set_property(mpv, "http-header-fields", MPV_FORMAT_NODE, &node);
    }
    const auto url = source.toUtf8();
    const char *args[] = {"loadfile", url.constData(), nullptr};
    mpv_command(mpv, args);
    QElapsedTimer clock;
    clock.start();
    bool failed = false;
    while (clock.elapsed() < 150000) {
        const auto *event = mpv_wait_event(mpv, 0.5);
        if (event->event_id == MPV_EVENT_END_FILE) {
            const auto *end = static_cast<mpv_event_end_file *>(event->data);
            failed = end && end->reason == MPV_END_FILE_REASON_ERROR;
            break;
        }
        if (CancelScope::cancelled())
            break;
    }
    mpv_terminate_destroy(mpv);
    QFile pcm(file);
    QByteArray samples;
    if (pcm.open(QIODevice::ReadOnly))
        samples = pcm.readAll();
    pcm.close();
    QFile::remove(file);
    if (failed && samples.size() < 16000 * 2 * 30)
        throw Error(QStringLiteral("The audio could not be read."));
    return samples;
#else
    Q_UNUSED(source) Q_UNUSED(headers) Q_UNUSED(options) Q_UNUSED(audioTrack) Q_UNUSED(start) Q_UNUSED(seconds)
    throw Error(QObject::tr("This build has no video player."));
#endif
}

} // namespace

Task *MpvPlayer::syncSubtitles() {
    QString file;
    int audioTrack = 0;
    for (const auto &value : std::as_const(m_tracks)) {
        const auto t = value.toMap();
        if (!t.value("selected").toBool())
            continue;
        if (t.value("type") == QLatin1String("sub") && t.value("external").toBool())
            file = t.value("file").toString();
        else if (t.value("type") == QLatin1String("audio") && !t.value("external").toBool())
            audioTrack = t.value("id").toInt();
    }
    const auto source = m_source;
    const auto headers = m_headers;
    const auto options = m_options;
    const double position = m_position, duration = m_duration;
    return Task::run([=]() -> QVariant {
        if (file.isEmpty() || source.isEmpty())
            throw Error(QObject::tr("Only downloaded subtitles can be matched."));
        QByteArray text;
        if (file.startsWith(QLatin1String("http://")) || file.startsWith(QLatin1String("https://"))) {
            const auto response = Http::get(QUrl(file), {}, 15000);
            if (!response.ok())
                throw Error(QObject::tr("The subtitles could not be read."));
            text = response.body;
        } else {
            QFile local(file.startsWith(QLatin1String("file:")) ? QUrl(file).toLocalFile() : file);
            if (local.open(QIODevice::ReadOnly))
                text = local.readAll();
        }
        const auto cues = subsync::parseCues(text);
        if (cues.size() < 10)
            throw Error(QObject::tr("The subtitles could not be read."));
        // Three minutes near here (ten minutes either way) with the most
        // subtitles showing, inside the video.
        const double length = duration > 0 ? std::min(180.0, duration) : 180.0;
        const double last = duration > 0 ? std::max(0.0, duration - length) : position + 600;
        double start = std::clamp(position - 60, 0.0, last), most = -1;
        for (double at = std::max(0.0, position - 600); at <= std::min(last, position + 600); at += 15) {
            double shown = 0;
            for (const auto &[a, b] : cues)
                shown += std::max(0.0, std::min(b, at + length) - std::max(a, at));
            if (shown > most + 1 || (shown > most - 1 && std::abs(at - position) < std::abs(start - position))) {
                most = std::max(most, shown);
                start = at;
            }
        }
        const auto pcm = audioSamples(source, headers, options, audioTrack, start, length);
        const auto match = subsync::alignSpeech(reinterpret_cast<const int16_t *>(pcm.constData()), size_t(pcm.size() / 2), 16000, start, cues);
        if (!match)
            throw Error(QObject::tr("No clear match with the speech."));
        return QVariantMap{{"delayMs", int(std::lround(match->delay * 1000))}, {"speed", match->speed}, {"confidence", match->confidence}};
    });
}

void MpvPlayer::adjustSubtitleDelay(int milliseconds) {
#ifdef SCANCORE_HAVE_MPV
    if (m_core->mpv) {
        m_subtitleDelay = m_options.value(QStringLiteral("sub-delay")).toDouble() + std::clamp(milliseconds, -30000, 30000) / 1000.0;
        applySubtitleDelay();
        showLine();
    }
#else
    Q_UNUSED(milliseconds)
#endif
}

void MpvPlayer::setTranslateSubtitles(bool translate) {
    if (translate == m_translate)
        return;
    m_translate = translate;
    // (Asked for once more: what failed before may work now.)
    m_givenUp = 0;
    m_misses = 0;
    setTranslateProblem({});
    emit translateSubtitlesChanged();
}

void MpvPlayer::setTranslateProblem(const QString &problem) {
    if (problem == m_translateProblem)
        return;
    m_translateProblem = problem;
    emit translateProblemChanged();
}

void MpvPlayer::applySubtitleDelay() {
#ifdef SCANCORE_HAVE_MPV
    // Read ahead, they are not shown: mpv has the next ones ready then.
    if (m_core->mpv)
        setNumber(m_core->mpv, "sub-delay", m_subtitleDelay - (m_interpreting ? AheadSeconds : 0));
#endif
}

static QString languageCode(const QString &text);

void MpvPlayer::interpret() {
#ifdef SCANCORE_HAVE_MPV
    if (!m_core->mpv)
        return;
    int track = 0;
    QString language;
    bool pictures = false, file = false;
    if (m_translate && m_loaded && interpreter.translate)
        for (const auto &item : std::as_const(m_tracks))
            if (const auto t = item.toMap(); t.value("type") == QLatin1String("sub") && t.value("selected").toBool()) {
                static const QSet<QString> drawn{QStringLiteral("hdmv_pgs_subtitle"), QStringLiteral("dvd_subtitle"), QStringLiteral("dvb_subtitle"),
                                                 QStringLiteral("xsub"), QStringLiteral("dvb_teletext")};
                track = t.value("id").toInt();
                language = languageCode(t.value("lang").toString());
                if (language.isEmpty())
                    language = languageCode(t.value("title").toString());
                pictures = drawn.contains(t.value("codec").toString());
                file = t.value("external").toBool();
            }
    if (!m_loaded)
        m_givenUp = m_misses = 0;
    if (track != m_givenUp)
        setTranslateProblem(pictures ? QObject::tr("These subtitles are pictures.") : QString());
    if (!track || pictures || track == m_givenUp || !interpreter.wanted(language))
        track = 0;
    if (track == m_spokenTrack && m_interpreting == (track > 0))
        return;
    stopInterpreting();
    if (!track)
        return;
    m_interpreting = true;
    m_spokenTrack = track;
    m_spokenLanguage = language;
    m_spokenFile = file;
    m_misses = 0;
    setString(m_core->mpv, "sub-visibility", QStringLiteral("no"));
    if (!m_core->secondDelay)
        setString(m_core->mpv, "secondary-sid", QStringLiteral("no"));
    applySubtitleDelay();
    // (Once mpv has read them that far.)
    QTimer::singleShot(200, this, &MpvPlayer::readAhead);
    m_aheadTimer->start();
#endif
}

void MpvPlayer::stopInterpreting() {
#ifdef SCANCORE_HAVE_MPV
    m_spokenTrack = 0;
    if (!std::exchange(m_interpreting, false))
        return;
    m_aheadTimer->stop();
    ++m_aheadRun;
    m_aheadBusy = false;
    m_interpreterTask = nullptr;
    m_lines.clear();
    showLine();
    applySubtitleDelay();
    setString(m_core->mpv, "sub-visibility", QStringLiteral("yes"));
#endif
}

// mpv tells what is on at any time it has read the subtitles of, by how far
// they are shifted: looked at step by step, in a few milliseconds.
void MpvPlayer::readAhead() {
#ifdef SCANCORE_HAVE_MPV
    if (!m_interpreting || m_aheadBusy || m_seeking || !m_loaded)
        return;
    const double now = subtitleTime(m_position);
    double until = now + AheadSeconds;
    // A stream's own come with its picture.
    if (!m_spokenFile && m_source.startsWith(QLatin1String("http")))
        until = std::min(until, now + m_buffered - 0.5);
    if (m_duration > 0)
        until = std::min(until, subtitleTime(m_duration));
    const double from = m_lines.knownUntil(now);
    // (In larger steps, unless little of it is known.)
    if (until - from < (from - now < 8 ? 0.5 : 5))
        return;
    m_aheadFrom = from;
    m_aheadLooks = std::min(int(LooksPerRun) - 1, int(std::ceil((until - from) / AheadStep)));
    m_aheadAt = m_position;
    m_aheadSeen.clear();
    m_aheadSeen.resize(m_aheadLooks);
    m_aheadBusy = true;
    ++m_aheadRun;
    int error = 0;
    const auto replyOf = [this](int look) { return AheadReplies + ((m_aheadRun % 65536) * LooksPerRun + look) * AheadParts; };
    for (int i = 0; i < m_aheadLooks && error >= 0; ++i) {
        double delay = m_position - (from + i * AheadStep) * m_subtitleSpeed;
        const quint64 reply = replyOf(i);
        error = mpv_set_property_async(m_core->mpv, 0, "sub-delay", MPV_FORMAT_DOUBLE, &delay);
        for (const auto &[part, name, format] : {std::tuple{AheadText, "sub-text", MPV_FORMAT_STRING}, {AheadStart, "sub-start", MPV_FORMAT_DOUBLE},
                                                 {AheadEnd, "sub-end", MPV_FORMAT_DOUBLE}})
            if (error >= 0)
                error = mpv_get_property_async(m_core->mpv, reply + part, name, format);
    }
    if (error >= 0)
        error = mpv_get_property_async(m_core->mpv, replyOf(m_aheadLooks), "time-pos", MPV_FORMAT_DOUBLE);
    applySubtitleDelay();
    // mpv has too much to do: again later.
    if (error < 0) {
        ++m_aheadRun;
        m_aheadBusy = false;
    }
#endif
}

void MpvPlayer::heardAhead(quint64 reply, const QVariant &value) {
#ifdef SCANCORE_HAVE_MPV
    const int part = int(reply % AheadParts), look = int(reply / AheadParts % LooksPerRun);
    if (!m_aheadBusy || reply / AheadParts / LooksPerRun != m_aheadRun % 65536)
        return;
    if (look < m_aheadLooks) {
        auto &seen = m_aheadSeen[look];
        if (part == AheadText)
            seen.text = value.toString();
        else
            (part == AheadStart ? seen.start : seen.end) = value.isValid() ? value.toDouble() : -1;
        return;
    }
    m_aheadBusy = false;
    // The viewer went elsewhere meanwhile, and so did the looks.
    if (!value.isValid() || std::abs(value.toDouble() - m_aheadAt) > 0.6)
        return;
    for (int i = 0; i < m_aheadLooks; ++i)
        m_lines.heard(m_aheadFrom + i * AheadStep, AheadStep, m_aheadSeen.at(i).text, m_aheadSeen.at(i).start, m_aheadSeen.at(i).end);
    m_lines.covered(m_aheadFrom, m_aheadFrom + m_aheadLooks * AheadStep);
    askInterpreter();
    showLine();
#else
    Q_UNUSED(reply)
    Q_UNUSED(value)
#endif
}

void MpvPlayer::askInterpreter() {
    if (!m_interpreting || m_interpreterTask)
        return;
    const auto lines = m_lines.ask(subtitleTime(m_position));
    if (lines.isEmpty())
        return;
    auto *task = interpreter.translate(lines, m_spokenLanguage);
    if (!task)
        return m_lines.forget(lines);
    m_interpreterTask = task;
    const auto over = [this, task] {
        task->deleteLater();
        // (Else another track or video since.)
        const bool mine = m_interpreterTask == task;
        if (mine)
            m_interpreterTask = nullptr;
        return mine;
    };
    connect(task, &Task::finished, this, [this, over, lines](const QVariant &result) {
        if (!over())
            return;
        m_misses = 0;
        m_lines.told(lines, result.toStringList());
        showLine();
        askInterpreter();
    });
    connect(task, &Task::failed, this, [this, over, lines](const QString &error) {
        if (!over())
            return;
        m_lines.forget(lines);
        // Twice in a row: as they are for the rest of this video, and why.
        if (++m_misses < 2)
            return;
        m_givenUp = m_spokenTrack;
        stopInterpreting();
        setTranslateProblem(error);
    });
}

void MpvPlayer::showLine() {
#ifdef SCANCORE_HAVE_MPV
    if (!m_core->mpv || (!m_interpreting && m_lineDrawn.isEmpty()))
        return;
    m_lineShown = m_interpreting ? m_lines.at(subtitleTime(m_position)) : QString();
    QString event;
    const int across = height() > 0 ? std::clamp(int(std::lround(720 * width() / height())), 200, 6000) : 1280;
    if (!m_lineShown.isEmpty()) {
        // As setLook() has mpv draw its own.
        const auto number = [&](const char *key, double fallback) { return m_look.value(QLatin1String(key), fallback).toDouble(); };
        const auto color = m_look.value(QStringLiteral("subtitleColor")).toString();
        const QColor ink(QColor::isValidColorName(color) ? color : QStringLiteral("#ffffff"));
        const bool box = m_look.value(QStringLiteral("subtitleBox")).toBool();
        event = QStringLiteral("{\\an2\\pos(%1,%2)\\fs%3\\bord%4\\shad0\\b0\\1c&H%5&\\3c&H000000&\\3a&H%6&}")
                    .arg(across / 2)
                    .arg(std::clamp(720 * m_subtitlePosition / 100.0 - m_core->lineMargin, 40.0, 716.0))
                    .arg(m_core->lineSize * std::clamp(number("subtitleScale", 1), 0.5, 3.0))
                    .arg(box ? 7.0 : std::clamp(number("subtitleOutline", 3), 0.0, 10.0))
                    .arg(QStringLiteral("%1%2%3").arg(ink.blue(), 2, 16, QLatin1Char('0')).arg(ink.green(), 2, 16, QLatin1Char('0')).arg(ink.red(), 2, 16, QLatin1Char('0')))
                    .arg(box ? QStringLiteral("4F") : QStringLiteral("00")) +
                LiveLines::escaped(m_lineShown);
    }
    if (const auto drawn = event.isEmpty() ? event : QString::number(across) + event; drawn == m_lineDrawn)
        return;
    else
        m_lineDrawn = drawn;
    const auto data = event.toUtf8();
    char *keys[] = {const_cast<char *>("name"), const_cast<char *>("id"), const_cast<char *>("format"), const_cast<char *>("data"),
                    const_cast<char *>("res_x"), const_cast<char *>("res_y"), const_cast<char *>("z")};
    mpv_node values[7];
    const auto text = [&](int i, const char *value) {
        values[i].format = MPV_FORMAT_STRING;
        values[i].u.string = const_cast<char *>(value);
    };
    const auto number = [&](int i, qint64 value) {
        values[i].format = MPV_FORMAT_INT64;
        values[i].u.int64 = value;
    };
    text(0, "osd-overlay");
    number(1, 1);
    text(2, event.isEmpty() ? "none" : "ass-events");
    text(3, data.constData());
    number(4, across);
    number(5, 720);
    number(6, 0);
    mpv_node_list list{7, values, keys};
    mpv_node all;
    all.format = MPV_FORMAT_NODE_MAP;
    all.u.list = &list;
    mpv_command_node_async(m_core->mpv, 0, &all);
#endif
}

void MpvPlayer::setSubtitlePosition(int position) {
    position = std::clamp(position, 0, 150);
    if (position == m_subtitlePosition)
        return;
    m_subtitlePosition = position;
    emit subtitlePositionChanged();
#ifdef SCANCORE_HAVE_MPV
    if (m_core->mpv) {
        qint64 value = position;
        mpv_set_property_async(m_core->mpv, 0, "sub-pos", MPV_FORMAT_INT64, &value);
    }
#endif
}

#ifdef SCANCORE_HAVE_MPV
namespace {

// Anime4K's mode A: restore, then upscale; "fast" for most graphics, "hq"
// for strong ones. The shaders come from the app's resources into its
// cache folder once, as mpv reads files.
//
// With `passes` 0 or more, only that many of them, for switching them on in
// steps. `all`: also the ones that wait for a larger picture (turning the
// phone, full screen), without the last of each, which enlarges it.
QStringList sharpenShaders(const QString &mode, const QStringList &own, int passes, bool all, int *total) {
    // The viewer's own come whole, one file after another.
    if (mode == QLatin1String("own")) {
        QStringList files;
        for (const auto &file : own)
            if (QFileInfo(file).isFile())
                files.append(file);
        if (total)
            *total += int(files.size());
        return passes < 0 ? files : files.mid(0, passes);
    }
    static const QHash<QString, QStringList> modes{
        {QStringLiteral("fast"),
         {"Clamp_Highlights", "Restore_CNN_M", "Upscale_CNN_x2_M", "AutoDownscalePre_x2", "AutoDownscalePre_x4", "Upscale_CNN_x2_S"}},
        {QStringLiteral("hq"),
         {"Clamp_Highlights", "Restore_CNN_VL", "Upscale_CNN_x2_VL", "AutoDownscalePre_x2", "AutoDownscalePre_x4", "Upscale_CNN_x2_M"}}};
    QStringList out;
    const auto dir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/anime4k");
    QDir().mkpath(dir);
    int left = passes;
    for (const auto &name : modes.value(mode)) {
        const auto file = QStringLiteral("Anime4K_%1.glsl").arg(name);
        const auto path = dir + QLatin1Char('/') + file;
        const QString resource = QStringLiteral(":/shaders/anime4k/") + file;
        if (QFileInfo(path).size() != QFileInfo(resource).size()) {
            QFile::remove(path);
            if (!QFile::copy(resource, path))
                return {};
        }
        if (passes < 0) {
            out.append(path);
            continue;
        }
        QFile source(resource);
        if (!source.open(QIODevice::ReadOnly))
            return {};
        const auto text = source.readAll();
        const bool waits = shaders::conditional(text);
        const int count = int(shaders::passes(text).size());
        const int usable = waits && all ? count - 1 : count;
        if (total)
            *total += usable;
        const int take = std::min(left, usable);
        left -= take;
        if (take <= 0)
            continue;
        if (take == count) {
            out.append(path);
            continue;
        }
        // (A name for each: mpv reads a file's text only once.)
        const auto part = dir + QStringLiteral("/%1.%2.glsl").arg(name).arg(take);
        const auto some = shaders::firstPasses(text, take, all);
        if (QFileInfo(part).size() != some.size()) {
            QSaveFile saved(part);
            if (!saved.open(QIODevice::WriteOnly) || saved.write(some) != some.size() || !saved.commit())
                return {};
        }
        out.append(part);
    }
    return out;
}

} // namespace
#endif

void MpvPlayer::setLook(const QVariantMap &look) {
    if (look == m_look)
        return;
    const bool matched = m_look.value(QStringLiteral("matchScreen")).toBool();
    m_look = look;
    emit lookChanged();
    if (matched != look.value(QStringLiteral("matchScreen")).toBool() && m_frameRate > 0)
        matchScreen(m_frameRate);
#ifdef SCANCORE_HAVE_MPV
    auto *mpv = m_core->mpv;
    if (!mpv)
        return;
    const auto number = [&](const char *key, double fallback) { return look.value(QLatin1String(key), fallback).toDouble(); };
    setString(mpv, "sub-scale", QString::number(std::clamp(number("subtitleScale", 1), 0.5, 3.0)));
    // Older mpv names it "sub-border-*".
    const auto outline = QString::number(std::clamp(number("subtitleOutline", 3), 0.0, 10.0));
    setString(mpv, m_core->outlineNames ? "sub-outline-size" : "sub-border-size", outline);
    const auto color = look.value(QStringLiteral("subtitleColor")).toString();
    setString(mpv, "sub-color", QColor::isValidColorName(color) ? color : QStringLiteral("#FFFFFFFF"));
    // A dark box behind the lines instead of an outline.
    const bool box = look.value(QStringLiteral("subtitleBox")).toBool();
    setString(mpv, "sub-border-style", box ? QStringLiteral("opaque-box") : QStringLiteral("outline-and-shadow"));
    const auto boxColor = box ? QStringLiteral("#B0000000") : QStringLiteral("#FF000000");
    setString(mpv, m_core->outlineNames ? "sub-outline-color" : "sub-border-color", boxColor);
    // How the picture fills the player: fit (all of it), crop (no bars),
    // stretch, or original (its own pixels, centred).
    const auto fit = look.value(QStringLiteral("fit")).toString();
    setString(mpv, "keepaspect", fit == QLatin1String("stretch") ? QStringLiteral("no") : QStringLiteral("yes"));
    setString(mpv, "panscan", fit == QLatin1String("crop") ? QStringLiteral("1.0") : QStringLiteral("0.0"));
    setString(mpv, "video-unscaled", fit == QLatin1String("original") ? QStringLiteral("yes") : QStringLiteral("no"));
    // Turned clockwise, on top of what the file says.
    const int turn = ((look.value(QStringLiteral("turn")).toInt() / 90) % 4 + 4) % 4 * 90;
    if (turn != m_turn) {
        m_turn = turn;
        setString(mpv, "video-rotate", QString::number(turn));
    }
    // Only when it changes: the sound stops for a moment as filters go in.
    QStringList filters;
    // Voices out of the rest: less of the rumble under them, more of where
    // they are understood, and their quiet words closer to the loud ones.
    const bool voices = look.value(QStringLiteral("voices")).toBool();
    if (voices)
        filters.append(QStringLiteral("highpass=f=90,equalizer=f=220:t=q:w=0.8:g=-3,equalizer=f=2600:t=q:w=0.8:g=5,"
                                      "acompressor=threshold=0.05:ratio=3:attack=10:release=250:makeup=1.8"));
    if (voices != m_voices) {
        m_voices = voices;
        // (In surround they come from the middle, which is mixed in louder.)
        setString(mpv, "audio-swresample-o", voices ? QStringLiteral("clev=1.4") : QString());
    }
    if (look.value(QStringLiteral("evenVolume")).toBool())
        filters.append(QStringLiteral("dynaudnorm=f=250:g=15:p=0.9:m=6"));
    // Louder than the video is, its loud parts held just under full.
    if (const double boost = std::clamp(number("boost", 1), 1.0, 4.0); boost > 1.01)
        filters.append(QStringLiteral("volume=%1,alimiter=limit=0.97:level=0").arg(boost));
    if (const auto filter = filters.isEmpty() ? QString() : QStringLiteral("lavfi=[%1]").arg(filters.join(QLatin1Char(','))); filter != m_soundFilter) {
        m_soundFilter = filter;
        setString(mpv, "af", filter);
    }
    // Dark scenes without steps between their shades.
    if (const bool smooth = look.value(QStringLiteral("smooth")).toBool(); smooth != m_smooth) {
        m_smooth = smooth;
        setString(mpv, "deband-iterations", QStringLiteral("2"));
        setString(mpv, "deband-grain", QStringLiteral("16"));
        setString(mpv, "deband", smooth ? QStringLiteral("yes") : QStringLiteral("no"));
    }
    // The sound as the file has it, for a receiver to decode. (Of DTS-HD the
    // part every DTS receiver knows: the whole, and TrueHD, need eight
    // channels at once, which mpv does not open on Android. Those are decoded.)
    const bool asIs = look.value(QStringLiteral("passthrough")).toBool();
    if (asIs != m_passthrough) {
        m_passthrough = asIs;
        setString(mpv, "audio-spdif", asIs ? QStringLiteral("ac3,eac3,dts") : QString());
    }
    applySharpen();
#endif
}

void MpvPlayer::setShape(double upright, bool onSide) {
    m_uprightAspect = upright;
    m_onSide = onSide;
    const auto shown = upright > 0 && onSide ? 1 / upright : upright;
    if (qFuzzyCompare(1 + shown, 1 + m_aspect))
        return;
    m_aspect = shown;
    emit aspectChanged();
}

// The graphics driver compiles each pass the first time it is drawn, on the
// thread the interface waits for. All at once that stood still for seconds
// (18 s for Best on a PC), so they come a few at a time, as many as go
// quickly: compiled ones are all on within a few pictures.
void MpvPlayer::applySharpen(bool fresh) {
#ifdef SCANCORE_HAVE_MPV
    if (!m_core->mpv)
        return;
    auto mode = (m_tv && m_software) || m_core->plain ? QStringLiteral("off") : m_look.value(QStringLiteral("sharpen")).toString();
    const auto own = mode == QLatin1String("own") ? m_look.value(QStringLiteral("shaders")).toStringList() : QStringList();
    // Best's networks come out tinted and checkered in mpv's OpenGL ES
    // renderer (desktop OpenGL draws them right): Fast there.
    if (mode == QLatin1String("hq") && m_core->gles)
        mode = QStringLiteral("fast");
    if (mode == m_sharpen && own == m_ownShaders && !fresh)
        return;
    m_sharpen = mode;
    m_ownShaders = own;
    m_sharpenPasses = 0;
    m_sharpenStep = 2;
    m_sharpenTotal = 0;
    sharpenShaders(mode, own, 0, !m_tv, &m_sharpenTotal);
    // A list, so no separator (":" or ";" by system) gets in the way.
    setStrings(m_core->mpv, "glsl-shaders", {});
    m_core->draws = 0;
    m_core->slowestDraw = 0;
    m_core->sharpening = m_sharpenTotal > 0;
    m_sharpenSince.start();
    if (!m_sharpenTimer) {
        m_sharpenTimer = new QTimer(this);
        m_sharpenTimer->setInterval(40);
        connect(m_sharpenTimer, &QTimer::timeout, this, &MpvPlayer::sharpenMore);
    }
    if (m_sharpenTotal > 0)
        m_sharpenTimer->start();
    else
        m_sharpenTimer->stop();
#else
    Q_UNUSED(fresh)
#endif
}

void MpvPlayer::sharpenMore() {
#ifdef SCANCORE_HAVE_MPV
    const int draws = m_core->draws, slowest = m_core->slowestDraw;
    const auto since = m_sharpenSince.elapsed();
    // Until this step is on the screen (a paused video draws only once), and
    // then as long a rest as it took.
    if (!draws || (draws < 3 && since < 150) || since < 2 * slowest)
        return;
    const bool last = m_sharpenPasses >= m_sharpenTotal;
    if (slowest > 100)
        m_sharpenStep = std::max(1, m_sharpenStep / 2);
    else if (slowest < 40)
        m_sharpenStep *= 4;
    m_sharpenPasses = std::min(m_sharpenPasses + m_sharpenStep, m_sharpenTotal);
    setStrings(m_core->mpv, "glsl-shaders", sharpenShaders(m_sharpen, m_ownShaders, last ? -1 : m_sharpenPasses, !m_tv, nullptr));
    m_core->draws = 0;
    m_core->slowestDraw = 0;
    m_sharpenSince.restart();
    if (last) {
        m_sharpenTimer->stop();
        m_core->sharpening = false;
    }
#endif
}

void MpvPlayer::seek(double seconds) {
#ifdef SCANCORE_HAVE_MPV
    if (m_core->mpv)
        command(m_core->mpv, {QStringLiteral("seek"), QString::number(std::max(0.0, seconds)), QStringLiteral("absolute")});
#else
    Q_UNUSED(seconds)
#endif
}

void MpvPlayer::seekBy(double seconds) {
#ifdef SCANCORE_HAVE_MPV
    if (m_core->mpv)
        command(m_core->mpv, {QStringLiteral("seek"), QString::number(seconds), QStringLiteral("relative")});
#else
    Q_UNUSED(seconds)
#endif
}

void MpvPlayer::togglePause() {
    // Over: again from the start.
    if (m_ended) {
        seek(0);
        setPaused(false);
        return;
    }
    setPaused(!m_paused);
}

void MpvPlayer::setZoom(double scale, double panX, double panY) {
#ifdef SCANCORE_HAVE_MPV
    if (!m_core->mpv)
        return;
    setNumber(m_core->mpv, "video-zoom", std::log2(std::clamp(scale, 1.0, 8.0)));
    setNumber(m_core->mpv, "video-pan-x", std::clamp(panX, -1.0, 1.0));
    setNumber(m_core->mpv, "video-pan-y", std::clamp(panY, -1.0, 1.0));
#else
    Q_UNUSED(scale)
    Q_UNUSED(panX)
    Q_UNUSED(panY)
#endif
}

void MpvPlayer::setAudioDelay(int milliseconds) {
#ifdef SCANCORE_HAVE_MPV
    if (m_core->mpv)
        setNumber(m_core->mpv, "audio-delay",
                  m_options.value(QStringLiteral("audio-delay")).toDouble() + std::clamp(milliseconds, -10000, 10000) / 1000.0);
#else
    Q_UNUSED(milliseconds)
#endif
}

void MpvPlayer::frameStep(bool forward) {
#ifdef SCANCORE_HAVE_MPV
    if (m_core->mpv && m_loaded)
        command(m_core->mpv, {forward ? QStringLiteral("frame-step") : QStringLiteral("frame-back-step")});
#else
    Q_UNUSED(forward)
#endif
}

void MpvPlayer::setTrack(const QString &type, int id) {
#ifdef SCANCORE_HAVE_MPV
    const char *name = type == QLatin1String("audio") ? "aid" : type == QLatin1String("video") ? "vid"
                       : type == QLatin1String("second") ? "secondary-sid" : "sid";
    if (!m_core->mpv)
        return;
    if (type == QLatin1String("second"))
        m_secondPending = false;
    if (type == QLatin1String("sub"))
        m_subtitleByHand = true;
    if (type == QLatin1String("video"))
        m_variantByHand = true;
    if (type == QLatin1String("audio")) {
        m_audioOff = id <= 0;
        m_allowAudioFallback = false;
        m_manualAudioLanguage.clear();
        for (const auto &item : std::as_const(m_tracks)) {
            const auto track = item.toMap();
            if (track.value("type") == QLatin1String("audio") && track.value("id").toInt() == id) {
                m_manualAudioLanguage = track.value("lang").toString();
                break;
            }
        }
    }
    setString(m_core->mpv, name, id > 0 ? QString::number(id) : QStringLiteral("no"));
    if (type != QLatin1String("video"))
        return;
    // An HLS variant often carries its own audio: take the one of the same
    // variant (and language), so only one variant downloads.
    QVariantMap video, audio;
    for (const auto &t : std::as_const(m_tracks)) {
        const auto m = t.toMap();
        if (m.value("type") == QLatin1String("video") && m.value("id").toInt() == id)
            video = m;
        else if (m.value("type") == QLatin1String("audio") && m.value("selected").toBool())
            audio = m;
    }
    const auto bitrate = video.value("bitrate").toLongLong();
    if (bitrate <= 0 || audio.isEmpty() || audio.value("external").toBool() || audio.value("bitrate").toLongLong() == bitrate)
        return;
    for (const auto &t : std::as_const(m_tracks)) {
        const auto m = t.toMap();
        if (m.value("type") == QLatin1String("audio") && m.value("bitrate").toLongLong() == bitrate && m.value("lang") == audio.value("lang")) {
            setString(m_core->mpv, "aid", m.value("id").toString());
            return;
        }
    }
#else
    Q_UNUSED(type)
    Q_UNUSED(id)
#endif
}

void MpvPlayer::stop() { setSource({}); }

void MpvPlayer::setPreferredHeight(int height) {
    if (height == m_preferredHeight)
        return;
    m_preferredHeight = height;
    emit preferredHeightChanged();
}

void MpvPlayer::setAudioLanguages(const QString &languages) {
    if (languages == m_audioLanguages)
        return;
    m_audioLanguages = languages;
    emit audioLanguagesChanged();
}

void MpvPlayer::setSubtitleChoice(const QString &choice) {
    if (choice == m_subtitleChoice)
        return;
    // Kept for the next file: the one playing has the viewer's own pick.
    m_subtitleChoice = choice;
    emit subtitleChoiceChanged();
}

namespace {

// A subtitle's language as one English word, from its name ("English [CC]",
// "Arabic - CR", "Español (España)") or its code ("ara", "en-US").
QString subtitleLanguage(const QString &text) {
    static const QHash<QString, QString> names{
        {"en", "english"},     {"eng", "english"},     {"ar", "arabic"},       {"ara", "arabic"},     {"zh", "chinese"},
        {"chi", "chinese"},    {"zho", "chinese"},     {"es", "spanish"},      {"spa", "spanish"},    {"pt", "portuguese"},
        {"por", "portuguese"}, {"fr", "french"},       {"fre", "french"},      {"fra", "french"},     {"de", "german"},
        {"ger", "german"},     {"deu", "german"},      {"it", "italian"},      {"ita", "italian"},    {"ru", "russian"},
        {"rus", "russian"},    {"ja", "japanese"},     {"jpn", "japanese"},    {"ko", "korean"},      {"kor", "korean"},
        {"id", "indonesian"},  {"ind", "indonesian"},  {"ms", "malay"},        {"msa", "malay"},      {"may", "malay"},
        {"th", "thai"},        {"tha", "thai"},        {"vi", "vietnamese"},   {"vie", "vietnamese"}, {"tr", "turkish"},
        {"tur", "turkish"},    {"pl", "polish"},       {"pol", "polish"},      {"hi", "hindi"},       {"hin", "hindi"},
        {"nl", "dutch"},       {"nld", "dutch"},       {"dut", "dutch"},       {"sv", "swedish"},     {"swe", "swedish"},
        {"uk", "ukrainian"},   {"ukr", "ukrainian"},   {"he", "hebrew"},       {"heb", "hebrew"},     {"fa", "persian"},
        {"per", "persian"},    {"fas", "persian"},     {"español", "spanish"}, {"espanol", "spanish"}, {"latino", "spanish"},
        {"castellano", "spanish"}, {"português", "portuguese"}, {"portugues", "portuguese"}, {"français", "french"},
        {"francais", "french"}, {"deutsch", "german"}, {"italiano", "italian"}, {"русский", "russian"}, {"العربية", "arabic"},
        {"中文", "chinese"},   {"简体中文", "chinese"}, {"繁體中文", "chinese"}, {"日本語", "japanese"}, {"한국어", "korean"},
        {"türkçe", "turkish"}, {"bahasa", "indonesian"}, {"tiếng", "vietnamese"}};
    static const QRegularExpression split(QStringLiteral(R"([\s\-_.,·:;()\[\]{}/|+]+)"));
    const auto words = text.toLower().split(split, Qt::SkipEmptyParts);
    for (const auto &w : words) {
        if (const auto it = names.constFind(w); it != names.constEnd())
            return *it;
        for (const auto &name : names)
            if (name == w)
                return w;
    }
    return words.isEmpty() ? QString() : words.first();
}

// How a subtitle named `name` fits the pick: 3 the same name, 2 the same
// language, 0 neither.
int subtitleFit(const QString &choice, const QString &name) {
    if (choice.isEmpty() || name.trimmed().isEmpty())
        return 0;
    if (name.trimmed().compare(choice.trimmed(), Qt::CaseInsensitive) == 0)
        return 3;
    const auto language = subtitleLanguage(choice);
    return !language.isEmpty() && language == subtitleLanguage(name) ? 2 : 0;
}

// What to look for: the viewer's pick, else the system's language, else
// English (1 for the fallbacks, below any pick).
QStringList subtitleWishes(const QString &choice) {
    if (!choice.isEmpty())
        return {choice};
    return {QLocale::languageToString(QLocale::system().language()), QStringLiteral("English")};
}

} // namespace

// …and as a code ("en"); "" when that cannot be told.
static QString languageCode(const QString &text) {
    const auto known = translation::canonical(text);
    if (!known.isEmpty() || text.trimmed().isEmpty())
        return known;
    const auto name = subtitleLanguage(text);
    for (int l = QLocale::C + 1; l <= QLocale::LastLanguage; ++l)
        if (QLocale::languageToString(QLocale::Language(l)).compare(name, Qt::CaseInsensitive) == 0)
            return translation::canonical(QLocale::languageToCode(QLocale::Language(l)));
    return {};
}

int MpvPlayer::subtitleIndex() const {
    if (m_subtitleChoice == QLatin1String("off"))
        return -1;
    for (const auto &wish : subtitleWishes(m_subtitleChoice)) {
        int best = -1, bestFit = 0;
        for (int i = 0; i < m_subtitles.size(); ++i) {
            const auto t = m_subtitles[i].toMap();
            if (ofAddon(t))
                continue;
            const int fit = std::max(subtitleFit(wish, t.value("lang").toString()), subtitleFit(wish, t.value("label").toString()));
            if (fit > bestFit) {
                best = i;
                bestFit = fit;
            }
        }
        if (best >= 0)
            return best;
    }
    // Nothing like it: the first, as the source lists them.
    const auto first = std::find_if_not(m_subtitles.cbegin(), m_subtitles.cend(), ofAddon);
    return first == m_subtitles.cend() ? -1 : int(first - m_subtitles.cbegin());
}

// Subtitles of add-ons, which can come while the video plays already: added
// beside its own, one of them shown when it is in the language looked for
// and the video has none in that.
void MpvPlayer::addLateSubtitles() {
#ifdef SCANCORE_HAVE_MPV
    if (!m_loaded || m_loadQueued || m_tracks.isEmpty() || !m_core->mpv)
        return;
    QList<QVariantMap> more;
    for (const auto &value : std::as_const(m_subtitles))
        if (const auto t = value.toMap(); ofAddon(t) && !m_lateSubtitles.contains(t.value("url").toString()))
            more.append(t);
    if (more.isEmpty())
        return;
    int shown = -1;
    const bool open = !m_subtitleByHand && m_ownSubtitle.isEmpty() && m_subtitleChoice != QLatin1String("off") && !m_options.contains(QLatin1String("sid"));
    const auto has = [this](const QString &wish) {
        return std::any_of(m_tracks.cbegin(), m_tracks.cend(), [&](const QVariant &value) {
            const auto t = value.toMap();
            return t.value("type") == QLatin1String("sub")
                && (subtitleFit(wish, t.value("title").toString()) > 0 || subtitleFit(wish, t.value("lang").toString()) > 0);
        });
    };
    for (const auto &wish : open ? subtitleWishes(m_subtitleChoice) : QStringList()) {
        if (shown >= 0 || has(wish))
            break;
        const auto it = std::find_if(more.cbegin(), more.cend(), [&](const QVariantMap &t) { return subtitleFit(wish, t.value("lang").toString()) > 0; });
        if (it != more.cend())
            shown = int(it - more.cbegin());
    }
    for (int i = 0; i < more.size(); ++i) {
        const auto url = more[i].value("url").toString(), lang = more[i].value("lang").toString();
        m_lateSubtitles.append(url);
        command(m_core->mpv, {QStringLiteral("sub-add"), url, i == shown ? QStringLiteral("select") : QStringLiteral("auto"), lang, lang});
    }
#endif
}

void MpvPlayer::pickSubtitle() {
#ifdef SCANCORE_HAVE_MPV
    // Subtitle files of the source's own are picked as they are added.
    if (!m_subtitlePending || !std::all_of(m_subtitles.cbegin(), m_subtitles.cend(), ofAddon) || !m_ownSubtitle.isEmpty() ||
        m_options.contains(QLatin1String("sid")) || !m_core->mpv) {
        m_subtitlePending = false;
        return;
    }
    QList<QVariantMap> subs;
    for (const auto &t : std::as_const(m_tracks))
        if (t.toMap().value("type") == QLatin1String("sub"))
            subs.append(t.toMap());
    if (subs.isEmpty())
        return;
    m_subtitlePending = false;
    if (m_subtitleChoice == QLatin1String("off"))
        return; // "sid" is "no" from the start.
    for (const auto &wish : subtitleWishes(m_subtitleChoice)) {
        int best = 0, bestFit = 0;
        for (const auto &t : std::as_const(subs)) {
            const int fit = std::max(subtitleFit(wish, t.value("title").toString()), subtitleFit(wish, t.value("lang").toString()));
            if (fit > bestFit) {
                best = t.value("id").toInt();
                bestFit = fit;
            }
        }
        if (best <= 0)
            continue;
        for (const auto &t : std::as_const(subs))
            if (t.value("id").toInt() == best && t.value("selected").toBool())
                return;
        setString(m_core->mpv, "sid", QString::number(best));
        return;
    }
#endif
}

// The second language, once the first is known: never the first's own.
void MpvPlayer::pickSecondSubtitle() {
#ifdef SCANCORE_HAVE_MPV
    if (!m_secondPending || !m_core->mpv)
        return;
    if (m_secondSubtitle.isEmpty()) {
        m_secondPending = false;
        return;
    }
    const auto fits = [&](const QVariantMap &t) {
        return std::max(subtitleFit(m_secondSubtitle, t.value("title").toString()), subtitleFit(m_secondSubtitle, t.value("lang").toString()));
    };
    int best = 0, bestFit = 0;
    bool first = false;
    for (const auto &value : std::as_const(m_tracks)) {
        const auto t = value.toMap();
        if (t.value("type") != QLatin1String("sub"))
            continue;
        const int fit = fits(t);
        if (t.value("selected").toBool()) {
            first = true;
            if (fit >= 2)
                return;
        } else if (fit > bestFit) {
            best = t.value("id").toInt();
            bestFit = fit;
        }
    }
    if (best > 0 && first)
        setTrack(QStringLiteral("second"), best);
#endif
}

void MpvPlayer::addOwnSubtitle() {
#ifdef SCANCORE_HAVE_MPV
    if (m_ownSubtitle.isEmpty() || !m_core->mpv)
        return;
    const auto name = QFileInfo(m_ownSubtitle).completeBaseName();
    command(m_core->mpv, {QStringLiteral("sub-add"), inUtf8(m_ownSubtitle, contentLanguage()), QStringLiteral("select"), name});
#endif
}

void MpvPlayer::setOwnSubtitle(const QString &file) {
    if (file == m_ownSubtitle)
        return;
    m_ownSubtitle = file;
    emit ownSubtitleChanged();
    if (m_loaded)
        addOwnSubtitle();
}

void MpvPlayer::setSecondSubtitle(const QString &choice) {
    if (choice == m_secondSubtitle)
        return;
    m_secondSubtitle = choice;
    emit secondSubtitleChanged();
}

void MpvPlayer::setSecondPosition(int position) {
    position = std::clamp(position, 0, 100);
    if (position == m_secondPosition)
        return;
    m_secondPosition = position;
    emit secondPositionChanged();
#ifdef SCANCORE_HAVE_MPV
    if (m_core->mpv) {
        qint64 value = position;
        mpv_set_property_async(m_core->mpv, 0, "secondary-sub-pos", MPV_FORMAT_INT64, &value);
    }
#endif
}

QString MpvPlayer::subtitleFile(const QUrl &url) const {
    if (url.isLocalFile())
        return url.toLocalFile();
#ifdef Q_OS_ANDROID
    // An address only its provider knows: a copy with the file's own name,
    // as the kind of subtitles and the list go by it.
    QFile given(url.toString(QUrl::FullyEncoded));
    if (!given.open(QIODevice::ReadOnly) || given.size() > 20 * 1024 * 1024)
        return {};
    const auto dir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/subtitles");
    QDir().mkpath(dir);
    auto name = local::nameOf(given.fileName());
    name.remove(QRegularExpression(QStringLiteral(R"([/\\:*?"<>|])")));
    QFile copy(dir + QLatin1Char('/') + (name.isEmpty() ? QStringLiteral("subtitles.srt") : name));
    if (!copy.open(QIODevice::WriteOnly) || copy.write(given.readAll()) <= 0)
        return {};
    return copy.fileName();
#else
    return {};
#endif
}

void MpvPlayer::pickVariant() {
    if (!m_variantPending || m_options.contains(QLatin1String("vid")))
        return;
    QList<QPair<int, int>> variants; // height, id
    for (const auto &t : std::as_const(m_tracks)) {
        const auto m = t.toMap();
        if (m.value("type") == QLatin1String("video") && m.value("height").toInt() > 0)
            variants.append({m.value("height").toInt(), m.value("id").toInt()});
    }
    if (variants.isEmpty())
        return;
    // The tracks are known now; later changes are the viewer's own picks.
    m_variantPending = false;
    // (Too slow for more a moment ago: the next episode starts there too.)
    const bool slow = m_adapts && m_loweredTo > 0 && m_loweredAt.isValid() && m_loweredAt.elapsed() < 15 * 60 * 1000;
    const int most = !slow ? m_preferredHeight : m_preferredHeight > 0 ? std::min(m_preferredHeight, m_loweredTo) : m_loweredTo;
    if (most <= 0 || variants.size() < 2)
        return;
    std::sort(variants.begin(), variants.end());
    auto pick = variants.first();
    for (const auto &v : std::as_const(variants))
        if (v.first <= most)
            pick = v;
    for (const auto &t : std::as_const(m_tracks)) {
        const auto m = t.toMap();
        if (m.value("type") == QLatin1String("video") && m.value("selected").toBool() && m.value("id").toInt() == pick.second)
            return;
    }
    showVariant(pick.second);
}

void MpvPlayer::showVariant(int id) {
    const bool byHand = m_variantByHand;
    setTrack(QStringLiteral("video"), id);
    m_variantByHand = byHand;
}

void MpvPlayer::setAdapts(bool adapts) {
    if (adapts == m_adapts)
        return;
    m_adapts = adapts;
    emit adaptsChanged();
}

void MpvPlayer::stalled() {
    // (Just begun, or just jumped: it always waits a little there.)
    if (!m_loaded || m_seeking || m_loadQueued || !m_calm.isValid() || m_calm.elapsed() < 8000)
        return;
    const bool again = m_stalledAt.isValid() && m_stalledAt.elapsed() < 2 * 60 * 1000;
    m_stalledAt.start();
    if (again)
        goLower();
}

void MpvPlayer::goLower() {
    if (!m_adapts || m_variantByHand || m_options.contains(QLatin1String("vid")) || !m_source.startsWith(QLatin1String("http")))
        return;
    m_stalledAt.invalidate();
    m_calm.start();
    // The next one down: less tall, or as tall and lighter by a quarter.
    QVariantMap now, next;
    for (const auto &value : std::as_const(m_tracks))
        if (const auto t = value.toMap(); t.value("type") == QLatin1String("video") && t.value("selected").toBool())
            now = t;
    const int height = now.value("height").toInt();
    const auto rate = now.value("bitrate").toDouble();
    for (const auto &value : std::as_const(m_tracks)) {
        const auto t = value.toMap();
        const int h = t.value("height").toInt();
        const auto r = t.value("bitrate").toDouble();
        if (t.value("type") != QLatin1String("video") || h <= 0 || !(h < height || (h == height && r > 0 && r < rate * 0.75)))
            continue;
        const int best = next.value("height").toInt();
        if (h > best || (h == best && r > next.value("bitrate").toDouble()))
            next = t;
    }
    if (next.isEmpty()) {
        emit slowed(0);
        return;
    }
    m_loweredTo = next.value("height").toInt();
    m_loweredAt.start();
    qInfo("mpv: too little comes in for %dp, going on in %dp", height, m_loweredTo);
    showVariant(next.value("id").toInt());
    emit slowed(m_loweredTo);
}

void MpvPlayer::askFacts() {
#ifdef SCANCORE_HAVE_MPV
    if (!m_core->mpv || !m_loaded)
        return;
    for (size_t i = 0; i < std::size(kFacts); ++i)
        mpv_get_property_async(m_core->mpv, FactReplies + i, kFacts[i], MPV_FORMAT_NODE);
#endif
}

void MpvPlayer::heardFact(int which, const QVariant &value) {
#ifdef SCANCORE_HAVE_MPV
    if (which == 0)
        m_factsComing.clear();
    if (which >= int(std::size(kFacts)))
        return;
    m_factsComing.insert(QString::fromLatin1(kFacts[which]), value);
    if (which + 1 < int(std::size(kFacts)))
        return;
    QVariantMap out;
    const auto keep = [&out](const char *name, const QVariant &v) {
        if (v.isValid() && v != QVariant(0) && !v.toString().isEmpty())
            out.insert(QString::fromLatin1(name), v);
    };
    const auto of = [this](const char *name) { return m_factsComing.value(QString::fromLatin1(name)); };
    const auto video = of("video-params").toMap(), audio = of("audio-params").toMap();
    keep("width", video.value("w"));
    keep("height", video.value("h"));
    const auto curve = video.value("gamma").toString();
    keep("hdr", curve == QLatin1String("pq") ? QStringLiteral("HDR") : curve == QLatin1String("hlg") ? QStringLiteral("HLG") : QString());
    keep("fps", of("container-fps"));
    keep("bitrate", of("video-bitrate"));
    keep("rate", audio.value("samplerate"));
    keep("channels", audio.value("channel-count"));
    keep("audioBitrate", of("audio-bitrate"));
    // (None is something to say too.)
    out.insert("late", of("frame-drop-count").toLongLong());
    out.insert("dropped", of("decoder-frame-drop-count").toLongLong());
    for (const auto &item : std::as_const(m_tracks))
        if (const auto t = item.toMap(); t.value("selected").toBool())
            keep(t.value("type") == QLatin1String("video") ? "codec" : t.value("type") == QLatin1String("audio") ? "audio" : "subtitles", t.value("codec"));
    if (out == m_facts)
        return;
    m_facts = out;
    emit factsChanged();
#else
    Q_UNUSED(which)
    Q_UNUSED(value)
#endif
}

} // namespace sc
