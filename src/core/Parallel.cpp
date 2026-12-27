#include "Parallel.h"

#include <QCoreApplication>

namespace sc {

namespace {

QMutex g_poolsLock;

QList<QThreadPool *> &pools() {
    static auto *all = new QList<QThreadPool *>;
    return *all;
}

} // namespace

QThreadPool *makePool(int threads, int expiryMs) {
    auto *pool = new QThreadPool;
    pool->setMaxThreadCount(threads);
    pool->setExpiryTimeout(expiryMs);
    QMutexLocker lock(&g_poolsLock);
    // Work still running once the application is gone met the process's own
    // objects being taken apart under it, and crashed as it quit.
    if (pools().isEmpty())
        qAddPostRoutine([] {
            CancelScope::cancelAll();
            finishPools(3000);
        });
    pools().append(pool);
    return pool;
}

bool finishPools(int msecs) {
    const QDeadlineTimer until(msecs);
    g_poolsLock.lock();
    const auto all = pools();
    g_poolsLock.unlock();
    bool done = true;
    for (auto *pool : all)
        done &= pool->waitForDone(int(until.remainingTime()));
    return done;
}

QThreadPool &fanoutPool() {
    // Source fan-out mostly waits on the network.
    static QThreadPool *pool = makePool(24, 60000);
    return *pool;
}

QThreadPool &batchPool() {
    // Requests to different sites do not compete, so a few more than
    // Mihon's five; each site sets its own pace (parallelByKeyEach).
    static QThreadPool *pool = makePool(8, 60000);
    return *pool;
}

} // namespace sc
