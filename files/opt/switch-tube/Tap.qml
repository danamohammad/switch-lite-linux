import QtQuick 2.15

MouseArea {          // a big soft button
    property string icon
    property real box: 30
    width: 60; height: 60
    Rectangle { anchors.fill: parent; radius: width / 2; color: "#fff"; opacity: parent.pressed ? .22 : 0; Behavior on opacity { NumberAnimation { duration: 120 } } }
    Icon { anchors.centerIn: parent; name: parent.icon; box: parent.box }
}
