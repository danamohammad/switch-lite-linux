import QtQuick 2.15

Item {             // a picture with round corners
    id: round
    property string source
    property string second
    property real radius: 12
    Rectangle { anchors.fill: parent; radius: round.radius; color: "#272727"; visible: pic.status !== Image.Ready }
    Image {
        id: pic
        anchors.fill: parent
        visible: false
        asynchronous: true
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(round.width, round.height)
        source: round.source
        onStatusChanged: if (status === Image.Error && round.second && source != round.second) source = round.second
    }
    ShaderEffect {
        anchors.fill: parent
        visible: pic.status === Image.Ready
        property var source: pic
        property size box: Qt.size(width, height)
        property real r: round.radius
        fragmentShader: "
            varying highp vec2 qt_TexCoord0;
            uniform sampler2D source; uniform highp vec2 box; uniform highp float r; uniform lowp float qt_Opacity;
            void main() {
                highp vec2 d = abs(qt_TexCoord0 * box - box * 0.5) - box * 0.5 + r;
                highp float a = clamp(0.5 - (length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - r), 0.0, 1.0);
                gl_FragColor = vec4(texture2D(source, qt_TexCoord0).rgb, 1.0) * a * qt_Opacity;
            }"
    }
}
