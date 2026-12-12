#include "Registry.h"

#include "LnCrawl.h"
#include "WtrLab.h"
#include "extensions/Host.h"
#include "extensions/Manager.h"
#include "plugins/PluginSource.h"
#include "core/Text.h"
#include "sources/Manifest.h"
#include "sources/local/LocalSources.h"
#include "sources/servers/Servers.h"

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
    // The optional lightnovel-crawler pack adds every active adapter whose
    // site is not already handled natively.
    if (LnCrawlRuntime::installed()) {
        QFile file(QStringLiteral(":/lncrawl/sources.json"));
        if (file.open(QIODevice::ReadOnly)) {
            for (const auto &value : QJsonDocument::fromJson(file.readAll()).array()) {
                const auto entry = value.toObject();
                if (!entry.value("disabledReason").toString().isEmpty() || entry.value("manga").toBool())
                    continue;
                SourceConfig config;
                config.key = entry.value("key").toString();
                config.label = entry.value("label").toString();
                config.engine = QStringLiteral("lncrawl");
                for (const auto &origin : entry.value("origins").toArray())
                    config.hosts.append(QUrl(origin.toString()).host().toLower());
                if (config.hosts.isEmpty())
                    continue;
                config.base = entry.value("origins").toArray().first().toString();
                while (config.base.endsWith(QLatin1Char('/')))
                    config.base.chop(1);
                config.searchable = entry.value("search").toBool();
                config.options = QJsonObject{{"extended", true}, {"language", entry.value("language")}};
                config.language = entry.value("language").toString(QStringLiteral("en"));
                const QUrl probe(config.base);
                const bool native = std::any_of(sources.begin(), sources.end(),
                                                [&](const std::shared_ptr<Source> &s) { return s->owns(probe); });
                if (!native)
                    sources.append(std::make_shared<LnCrawlSource>(config, entry));
            }
        }
    }
    // Sources of installed LNReader plugins.
    for (const auto &entry : ext::Manager::sources(ext::Kind::LNReader))
        sources.append(std::make_shared<plugins::PluginSource>(entry));
    // The books of the reader's own OPDS catalogues.
    for (const auto &server : servers::load())
        if (auto source = servers::createNovelSource(server))
            sources.append(std::shared_ptr<Source>(std::move(source)));
    // EPUB books on this device.
    SourceConfig local;
    local.key = QStringLiteral("local");
    local.label = QStringLiteral("On this device");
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
