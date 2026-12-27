#include <QPointer>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QSemaphore>
#include <QtTest>

#include "core/Parallel.h"
#include "core/Task.h"

using namespace sc;

// What pages do with their tasks (core/Task.h): held in a "var" property,
// first by a binding, later replaced by the page's compiled code.
class TestTask : public QObject {
    Q_OBJECT

    static QObject *page(QQmlEngine &engine) {
        QQmlComponent component(&engine);
        component.setData("import QtQml\nQtObject { property var task: null; property int turns: 0; onTaskChanged: ++turns\n"
                          "function put(it) { task = it } }",
                          QUrl());
        auto *made = component.create();
        if (!made)
            qWarning() << component.errorString();
        return made;
    }
    static void collect(QQmlEngine &engine) {
        engine.collectGarbage();
        QCoreApplication::sendPostedEvents(nullptr, QEvent::DeferredDelete);
    }

private slots:
    // Qt watches the first object written to such a property and empties it
    // when that one goes, even where compiled code (which writes through the
    // meta-object) has put another one there since.
    void aPageKeepsItsNewTask() {
        QQmlEngine engine;
        const std::unique_ptr<QObject> root(page(engine));
        QVERIFY(root);
        const QPointer<Task> first(Task::resolved(1));
        QVERIFY(QMetaObject::invokeMethod(root.get(), "put", Q_ARG(QVariant, QVariant::fromValue<QObject *>(first))));
        const QPointer<Task> second(Task::resolved(2));
        QVERIFY(root->setProperty("task", QVariant::fromValue<QObject *>(second)));
        QCOMPARE(root->property("turns").toInt(), 2);
        collect(engine);
        QVERIFY(!first);
        QVERIFY(second);
        QCOMPARE(root->property("task").value<QObject *>(), second.data());
        QCOMPARE(root->property("turns").toInt(), 2);
        collect(engine);
        QVERIFY(second);
    }

    // The same while the new one still runs: it must get to its end.
    void aRunningTaskGetsToItsEnd() {
        QQmlEngine engine;
        const std::unique_ptr<QObject> root(page(engine));
        QVERIFY(root);
        QVERIFY(QMetaObject::invokeMethod(root.get(), "put", Q_ARG(QVariant, QVariant::fromValue<QObject *>(Task::resolved(1)))));
        QSemaphore go;
        const QPointer<Task> second(Task::run([&go]() -> QVariant {
            go.acquire();
            return 7;
        }));
        QVERIFY(root->setProperty("task", QVariant::fromValue<QObject *>(second)));
        collect(engine);
        collect(engine);
        go.release();
        QVERIFY(second);
        QTRY_VERIFY(second && second->ok());
        QCOMPARE(second->result().toInt(), 7);
    }

    // One nobody holds is let go, and its work is told to stop.
    void oneNobodyHoldsIsLetGo() {
        QQmlEngine engine;
        const std::unique_ptr<QObject> root(page(engine));
        QVERIFY(root);
        const QPointer<Task> only(Task::resolved(1));
        QVERIFY(QMetaObject::invokeMethod(root.get(), "put", Q_ARG(QVariant, QVariant::fromValue<QObject *>(only))));
        QVERIFY(QMetaObject::invokeMethod(root.get(), "put", Q_ARG(QVariant, QVariant())));
        collect(engine);
        QVERIFY(!only);
        QVERIFY(root->property("task").value<QObject *>() == nullptr);
    }

    // Quitting waits for work on every pool, but not longer than it is given.
    void quittingWaitsForWork() {
        QSemaphore go;
        std::atomic_bool done = false;
        makePool(1)->start([&] {
            go.acquire();
            done = true;
        });
        QVERIFY(!finishPools(20));
        QVERIFY(!done);
        go.release();
        QVERIFY(finishPools(10000));
        QVERIFY(done);
    }
};

QTEST_GUILESS_MAIN(TestTask)
#include "tst_task.moc"
