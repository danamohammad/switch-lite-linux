import QtQuick 2.15

GridView {
    id: grid
    property string name
    property bool loaded: false
    property bool loading: false
    property string token: ""
    property string problem: ""
    property string empty: "Nothing here yet"
    property var items: []
    property var fetch: null        // function (token, done)
    property int serial: 0
    function refresh(force) {
        if ((loaded && !force) || !fetch) return
        loaded = true
        serial += 1
        token = ""
        list.clear()
        items = []
        problem = ""
        load()
    }
    function load() {
        loading = true
        var mine = serial
        fetch(token, function (a) {
            if (mine !== serial) return
            loading = false
            if (!a.ok) { problem = a.error; loaded = items.length > 0; return }
            var have = {}
            items.forEach(function (x) { have[x.id] = 1 })
            a.items.forEach(function (x) { if (!have[x.id]) { items.push(x); list.append({ n: items.length }) } })
            token = a.token || ""
            if (currentIndex < 0) currentIndex = 0
            if (token && items.length < 9) load()
        })
    }
    visible: app.page === name
    anchors.fill: parent
    clip: true
    cellWidth: 420; cellHeight: 326
    leftMargin: 10
    cacheBuffer: 660
    maximumFlickVelocity: 5000
    flickDeceleration: 2200
    boundsBehavior: Flickable.DragAndOvershootBounds
    highlightMoveDuration: 200
    keyNavigationEnabled: true
    model: ListModel { id: list }
    onContentYChanged: if (token && !loading && contentHeight > 0 && contentY - originY > contentHeight - height - 1200) load()
    onDragEnded: if (contentY - originY < -110 && !loading) refresh(true)
    Keys.onReturnPressed: if (currentItem) app.play(items[currentIndex])
    Keys.onUpPressed: {
        if (currentIndex >= 3) moveCurrentIndexUp()
        else if (name === "home") { chips.forceActiveFocus(); positionViewAtBeginning() }
        else { positionViewAtBeginning(); top.forceActiveFocus() }
    }
    Keys.onDownPressed: if (currentIndex + 3 < count) moveCurrentIndexDown(); else if (currentIndex < count - 1) currentIndex = count - 1; else tabs.forceActiveFocus()
    delegate: Item {
        id: card
        width: 420; height: 326
        property var d: grid.items[index] || ({})
        property real done: { var s = app.seconds(d.length), t = app.saved.pos[d.id] || 0; return s && t ? Math.min(1, t / s) : 0 }
        property bool lit: app.buttons && grid.activeFocus && GridView.isCurrentItem
        scale: hit.pressed ? .97 : 1
        Behavior on scale { NumberAnimation { duration: 120 } }
        Rectangle { x: 4; y: 2; width: 412; height: 318; radius: 16; color: "#1d2733"; border.color: "#3ea6ff"; border.width: 3; visible: card.lit }
        Round {
            id: shot
            x: 12; y: 10; width: 396; height: 223
            source: "https://i.ytimg.com/vi/" + card.d.id + "/hq720.jpg"
            second: "https://i.ytimg.com/vi/" + card.d.id + "/mqdefault.jpg"
            Rectangle {
                anchors { right: parent.right; bottom: parent.bottom; margins: 8 }
                visible: !!card.d.length
                width: len.implicitWidth + 12; height: 26; radius: 6
                color: card.d.length === "LIVE" ? "#e60000" : "#cc000000"
                Words { id: len; anchors.centerIn: parent; text: card.d.length || ""; font.pixelSize: 16; font.weight: Font.Medium }
            }
            Rectangle { visible: card.done > 0; x: 4; y: 217; width: 388 * card.done; height: 5; radius: 2; color: "#ff0033" }
        }
        Round { x: 12; y: 244; width: 44; height: 44; radius: 22; source: card.d.avatar || ""; visible: !!card.d.avatar }
        Words { x: card.d.avatar ? 66 : 14; y: 240; width: 406 - x; text: card.d.title || ""; maximumLineCount: 2; wrapMode: Text.Wrap; lineHeightMode: Text.FixedHeight; lineHeight: 24; font.pixelSize: 18; font.weight: Font.Medium }
        Words {
            x: card.d.avatar ? 66 : 14; y: 291; width: 406 - x; color: "#aaa"; font.pixelSize: 15
            text: [card.d.channel, card.d.views, card.d.date].filter(function (t) { return !!t }).join(" · ")
        }
        MouseArea {
            id: hit
            anchors.fill: parent
            onClicked: {
                grid.currentIndex = index
                if (mouse.y > 240 && mouse.x < 60 && card.d.cid) app.openChannel(card.d.cid, card.d.channel, card.d.avatar)
                else app.play(card.d)
            }
        }
    }
    Spinner { parent: grid; anchors.horizontalCenter: parent.horizontalCenter; y: grid.count ? grid.height - 76 : 250; visible: grid.loading }
    Column {
        parent: grid
        anchors.centerIn: parent
        spacing: 18
        visible: !grid.loading && !grid.count
        Words { anchors.horizontalCenter: parent.horizontalCenter; width: 800; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; color: "#aaa"; font.pixelSize: 22; text: grid.problem ? "YouTube didn't answer. Check the Wi-Fi.\n" + grid.problem : grid.empty }
        Pill { anchors.horizontalCenter: parent.horizontalCenter; visible: !!grid.problem; label: "Try again"; onHit: grid.refresh(true) }
    }
}
