import QtQuick
import Scancore

// A page of TV settings: its rows in groups, and the pane that shows it.
//   groups: [{ label, rows: [{ kind, label, sub, icon, tint, … }] }]
// A row's kind says what Select does:
//   toggle     { on, set(bool) }
//   segmented  { labels, at, set(index) }
//   choice     { options: [{ value, label }], at (a value), set(value) }
//   several    { options, picked: [values], set(values), none (label) }; with
//              excludable, some left out: { excluded: [values] }
//   swatches   { colors, at, set(index) }
//   text       { value, set(text), secret, placeholder, hints }
//   page       { run() } with a chevron and `value`
//   person     { person, locked, chip, run() }
//   action     { run() }
//   order      an entry of a list: { run(), move(d) }
//   info       no stop: { value }
// `shown: false` leaves a row or a group out, `off` keeps it but not as a
// stop, `dim` shows it quieter, `error` goes under its name.
QtObject {
    id: page
    property string title
    property var groups: []
    // Long words under the rows (a licence, a crash report).
    property string text
    // Said in place of rows when there are none.
    property string empty
    // Filled in from the top: Done on one field goes to the next row.
    property bool form: false
    // TvSettings, while the page is open.
    property var pane: null
    // Where the remote was, kept while another page is over it.
    property int at: 0
    property real scroll: 0
    // Back, for a page that has a step of its own to go back to (true: done).
    function stepBack() { return false }
    // The rows cannot be used now (something is being sent).
    property bool busy: false
    // One of its own pages by name (Router.openSettings("sources/extensions")).
    function openInner(name) {}
    // Shown (again): what it lists may have changed.
    signal opened()

    default property list<QtObject> parts

    // Rows of plain settings.
    function toggle(label, icon, key, fallback, sub, more) {
        const on = fallback ? App.settings[key] !== false : App.settings[key] === true
        return Object.assign({ kind: "toggle", label: label, icon: icon, sub: sub || "", on: on, set: (v) => App.setSetting(key, v) }, more || {})
    }
    function segmented(label, icon, key, options, value, more) {
        return Object.assign({ kind: "segmented", label: label, icon: icon, labels: options.map(o => o.label),
                               at: Math.max(0, options.findIndex(o => o.value === value)),
                               set: (i) => App.setSetting(key, options[i].value) }, more || {})
    }
    function choice(label, icon, key, options, value, more) {
        return Object.assign({ kind: "choice", label: label, icon: icon, options: options, at: value, set: (v) => App.setSetting(key, v) }, more || {})
    }
    // A question whose first answer does something: the remote starts on
    // the other one when it cannot be taken back.
    function confirm(title, words, yes, run, no, harmless) {
        pane.ask({ title: title, text: words, options: [{ value: true, label: yes, danger: !harmless }, { value: false, label: no || qsTr("Cancel") }],
                   onPick: (v) => { if (v) run() } })
    }
    // Sends a change to the account's site, and says so.
    function send(task, done, failed) {
        busy = true
        task.finished.connect((r) => {
            page.busy = false
            if (done) done(r)
            else Router.toast(qsTr("Saved"), "success")
        })
        task.failed.connect((e) => {
            page.busy = false
            if (e === "Cancelled") return
            if (failed) failed(e)
            else Router.toast(e, "error")
        })
        return task
    }
}
