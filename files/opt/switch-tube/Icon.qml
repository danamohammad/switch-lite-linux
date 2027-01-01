import QtQuick 2.15

Image {
    property string name
    property real box: 30
    width: box; height: box
    sourceSize: Qt.size(box, box)
    source: name ? "icons/" + name + ".svg" : ""
}
