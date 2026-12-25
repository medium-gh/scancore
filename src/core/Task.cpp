#include "Task.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDebug>
#include <QJsonArray>
#include <QJsonDocument>
#include <QMetaMethod>
#include <QThreadPool>
#if __has_include(<QtQml/private/qqmldata_p.h>)
#include <QtQml/private/qqmldata_p.h>
#include <QtQml/private/qqmlguard_p.h>
#define SCANCORE_QML_DATA
#endif

namespace sc {

namespace {

QThreadPool &pool() {
    // Never deleted: owned by the application, the pool waited (as the app
    // was destroyed after main) for every worker without a time limit, so
    // one waiting on a site that never answers kept the process from
    // ending. finishAll gives work a bounded time instead.
    static QThreadPool *instance = [] {
        auto *p = new QThreadPool;
        // Workers mostly wait on the network, so allow more than the core count.
        p->setMaxThreadCount(std::max(16, QThread::idealThreadCount() * 2));
        p->setExpiryTimeout(60000);
        return p;
    }();
    return *instance;
}

// The task whose work runs on this thread, for report().
thread_local QPointer<Task> *t_current = nullptr;

} // namespace

// Lists this long get a digest (Task::digest).
constexpr qsizetype kDigestFrom = 50;

// Set once the app quits: work asked for after that never starts.
static std::atomic_bool g_finished = false;

bool Task::finishAll(int msecs) {
    g_finished = true;
    pool().clear();
    return pool().waitForDone(msecs);
}

bool Task::waitAll(int msecs) { return pool().waitForDone(msecs); }

Task::Task(QObject *parent) : QObject(parent), m_cancel(std::make_shared<std::atomic_bool>(false)) {}

// Qt watches the object in a page's "var" property and empties the property
// when that object goes. Compiled pages write there without telling it (up
// to Qt 6.12 at least): it still watched the first one, and with that one
// the page lost the new task, answered or still running. A task goes when
// nobody holds it any more, so nobody has to hear of it.
Task::~Task() {
    m_cancel->store(true);
#ifdef SCANCORE_QML_DATA
    if (auto *data = QQmlData::get(this))
        while (data->guards)
            data->guards->setObject(nullptr);
#endif
}

Task *Task::run(Work work) { return run(std::move(work), {}); }

QString Task::digestOf(const QVariant &value) {
    if (value.metaType() != QMetaType::fromType<QVariantList>())
        return {};
    const auto list = value.toList();
    if (list.size() < kDigestFrom)
        return {};
    return QString::fromLatin1(
        QCryptographicHash::hash(QJsonDocument(QJsonArray::fromVariantList(list)).toJson(QJsonDocument::Compact), QCryptographicHash::Sha1).toHex());
}

Task *Task::run(Work work, More more) {
    auto *task = new Task;
    QQmlEngine::setObjectOwnership(task, QQmlEngine::JavaScriptOwnership);
    QPointer<Task> guard(task);
    auto cancel = task->m_cancel;
    if (g_finished) {
        cancel->store(true);
        return task;
    }
    pool().start([guard, cancel, work = std::move(work), more = std::move(more)] {
        if (cancel->load())
            return;
        CancelScope scope(cancel);
        auto current = guard;
        t_current = &current;
        QVariant value;
        QString error;
        QString verifyUrl;
        int status = 0;
        try {
            value = work();
        } catch (const Error &e) {
            error = e.message();
            status = e.status();
            verifyUrl = e.verifyUrl();
        } catch (const std::exception &e) {
            error = QString::fromUtf8(e.what());
        }
        t_current = nullptr;
        if (cancel->load())
            return;
        if (!error.isEmpty() && status != 499)
            qWarning().noquote() << "task failed:" << error;
        const auto digest = digestOf(value);
        QMetaObject::invokeMethod(
            QCoreApplication::instance(),
            [guard, value, error, status, verifyUrl, digest] {
                if (guard)
                    guard->complete(value, error, status, verifyUrl, digest);
            },
            Qt::QueuedConnection);
        if (!more || !error.isEmpty() || g_finished)
            return;
        t_current = &current;
        try {
            more(value);
        } catch (const std::exception &e) {
            qInfo().noquote() << "the rest of a task failed:" << e.what();
        }
        t_current = nullptr;
    });
    return task;
}

void Task::amend(const QVariant &value) {
    if (!t_current)
        return;
    QMetaObject::invokeMethod(
        QCoreApplication::instance(),
        [guard = *t_current, value, digest = digestOf(value)] {
            if (!guard || !guard->ok() || guard->m_cancel->load())
                return;
            guard->m_result = value;
            guard->m_digest = digest;
            emit guard->changed();
        },
        Qt::QueuedConnection);
}

Task *Task::resolved(const QVariant &value) {
    auto *task = new Task;
    QQmlEngine::setObjectOwnership(task, QQmlEngine::JavaScriptOwnership);
    task->m_loading = false;
    task->m_result = value;
    return task;
}

void Task::report(const QVariant &value) {
    if (!t_current)
        return;
    QMetaObject::invokeMethod(
        QCoreApplication::instance(),
        [guard = *t_current, value] {
            if (guard && guard->m_loading) {
                guard->m_partial = value;
                emit guard->progressed(value);
            }
        },
        Qt::QueuedConnection);
}

void Task::cancel() {
    // (One that has finished may still be at the rest of its work.)
    m_cancel->store(true);
    if (!m_loading)
        return;
    complete({}, QStringLiteral("Cancelled"), 499);
}

void Task::then(QObject *context, std::function<void(const QVariant &)> fn) {
    if (!m_loading) {
        if (m_error.isEmpty())
            fn(m_result);
        return;
    }
    connect(this, &Task::finished, context, [fn](const QVariant &value) { fn(value); });
}

void Task::complete(const QVariant &value, const QString &error, int status, const QString &verifyUrl, const QString &digest) {
    if (!m_loading)
        return;
    m_loading = false;
    m_verifyUrl = verifyUrl;
    m_digest = digest;
    m_result = value;
    m_error = error;
    m_status = status;
    emit changed();
    m_unheard = status != 499 && !isSignalConnected(error.isEmpty() ? QMetaMethod::fromSignal(&Task::finished) : QMetaMethod::fromSignal(&Task::failed));
    if (error.isEmpty())
        emit finished(value);
    else
        emit failed(error);
}

void Task::connectNotify(const QMetaMethod &signal) {
    if (!m_unheard || signal != (m_error.isEmpty() ? QMetaMethod::fromSignal(&Task::finished) : QMetaMethod::fromSignal(&Task::failed)))
        return;
    m_unheard = false;
    // Once whatever is connecting is done with that.
    QMetaObject::invokeMethod(
        this,
        [this] {
            if (m_error.isEmpty())
                emit finished(m_result);
            else
                emit failed(m_error);
        },
        Qt::QueuedConnection);
}

void runInBackground(std::function<void()> work) {
    pool().start([work = std::move(work)] {
        try {
            work();
        } catch (const std::exception &e) {
            qWarning().noquote() << "background work failed:" << e.what();
        }
    });
}

} // namespace sc
