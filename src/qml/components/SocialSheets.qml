import QtQuick
import Scancore

// What friends open anywhere in the window: people, a title to send, and
// one of theirs looked for on the sources here.
Item {
    function people(kind, readers) { list.get().show(kind, readers) }
    function recommend(item) { send.get().show(item) }
    function readFrom(item) { find.get().start(item) }
    LazyPanel { id: list; PeopleSheet {} }
    LazyPanel { id: send; RecommendSheet {} }
    LazyPanel { id: find; ReadFromDialog {} }
}
