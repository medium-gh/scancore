#include "OnDevice.h"

#include "Archive.h"
#include "LocalOcr.h"
#include "LocalUpscale.h"
#include "core/Http.h"
#include "core/Task.h"
#include "core/translation/Languages.h"
#include "core/translation/LocalMt.h"
#include "core/translation/Onnx.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QMutex>
#include <QRegularExpression>
#include <QSet>
#include <QStandardPaths>
#include <QSysInfo>

#include <memory>
#include <optional>

namespace sc {

namespace {

using translation::baseOf;
using translation::canonical;

// ONNX Runtime 1.31.0 for each computer: the one library, fetched alone
// (a range) out of Microsoft's own package — the NuGet package on
// nuget.org for computers, the AAR on Maven Central for Android — and
// checked against its sum here. (Microsoft's GitHub releases, where it
// came from before, are gone.)
struct Runtime {
    const char *package = nullptr;
    // The library's entry in the package (a zip): where its local header
    // starts and how long it is, compressed and not (0 when not known).
    const char *entry = nullptr;
    qint64 offset = 0;
    qint64 compressed = 0;
    qint64 size = 0;
    const char *sha256 = nullptr;
    // Where it is kept, under runtime/.
    const char *library = nullptr;
};
constexpr auto kRuntimeVersion = "1.31.0";
constexpr auto kNuget = "https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/1.31.0/microsoft.ml.onnxruntime.1.31.0.nupkg";
[[maybe_unused]] constexpr auto kMaven =
    "https://repo1.maven.org/maven2/com/microsoft/onnxruntime/onnxruntime-android/1.31.0/onnxruntime-android-1.31.0.aar";
#if defined(Q_OS_ANDROID)
// An ARM build run by an Intel or AMD processor's ARM translation (Android
// emulators on a PC, Chromebooks): ONNX Runtime finds no ARM processor
// there and crashes as it starts, so its models are not offered.
bool armTranslated() {
    static const bool translated = [] {
        const auto cpu = QSysInfo::buildCpuArchitecture();
        if (!cpu.startsWith(QLatin1String("arm")))
            return false;
        QFile info(QStringLiteral("/proc/cpuinfo"));
        if (!info.open(QIODevice::ReadOnly))
            return false;
        const auto text = info.readAll();
        return text.contains("vendor_id") || text.contains("GenuineIntel") || text.contains("AuthenticAMD");
    }();
    return translated;
}
#endif

Runtime runtimeBuild() {
    // The processor the app was built for (an x64 build on an ARM PC runs
    // as x64 and needs the x64 library).
    const auto cpu = QSysInfo::buildCpuArchitecture();
#if defined(Q_OS_ANDROID)
    if (armTranslated())
        return {};
    // onnxruntime-android-1.31.0.aar (55 MB): only this phone's library
    // comes, 11 to 15 MB.
    if (cpu == QLatin1String("arm64"))
        return {kMaven, "jni/arm64-v8a/libonnxruntime.so", 353648, 12887720, 0,
                "8005a741e57117b4d7b476417706c0e9af13cf1b89db47e60f0cbc56e1af91e0", "lib/libonnxruntime.so"};
    if (cpu == QLatin1String("arm"))
        return {kMaven, "jni/armeabi-v7a/libonnxruntime.so", 13277471, 11639973, 0,
                "2a63f9a56b211511209dbf4b5bc143f18d0b365977dd7a0afd57d95c85479af6", "lib/libonnxruntime.so"};
    if (cpu == QLatin1String("x86_64"))
        return {kMaven, "jni/x86_64/libonnxruntime.so", 40108685, 14993057, 0,
                "068896846a7fe679cf780c1c532745286d9ef2e469f3dbde5bb9cf2c02095b18", "lib/libonnxruntime.so"};
#elif defined(Q_OS_WIN)
    // microsoft.ml.onnxruntime.1.31.0.nupkg (160 MB): 6 MB of it.
    if (cpu == QLatin1String("x86_64"))
        return {kNuget, "runtimes/win-x64/native/onnxruntime.dll", 152948620, 6331918, 17253176,
                "0c42dc4e278f0968fdf9ebf1b1e54a74c657a9942e70803e453c91993451cf4c", "lib/onnxruntime.dll"};
    if (cpu == QLatin1String("arm64"))
        return {kNuget, "runtimes/win-arm64/native/onnxruntime.dll", 146627738, 6307983, 17507640,
                "b6da671624bce049c13c34a3b48b7ddfd1b521dbf07d20e83ff9af4441110641", "lib/onnxruntime.dll"};
#elif defined(Q_OS_MACOS)
    if (cpu == QLatin1String("arm64"))
        return {kNuget, "runtimes/osx-arm64/native/libonnxruntime.dylib", 134061396, 12566266, 44830288,
                "83973572676032b4ba9418afed0b51f45599d35bb4e4628ca8ae1954c8362e31", "lib/libonnxruntime.dylib"};
#elif defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID)
    if (cpu == QLatin1String("x86_64"))
        return {kNuget, "runtimes/linux-x64/native/libonnxruntime.so", 122902757, 11156796, 29345384,
                "469849977cb60744ea160927e1a3a0643fd4c55c0aff743251c6d293402e334e", "lib/libonnxruntime.so"};
    if (cpu == QLatin1String("arm64"))
        return {kNuget, "runtimes/linux-arm64/native/libonnxruntime.so", 112816815, 10083753, 25266408,
                "595c7f7a6775f5c7b3d567c3ed94c04f722092575abcc092560f5208a54daf99", "lib/libonnxruntime.so"};
#endif
    Q_UNUSED(cpu)
    return {};
}

// PaddleOCR's models (official ONNX exports): one finds text, one per
// script reads it. Sizes in MB.
struct Model {
    const char *name;
    const char *repo;
    const char *revision;
    const char *sha256;
    int size;
};
constexpr Model kDetector{"det", "PaddlePaddle/PP-OCRv5_mobile_det_onnx", "e6f4fa85f00e168c862bc462aebca69eef9b3d3d",
                          "a431985659dc921974177a95adcfbb90fd9e51989a5e04d70d0b75f597b6e61d", 5};
constexpr Model kReaders[]{
    {"korean", "PaddlePaddle/korean_PP-OCRv5_mobile_rec_onnx", "5c6f574b8e2230adf4287b33e736d71b9fabd28e",
     "92f0b7785e64fc9090106a241cf4c1eb97472824558272751b88a2a4476d3a08", 14},
    {"cjk", "PaddlePaddle/PP-OCRv5_mobile_rec_onnx", "ed152b8b495f84de93cda5709d768548a9127622",
     "da72dc72ca4dc220df0dfde68c1dedc31c58d3e76a25871122e5056227d50092", 17},
    {"latin", "PaddlePaddle/latin_PP-OCRv5_mobile_rec_onnx", "89d3a50e2c27e2e7cceeab0e944c25c807d5db4f",
     "7888113072263cb471b93f66dd5e2ad70548dc526fa1ace760d0d973dd121498", 8},
    {"eslav", "PaddlePaddle/eslav_PP-OCRv5_mobile_rec_onnx", "9a32171fc5718746875e1a261818884517975013",
     "b3018ef2b09a0250b6e0c8e871c927098363e5fd4df890cc68e8358eb0aaf1bd", 8},
    {"cyrillic", "PaddlePaddle/cyrillic_PP-OCRv5_mobile_rec_onnx", "2cef88145434beb8afa9dd82d77d799eb1ad7b29",
     "5371ee1ddaa7983cc62d0818d99e982b6804638c85e4f960d59a574094e172e5", 8},
    {"arabic", "PaddlePaddle/arabic_PP-OCRv5_mobile_rec_onnx", "14aaedcd75825982689ecf5cd64ab33ee083215a",
     "799113ebf267fbe742deb99eb36e8d42c9ddc5291ceacf92add41b4d52a59110", 8},
    {"thai", "PaddlePaddle/th_PP-OCRv5_mobile_rec_onnx", "1d4adbbafb1034a2fd6618498575b81ea7b69f69",
     "27618be66018f8598ac0a526a593f9f1cebf794e7eded93428e8fb016e537f5f", 8},
    {"devanagari", "PaddlePaddle/devanagari_PP-OCRv5_mobile_rec_onnx", "251aec19e36739540d35e2cc943f6aa7503b98e5",
     "cb789212ce96c69d3e74728ae4309d179281d68cb3945d0616b67cafab41c986", 8},
};

// waifu2x's CUNet "art" model, 2x with light noise removal (nunif, MIT),
// as deepghs exports it to ONNX.
constexpr auto kUpscalerPath = "20250502/onnx_models/cunet/art/noise1_scale2x.onnx";
constexpr Model kUpscaler{"waifu2x", "deepghs/waifu2x_onnx", "333b95cc88a6a9f39abb6426ab580f0d673f1185",
                          "8676098939edfb0fc7d7a40839ec650ba9412229f703a9eb04d8ed521938f824", 5};

// The text reader for a language's pages (a base code).
QString scriptOf(const QString &language) {
    static const QHash<QString, QString> scripts{
        {"ko", "korean"}, {"ja", "cjk"}, {"zh", "cjk"}, {"en", "cjk"}, {"ru", "eslav"}, {"uk", "eslav"}, {"be", "eslav"},
        {"bg", "cyrillic"}, {"sr", "cyrillic"}, {"mk", "cyrillic"}, {"ar", "arabic"}, {"fa", "arabic"}, {"ur", "arabic"},
        {"th", "thai"}, {"hi", "devanagari"}, {"mr", "devanagari"}, {"ne", "devanagari"}};
    static const QStringList latin{"es", "fr", "de", "it", "pt", "id", "tr", "pl", "nl", "vi", "af", "cs", "da", "et", "fi", "hu", "sv",
                                   "sw", "xh", "ro", "fil", "ms", "hr", "sk", "sl", "lt", "lv", "no", "ca", "gl", "cy", "ga", "is", "sq"};
    if (scripts.contains(language))
        return scripts.value(language);
    return latin.contains(language) ? QStringLiteral("latin") : QString();
}

const Model *reader(const QString &script) {
    for (const auto &m : kReaders)
        if (script == QLatin1String(m.name))
            return &m;
    return nullptr;
}

// Opus-MT models in ONNX (Xenova's exports of Helsinki-NLP's), each at a
// pinned commit. Sizes in MB (the quantized encoder and decoder, and the
// tokenizer).
struct Pair {
    const char *pair;
    const char *revision;
    int size;
};
constexpr Pair kPairs[]{
    {"af-en", "0eba4e40af86c6ad316a58fc9a7ed1134b05fd90", 110},
    {"ar-en", "09c7556866400dcc53562ba8d7035119e7d9a2c1", 117},
    {"cs-en", "c9f7336d1cf49ba5b7a412cba3b86999fa781716", 116},
    {"da-en", "6496d5e47a016552357be8f06294096609256ac4", 112},
    {"de-en", "399dfd68706739fffd503f876093e455ae268a06", 111},
    {"en-af", "3d48312617d092d77cb5aef9f9e9636ad639dd8d", 110},
    {"en-ar", "034a684356c19021a187cda4d7f823298b913921", 117},
    {"en-cs", "ed163ca109a93297e2f055eb3397bd33230141ad", 116},
    {"en-da", "33862dc071a5cc43e821e60742553c501c587e77", 112},
    {"en-de", "1ca130c44c4c5441ef16d48aae521a424ab644f7", 111},
    {"en-es", "4b002a4c7edd54a7ced58877258b87f7efd3f892", 119},
    {"en-fi", "4e5799273dbd7cce94c1e99cc9d3acb9f191b8eb", 119},
    {"en-fr", "28726206f80896b90035bd99cccd5cc1e151f916", 112},
    {"en-hi", "7aad72006a1588a9c3485ed6203aed99eebbc872", 116},
    {"en-hu", "1b7df958c1bd8f094eff1ce76d536468923ed7e3", 116},
    {"en-id", "b3b41f654c2fb3286d007dee1da7b0f47fd27d82", 107},
    {"en-it", "075406e3c8c2c30634d4a1bd8f00c21d9e162011", 136},
    {"en-nl", "c3a0541231a7329b4492809fc2bd7ab7d2ceb0bc", 121},
    {"en-ro", "3d816891778276930df2a45cbfb70689b3fe8981", 112},
    {"en-ru", "e050376e960175e8ddc5cff85025dc8436cddd68", 117},
    {"en-sv", "33d522d806c041cdebecd549c558d22a2b9b4ea4", 109},
    {"en-uk", "e6ca587292984b343fd829b6430ed55858496525", 116},
    {"en-vi", "30bcd461c0d7338ad106b36314d3eedc2d4e998c", 106},
    {"en-xh", "1ab9c4f4400ea4805f220ff5d551d3d0169b7a96", 114},
    {"en-zh", "046f55aec303cdee3e0318604406d4df20f1e8ea", 119},
    {"es-en", "eadfd7c658a9d8929ac3b8e996b68a68e2c7d480", 119},
    {"et-en", "58104952b730220eb7a9cdbbe19533a064f40dc0", 112},
    {"fi-en", "a623e4812687be788e3ab720c8a950ab64704793", 113},
    {"fr-en", "6b166a182780e118c997879d0ad5be4b53671644", 112},
    {"hi-en", "99853100ed9d932987a6816e8cf7b1b6742a6116", 115},
    {"hu-en", "c9e8a7617fb4cb4fca3785c5bb22cfe457cde00b", 116},
    {"id-en", "c38ef36c843b71177da903442835c3c870975fd6", 107},
    {"it-en", "fd0b89b9c052adc1f2f64152f555aa17353728be", 136},
    {"ja-en", "1a906cfaaf7c8f4193f67f5885c082aa6dbd9d16", 114},
    {"ko-en", "d9fa1ac6008242100fecb4fff9b0a5917a1be81f", 119},
    {"nl-en", "82c42d95d1508037cbe7172d85fd4e940a2f3584", 121},
    {"pl-en", "aeaf0e003b045248c28a559a5ce6027b54ebdaba", 117},
    {"ru-en", "afe8c6c738ec81b6d033fd8f44f9678a639a7c67", 117},
    {"sv-en", "63a40256869b6a2b29a84e47aa7f03524fa5f3a2", 109},
    {"th-en", "7f0406b972f742985cfbe3be8f61dead9f1bc0e3", 116},
    {"tr-en", "78247f41f354af036d24e6f0f8a3d02c6806f96e", 116},
    {"uk-en", "b2ad6afa424aaeff8913ff350860b7a7b7c0a607", 116},
    {"vi-en", "541dfd72ec07e8f1563795e0224408ad8d729e80", 106},
    {"xh-en", "f2950c1503ae17ba532ea858914ea13838bc2ab1", 114},
    {"zh-en", "39d480d52a9ea3065a1f117adfe4dbc55de10e6f", 119},
};

// M2M-100 (418M, quantized; Xenova's export of Meta's model, MIT): any of
// a hundred languages into any other, for what Opus-MT has no model for.
// About 640 MB, once for every language. Not on phones: Android's own
// translator does those languages there, and the download is too big for
// a phone's memory.
constexpr auto kM2mRepo = "Xenova/m2m100_418M";
constexpr auto kM2mRevision = "9c374f0b7aca709787cea97b047bfbbd1559d177";
constexpr int kM2mSize = 640;
bool m2mAvailable() {
#ifdef Q_OS_ANDROID
    return false;
#else
    return true;
#endif
}

const Pair *pairOf(const QString &from, const QString &to) {
    const auto key = from + QLatin1Char('-') + to;
    for (const auto &p : kPairs)
        if (key == QLatin1String(p.pair))
            return &p;
    return nullptr;
}

// Development hook: SCANCORE_ONDEVICE_ROOT keeps the downloads in another
// folder (a test profile's in the build tree).
QString root() {
    const auto own = qEnvironmentVariable("SCANCORE_ONDEVICE_ROOT");
    return own.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/on-device") : own;
}
QString runtimeDir() { return root() + QStringLiteral("/runtime"); }
QString ocrDir() { return root() + QStringLiteral("/ocr"); }
QString pairDir(const char *pair) { return root() + QStringLiteral("/mt/") + QLatin1String(pair); }
QString m2mDir() { return root() + QStringLiteral("/mt/m2m100"); }

bool runtimeInstalled() {
    const auto build = runtimeBuild();
    QFile marker(runtimeDir() + QStringLiteral("/scancore-version.txt"));
    return build.library && QFileInfo::exists(runtimeDir() + QLatin1Char('/') + QLatin1String(build.library)) &&
           marker.open(QIODevice::ReadOnly) && marker.readAll().trimmed() == kRuntimeVersion;
}
QString upscalerFile() { return root() + QStringLiteral("/upscale/waifu2x.onnx"); }

bool detectorInstalled() { return QFileInfo::exists(ocrDir() + QStringLiteral("/det.onnx")); }
bool readerInstalled(const QString &script) {
    return !script.isEmpty() && QFileInfo::exists(ocrDir() + QLatin1Char('/') + script + QStringLiteral("/rec.onnx")) &&
           QFileInfo::exists(ocrDir() + QLatin1Char('/') + script + QStringLiteral("/chars.txt"));
}
bool pairInstalled(const Pair *p) { return p && QFileInfo::exists(pairDir(p->pair) + QStringLiteral("/decoder.onnx")); }
bool m2mInstalled() { return m2mAvailable() && QFileInfo::exists(m2mDir() + QStringLiteral("/decoder.onnx")); }

// A way from one language into another: Opus-MT (one model, or two
// through English), or M2M-100.
struct Route {
    QList<const Pair *> pairs;
    bool m2m = false;

    bool installed() const {
        if (m2m)
            return m2mInstalled();
        for (const auto *p : pairs)
            if (!pairInstalled(p))
                return false;
        return true;
    }
    int missing() const {
        if (m2m)
            return m2mInstalled() ? 0 : kM2mSize;
        int size = 0;
        for (const auto *p : pairs)
            size += pairInstalled(p) ? 0 : p->size;
        return size;
    }
};

// The ways from `from` (a base code) into `to` (canonical), best first:
// Opus-MT's own model, Opus-MT through English, M2M-100.
QList<Route> routes(const QString &from, const QString &to) {
    const auto target = baseOf(to);
    QList<Route> out;
    if (from.isEmpty() || target.isEmpty() || translation::sameLanguage(from, to))
        return out;
    if (const auto *direct = pairOf(from, target))
        out.append({{direct}, false});
    if (from != QLatin1String("en") && target != QLatin1String("en"))
        if (const auto *first = pairOf(from, QStringLiteral("en")), *second = pairOf(QStringLiteral("en"), target); first && second)
            out.append({{first, second}, false});
    if (m2mAvailable() && !translation::M2m100::codeFor(from).isEmpty() && !translation::M2m100::codeFor(to).isEmpty())
        out.append({{}, true});
    return out;
}

// The way used: the best one there is, else none.
std::optional<Route> installedRoute(const QString &from, const QString &to) {
    for (const auto &r : routes(from, to))
        if (r.installed())
            return r;
    return std::nullopt;
}

// The way to download: the least to fetch (Opus-MT before M2M-100 when
// they are alike).
std::optional<Route> cheapestRoute(const QString &from, const QString &to) {
    std::optional<Route> best;
    for (const auto &r : routes(from, to))
        if (!best || r.missing() < best->missing())
            best = r;
    return best;
}

// The way a language is downloaded for: a model of its own into the target
// when there is one (it translates better than going through English or
// the many-language model), else one already there, else the least to
// fetch.
std::optional<Route> chosenRoute(const QString &from, const QString &to) {
    const auto all = routes(from, to);
    if (!all.isEmpty() && !all.first().m2m && all.first().pairs.size() == 1)
        return all.first();
    if (const auto installed = installedRoute(from, to))
        return installed;
    return cheapestRoute(from, to);
}

bool languageInstalled(const QString &language, const QString &target) {
    if (!runtimeInstalled() || !detectorInstalled() || !readerInstalled(scriptOf(language)))
        return false;
    return installedRoute(language, target).has_value();
}

// Downloaded as well as it can be: by the way it is downloaded for.
bool languageComplete(const QString &language, const QString &target) {
    const auto route = chosenRoute(language, target);
    return languageInstalled(language, target) && route && route->installed();
}

QString englishName(const QString &code) {
    const auto c = canonical(code);
    if (c == QLatin1String("zh-Hant"))
        return QStringLiteral("Chinese (Traditional)");
    const QLocale locale(QString(c).replace(QLatin1Char('-'), QLatin1Char('_')));
    return locale.language() == QLocale::C ? c : QLocale::languageToString(locale.language());
}

void report(const QString &status) { Task::report(QVariantMap{{"status", status}}); }

QByteArray fetch(const QString &url, qint64 maxBytes, const QString &what) {
    Request request;
    request.url = QUrl(url);
    request.timeoutMs = 900000;
    request.maxBytes = maxBytes;
    const auto response = Http::send(request);
    if (!response.ok())
        throw Error(QStringLiteral("%1 could not be downloaded (HTTP %2).").arg(what).arg(response.status), response.status);
    return response.body;
}

void save(const QString &path, const QByteArray &data) {
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile out(path + QStringLiteral(".part"));
    if (!out.open(QIODevice::WriteOnly) || out.write(data) != data.size())
        throw Error(QStringLiteral("Could not write to the app data folder."));
    out.close();
    QFile::remove(path);
    if (!QFile::rename(path + QStringLiteral(".part"), path))
        throw Error(QStringLiteral("Could not write to the app data folder."));
}

void checkSha(const QByteArray &data, const QString &expected) {
    if (QCryptographicHash::hash(data, QCryptographicHash::Sha256).toHex() != expected.toLatin1())
        throw Error(QStringLiteral("The download was damaged. Try again."));
}

void installRuntime() {
    const auto build = runtimeBuild();
    if (!build.package)
        throw Error(QStringLiteral("Translating on the computer is not available for this computer."));
    report(QStringLiteral("Downloading ONNX Runtime (about %1 MB)…").arg(std::max<qint64>(1, build.compressed / (1024 * 1024))));
    // The library's entry alone: its local header (30 bytes, its name, and
    // room for an extra field), then its data.
    Request request;
    request.url = QUrl(QLatin1String(build.package));
    const qint64 headerRoom = 30 + 512;
    request.headers.append(QPair<QByteArray, QByteArray>(
        "Range", QStringLiteral("bytes=%1-%2").arg(build.offset).arg(build.offset + headerRoom + build.compressed - 1).toLatin1()));
    request.timeoutMs = 900000;
    request.maxBytes = headerRoom + build.compressed + 1024;
    const auto response = Http::send(request);
    if (response.status != 206)
        throw Error(QStringLiteral("ONNX Runtime could not be downloaded (HTTP %1).").arg(response.status), response.status);
    report(QStringLiteral("Unpacking…"));
    const auto library = archive::zipEntry(response.body, build.entry, build.compressed, build.size);
    checkSha(library, QLatin1String(build.sha256));
    const auto staging = runtimeDir() + QStringLiteral(".new");
    QDir(staging).removeRecursively();
    save(staging + QLatin1Char('/') + QLatin1String(build.library), library);
    save(staging + QStringLiteral("/scancore-version.txt"), kRuntimeVersion);
    QDir(runtimeDir()).removeRecursively();
    if (!QDir().rename(staging, runtimeDir()))
        throw Error(QStringLiteral("ONNX Runtime could not be installed."));
}

QString hf(const char *repo, const char *revision, const QString &path) {
    return QStringLiteral("https://huggingface.co/%1/resolve/%2/%3").arg(QLatin1String(repo), QLatin1String(revision), path);
}

void installModel(const Model &model, const QString &dir, bool characters) {
    report(QStringLiteral("Downloading the text reader (%1 MB)…").arg(model.size));
    const auto onnx = fetch(hf(model.repo, model.revision, QStringLiteral("inference.onnx")), 100LL * 1024 * 1024, QStringLiteral("The text reader"));
    checkSha(onnx, QLatin1String(model.sha256));
    if (characters) {
        // The characters it reads, from its settings, one a line.
        const auto yaml = fetch(hf(model.repo, model.revision, QStringLiteral("inference.yml")), 8LL * 1024 * 1024, QStringLiteral("The text reader"));
        const auto list = translation::charactersFromYaml(yaml);
        if (list.size() < 10)
            throw Error(QStringLiteral("The text reader's characters could not be read."));
        save(dir + QStringLiteral("/chars.txt"), list.join(QLatin1Char('\n')).toUtf8() + '\n');
    }
    save(dir + QLatin1Char('/') + (characters ? QStringLiteral("rec.onnx") : QStringLiteral("det.onnx")), onnx);
}

// A translation model's files from Hugging Face at a pinned revision, the
// large ones checked against the sums that revision lists. The decoder
// comes last: a model is there when its decoder is.
void installRepo(const QString &repo, const char *revision, const QList<QPair<QString, QString>> &files, const QString &dir, const QString &what,
                 int size) {
    report(QStringLiteral("Downloading %1 (%2 MB)…").arg(what).arg(size));
    QHash<QString, QString> sums;
    const auto listing = Http::getJson(QUrl(QStringLiteral("https://huggingface.co/api/models/%1/revision/%2?blobs=true").arg(repo, QLatin1String(revision))), {}, 30000);
    for (const auto &v : listing.object().value(QStringLiteral("siblings")).toArray()) {
        const auto o = v.toObject();
        const auto sha = o.value(QStringLiteral("lfs")).toObject().value(QStringLiteral("sha256")).toString();
        if (!sha.isEmpty())
            sums.insert(o.value(QStringLiteral("rfilename")).toString(), sha);
    }
    const auto repoUtf8 = repo.toUtf8();
    for (const auto &[from, to] : files) {
        const auto data = fetch(hf(repoUtf8.constData(), revision, from), 600LL * 1024 * 1024, QStringLiteral("The translation model"));
        if (from.endsWith(QLatin1String(".onnx"))) {
            if (!sums.contains(from))
                throw Error(QStringLiteral("The translation model could not be checked."));
            checkSha(data, sums.value(from));
        }
        save(dir + QLatin1Char('/') + to, data);
    }
}

void installPair(const Pair &pair) {
    installRepo(QStringLiteral("Xenova/opus-mt-") + QLatin1String(pair.pair), pair.revision,
                {{"config.json", "config.json"},
                 {"tokenizer.json", "tokenizer.json"},
                 {"onnx/encoder_model_quantized.onnx", "encoder.onnx"},
                 {"onnx/decoder_model_quantized.onnx", "decoder.onnx"}},
                pairDir(pair.pair), QStringLiteral("the %1 model").arg(QLatin1String(pair.pair)), pair.size);
}

void installM2m() {
    // The merged decoder, with its cache: each word read once.
    installRepo(QLatin1String(kM2mRepo), kM2mRevision,
                {{"config.json", "config.json"},
                 {"tokenizer.json", "tokenizer.json"},
                 {"onnx/encoder_model_quantized.onnx", "encoder.onnx"},
                 {"onnx/decoder_model_merged_quantized.onnx", "decoder.onnx"}},
                m2mDir(), QStringLiteral("the many-language model"), kM2mSize);
}

// Models in use, loaded once (a second or so each).
QMutex g_mutex;
QHash<QString, std::shared_ptr<translation::LocalOcr>> g_readers;
QHash<QString, std::shared_ptr<translation::Marian>> g_models;
std::shared_ptr<translation::M2m100> g_m2m;

bool loadRuntime() {
    if (onnx::loaded())
        return true;
    const auto build = runtimeBuild();
    if (!build.library || !runtimeInstalled())
        return false;
    QString error;
    if (!onnx::load(runtimeDir() + QLatin1Char('/') + QLatin1String(build.library), &error))
        throw Error(QStringLiteral("ONNX Runtime could not start: %1").arg(error));
    return true;
}

std::shared_ptr<translation::LocalOcr> readerFor(const QString &script) {
    QMutexLocker lock(&g_mutex);
    if (auto found = g_readers.value(script))
        return found;
    if (!loadRuntime() || !detectorInstalled() || !readerInstalled(script))
        throw Error(QStringLiteral("Download this language in Settings → Reading → Translate on this computer."));
    const auto dir = ocrDir() + QLatin1Char('/') + script;
    auto made = std::make_shared<translation::LocalOcr>(ocrDir() + QStringLiteral("/det.onnx"), dir + QStringLiteral("/rec.onnx"), dir + QStringLiteral("/chars.txt"));
    g_readers.insert(script, made);
    return made;
}

std::shared_ptr<translation::Waifu2x> g_upscaler;

std::shared_ptr<translation::Waifu2x> upscalerNow() {
    QMutexLocker lock(&g_mutex);
    if (g_upscaler)
        return g_upscaler;
    if (!loadRuntime() || !QFileInfo::exists(upscalerFile()))
        throw Error(QStringLiteral("The upscaler is not installed."));
    g_upscaler = std::make_shared<translation::Waifu2x>(upscalerFile());
    return g_upscaler;
}

std::shared_ptr<translation::Marian> modelFor(const Pair *pair) {
    QMutexLocker lock(&g_mutex);
    const auto key = QLatin1String(pair->pair);
    if (auto found = g_models.value(key))
        return found;
    if (!loadRuntime() || !pairInstalled(pair))
        throw Error(QStringLiteral("Download this language in Settings → Reading → Translate on this computer."));
    auto made = std::make_shared<translation::Marian>(pairDir(pair->pair));
    g_models.insert(key, made);
    return made;
}

std::shared_ptr<translation::M2m100> m2mNow() {
    QMutexLocker lock(&g_mutex);
    if (g_m2m)
        return g_m2m;
    if (!loadRuntime() || !m2mInstalled())
        throw Error(QStringLiteral("Download this language in Settings → Reading → Translate on this computer."));
    g_m2m = std::make_shared<translation::M2m100>(m2mDir());
    return g_m2m;
}

QStringList installedScripts() {
    QStringList out;
    for (const auto &r : kReaders)
        if (readerInstalled(QLatin1String(r.name)))
            out.append(QLatin1String(r.name));
    return out;
}

// A long text in pieces of a few sentences: the models were trained on
// sentences, and lose the thread (or stop) in a whole paragraph.
QStringList pieces(const QString &text, const QString &language) {
    const bool tight = translation::writesWithoutSpaces(language);
    const int limit = tight ? 120 : 280;
    if (text.size() <= limit)
        return {text};
    static const QRegularExpression sentenceEnd(QStringLiteral("(?<=[.!?…»”\"')])\\s+|(?<=[。！？])"));
    QStringList out;
    QString now;
    for (const auto &sentence : text.split(sentenceEnd, Qt::SkipEmptyParts)) {
        if (!now.isEmpty() && now.size() + sentence.size() > limit) {
            out.append(now);
            now.clear();
        }
        now += (now.isEmpty() || tight ? QString() : QStringLiteral(" ")) + sentence.trimmed();
    }
    if (!now.isEmpty())
        out.append(now);
    return out;
}

} // namespace

OnDevice *OnDevice::instance() {
    static auto *self = [] {
        auto *created = new OnDevice;
        QJSEngine::setObjectOwnership(created, QJSEngine::CppOwnership);
        return created;
    }();
    return self;
}

OnDevice::OnDevice(QObject *parent) : QObject(parent) {}

bool OnDevice::available() const { return runtimeBuild().package != nullptr; }

QVariantList OnDevice::languages(const QString &target) const {
    const auto to = canonical(target);
    // Every language with a text reader that some model translates.
    QStringList sources;
    for (const auto &p : kPairs) {
        const auto from = QString::fromLatin1(p.pair).section(QLatin1Char('-'), 0, 0);
        if (!sources.contains(from))
            sources.append(from);
    }
    if (m2mAvailable())
        for (const auto &l : translation::M2m100::languages())
            if (!sources.contains(l))
                sources.append(l);
    QVariantList out;
    for (const auto &from : std::as_const(sources)) {
        const auto script = scriptOf(from);
        if (script.isEmpty() || translation::sameLanguage(from, to))
            continue;
        const auto route = chosenRoute(from, to);
        if (!route)
            continue;
        int size = route->missing();
        if (!readerInstalled(script))
            size += reader(script)->size;
        if (!detectorInstalled())
            size += kDetector.size;
        if (!runtimeInstalled())
            size += int(std::max<qint64>(1, runtimeBuild().compressed / (1024 * 1024)));
        out.append(QVariantMap{{"language", from},
                               {"label", englishName(from)},
                               {"size", size},
                               {"installed", languageComplete(from, to)},
                               {"through", !route->m2m && route->pairs.size() > 1},
                               {"many", route->m2m}});
    }
    std::sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        // Comics' own languages first, then by name.
        static const QStringList first{"ko", "ja", "zh"};
        const auto la = a.toMap().value("language").toString(), lb = b.toMap().value("language").toString();
        const auto fa = first.indexOf(la), fb = first.indexOf(lb);
        if ((fa >= 0) != (fb >= 0))
            return fa >= 0;
        if (fa >= 0)
            return fa < fb;
        return a.toMap().value("label").toString() < b.toMap().value("label").toString();
    });
    return out;
}

Task *OnDevice::install(const QString &language, const QString &target) {
    const auto from = baseOf(language), to = canonical(target);
    auto *task = Task::run([from, to]() -> QVariant {
        const auto script = scriptOf(from);
        const auto route = chosenRoute(from, to);
        if (script.isEmpty() || !route)
            throw Error(QStringLiteral("This language cannot be translated on the computer yet."));
        if (!runtimeInstalled())
            installRuntime();
        if (!detectorInstalled())
            installModel(kDetector, ocrDir(), false);
        if (!readerInstalled(script))
            installModel(*reader(script), ocrDir() + QLatin1Char('/') + script, true);
        if (route->m2m && !m2mInstalled())
            installM2m();
        for (const auto *p : route->pairs)
            if (!pairInstalled(p))
                installPair(*p);
        // Started once now: a runtime this computer cannot load says so
        // here, not on the first page.
        if (!loadRuntime())
            throw Error(QStringLiteral("ONNX Runtime could not be installed."));
        return true;
    });
    task->then(this, [this](const QVariant &) {
        ++m_revision;
        emit changed();
    });
    return task;
}

void OnDevice::remove(const QString &language, const QString &target) {
    const auto from = baseOf(language), to = canonical(target);
    // What the other installed languages still need stays.
    QSet<QString> needed;
    QSet<QString> scripts;
    bool m2mNeeded = false;
    for (const auto &v : languages(to)) {
        const auto other = v.toMap().value("language").toString();
        if (other == from || !v.toMap().value("installed").toBool())
            continue;
        scripts.insert(scriptOf(other));
        if (const auto route = installedRoute(other, to)) {
            m2mNeeded = m2mNeeded || route->m2m;
            for (const auto *p : route->pairs)
                needed.insert(QLatin1String(p->pair));
        }
    }
    {
        QMutexLocker lock(&g_mutex);
        for (const auto &route : routes(from, to)) {
            if (!route.installed())
                continue;
            if (route.m2m && !m2mNeeded) {
                g_m2m.reset();
                QDir(m2mDir()).removeRecursively();
            }
            for (const auto *p : route.pairs) {
                if (needed.contains(QLatin1String(p->pair)))
                    continue;
                g_models.remove(QLatin1String(p->pair));
                QDir(pairDir(p->pair)).removeRecursively();
            }
        }
        if (!scripts.contains(scriptOf(from))) {
            g_readers.remove(scriptOf(from));
            QDir(ocrDir() + QLatin1Char('/') + scriptOf(from)).removeRecursively();
        }
    }
    ++m_revision;
    emit changed();
}

bool OnDevice::upscalerInstalled() const { return runtimeInstalled() && QFileInfo::exists(upscalerFile()); }

Task *OnDevice::installUpscaler() {
    auto *task = Task::run([]() -> QVariant {
        if (!runtimeInstalled())
            installRuntime();
        if (!QFileInfo::exists(upscalerFile())) {
            report(QStringLiteral("Downloading the upscaler (%1 MB)…").arg(kUpscaler.size));
            const auto data = fetch(hf(kUpscaler.repo, kUpscaler.revision, QLatin1String(kUpscalerPath)), 50LL * 1024 * 1024,
                                    QStringLiteral("The upscaler"));
            checkSha(data, QLatin1String(kUpscaler.sha256));
            save(upscalerFile(), data);
        }
        // Started once now: a runtime this device cannot load says so here,
        // not later in every download.
        upscalerNow();
        return true;
    });
    task->then(this, [this](const QVariant &) {
        ++m_revision;
        emit changed();
    });
    return task;
}

QImage OnDevice::upscale(const QImage &image) const { return upscalerNow()->upscale(image); }

bool OnDevice::any() const { return runtimeInstalled() && !installedScripts().isEmpty(); }

bool OnDevice::canRead(const QString &language) const {
    if (!runtimeInstalled() || !detectorInstalled())
        return false;
    if (canonical(language).isEmpty())
        return any();
    return readerInstalled(scriptOf(baseOf(language)));
}

QString OnDevice::readersFor(const QString &language) const {
    return scriptOf(baseOf(language)) + QLatin1Char('|') + installedScripts().join(QLatin1Char(','));
}

QList<translation::TextLine> OnDevice::read(const QImage &image, const QString &language) const {
    const auto installed = installedScripts();
    if (installed.isEmpty())
        throw Error(QStringLiteral("Download a language in Settings → Reading → Translate on this computer."));
    // The language's own reader first; when it is unsure of what it read
    // (a page in another script than the source says) or the language is
    // not known, each reader there is, and what the surest one read.
    const auto preferred = scriptOf(baseOf(language));
    QStringList order;
    if (installed.contains(preferred))
        order.append(preferred);
    for (const auto &s : installed)
        if (s != preferred)
            order.append(s);
    const auto boxes = readerFor(order.first())->find(image);
    QList<translation::TextLine> best;
    double bestScore = -1;
    for (const auto &script : std::as_const(order)) {
        const auto ocr = readerFor(script);
        QList<translation::TextLine> lines;
        double sum = 0, weight = 0;
        for (const auto &box : boxes) {
            double score = 0;
            const auto text = ocr->read(image.copy(box), &score);
            if (text.isEmpty())
                continue;
            lines.append({QRectF(box), text, score});
            sum += score * text.size();
            weight += text.size();
        }
        const double mean = weight > 0 ? sum / weight : 0;
        if (mean > bestScore) {
            best = lines;
            bestScore = mean;
        }
        if (script == preferred && mean >= 0.85)
            break;
    }
    return best;
}

bool OnDevice::canTranslate(const QString &from, const QString &to) const {
    if (canonical(from).isEmpty())
        return any();
    return languageInstalled(baseOf(from), canonical(to));
}

QStringList OnDevice::translate(const QStringList &texts, const QString &from, const QString &to) const {
    const auto target = canonical(to);
    QStringList out;
    for (const auto &text : texts) {
        // Each text's own language: the one said unless the text is plainly
        // in another script; a Latin text of no telling is taken as English.
        const auto guess = translation::sourceFor(from, {text});
        auto source = guess.language;
        if (source.isEmpty() && translation::guessLanguage(text).script == QLatin1String("latin"))
            source = QStringLiteral("en");
        if (source.isEmpty() || translation::sameLanguage(source, target) || text.trimmed().isEmpty()) {
            out.append(text);
            continue;
        }
        const auto base = baseOf(source);
        const auto route = installedRoute(base, target);
        if (!route) {
            if (routes(base, target).isEmpty())
                throw Error(tr("%1 cannot be translated into %2 on this computer.").arg(englishName(base), englishName(target)));
            throw Error(tr("To translate %1 into %2, download %1 in Settings → Reading → Translate on this computer.")
                            .arg(englishName(base), englishName(target)));
        }
        QStringList done;
        for (const auto &piece : pieces(text, base)) {
            auto now = piece;
            if (route->m2m) {
                now = m2mNow()->translate(now, base, target);
            } else {
                for (int i = 0; i < route->pairs.size(); ++i)
                    now = modelFor(route->pairs[i])->translate(now, i + 1 == route->pairs.size() ? target : QStringLiteral("en"));
            }
            done.append(now);
        }
        out.append(done.join(translation::writesWithoutSpaces(target) ? QString() : QStringLiteral(" ")));
    }
    return out;
}

} // namespace sc
