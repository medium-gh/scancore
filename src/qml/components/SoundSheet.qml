import QtQuick
import QtQuick.Controls.Basic
import Scancore

// How songs sound: speed, pitch, the equaliser, less voice and skipping
// silence. Heard as it is changed.
SheetDialog {
    id: sheet
    heading: qsTr("Sound")
    panelWidth: 520
    gap: 18

    component Line: Item {
        id: line
        property string label
        property string value
        property alias from: slider.from
        property alias to: slider.to
        property alias step: slider.stepSize
        property real at: 0
        signal moved(real v)
        width: parent ? parent.width : 0
        height: 50
        Text {
            text: line.label
            color: Theme.text
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            font.weight: Font.Medium
        }
        Text {
            anchors.right: parent.right
            text: line.value
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            font.features: ({ "tnum": 1 })
        }
        ScSlider {
            id: slider
            y: 24
            width: parent.width
            snapMode: Slider.SnapAlways
            value: line.at
            onMoved: line.moved(value)
            Accessible.name: line.label
        }
    }
    component Switch: Item {
        id: row
        property string label
        property bool on: false
        signal toggled(bool on)
        width: parent ? parent.width : 0
        height: 36
        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - toggle.width - 12
            text: row.label
            color: Theme.text
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            font.weight: Font.Medium
            elide: Text.ElideRight
        }
        Toggle {
            id: toggle
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            checked: row.on
            Accessible.name: row.label
            onToggled: row.toggled(checked)
        }
    }

    Line {
        label: qsTr("Speed")
        value: qsTr("%1×").arg(Number(MusicQueue.sound.speed).toLocaleString(Qt.locale(), "f", 2))
        from: 0.5
        to: 2
        step: 0.05
        at: MusicQueue.sound.speed
        onMoved: (v) => App.setSetting("musicSpeed", Math.round(v * 100) / 100)
    }
    Line {
        label: qsTr("Pitch")
        value: (MusicQueue.sound.pitch > 0 ? "+" : "") + MusicQueue.sound.pitch
        from: -6
        to: 6
        step: 1
        at: MusicQueue.sound.pitch
        onMoved: (v) => App.setSetting("musicPitch", Math.round(v))
    }
    Column {
        width: parent ? parent.width : 0
        spacing: 12
        Item {
            width: parent.width
            height: 34
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Equaliser")
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.Medium
            }
            Select {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                Accessible.name: qsTr("Equaliser")
                model: MusicQueue.equalisers.map(e => ({ value: e.value, label: e.label }))
                    .concat(MusicQueue.equaliser === "own" ? [{ value: "own", label: qsTr("Your own") }] : [])
                value: MusicQueue.equaliser
                onPicked: (v) => { if (v !== "own") App.setSetting("musicBands", MusicQueue.equalisers.find(e => e.value === v).bands) }
            }
        }
        Row {
            id: bands
            width: parent.width
            readonly property var names: ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
            Repeater {
                model: 10
                Item {
                    id: band
                    required property int index
                    width: bands.width / 10
                    height: 158
                    Slider {
                        id: fader
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Math.min(parent.width, 34)
                        height: 134
                        orientation: Qt.Vertical
                        from: -12
                        to: 12
                        stepSize: 0.5
                        value: MusicQueue.sound.bands[band.index]
                        onMoved: {
                            const all = Array.from(MusicQueue.sound.bands)
                            // The middle holds on a little.
                            all[band.index] = Math.abs(value) < 0.8 ? 0 : value
                            App.setSetting("musicBands", all)
                        }
                        Accessible.name: qsTr("%1 Hz").arg(bands.names[band.index])
                        background: Item {
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 4
                                height: parent.height
                                radius: 2
                                color: Theme.surface3
                                Rectangle {
                                    readonly property real middle: parent.height / 2
                                    readonly property real at: fader.visualPosition * parent.height
                                    width: 4
                                    radius: 2
                                    y: Math.min(at, middle)
                                    height: Math.abs(at - middle)
                                    color: Theme.accent
                                }
                            }
                        }
                        handle: Rectangle {
                            x: (fader.width - width) / 2
                            y: fader.visualPosition * (fader.height - height)
                            width: 16
                            height: 16
                            radius: 8
                            color: "#ffffff"
                            border.width: fader.visualFocus ? 2 : 1
                            border.color: fader.visualFocus ? Theme.accent : Theme.borderStrong
                        }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        text: bands.names[band.index]
                        color: Theme.textFaint
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textXs
                    }
                }
            }
        }
    }
    Item {
        width: parent ? parent.width : 0
        height: 36
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: qsTranslate("WatchPage", "Sleep timer")
            color: Theme.text
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            font.weight: Font.Medium
        }
        Select {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            Accessible.name: qsTranslate("WatchPage", "Sleep timer")
            model: [0, 15, 30, 45, 60, 90].map(n => ({ value: n, label: n ? qsTranslate("WatchPage", "%1 minutes").arg(n) : qsTranslate("WatchPage", "Off") }))
            value: MusicQueue.sleepMinutes
            onPicked: (v) => MusicQueue.sleepAfter(v)
        }
    }
    Switch { label: qsTr("Less voice"); on: MusicQueue.sound.lessVoice; onToggled: (v) => App.setSetting("musicLessVoice", v) }
    Switch { label: qsTr("Skip silence"); on: MusicQueue.sound.skipSilence; onToggled: (v) => App.setSetting("musicSkipSilence", v) }
    actions: ScButton {
        visible: MusicQueue.soundChanged
        text: qsTr("Reset")
        variant: "ghost"
        onClicked: MusicQueue.resetSound()
    }
}
