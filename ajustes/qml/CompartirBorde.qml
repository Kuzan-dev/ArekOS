import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell

// Marca lo que se está compartiendo, con el color de acento (Ajustes › Privacidad › Borde en lo compartido):
//   una ventana: un marco fino alrededor (es otra superficie: no sale en lo que ven los demás)
//   una pantalla entera: solo las cuatro esquinas (esas sí salen: la imagen es la pantalla)
// Superficie transparente de pantalla completa sobre todo lo demás que no recibe clics.
Window {
    id: b
    visible: false
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
    title: "vitrum-compartir-borde"
    LayerShell.Window.scope: "share-border"
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone

    property bool whole: true            // true: la pantalla entera · false: el rectángulo de una ventana
    property rect area: Qt.rect(0, 0, 0, 0)   // la ventana, en coordenadas de esta pantalla
    readonly property color ink: Theme.accent

    function place(s) { screen = s }
    onVisibleChanged: if (visible) Qt.callLater(() => Sys.setInputRegion(b, b.width - 1, b.height - 1, 1, 1))

    // pantalla entera: esquinas
    Repeater {
        model: b.whole ? 4 : 0
        Item {
            required property int index
            readonly property bool r: index % 2 === 1
            readonly property bool d: index > 1
            x: r ? b.width - 28 : 0; y: d ? b.height - 28 : 0
            width: 28; height: 28
            Rectangle { x: 0; y: parent.d ? parent.height - 4 : 0; width: parent.width; height: 4; color: b.ink }
            Rectangle { x: parent.r ? parent.width - 4 : 0; y: 0; width: 4; height: parent.height; color: b.ink }
        }
    }
    // una ventana: marco
    Rectangle {
        visible: !b.whole && b.area.width > 0
        x: b.area.x - 4; y: b.area.y - 4
        width: b.area.width + 8; height: b.area.height + 8
        radius: 12
        color: "transparent"
        border.width: 2.5
        border.color: b.ink
        antialiasing: true
    }
}
