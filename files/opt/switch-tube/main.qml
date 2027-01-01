import QtQuick 2.15
import Tube 1.0

Rectangle {
    id: app
    width: 1280; height: 720
    color: "#0f0f0f"
    focus: true

    property string page: "home"
    property var saved: ({ subs: [], history: [], pos: {}, quality: 720, autoplay: true, captions: false })
    property var calls: ({})
    property int counter: 0
    property var now: null          // the video that is open
    property var about: ({})        // its details
    property var channelInfo: ({})
    property bool following: false
    property string trouble: ""
    property bool opening: false
    property int tries: 0
    property var marks: [0, 0, 0]   // asked, answered, picture: for repairs
    property real f: 0              // 1 = video fills the screen
    property real p: 0              // 1 = small player in the corner
    property bool open: now !== null
    property bool mini: open && p > 0.5
    property bool watching: open && p < 0.5
    property bool full: f > 0.5
    onWatchingChanged: link.watching(watching)
    property bool buttons: false      // the last touch was a button, not a finger
    property bool captions: false
    property var subs: []           // every subtitle this video can have
    property var sub: null          // the chosen one
    property bool subBusy: false
    property bool autoplay: true
    property var me: ({ "in": false, name: "", avatar: "" })
    property bool signing: false
    property var topics: ["All", "Gaming", "Music", "Tech", "Movies trailers", "Nature", "Science", "Cars", "Football", "Cooking", "News"]

    Behavior on f { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
    Behavior on p { id: pMove; NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }

    // ---------------------------------------------------------------- requests and memory
    function ask(op, args, done) {
        counter += 1
        calls[counter] = done
        link.ask(counter, op, JSON.stringify(args))
        return counter
    }
    Connections {
        target: link
        function onReply(n, a) {
            var c = app.calls[n]
            delete app.calls[n]
            if (c) c(a)
        }
    }
    function keep() { link.keep(JSON.stringify(saved)) }
    function debug(js) { try { return String(eval(js)) } catch (e) { return "error: " + e } }
    function clock(s) {
        s = Math.max(0, Math.floor(s))
        var h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60, x = s % 60
        return (h ? h + ":" + (m < 10 ? "0" : "") : "") + m + ":" + (x < 10 ? "0" : "") + x
    }
    function seconds(t) {
        return /^[\d:]+$/.test(t || "") ? t.split(":").reduce(function (a, b) { return a * 60 + Number(b) }, 0) : 0
    }
    function isSub(cid) { return saved.subs.some(function (s) { return s.id === cid }) }
    function follow(cid, name, avatar) {
        if (!cid) return
        if (isSub(cid)) saved.subs = saved.subs.filter(function (s) { return s.id !== cid })
        else saved.subs.push({ id: cid, name: name, avatar: avatar })
        following = isSub(cid)
        subsFeed.loaded = false
        subsFeed.people = saved.subs.slice()
        keep()
    }
    function remember(v) {
        saved.history = [v].concat(saved.history.filter(function (h) { return h.id !== v.id })).slice(0, 200)
        youFeed.loaded = false
        keep()
    }
    function savePlace() {
        if (now && player.playing && player.length > 60) {
            saved.pos[now.id] = player.time > player.length - 15 ? 0 : Math.floor(player.time)
            keep()
        }
    }

    Component.onCompleted: {
        var s = JSON.parse(link.state())
        for (var k in s) saved[k] = s[k]
        subsFeed.people = saved.subs.slice()
        if (saved.me) me = saved.me
        checkMe()
        captions = saved.captions
        autoplay = saved.autoplay
        go("home")
        app.forceActiveFocus()
        homeFeed.forceActiveFocus()
    }

    // ---------------------------------------------------------------- pages
    function feed() { return { home: homeFeed, search: searchFeed, subs: subsFeed, you: youFeed, channel: channelFeed }[page] }
    function go(name) {
        page = name
        if (name === "search" && !searchFeed.query) { typing.show(); return }
        typing.visible = false
        feed().refresh()
        if (!watching) feed().forceActiveFocus()
    }
    function openChannel(cid, name, avatar) {
        if (!cid) return
        channelInfo = { id: cid, name: name, avatar: avatar }
        following = isSub(cid)
        channelFeed.loaded = false
        if (open) p = 1
        go("channel")
    }

    // ---------------------------------------------------------------- playing
    function play(v) {
        savePlace()
        player.stop()
        now = v
        about = { title: v.title, channel: v.channel, views: v.views, date: v.date, avatar: v.avatar, cid: v.cid, subs: "", about: "", items: [] }
        following = isSub(v.cid)
        nextList.model = []
        words.expanded = false
        menu.visible = false
        p = 0
        tries = 0
        remember(v)
        start(saved.pos[v.id] || 0)
        ask("watch", { id: v.id }, function (a) {
            if (!now || now.id !== v.id || !a.ok) return
            if (!a.title) a.title = v.title
            if (!a.channel) a.channel = v.channel
            about = a
            following = isSub(a.cid)
            nextList.model = a.items
        })
        stage.forceActiveFocus()
    }
    function start(at) {
        var v = now
        trouble = ""
        opening = true
        subs = []; sub = null; subBusy = false; subAgain.stop(); note.text = ""
        marks = [Date.now(), 0, 0]
        ask("open", { id: v.id, height: saved.quality }, function (a) {
            if (!now || now.id !== v.id) return
            if (!a.ok) { opening = false; trouble = a.error; return }
            marks[1] = Date.now() - marks[0]
            stage.size = a.size
            stage.live = a.live
            player.load(a.video, a.audio, a.live ? 0 : at)
            subs = a.subs
            sub = null
            if (captions) showSub(bestSub())
        })
    }
    // ---------------------------------------------------------------- subtitles
    function findSub(kinds, code) {
        for (var i = 0; i < kinds.length; i++)
            for (var exact = 1; exact >= 0; exact--)
                for (var j = 0; j < subs.length; j++)
                    if (subs[j].kind === kinds[i] && (code === "" || subs[j].code === code || !exact && subs[j].code.split("-")[0] === code.split("-")[0])) return subs[j]
        return null
    }
    function bestSub() {            // the language chosen last, however this video has it
        return (saved.sub ? findSub(["own", "auto", "to"], saved.sub) : null) || findSub(["own", "auto"], "en") || findSub(["auto", "own"], "")
    }
    function sameSub(a, b) { return !!a && !!b && a.kind === b.kind && a.code === b.code }
    function subTag(s) { return s.kind === "own" ? "From the video" : s.kind === "auto" ? "Automatic" : "Translated" }
    function chooseSub(s) {
        captions = saved.captions = s !== null
        if (s) { saved.sub = s.code; saved.subUsed = [s.code].concat((saved.subUsed || []).filter(function (c) { return c !== s.code })).slice(0, 4) }
        keep()
        showSub(s)
    }
    function showSub(s, again) {
        var v = now
        if (!again) subAgain.interval = 30000
        sub = s; subBusy = false; subAgain.stop(); if (!again) note.text = ""
        if (!s) { player.caption(""); return }
        subBusy = true
        var first = s.kind === "to" ? findSub(["own"], "en") || findSub(["auto"], "") || findSub(["own"], "") : null
        ask("caption", { id: v.id, kind: s.kind, code: s.code }, function (a) {
            if (now !== v || sub !== s) return
            subBusy = false
            if (a.ok) { first = null; player.caption(a.path); note.text = "" }
            else if (a.error === "busy") {
                if (!again) note.say("YouTube is limiting translations right now. " + s.name + " comes as soon as it lets us.")
                subAgain.interval = Math.min(600000, subAgain.interval * 2); subAgain.restart()
            }
            else if (a.error === "empty") note.say("There are no words in " + s.name + " for this video.")
            else note.say("The subtitles didn't load. Check the Wi-Fi and choose them again.")
        })
        if (first) ask("caption", { id: v.id, kind: first.kind, code: first.code }, function (a) {       // the original words until the translation is here
            if (now === v && sub === s && first && a.ok) player.caption(a.path)
        })
    }
    Timer { id: subAgain; onTriggered: if (app.open && app.sub) app.showSub(app.sub, true) }

    function shut() {
        savePlace()
        player.stop()
        now = null
        opening = false
        f = 0
        feed().forceActiveFocus()
    }
    function playNext() {
        if (nextList.model.length) play(nextList.model[0])
    }
    function trigger(by) { if (watching && !typing.visible && !menu.visible && !picker.visible) jump(by) }

    // ---------------------------------------------------------------- the account
    function setMe(a) {
        var changed = a["in"] !== me["in"]
        me = { "in": a["in"], name: a.name || "", avatar: a.avatar || "" }
        saved.me = me
        keep()
        if (changed) { homeFeed.loaded = false; subsFeed.loaded = false; if (page === "home" || page === "subs") feed().refresh(true) }
    }
    function checkMe() {
        ask("account", {}, function (a) {
            if (!a.ok) return
            setMe(a)
            if (signing && a["in"]) { signing = false; link.logged() }
        })
    }
    function signIn() { signing = true; link.login(); signCheck.restart() }
    function signOut() { ask("leave", {}, function (a) { setMe({ "in": false }) }) }
    Timer {
        id: signCheck
        interval: 4000; repeat: true
        onTriggered: {
            if (!app.signing) { stop(); return }
            app.checkMe()
            if (!link.asking()) { app.signing = false; stop() }       // closed by hand: one last look was just asked for
        }
    }
    function jump(by) { player.seek(Math.max(0, Math.min(player.length - 1, player.time + by))); stage.flash(by) }

    function back() {
        if (picker.visible) picker.hide()
        else if (menu.visible) menu.visible = false
        else if (typing.visible) { typing.visible = false; if (searchFeed.query) searchFeed.forceActiveFocus(); else go("home") }
        else if (watching && full) f = 0
        else if (watching) { p = 1; feed().forceActiveFocus() }
        else if (page === "channel") go("home")
        else if (!tabs.activeFocus) tabs.forceActiveFocus()
        else if (mini) shut()
        else { link.home(); Qt.quit() }
    }
    Keys.onPressed: {
        if (event.key === Qt.Key_Backspace || event.key === Qt.Key_Escape) { back(); event.accepted = true }
        else if (event.key === Qt.Key_Space && open) { player.pause(!player.paused); event.accepted = true }
    }

    // In the background the picture stops, and after ten quiet minutes the app gives its memory back.
    Connections {
        target: Qt.application
        function onStateChanged() {
            if (Qt.application.state !== Qt.ApplicationActive) { player.pause(true); app.savePlace(); if (!app.signing) quiet.restart() }
            else quiet.stop()
        }
    }
    Timer { id: quiet; interval: 600000; onTriggered: Qt.quit() }
    Timer { interval: 15000; repeat: true; running: app.open && !player.paused; onTriggered: app.savePlace() }

    // ---------------------------------------------------------------- a page of videos
    Item {
        id: browse
        anchors.fill: parent
        visible: !(app.watching && app.p === 0)
        Item {
            id: pages
            anchors { left: parent.left; right: parent.right; top: parent.top; bottom: tabs.top; topMargin: 64 }
            clip: true

            Feed {
                id: homeFeed
                name: "home"
                property string topic: "All"
                anchors.topMargin: 62
                fetch: function (token, done) {
                    if (topic !== "All") { app.ask("search", token ? { token: token } : { q: topic }, done); return }
                    if (app.me["in"]) {
                        app.ask("own", token ? { token: token } : { page: "home" }, function (a) {
                            if (a.ok && (a.items.length || token)) done(a); else guess("", done)
                        })
                        return
                    }
                    guess(token, done)
                }
                function guess(token, done) {
                    var h = app.saved.history, seeds = []
                    if (token) for (var i = 0; i < 4 && items.length; i++) seeds.push(items[Math.floor(Math.random() * items.length)].id)
                    else seeds = h.slice(0, 5).map(function (v) { return v.id })
                    app.ask("home", { seeds: seeds, subs: token ? [] : app.saved.subs.slice(-8).map(function (s) { return s.id }), skip: h.slice(0, 60).map(function (v) { return v.id }) },
                            function (a) { if (a.ok && a.items.length) a.token = "more"; done(a) })
                }
            }
            ListView {
                id: chips
                visible: app.page === "home"
                width: parent.width; height: 58
                orientation: ListView.Horizontal
                spacing: 10; leftMargin: 20; rightMargin: 20
                model: app.topics
                highlightMoveDuration: 180
                delegate: Pill {
                    y: 4; label: modelData
                    on: homeFeed.topic === modelData
                    lit: app.buttons && chips.activeFocus && ListView.isCurrentItem
                    onHit: { chips.currentIndex = index; homeFeed.topic = modelData; homeFeed.refresh(true) }
                }
                Keys.onReturnPressed: currentItem.hit()
                Keys.onDownPressed: homeFeed.forceActiveFocus()
                Keys.onUpPressed: top.forceActiveFocus()
            }

            Feed {
                id: searchFeed
                name: "search"
                property string query: ""
                empty: "No videos found"
                fetch: function (token, done) { app.ask("search", token ? { token: token } : { q: query }, done) }
            }
            Feed {
                id: subsFeed
                name: "subs"
                property var people: []
                anchors.topMargin: people.length ? 120 : 0
                empty: "Channels you subscribe to show up here"
                fetch: function (token, done) {
                    if (app.me["in"]) { app.ask("own", token ? { token: token } : { page: "subs" }, done); return }
                    if (!people.length) { done({ ok: true, items: [] }); return }
                    app.ask("latest", { subs: people.map(function (s) { return s.id }) }, done)
                }
            }
            ListView {
                visible: app.page === "subs" && subsFeed.people.length > 0
                width: parent.width; height: 116
                orientation: ListView.Horizontal
                spacing: 8; leftMargin: 20
                model: subsFeed.people
                delegate: MouseArea {
                    width: 112; height: 112
                    onClicked: app.openChannel(modelData.id, modelData.name, modelData.avatar)
                    Round { anchors.horizontalCenter: parent.horizontalCenter; y: 4; width: 72; height: 72; radius: 36; source: modelData.avatar }
                    Words { y: 82; width: 112; horizontalAlignment: Text.AlignHCenter; text: modelData.name; font.pixelSize: 15; color: "#aaa" }
                }
            }
            Feed {
                id: youFeed
                name: "you"
                anchors.topMargin: 62
                empty: "Videos you watch show up here"
                fetch: function (token, done) { done({ ok: true, items: app.saved.history.slice() }) }
            }
            Item {
                visible: app.page === "you"
                width: parent.width; height: 60
                Words { x: 24; anchors.verticalCenter: parent.verticalCenter; text: "History"; font.pixelSize: 26; font.weight: Font.Bold }
                Round { x: 168; anchors.verticalCenter: parent.verticalCenter; width: 44; height: 44; radius: 22; visible: app.me["in"] && !!app.me.avatar; source: app.me.avatar || "" }
                Words { x: 222; width: 300; anchors.verticalCenter: parent.verticalCenter; visible: app.me["in"]; text: app.me.name || "Signed in"; font.pixelSize: 20 }
                Pill {
                    property bool sure: false
                    anchors { right: parent.right; rightMargin: 250; verticalCenter: parent.verticalCenter }
                    label: app.signing ? "Waiting for Google…" : !app.me["in"] ? "Sign in" : sure ? "Tap again to sign out" : "Sign out"
                    on: !app.me["in"]
                    onHit: {
                        if (!app.me["in"]) { app.signIn(); return }
                        if (!sure) { sure = true; notSure.restart(); return }
                        sure = false
                        app.signOut()
                    }
                    Timer { id: notSure; interval: 3000; onTriggered: parent.sure = false }
                }
                Pill {
                    property bool sure: false
                    anchors { right: parent.right; rightMargin: 20; verticalCenter: parent.verticalCenter }
                    visible: youFeed.count > 0
                    label: sure ? "Tap again to clear" : "Clear history"
                    onHit: {
                        if (!sure) { sure = true; unsure.restart(); return }
                        sure = false
                        app.saved.history = []
                        app.saved.pos = {}
                        app.keep()
                        youFeed.refresh(true)
                    }
                    Timer { id: unsure; interval: 3000; onTriggered: parent.sure = false }
                }
            }
            Feed {
                id: channelFeed
                name: "channel"
                anchors.topMargin: 92
                fetch: function (token, done) {
                    var c = app.channelInfo
                    app.ask("channel", token ? { cid: c.id, token: token } : { cid: c.id }, function (a) {
                        if (a.ok && a.name && app.channelInfo.id === c.id) app.channelInfo = { id: c.id, name: a.name, avatar: a.avatar || c.avatar }
                        done(a)
                    })
                }
            }
            Item {
                visible: app.page === "channel"
                width: parent.width; height: 90
                Tap { x: 8; anchors.verticalCenter: parent.verticalCenter; icon: "left"; onClicked: app.go("home") }
                Round { x: 76; anchors.verticalCenter: parent.verticalCenter; width: 72; height: 72; radius: 36; source: app.channelInfo.avatar || "" }
                Words { x: 166; width: 780; anchors.verticalCenter: parent.verticalCenter; text: app.channelInfo.name || ""; font.pixelSize: 27; font.weight: Font.Bold }
                Pill {
                    anchors { right: parent.right; rightMargin: 20; verticalCenter: parent.verticalCenter }
                    property bool have: app.following || false
                    label: have ? "Subscribed" : "Subscribe"; on: !have
                    onHit: app.follow(app.channelInfo.id, app.channelInfo.name, app.channelInfo.avatar)
                }
            }
        }

        // the top bar
        FocusScope {
            id: top
            width: parent.width; height: 64
            Rectangle { x: 22; y: 17; width: 42; height: 30; radius: 9; color: "#ff0033"; Icon { anchors.centerIn: parent; name: "play"; box: 17 } }
            Words { x: 72; y: 11; text: "YouTube"; font.pixelSize: 27; font.weight: Font.Bold; font.letterSpacing: -1 }
            Rectangle {
                x: 330; y: 8; width: 620; height: 48; radius: 24
                color: "#1e1e1e"; border.width: app.buttons && top.activeFocus ? 3 : 1; border.color: app.buttons && top.activeFocus ? "#3ea6ff" : "#333"
                Icon { x: 18; anchors.verticalCenter: parent.verticalCenter; name: "search"; box: 24 }
                Words { x: 54; width: 540; anchors.verticalCenter: parent.verticalCenter; text: searchFeed.query || "Search YouTube"; color: searchFeed.query ? "#f1f1f1" : "#888" }
                MouseArea { anchors.fill: parent; onClicked: typing.show() }
            }
            Keys.onReturnPressed: typing.show()
            Keys.onDownPressed: app.page === "home" ? chips.forceActiveFocus() : app.feed().forceActiveFocus()
        }

        // the tab bar
        FocusScope {
            id: tabs
            property int at: 0
            property var names: ["home", "search", "subs", "you"]
            anchors.bottom: parent.bottom
            width: parent.width; height: 66
            onActiveFocusChanged: if (activeFocus) at = Math.max(0, names.indexOf(app.page))
            Rectangle { anchors.fill: parent; color: "#0f0f0f" }
            Rectangle { width: parent.width; height: 1; color: "#2a2a2a" }
            Row {
                anchors.fill: parent
                Repeater {
                    model: ["Home", "Search", "Subscriptions", "You"]
                    MouseArea {
                        width: 320; height: 66
                        property bool here: app.page === tabs.names[index]
                        onClicked: tabs.pick(index)
                        Rectangle { anchors.centerIn: parent; width: 190; height: 60; radius: 16; color: "#1d2733"; border.color: "#3ea6ff"; border.width: 3; visible: app.buttons && tabs.activeFocus && tabs.at === index }
                        Icon { anchors.horizontalCenter: parent.horizontalCenter; y: 7; name: index === 0 && !parent.here ? "home0" : tabs.names[index]; opacity: parent.here ? 1 : .6 }
                        Words { anchors.horizontalCenter: parent.horizontalCenter; y: 39; text: modelData; font.pixelSize: 15; opacity: parent.here ? 1 : .6 }
                    }
                }
            }
            function pick(i) {
                var n = names[i], again = app.page === n
                if (n === "search") { app.page = "search"; typing.show(); return }
                if (again) { app.feed().positionViewAtBeginning(); app.feed().refresh(n !== "you") }
                app.go(n)
            }
            Keys.onLeftPressed: at = Math.max(0, at - 1)
            Keys.onRightPressed: at = Math.min(3, at + 1)
            Keys.onUpPressed: app.feed().forceActiveFocus()
            Keys.onReturnPressed: pick(at)
        }
    }

    // ---------------------------------------------------------------- search with its own keyboard
    Rectangle {
        id: typing
        property alias text: field.text
        property var ideas: []
        property int row: 1
        property int col: 0
        property bool kurdish: false
        property var rows: kurdish
            ? [["1","2","3","4","5","6","7","8","9","0"], ["ق","و","ە","ر","ت","ی","ێ","ئ","ح","ۆ","پ"], ["ا","س","ش","د","ف","گ","ه","ژ","ک","ل","ڵ"], ["ز","خ","ج","چ","ڤ","ب","ن","م","ع","غ","ڕ"], ["EN", " ", "erase", "search"]]
            : [["1","2","3","4","5","6","7","8","9","0"], ["q","w","e","r","t","y","u","i","o","p"], ["a","s","d","f","g","h","j","k","l","'"], ["z","x","c","v","b","n","m","-",".","&"], ["کو", " ", "erase", "search"]]
        function show() {                // the last search stays, ready to be changed
            text = searchFeed.query
            field.cursorPosition = text.length
            ideas = text ? [] : (app.saved.searches || []).slice(0, 6)
            if (text) later.restart()
            row = 1; col = 0
            visible = true
            forceActiveFocus()
        }
        function press(k) {
            if (k === "search") { find(text); return }
            if (k === "EN" || k === "کو") { kurdish = !kurdish; return }
            var at = field.cursorPosition
            if (k !== "erase") field.insert(at, k)
            else if (at > 0) field.remove(at - 1, at)
            later.restart()
        }
        function fill(q) { text = q; field.cursorPosition = q.length; row = 1; later.restart() }      // takes a suggestion to change it, without searching yet
        function find(q) {
            q = q.trim()
            if (!q) return
            app.saved.searches = [q].concat((app.saved.searches || []).filter(function (s) { return s !== q })).slice(0, 12)
            app.keep()
            searchFeed.query = q
            if (app.open) app.p = 1
            app.page = "search"
            visible = false
            searchFeed.refresh(true)
            searchFeed.forceActiveFocus()
        }
        visible: false
        z: 5
        anchors.fill: parent
        color: "#0f0f0f"
        Timer {
            id: later
            interval: 220
            onTriggered: {
                var q = typing.text
                if (!q.trim()) { typing.ideas = (app.saved.searches || []).slice(0, 6); return }
                app.ask("suggest", { q: q }, function (a) { if (a.ok && q === typing.text) typing.ideas = a.words })
            }
        }
        Keys.onPressed: {
            var r = rows[row], k = event.key
            event.accepted = true
            if (k === Qt.Key_Left) { if (row >= 0) col = (Math.min(col, r.length - 1) + r.length - 1) % r.length }
            else if (k === Qt.Key_Right) { if (row >= 0) col = (Math.min(col, r.length - 1) + 1) % r.length }
            else if (k === Qt.Key_Down) { if (row < 4) move(row + 1) }
            else if (k === Qt.Key_Up) { if (row > -ideas.length) move(row - 1) }
            else if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (row < 0) find(ideas[ideas.length + row]); else press(r[Math.min(col, r.length - 1)]) }
            else if (k === Qt.Key_Backspace && text) press("erase")
            else if (k === Qt.Key_Backspace || k === Qt.Key_Escape) app.back()
            else if (event.text && event.text >= " ") press(event.text)
            else event.accepted = false
        }
        function move(to) {             // keeps the place on the line when lines have different lengths
            var a = row >= 0 ? rows[row].length : 1, b = to >= 0 ? rows[to].length : 1
            col = Math.min(b - 1, Math.floor((col + .5) * b / a))
            row = to
        }
        MouseArea { anchors.fill: parent }
        Tap { x: 12; y: 4; icon: "left"; onClicked: app.back() }
        Rectangle {
            x: 84; y: 8; width: 1100; height: 50; radius: 25; color: "#1e1e1e"; border.color: "#3ea6ff"; border.width: 2
            Item {
                x: 24; width: 1010; height: parent.height; clip: true
                TextInput {                 // only shows and edits the words: the keys come from the keyboard below
                    id: field
                    width: parent.width; anchors.verticalCenter: parent.verticalCenter
                    color: "#f1f1f1"; font.family: "Noto Sans"; font.pixelSize: 23
                    activeFocusOnPress: false
                    cursorVisible: typing.visible
                    cursorDelegate: Rectangle {
                        width: 2; color: "#3ea6ff"
                        SequentialAnimation on opacity { running: typing.visible; loops: Animation.Infinite; NumberAnimation { to: 0; duration: 500 } NumberAnimation { to: 1; duration: 500 } }
                    }
                }
                MouseArea {                 // a finger puts the line between two letters
                    anchors.fill: parent
                    onPressed: field.cursorPosition = field.positionAt(mouse.x)
                    onPositionChanged: field.cursorPosition = field.positionAt(mouse.x)
                }
            }
            Words { x: 30; anchors.verticalCenter: parent.verticalCenter; text: "Search YouTube"; color: "#777"; font.pixelSize: 23; visible: !typing.text }
            Tap { visible: !!typing.text; x: parent.width - 56; y: -5; icon: "close"; box: 22; onClicked: { typing.text = ""; later.restart() } }
        }
        Column {
            x: 84; y: 66
            Repeater {
                model: typing.ideas
                MouseArea {
                    width: 1100; height: 48
                    onClicked: typing.find(modelData)
                    Rectangle { anchors.fill: parent; radius: 12; color: parent.pressed ? "#2a2a2a" : "#1d2733"; visible: parent.pressed || (app.buttons && typing.row === index - typing.ideas.length); border.color: "#3ea6ff"; border.width: 2 }
                    Icon { x: 20; anchors.verticalCenter: parent.verticalCenter; name: "search"; box: 22; opacity: .6 }
                    Words { x: 58; width: 970; anchors.verticalCenter: parent.verticalCenter; text: modelData; font.pixelSize: 21 }
                    MouseArea { anchors.right: parent.right; width: 72; height: 48; onClicked: typing.fill(modelData); Icon { anchors.centerIn: parent; name: "fill"; box: 24; opacity: parent.pressed ? 1 : .6 } }
                }
            }
        }
        Column {
            id: keys
            anchors { bottom: parent.bottom; bottomMargin: 8; horizontalCenter: parent.horizontalCenter }
            spacing: 7
            Repeater {
                model: 5
                Row {
                    property int line: index
                    property var set: typing.rows[index]
                    spacing: 8
                    Repeater {
                        model: parent.set
                        Rectangle {
                            property bool lit: app.buttons && typing.row === line && Math.min(typing.col, set.length - 1) === index
                            width: line < 4 ? (1240 - 8 * (set.length - 1)) / set.length : [150, 610, 180, 276][index]
                            height: 60; radius: 11
                            color: keyHit.pressed ? "#6a6a6a" : modelData === "search" ? "#3ea6ff" : line === 4 && index !== 1 ? "#2c2c2e" : "#48484a"
                            border.width: lit ? 3 : 0
                            border.color: modelData === "search" ? "#fff" : "#3ea6ff"
                            Words { anchors.centerIn: parent; text: modelData.length < 3 && modelData !== " " ? modelData : modelData === " " ? "space" : ""; font.pixelSize: modelData === " " ? 18 : 27 }
                            Icon { anchors.centerIn: parent; name: modelData.length > 2 ? modelData : "" }
                            MouseArea { id: keyHit; anchors.fill: parent; onPressed: { typing.row = line; typing.col = index } onClicked: typing.press(modelData) }
                        }
                    }
                }
            }
        }
    }

    // ---------------------------------------------------------------- the watch page
    Item {
        id: watch
        anchors.fill: parent
        visible: app.open && app.p < 1
        opacity: 1 - app.p
        y: 0
        transform: Translate { y: app.p * 500 }
        Rectangle { anchors.fill: parent; color: "#0f0f0f"; MouseArea { anchors.fill: parent } }

        Flickable {
            id: words
            property bool expanded: false
            x: 0; y: 480; width: 832; height: 240
            clip: true
            contentHeight: info.height + 30
            visible: app.f < 1
            Column {
                id: info
                x: 20; width: 796; spacing: 10
                Words { width: parent.width; text: app.about.title || ""; font.pixelSize: 23; font.weight: Font.Bold; wrapMode: Text.Wrap; maximumLineCount: words.expanded ? 6 : 2 }
                Words { width: parent.width; text: [app.about.views, app.about.date].filter(function (t) { return !!t }).join(" · "); color: "#aaa"; font.pixelSize: 17 }
                Item {
                    width: parent.width; height: 62
                    Round { y: 5; width: 52; height: 52; radius: 26; source: app.about.avatar || "" }
                    Words { x: 66; y: 6; width: 470; text: app.about.channel || ""; font.pixelSize: 20; font.weight: Font.Medium }
                    Words { x: 66; y: 33; width: 470; text: app.about.subs || ""; color: "#aaa"; font.pixelSize: 15 }
                    MouseArea { width: 540; height: 62; onClicked: app.openChannel(app.about.cid, app.about.channel, app.about.avatar) }
                    Pill {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        visible: !!app.about.cid
                        label: app.following ? "Subscribed" : "Subscribe"; on: !app.following
                        onHit: app.follow(app.about.cid, app.about.channel, app.about.avatar)
                    }
                }
                Rectangle {
                    width: parent.width; height: aboutText.height + 28; radius: 14; color: "#1e1e1e"
                    visible: !!app.about.about
                    Words { id: aboutText; x: 16; y: 14; width: 764; text: app.about.about || ""; wrapMode: Text.Wrap; maximumLineCount: words.expanded ? 60 : 2; font.pixelSize: 17; color: "#ddd" }
                    MouseArea { anchors.fill: parent; onClicked: words.expanded = !words.expanded }
                }
            }
        }

        ListView {
            id: nextList
            x: 848; y: 0; width: 432; height: 720
            visible: app.f < 1
            clip: true
            cacheBuffer: 500
            maximumFlickVelocity: 5000
            model: []
            highlightMoveDuration: 180
            header: Item {
                width: 432; height: 62
                Words { x: 4; anchors.verticalCenter: parent.verticalCenter; text: "Up next"; font.pixelSize: 22; font.weight: Font.Bold }
                Words { anchors { right: toggle.left; rightMargin: 10; verticalCenter: parent.verticalCenter } text: "Autoplay"; color: "#aaa"; font.pixelSize: 16 }
                Rectangle {
                    id: toggle
                    property bool on: app.autoplay
                    anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter }
                    width: 54; height: 30; radius: 15; color: on ? "#3ea6ff" : "#48484a"
                    Behavior on color { ColorAnimation { duration: 150 } }
                    Rectangle { x: parent.on ? 27 : 3; y: 3; width: 24; height: 24; radius: 12; Behavior on x { NumberAnimation { duration: 150 } } }
                    MouseArea { anchors { fill: parent; margins: -14 } onClicked: { app.autoplay = !app.autoplay; app.saved.autoplay = app.autoplay; app.keep() } }
                }
            }
            Keys.onUpPressed: currentIndex > 0 ? decrementCurrentIndex() : stage.forceActiveFocus()
            Keys.onLeftPressed: stage.forceActiveFocus()
            Keys.onReturnPressed: if (model[currentIndex]) app.play(model[currentIndex])
            delegate: MouseArea {
                id: small
                width: 432; height: 112
                onClicked: app.play(modelData)
                Rectangle { x: 0; y: 2; width: 426; height: 108; radius: 12; color: "#1d2733"; border.color: "#3ea6ff"; border.width: 3; visible: app.buttons && nextList.activeFocus && small.ListView.isCurrentItem }
                Round {
                    x: 6; y: 8; width: 171; height: 96; radius: 9
                    source: "https://i.ytimg.com/vi/" + modelData.id + "/mqdefault.jpg"
                    Rectangle {
                        anchors { right: parent.right; bottom: parent.bottom; margins: 5 }
                        visible: !!modelData.length; width: l.implicitWidth + 8; height: 20; radius: 4; color: "#cc000000"
                        Words { id: l; anchors.centerIn: parent; text: modelData.length || ""; font.pixelSize: 13 }
                    }
                }
                Words { x: 188; y: 8; width: 234; text: modelData.title; font.pixelSize: 16; font.weight: Font.Medium; wrapMode: Text.Wrap; maximumLineCount: 2; lineHeightMode: Text.FixedHeight; lineHeight: 22 }
                Words { x: 188; y: 58; width: 234; text: modelData.channel; color: "#aaa"; font.pixelSize: 14 }
                Words { x: 188; y: 80; width: 234; text: [modelData.views, modelData.date].filter(function (t) { return !!t }).join(" · "); color: "#aaa"; font.pixelSize: 14 }
            }
            Spinner { parent: nextList; anchors.centerIn: parent; visible: !nextList.count && !app.trouble }
        }
    }

    // ---------------------------------------------------------------- the video itself
    FocusScope {
        id: stage
        property string size: ""
        property bool live: false
        property bool shown: true
        property real bx: 0
        property real bw: 832 + 448 * app.f
        width: bw + (320 - bw) * app.p
        height: width * 9 / 16
        x: (1280 - 320 - 18) * app.p
        y: (720 - 66 - 180 - 16) * app.p
        visible: app.open
        function wake() { shown = true; rest.restart() }
        function flash(by) { side.by = by; side.total = blink.running ? side.total + by : by; blink.restart() }
        Timer { id: rest; interval: 3000; onTriggered: if (!player.paused && !app.opening && !bar.held && !menu.visible) stage.shown = false }
        onShownChanged: if (shown) rest.restart()

        Rectangle { anchors { fill: parent; margins: -app.p * 2 } color: app.p > 0 ? "#333" : "#000"; radius: 2 }
        Player {
            id: player
            width: 1280; height: 720            // always drawn at one size, so moving and shrinking stays smooth
            transformOrigin: Item.TopLeft
            scale: stage.width / 1280
            opacity: app.opening && !playing ? 0 : 1
            onPlayingChanged: if (playing) { app.marks[2] = Date.now() - app.marks[0]; app.opening = false; stage.wake() }
            onPausedChanged: stage.wake()
            onEnded: {
                app.savePlace()
                if (app.autoplay && Qt.application.state === Qt.ApplicationActive) app.playNext(); else stage.wake()
            }
            onFailed: {
                if (!app.now) return
                if (app.tries < 1) { app.tries += 1; app.start(time) }
                else { app.opening = false; app.trouble = "This video didn't open." }
            }
        }
        Image {
            anchors.fill: parent
            visible: app.opening
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            source: app.now ? "https://i.ytimg.com/vi/" + app.now.id + "/mqdefault.jpg" : ""
            Rectangle { anchors.fill: parent; color: "#90000000" }
        }

        // fingers on the picture
        MouseArea {
            id: touch
            property real startY: 0
            property real startX: 0
            property real last: 0
            property bool moved: false
            property int half: 0
            anchors.fill: parent
            preventStealing: true
            onPressed: { var g = mapToItem(app, mouse.x, mouse.y); startX = g.x; startY = g.y; moved = false }
            onPositionChanged: {
                var g = mapToItem(app, mouse.x, mouse.y), dy = g.y - startY
                if (!moved && Math.abs(dy) < 24) return
                moved = true
                if (app.p < 1 && !app.full && dy > 0 || app.p > 0 && app.p < 1) { pMove.enabled = false; app.p = Math.max(0, Math.min(.98, dy / 480)); pMove.enabled = true }
            }
            onReleased: {
                if (!moved) return
                var dy = mapToItem(app, mouse.x, mouse.y).y - startY, dx = mapToItem(app, mouse.x, mouse.y).x - startX
                if (app.mini && app.p === 1) { if (dy < -30) app.p = 0; else if (Math.abs(dx) > 90 || dy > 40) app.shut(); return }
                if (app.full) { if (dy > 90) app.f = 0; return }
                if (dy < -60) { app.p = 0; app.f = 1; return }
                app.p = dy > 130 ? 1 : 0
                if (app.p === 1 || dy > 130) app.feed().forceActiveFocus()
            }
            onClicked: {
                if (moved) return
                if (app.mini) { app.p = 0; stage.forceActiveFocus(); return }
                stage.forceActiveFocus()
                var t = Date.now(), s = mouse.x < width * .36 ? -1 : mouse.x > width * .64 ? 1 : 0
                if (s && s === half && t - last < 330) { app.jump(10 * s); stage.shown = false; last = t; return }
                last = t; half = s
                if (stage.shown) { stage.shown = false; rest.stop() } else stage.wake()
            }
        }

        // back and forward
        Item {
            id: side
            property int by: 10
            property int total: 10
            anchors.fill: parent
            opacity: 0
            clip: true
            SequentialAnimation { id: blink; NumberAnimation { target: side; property: "opacity"; to: 1; duration: 80 } PauseAnimation { duration: 420 } NumberAnimation { target: side; property: "opacity"; to: 0; duration: 220 } }
            Rectangle { width: parent.width; height: parent.height * 1.8; radius: height / 2; y: -parent.height * .4; x: side.by > 0 ? parent.width * .64 : -parent.width * .64; color: "#28ffffff" }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                x: parent.width * (side.by > 0 ? .82 : .18) - width / 2
                Icon { anchors.horizontalCenter: parent.horizontalCenter; name: side.by > 0 ? "ahead" : "back"; box: 44 }
                Words { text: Math.abs(side.total) + " seconds"; font.pixelSize: 18; font.weight: Font.Medium }
            }
        }

        // the controls
        Item {
            anchors.fill: parent
            visible: opacity > 0 && app.p < .05
            opacity: stage.shown && !app.trouble ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 180 } }
            Rectangle { anchors.fill: parent; color: "#70000000" }
            Tap { x: 8; y: 6; icon: "down"; onClicked: { app.f = 0; app.p = 1; app.feed().forceActiveFocus() } }
            Words { x: 76; y: 20; width: parent.width - 300; visible: app.full; text: app.about.title || ""; font.pixelSize: 21; font.weight: Font.Medium }
            Row {
                anchors { right: parent.right; rightMargin: 8 }
                y: 6
                MouseArea {
                    width: 60; height: 60
                    onClicked: { menu.visible = false; picker.show() }
                    Rectangle { property bool on: app.captions; anchors.centerIn: parent; width: 36; height: 27; radius: 5; color: on ? "#fff" : "transparent"; border.width: 2; border.color: "#fff"
                        Words { anchors.centerIn: parent; text: "CC"; font.pixelSize: 15; font.weight: Font.Bold; color: parent.on ? "#000" : "#fff" } }
                }
                Tap { icon: "gear"; onClicked: { menu.visible = !menu.visible; stage.wake() } }
            }
            Row {
                anchors.centerIn: parent
                spacing: 54
                visible: !app.opening && !player.waiting
                Tap { width: 76; height: 76; box: 44; icon: "back"; onClicked: { app.jump(-10); stage.wake() } Words { anchors.centerIn: parent; anchors.verticalCenterOffset: 2; text: "10"; font.pixelSize: 13; font.weight: Font.Bold } }
                Tap { width: 76; height: 76; box: 56; icon: player.paused ? "play" : "pause"; onClicked: { player.pause(!player.paused); stage.wake() } }
                Tap { width: 76; height: 76; box: 44; icon: "ahead"; onClicked: { app.jump(10); stage.wake() } Words { anchors.centerIn: parent; anchors.verticalCenterOffset: 2; text: "10"; font.pixelSize: 13; font.weight: Font.Bold } }
            }
            Words {
                x: 20; y: parent.height - 72
                text: stage.live ? "LIVE" : app.clock(bar.held ? bar.pick * player.length : player.time) + " / " + app.clock(player.length)
                font.pixelSize: 18; font.weight: Font.Medium
            }
            Words { x: parent.width - 76 - width - 12; y: parent.height - 72; text: stage.size; color: "#ccc"; font.pixelSize: 16 }
            Tap { x: parent.width - 68; y: parent.height - 88; icon: app.full ? "small" : "full"; onClicked: { app.f = app.full ? 0 : 1; stage.wake() } }
        }
        // the progress line, always there on the small player and under the video
        Item {
            id: bar
            property bool held: false
            property real pick: 0
            property real at: held ? pick : player.length > 0 ? Math.min(1, player.time / player.length) : 0
            property bool big: stage.shown && app.p < .05
            x: app.full ? 20 : 0
            width: parent.width - 2 * x; height: 30
            y: parent.height - (app.full ? 40 : 17)
            visible: (big || !app.full) && !stage.live
            Rectangle { y: 13; width: parent.width; height: 4; radius: 2; color: "#60ffffff" }
            Rectangle { y: 13; width: parent.width * (player.length > 0 ? Math.min(1, player.buffer / player.length) : 0); height: 4; radius: 2; color: "#70ffffff" }
            Rectangle { y: 13; width: parent.width * bar.at; height: 4; radius: 2; color: "#ff0033" }
            Rectangle { visible: bar.big; width: bar.held ? 24 : 16; height: width; radius: width / 2; x: parent.width * bar.at - width / 2; y: 15 - height / 2; color: "#ff0033"; Behavior on width { NumberAnimation { duration: 100 } } }
            MouseArea {
                anchors { fill: parent; topMargin: -14; bottomMargin: -6 }
                enabled: bar.big && player.length > 0
                preventStealing: true
                function put(x) { bar.pick = Math.max(0, Math.min(1, x / width)) }
                onPressed: { put(mouse.x); bar.held = true }
                onPositionChanged: put(mouse.x)
                onReleased: { player.seek(bar.pick * player.length); bar.held = false; stage.wake() }
                onCanceled: bar.held = false
            }
        }
        // the small player's own buttons
        Item {
            anchors.fill: parent
            visible: app.p === 1
            Rectangle { width: 52; height: 52; radius: 26; x: parent.width - 58; y: 6; color: "#a0000000"; Tap { anchors.fill: parent; icon: "close"; box: 26; onClicked: app.shut() } }
            Rectangle { width: 52; height: 52; radius: 26; x: 6; y: 6; color: "#a0000000"; Tap { anchors.fill: parent; icon: player.paused ? "play" : "pause"; box: 24; onClicked: player.pause(!player.paused) } }
        }
        Spinner { anchors.centerIn: parent; visible: app.opening || (player.waiting && !player.paused) }
        Column {
            anchors.centerIn: parent
            visible: !!app.trouble && app.p < .5
            spacing: 16
            Words { anchors.horizontalCenter: parent.horizontalCenter; width: stage.width - 80; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: app.trouble; font.pixelSize: 20 }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 14
                Pill { label: "Try again"; on: true; onHit: app.start(app.saved.pos[app.now.id] || 0) }
                Pill { label: "Back"; onHit: app.shut() }
            }
        }

        // a short message about the subtitles
        Rectangle {
            id: note
            property alias text: noteText.text
            function say(t) { text = t; noteTime.restart() }
            visible: !!text && app.p < .05
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 100 }
            width: noteText.width + 44; height: 48; radius: 24; color: "#f0212121"
            Words { id: noteText; anchors.centerIn: parent; width: Math.min(implicitWidth, stage.width - 90); font.pixelSize: 18 }
            Timer { id: noteTime; interval: 6000; onTriggered: note.text = "" }
        }

        // quality and speed
        Rectangle {
            id: menu
            property real speed: 1
            property int quality: 720
            visible: false
            onVisibleChanged: quality = app.saved.quality
            anchors { right: parent.right; rightMargin: 16 }
            y: 72
            width: 470; height: 232; radius: 18
            color: "#f0212121"
            MouseArea { anchors.fill: parent }
            Words { x: 20; y: 14; text: "Quality"; color: "#aaa"; font.pixelSize: 17 }
            Row {
                x: 16; y: 46; spacing: 10
                Repeater { model: [720, 480, 360]; Pill { width: 138; label: modelData + "p"; on: menu.quality === modelData; onHit: { app.saved.quality = modelData; app.keep(); menu.visible = false; var t = player.time; player.stop(); app.start(t) } } }
            }
            Words { x: 20; y: 116; text: "Speed"; color: "#aaa"; font.pixelSize: 17 }
            Row {
                x: 16; y: 150; spacing: 8
                Repeater { model: [.75, 1, 1.25, 1.5, 2]; Pill { width: 81; label: modelData + "×"; on: menu.speed === modelData; onHit: { menu.speed = modelData; player.rate(modelData); menu.visible = false } } }
            }
        }

        Keys.onPressed: {
            var k = event.key
            if (app.mini) return
            event.accepted = true
            if (k === Qt.Key_Return || k === Qt.Key_Enter) { player.pause(!player.paused); stage.wake() }
            else if (k === Qt.Key_C) picker.show()
            else if (k === Qt.Key_Left) app.jump(-10)
            else if (k === Qt.Key_Right) app.jump(10)
            else if (k === Qt.Key_Up) { app.f = 1; stage.wake() }
            else if (k === Qt.Key_Down) { if (app.full) app.f = 0; else if (nextList.count) nextList.forceActiveFocus() }
            else event.accepted = false
        }
    }

    // ---------------------------------------------------------------- the languages of the subtitles
    Item {
        id: picker
        property var list: []
        visible: false
        z: 6
        anchors.fill: parent
        function show() {
            var used = (app.saved.subUsed || []).concat(["en"]), order = { own: 0, auto: 1, to: 2 }, all = app.subs.slice()
            all.sort(function (a, b) {
                var x = used.indexOf(a.code), y = used.indexOf(b.code)
                if (x < 0) x = 9 + order[a.kind]
                if (y < 0) y = 9 + order[b.kind]
                return x - y || order[a.kind] - order[b.kind] || a.name.localeCompare(b.name)
            })
            list = [null].concat(all)
            visible = true
            grid.currentIndex = 0
            for (var i = 1; i < list.length; i++) if (app.captions && app.sameSub(list[i], app.sub)) grid.currentIndex = i
            grid.positionViewAtBeginning()
            if (grid.currentIndex > 11) grid.positionViewAtIndex(grid.currentIndex, GridView.Center)
            grid.forceActiveFocus()
        }
        function hide() { visible = false; stage.forceActiveFocus(); stage.wake() }
        function pick(s) { app.chooseSub(s); hide() }
        MouseArea { anchors.fill: parent; onClicked: picker.hide() }
        Rectangle {
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
            width: 800; color: "#f51c1c1e"
            MouseArea { anchors.fill: parent }
            Words { x: 28; y: 20; text: "Subtitles"; font.pixelSize: 27; font.weight: Font.Bold }
            Words { x: 172; y: 28; text: app.subs.length ? app.subs.length + " to choose from" : ""; color: "#999"; font.pixelSize: 17 }
            Tap { x: parent.width - 72; y: 8; icon: "close"; box: 26; onClicked: picker.hide() }
            GridView {
                id: grid
                anchors { fill: parent; topMargin: 76; leftMargin: 20; rightMargin: 12; bottomMargin: 8 }
                clip: true
                cellWidth: 384; cellHeight: 74
                model: picker.list
                delegate: Item {
                    property bool chosen: modelData === null ? !app.captions : app.captions && app.sameSub(app.sub, modelData)
                    width: 384; height: 74
                    Rectangle {
                        anchors { fill: parent; margins: 4 }
                        radius: 14
                        color: parent.chosen ? "#f1f1f1" : cellHit.pressed ? "#48484a" : "#2c2c2e"
                        border.width: app.buttons && grid.activeFocus && index === grid.currentIndex ? 3 : 0; border.color: "#3ea6ff"
                        Words { x: 18; y: modelData ? 8 : 19; width: 336; text: modelData ? modelData.name : "Off"; font.pixelSize: 20; font.weight: Font.Medium; color: parent.parent.chosen ? "#0f0f0f" : "#f1f1f1" }
                        Words { x: 18; y: 37; visible: !!modelData; text: modelData ? app.subTag(modelData) : ""; font.pixelSize: 14; color: parent.parent.chosen ? "#555" : "#999" }
                        MouseArea { id: cellHit; anchors.fill: parent; onClicked: picker.pick(modelData) }
                    }
                }
                Keys.onReturnPressed: picker.pick(picker.list[currentIndex])
                Keys.onEnterPressed: picker.pick(picker.list[currentIndex])
            }
            Words { visible: !app.subs.length; x: 28; y: 172; width: 740; wrapMode: Text.Wrap; color: "#aaa"; text: app.opening ? "The video is still opening. Close this and try again in a moment." : "This video has no subtitles, not even automatic ones, so there is nothing to translate." }
        }
    }
}
