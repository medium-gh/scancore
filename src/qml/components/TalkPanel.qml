import QtQuick
import Scancore

// What people say of a title, and in the player and readers of the episode
// or chapter open there: reviews first, then the discussion.
Column {
    id: panel
    property string media: "comic"
    property string title
    property string comickHid
    property int anilistId: 0
    property string url
    property string unit
    // "Episode 8", when it is of one.
    property string about: ""
    property bool active: true
    property bool dark: false
    // Whether the friends who read it stand over what is said.
    property bool friends: false
    readonly property int count: talk.count
    topPadding: 16
    spacing: 12

    Loader {
        active: panel.friends && panel.active && Social.sends && Social.friends.length > 0
        visible: item?.visible ?? false
        width: panel.width
        sourceComponent: FriendsOn { media: panel.media; titles: [panel.title] }
    }
    Reviews {
        width: panel.width
        media: panel.media
        title: panel.title
        comickHid: panel.comickHid
        anilistId: panel.anilistId
        url: panel.url
        active: panel.active
        dark: panel.dark
    }
    Discussion {
        id: talk
        width: panel.width
        media: panel.media
        title: panel.title
        comickHid: panel.comickHid
        anilistId: panel.anilistId
        url: panel.url
        unit: panel.unit
        about: panel.about
        active: panel.active
        dark: panel.dark
    }
}
