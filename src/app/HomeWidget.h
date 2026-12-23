#pragma once

#include <QObject>
#include <QSize>
#include <QTimer>

namespace sc {

// Android's home-screen widget (packaging/android/.../HomeWidget.java):
// Continue reading and watching, and how many new chapters wait. After the
// library changes (a few seconds later, in the background) the widget's
// data is written to files/widget.json with small copies of the covers,
// and the widget is told to draw again. Its rows open scancore://continue/
// <series>, which Main resumes. On a TV it is the home screen's own
// "continue watching" row instead (TvRow.java). Elsewhere it does nothing.
class HomeWidget : public QObject {
    Q_OBJECT

public:
    static HomeWidget *instance();
    void start();

    // A cover small enough for a widget or a notification, saved at `path`;
    // empty when it could not be had. Waits for the network: never on the
    // interface's thread.
    // `crop`: exactly `size`, of the cover's upper part.
    static QString picture(const QString &url, const QString &source, const QString &path, const QSize &size, bool crop = false);

private:
    explicit HomeWidget(QObject *parent = nullptr);
    void write();
    void writeTv();
    void wrote();

    QTimer m_later;
    bool m_writing = false;
    bool m_again = false;
    bool m_tvShown = false; // the setting and the locks, as last written
};

} // namespace sc
