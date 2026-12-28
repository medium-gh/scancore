#include "Registry.h"
#include "sources/servers/Servers.h"

#include "extensions/ExtensionSource.h"
#include "extensions/Host.h"
#include "sources/Manifest.h"
#include "sources/local/LocalSources.h"

#include <QObject>
#include <QJsonArray>
#include <QReadWriteLock>

namespace sc::comics {

namespace {
QReadWriteLock g_lock;
QList<std::shared_ptr<Source>> g_sources;
} // namespace

void Registry::rebuild() {
    QList<std::shared_ptr<Source>> sources;
    // Sources of installed extensions.
    for (const auto &entry : ext::Manager::sources(ext::Kind::Mihon))
        sources.append(std::make_shared<ext::ExtensionSource>(entry));
    for (const auto &entry : ext::Manager::sources(ext::Kind::Mana))
        if (entry.mediaTypes.isEmpty() || entry.mediaTypes.contains(QStringLiteral("comic")))
            sources.append(std::make_shared<ext::ExtensionSource>(entry));
    // The reader's own servers (Komga, Kavita, Suwayomi).
    servers::registerImages();
    for (const auto &server : servers::load())
        if (auto source = servers::createSource(server))
            sources.append(std::shared_ptr<Source>(std::move(source)));
    // Files on this device: opens any file, and lists the chosen folders.
    SourceConfig local;
    local.key = QStringLiteral("local");
    local.label = QObject::tr("On this device");
    local.engine = QStringLiteral("local");
    local.base = QStringLiteral("file://");
    sources.append(std::shared_ptr<Source>(local::createComicSource(local)));
    QWriteLocker lock(&g_lock);
    g_sources = sources;
}

QList<std::shared_ptr<Source>> Registry::all() {
    QReadLocker lock(&g_lock);
    return g_sources;
}

std::shared_ptr<Source> Registry::byKey(const QString &key) {
    for (const auto &source : all())
        if (source->key() == key)
            return source;
    return nullptr;
}

std::shared_ptr<Source> Registry::forUrl(const QString &url) {
    // Extension links name their source ("mihon:<id>:<link>").
    if (const auto wrapped = ext::unwrapUrl(url))
        return byKey(wrapped->key);
    // Prefer the user's servers and local files. A site can have several
    // language variants, so never silently choose between active providers.
    const QUrl parsed(url);
    std::shared_ptr<Source> match;
    bool ambiguous = false;
    for (const auto &source : all()) {
        if (!source->owns(parsed))
            continue;
        if (!source->isExtension())
            return source;
        if (match && match->enabled() && source->enabled())
            ambiguous = true;
        if (!match || source->enabled())
            match = source;
    }
    return ambiguous ? nullptr : match;
}

} // namespace sc::comics
