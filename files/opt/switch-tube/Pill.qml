import QtQuick 2.15

Rectangle {
    property string label
    property bool on: false
    property bool lit: false
    signal hit()
    width: pillText.implicitWidth + 36; height: 46; radius: 23
    color: on ? "#f1f1f1" : "#272727"
    border.width: lit ? 3 : 0
    border.color: "#3ea6ff"
    Words { id: pillText; anchors.centerIn: parent; text: parent.label; color: parent.on ? "#0f0f0f" : "#f1f1f1"; font.weight: Font.Medium }
    MouseArea { anchors.fill: parent; onClicked: parent.hit() }
}
