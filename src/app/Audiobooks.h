#pragma once

#include "SleepTimer.h"
#include "sources/local/BookFiles.h"

#include <QElapsedTimer>
#include <QHash>
#include <QJsonObject>
#include <QObject>
#include <QPointer>
#include <QQmlEngine>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

namespace sc {

#ifdef Q_OS_IOS
class SystemPlayer;
using BookPlayer = SystemPlayer;
#else
class AudioPlayer;
using BookPlayer = AudioPlayer;
#endif
class Task;

// Audiobooks from the listener's own files: the ones there are, and the one
// open. It holds the book's files, its chapters, the place, the speed and
// the sleep timer, and plays through a player of its own
// (AudioPlayer::forBooks; SystemPlayer on an iPhone), so nothing of music
// takes a book for songs.
//
// Which files are one book, and their order, is local::groupBooks. A place is
// a file and the seconds in it, never a chapter; it is kept at every pause
// and jump, at each new file and every 30 seconds ("audiobook|<id>" among the
// device's own preferences: {path, file, at, state, part, speed, changed,
// print}). Nothing is kept in incognito.
class Audiobooks : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // Something here plays files: without it there is no way to this page.
    Q_PROPERTY(bool available READ available CONSTANT)
    // [{audiobook: true, id, title, author, cover, seconds (0: not known), part (0 to 1),
    // state ("", "current" or "finished"), canSplit, canJoin}]: those begun
    // first, the one heard last at the front; the finished ones last.
    Q_PROPERTY(QVariantList books READ books NOTIFY booksChanged)
    Q_PROPERTY(bool looking READ looking NOTIFY lookingChanged)

    // The open one.
    Q_PROPERTY(bool active READ active NOTIFY bookChanged)
    Q_PROPERTY(QString bookId READ bookId NOTIFY bookChanged)
    Q_PROPERTY(QString title READ title NOTIFY bookChanged)
    Q_PROPERTY(QString author READ author NOTIFY bookChanged)
    Q_PROPERTY(QString cover READ cover NOTIFY bookChanged)
    // Playing, or about to (its file is being opened).
    Q_PROPERTY(bool playing READ playing NOTIFY stateChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY stateChanged)
    Q_PROPERTY(QString error READ error NOTIFY stateChanged)
    // [{title, seconds (0: not known)}]
    Q_PROPERTY(QVariantList chapters READ chapters NOTIFY chaptersChanged)
    Q_PROPERTY(int chapter READ chapter NOTIFY chapterChanged)
    Q_PROPERTY(QString chapterTitle READ chapterTitle NOTIFY chapterChanged)
    Q_PROPERTY(double chapterLength READ chapterLength NOTIFY chapterChanged)
    Q_PROPERTY(double chapterAt READ chapterAt NOTIFY placeChanged)
    // How far through the book, 0 to 1.
    Q_PROPERTY(double part READ part NOTIFY placeChanged)
    // Until the end of the chapter and of the book, at the chosen speed; -1
    // while a length is not known.
    Q_PROPERTY(double chapterLeft READ chapterLeft NOTIFY placeChanged)
    Q_PROPERTY(double bookLeft READ bookLeft NOTIFY placeChanged)
    // 0.5 to 3, this book's.
    Q_PROPERTY(double speed READ speed WRITE setSpeed NOTIFY speedChanged)
    // Long silences are hurried through (not on an iPhone).
    Q_PROPERTY(bool skipSilence READ skipSilence WRITE setSkipSilence NOTIFY speedChanged)
    // "off", "minutes" or "chapter"; with minutes, the seconds left.
    Q_PROPERTY(QString sleepMode READ sleepMode NOTIFY sleepChanged)
    Q_PROPERTY(double sleepLeft READ sleepLeft NOTIFY placeChanged)

public:
    static Audiobooks *instance();
    static Audiobooks *create(QQmlEngine *, QJSEngine *) { return instance(); }

    bool available() const;
    QVariantList books() const { return m_list; }
    bool looking() const { return m_task != nullptr; }
    bool active() const { return !m_book.id.isEmpty(); }
    QString bookId() const { return m_book.id; }
    QString title() const { return m_book.title; }
    QString author() const { return m_book.author; }
    QString cover() const { return m_book.cover; }
    bool playing() const { return m_playing; }
    bool loading() const;
    QString error() const { return m_error; }
    QVariantList chapters() const;
    int chapter() const { return m_chapter; }
    QString chapterTitle() const;
    double chapterLength() const { return lengthOf(m_chapter); }
    double chapterAt() const;
    double part() const;
    double chapterLeft() const;
    double bookLeft() const;
    double speed() const { return m_speed; }
    void setSpeed(double speed);
    bool skipSilence() const { return m_skipSilence; }
    void setSkipSilence(bool skip);
    // How far back it goes on after so many seconds away: the longer, the
    // more is said again.
    static double againAfter(qint64 away);
    QString sleepMode() const { return m_sleep.mode(); }
    double sleepLeft() const { return m_sleep.left() / 1000.0; }

    // Looks through the folders again (what was found last shows meanwhile).
    Q_INVOKABLE void refresh();
    // Goes on with a book where it was left; a finished one from its start.
    Q_INVOKABLE void open(const QString &id);
    Q_INVOKABLE void play();
    Q_INVOKABLE void pause();
    Q_INVOKABLE void toggle();
    // So many seconds on, or back.
    Q_INVOKABLE void jump(double seconds);
    Q_INVOKABLE void goToChapter(int index);
    Q_INVOKABLE void seekInChapter(double seconds);
    // minutes > 0; -1: at the end of this chapter; 0: off.
    Q_INVOKABLE void setSleep(int minutes);
    // Puts the book away; its place is kept.
    Q_INVOKABLE void close();
    // A wrong guess put right, and remembered: its files as books of their
    // own, or all that lies in its folder as one.
    Q_INVOKABLE void split(const QString &id);
    Q_INVOKABLE void join(const QString &id);
    // "finished", or "" for not started (which forgets its place).
    Q_INVOKABLE void mark(const QString &id, const QString &state);
    // 3:07, or 1:02:45.
    Q_INVOKABLE static QString clock(double seconds);
    // Keeps its place now.
    Q_INVOKABLE void save();

signals:
    void booksChanged();
    void lookingChanged();
    void bookChanged();
    void stateChanged();
    void chaptersChanged();
    void chapterChanged();
    void placeChanged();
    void speedChanged();
    void sleepChanged();
    // The sleep timer stopped it.
    void slept();
    // A file could not be played (its place is kept).
    void failed(const QString &message);

private:
    struct File {
        QString path, name, title, stamp;
        double seconds = 0;
    };
    struct Book {
        QString id, path, title, author, cover, joins, print;
        bool folder = false;
        QList<File> files;
    };
    struct Chapter {
        QString title;
        int file = 0;
        double start = 0;
    };

    explicit Audiobooks(QObject *parent = nullptr);
    // What the background work found, as maps (they are kept in the cache).
    static QVariant look(const QStringList &folders, const QStringList &songs, const local::BookChoices &choices, const QJsonObject &heard);
    void adopt(const QVariantList &found, const QStringList &answered, bool whole);
    // Places whose book was moved, renamed, split or joined go with it.
    void carryOver(const QStringList &answered);
    void list();
    const Book *find(const QString &id) const;
    void loadPlaces();
    void setPlace(const QString &id, const QVariantMap &place);
    void setShape(const QString &folder, const QString &shape);

    BookPlayer *player();
    // Goes to a place: a jump in the file that is open, or another file.
    void go(int file, double at, bool paused);
    void fileOver();
    void playerPaused();
    void moved();
    void learn(const QJsonObject &what);
    void readChapters();
    void follow();
    void tell();
    void sound();
    void setSound();
    void setError(const QString &error);
    QList<double> lengths() const;
    // Whether every file's is known.
    bool measured() const;
    // Of a chapter; 0 while not known.
    double lengthOf(int chapter) const;
    int chapterFor(int file, double at) const;

    QList<Book> m_books;
    QVariantList m_list;
    QHash<QString, QVariantMap> m_places;
    bool m_placesRead = false;
    // What only playing a file told: {path: {stamp, seconds, chapters}}.
    QJsonObject m_heard;
    bool m_heardChanged = false;
    QPointer<Task> m_task;
    bool m_again = false;
    QStringList m_lookedIn;

    BookPlayer *m_player = nullptr;
    Book m_book;
    QList<Chapter> m_chapters;
    int m_chapter = 0;
    int m_file = 0;
    double m_at = 0;
    double m_speed = 1;
    bool m_playing = false;
    // A sound of it was heard since it was opened.
    bool m_begun = false;
    // It played to its end.
    bool m_over = false;
    double m_goBack = 2; // seconds, at the next pause
    bool m_skipSilence = false;
    qint64 m_left = 0; // when it was paused, or 0
    bool m_stopping = false; // by the sleep timer: quiet until it has
    QString m_error;
    SleepTimer m_sleep;
    QTimer m_saving;
    QElapsedTimer m_told;
    // Where it was sent, and when: the player may still say where it was.
    double m_sentTo = 0;
    QElapsedTimer m_sent;
};

} // namespace sc
