pragma Singleton
import QtQuick
QtObject {
    property int updateCount: 0
    property int revision: 0
    property var installing: []
    // {source key: what a repository offers for it}.
    property var offers: ({})
    property var installs: []
    signal extensionsChanged()
    function installed(type) { return [] }
    function offering(key) { return offers[key] || ({}) }
    function install(kind, pkg) { const t = Comics.task(); installs = installs.concat([{ kind, pkg, task: t }]); return t }
}
