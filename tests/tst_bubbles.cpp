#include "app/BubbleShape.h"

#include <QElapsedTimer>
#include <QPainter>
#include <QPainterPath>
#include <QTest>

#include <utility>

using namespace sc;

namespace {

// A drawn page: hatched "artwork" on white paper with a gutter around it.
// Letters are strokes, so no font is needed.
QImage page(int w = 900, int h = 1300) {
    QImage out(w, h, QImage::Format_RGB32);
    out.fill(Qt::white);
    QPainter p(&out);
    p.fillRect(40, 40, w - 80, h - 80, QColor("#8a8f96"));
    p.setPen(QPen(QColor("#4b4f55"), 5));
    for (int x = -h; x < w; x += 23)
        p.drawLine(std::max(40, x), 40 + std::max(0, 40 - x), x + h - 80, h - 40);
    p.end();
    // The gutter again, over the lines' ends.
    QPainter q(&out);
    q.fillRect(0, 0, w, 40, Qt::white);
    q.fillRect(0, h - 40, w, 40, Qt::white);
    q.fillRect(0, 0, 40, h, Qt::white);
    q.fillRect(w - 40, 0, 40, h, Qt::white);
    return out;
}

void letters(QPainter &p, const QPoint &middle, int rows, int each, const QColor &ink, int size = 18) {
    p.save();
    p.setPen(QPen(ink, 3));
    for (int r = 0; r < rows; ++r)
        for (int c = 0; c < each; ++c) {
            const int x = middle.x() - each * size / 2 + c * size, y = middle.y() - rows * size * 3 / 4 + r * size * 3 / 2;
            p.drawLine(x + 2, y, x + 2, y + size - 4);
            p.drawLine(x + 2, y + (c % 3) * 5, x + size - 7, y + (c % 3) * 5);
            if (c % 2)
                p.drawLine(x + size - 7, y, x + size - 7, y + size - 4);
        }
    p.restore();
}

void bubble(QImage &image, const QRect &box, const QColor &paper, const QColor &line, int rows = 3, int each = 7) {
    QPainter p(&image);
    p.setRenderHint(QPainter::Antialiasing);
    p.setPen(line.isValid() ? QPen(line, 3) : QPen(Qt::NoPen));
    p.setBrush(paper);
    p.drawEllipse(box);
    letters(p, box.center(), rows, each, paper.lightness() < 128 ? QColor(Qt::white) : QColor(Qt::black));
}

} // namespace

class TestBubbles : public QObject {
    Q_OBJECT
private slots:
    void found_data() {
        QTest::addColumn<QColor>("paper");
        QTest::addColumn<QColor>("line");
        QTest::newRow("white") << QColor(Qt::white) << QColor(Qt::black);
        QTest::newRow("white, no line") << QColor(Qt::white) << QColor();
        QTest::newRow("light yellow") << QColor("#fff3b0") << QColor(Qt::black);
        QTest::newRow("light blue") << QColor("#cfe6ff") << QColor(Qt::black);
        QTest::newRow("red") << QColor("#b3202a") << QColor(Qt::black);
        QTest::newRow("black") << QColor("#101010") << QColor(Qt::white);
        QTest::newRow("dark blue") << QColor("#14214a") << QColor(Qt::white);
    }
    void found() {
        QFETCH(QColor, paper);
        QFETCH(QColor, line);
        auto image = page();
        const QRect box(300, 420, 240, 150);
        bubble(image, box, paper, line);
        // In the open, on a letter, and near its edge.
        for (const auto &at : {QPoint(420, 435), box.center(), QPoint(330, 495)}) {
            const auto shape = bubbles::find(image, at, image.rect());
            QVERIFY2(shape, qPrintable(QStringLiteral("%1,%2").arg(at.x()).arg(at.y())));
            QVERIFY(std::abs(shape->box.left() - box.left()) < 10 && std::abs(shape->box.right() - box.right()) < 10);
            QVERIFY(std::abs(shape->box.top() - box.top()) < 10 && std::abs(shape->box.bottom() - box.bottom()) < 10);
            // Whole inside (letters too), nothing in the frame's corner.
            QCOMPARE(shape->mask.size(), shape->frame.size());
            const auto on = [&](QPoint q) { return qRed(shape->mask.pixel(q - shape->frame.topLeft())); };
            QCOMPARE(on(box.center()), 255);
            QCOMPARE(on(box.center() + QPoint(-30, 5)), 255);
            QCOMPARE(on(shape->frame.topLeft()), 0);
            QCOMPARE(on(box.topLeft()), 0);
        }
    }
    // An "OH" is little to go by: white is enough.
    void shortWords() {
        auto image = page();
        bubble(image, QRect(200, 200, 130, 100), Qt::white, Qt::black, 1, 2);
        QVERIFY(bubbles::find(image, {265, 215}, image.rect()));
    }
    // Letters that touch the outline.
    void crowded() {
        auto image = page();
        bubble(image, QRect(200, 200, 190, 120), Qt::white, Qt::black, 4, 9);
        QVERIFY(bubbles::find(image, {295, 210}, image.rect()));
    }
    // White without a line, half over the gutter: the gutter is not part of it.
    void openToGutter() {
        auto image = page();
        const QRect box(16, 420, 200, 130);
        bubble(image, box, Qt::white, {}, 3, 8);
        for (const auto &at : {QPoint(116, 440), box.center(), QPoint(60, 498)}) {
            const auto shape = bubbles::find(image, at, image.rect());
            QVERIFY2(shape, qPrintable(QStringLiteral("%1,%2").arg(at.x()).arg(at.y())));
            QVERIFY(shape->box.right() > box.right() - 14 && shape->box.right() < box.right() + 14);
            QVERIFY(shape->box.top() > box.top() - 30 && shape->box.bottom() < box.bottom() + 30);
            // Every letter is in it.
            for (const QPoint letter : {QPoint(50, 452), QPoint(180, 452), QPoint(50, 512), QPoint(180, 512)})
                QCOMPARE(qRed(shape->mask.pixel(letter - shape->frame.topLeft())), 255);
        }
    }
    // Two joined by a neck: only the one under the finger.
    void chain() {
        auto image = page();
        const QRect upper(180, 300, 260, 160), lower(330, 520, 260, 160);
        {
            QPainter p(&image);
            p.setRenderHint(QPainter::Antialiasing);
            p.setPen(QPen(Qt::black, 3));
            p.setBrush(Qt::white);
            QPainterPath one, two, neck;
            one.addEllipse(upper);
            two.addEllipse(lower);
            neck.addPolygon(QPolygonF({{345, 440}, {372, 430}, {420, 540}, {395, 550}, {345, 440}}));
            p.drawPath(one.united(two).united(neck));
            letters(p, upper.center(), 3, 7, Qt::black);
            letters(p, lower.center(), 3, 7, Qt::black);
        }
        for (const auto &[mine, other] : {std::pair(upper, lower), std::pair(lower, upper)}) {
            const auto shape = bubbles::find(image, mine.center(), image.rect());
            QVERIFY(shape);
            QVERIFY(shape->box.contains(mine.center()));
            QVERIFY(!shape->box.contains(other.center()));
            QVERIFY(std::abs(shape->box.width() - mine.width()) < 40 && std::abs(shape->box.height() - mine.height()) < 60);
        }
    }
    // The finger inside an "o": the paper is around it.
    void insideLetter() {
        auto image = page();
        const QRect box(300, 420, 260, 170);
        bubble(image, box, Qt::white, Qt::black, 3, 7);
        {
            QPainter p(&image);
            p.setRenderHint(QPainter::Antialiasing);
            p.fillRect(QRect(box.center() - QPoint(14, 14), QSize(29, 29)), Qt::white);
            p.setPen(QPen(Qt::black, 3));
            p.drawEllipse(box.center(), 8, 8);
        }
        const auto shape = bubbles::find(image, box.center(), image.rect());
        QVERIFY(shape);
        QVERIFY(std::abs(shape->box.width() - box.width()) < 20 && std::abs(shape->box.height() - box.height()) < 20);
    }
    void notBubbles() {
        auto image = page();
        QPainter p(&image);
        p.setRenderHint(QPainter::Antialiasing);
        // A face, with eyes and a mouth.
        p.setPen(QPen(Qt::black, 3));
        p.setBrush(QColor("#f0c8a0"));
        p.drawEllipse(QRect(150, 700, 200, 240));
        p.setBrush(Qt::black);
        p.drawEllipse(QRect(200, 780, 22, 12));
        p.drawEllipse(QRect(280, 780, 22, 12));
        p.drawLine(225, 880, 275, 884);
        // An empty white patch.
        p.setBrush(Qt::white);
        p.drawEllipse(QRect(500, 700, 200, 140));
        p.end();
        QVERIFY(!bubbles::find(image, {250, 830}, image.rect()));
        QVERIFY(!bubbles::find(image, {600, 770}, image.rect()));
        // The gutter, the artwork, and beside the page.
        QVERIFY(!bubbles::find(image, {20, 600}, image.rect()));
        QVERIFY(!bubbles::find(image, {450, 300}, image.rect()));
        QVERIFY(!bubbles::find(image, {-5, 300}, image.rect()));
        QVERIFY(!bubbles::find(QImage(), {5, 5}, QRect(0, 0, 10, 10)));
    }
    // In the strip the page goes on past the screen: one cut off is not whole.
    void cutOff() {
        auto image = page();
        bubble(image, QRect(300, 420, 240, 150), Qt::white, Qt::black);
        const auto screen = image.copy(0, 0, 900, 500);
        const QRect strip(0, -100000, 900, 200000);
        QVERIFY(!bubbles::find(screen, {420, 435}, strip, 0.3));
        QVERIFY(bubbles::find(image.copy(0, 300, 900, 500), {420, 135}, strip, 0.3));
    }
    void quick() {
        auto image = page(1080, 2400);
        bubble(image, QRect(300, 420, 420, 260), Qt::white, Qt::black, 5, 12);
        QElapsedTimer timer;
        timer.start();
        for (int i = 0; i < 10; ++i)
            QVERIFY(bubbles::find(image, {510, 440}, image.rect()));
        qInfo("one takes %lld ms", timer.elapsed() / 10);
        QVERIFY(timer.elapsed() < 5000);
        // Open to the gutter there is more to look at.
        bubble(image, QRect(10, 1200, 300, 200), Qt::white, {}, 5, 12);
        timer.restart();
        for (int i = 0; i < 10; ++i)
            QVERIFY(bubbles::find(image, {160, 1300}, image.rect()));
        qInfo("one at the gutter takes %lld ms", timer.elapsed() / 10);
        QVERIFY(timer.elapsed() < 5000);
    }
};

QTEST_GUILESS_MAIN(TestBubbles)
#include "tst_bubbles.moc"
