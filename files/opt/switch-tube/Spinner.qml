import QtQuick 2.15

Item {
    id: spin
    width: 56; height: 56
    Repeater {
        model: 8
        Rectangle {
            x: 24 + 21 * Math.cos(index * Math.PI / 4); y: 24 + 21 * Math.sin(index * Math.PI / 4)
            width: 8; height: 8; radius: 4; opacity: (index + 1) / 8
        }
    }
    RotationAnimation on rotation { running: spin.visible; from: 0; to: 360; duration: 900; loops: Animation.Infinite }
}
