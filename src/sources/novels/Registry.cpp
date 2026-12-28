#include "Registry.h"

#include "WtrLab.h"
#include "extensions/Host.h"
#include "extensions/Manager.h"
#include "mana/ManaHost.h"
#include "plugins/PluginSource.h"
#include "core/Text.h"
#include "sources/Manifest.h"
#include "sources/local/LocalSources.h"
#include "sources/servers/Servers.h"

#include <QObject>
#include <QFile>
#include <QJsonDocument>

#include <QJsonArray>
#include <QReadWriteLock>

namespace sc::novels {

namespace {
QReadWriteLock g_lock;
QList<std::shared_ptr<Source>> g_sources;
} // namespace

void Registry::rebuild() {
    QList<std::shared_ptr<Source>> sources;
    sources.append(std::make_shared<WtrLab>());
    // Sources of installed LNReader plugins.
    for (const auto &entry : ext::Manager::sources(ext::Kind::LNReader))
        sources.append(std::make_shared<plugins::PluginSource>(entry));
    for (const auto &entry : ext::Manager::sources(ext::Kind::Mana))
        if (entry.mediaTypes.contains(QStringLiteral("novel")))
            sources.append(std::make_shared<mana::NovelSource>(entry));
    // The books of the reader's own OPDS catalogues.
    for (const auto &server : servers::load())
        if (auto source = servers::createNovelSource(server))
            sources.append(std::shared_ptr<Source>(std::move(source)));
    // EPUB books on this device.
    SourceConfig local;
    local.key = QStringLiteral("local");
    local.label = QObject::tr("On this device");
    local.engine = QStringLiteral("local");
    local.base = QStringLiteral("file://");
    sources.append(std::shared_ptr<Source>(local::createNovelSource(local)));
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
    // Plugin links name their source ("lnreader:<id>:<path>").
    if (const auto wrapped = ext::unwrapUrl(url))
        return byKey(wrapped->key);
    return sourceForUrl(all(), url);
}

} // namespace sc::novels
