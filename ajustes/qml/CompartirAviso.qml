import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import org.kde.kirigami as Kirigami

// Aviso de pantalla compartida, arriba a la derecha bajo la barra de menús (como el de volumen):
//   al empezar: «Vesktop está compartiendo · Pantalla completa · LG TV · con audio» con Dejar de compartir / Vale
//   al terminar: «Dejaste de compartir · Vesktop · 12:04», corto y sin botones
// Sale aunque No molestar esté activo (no es una notificación) y no quita el foco a nadie.
Window {
    id: av
    visible: false
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
    title: "vitrum-compartir-aviso#r" + box.radius
    width: box.width + 2 * pad
    height: box.height + 2 * pad
    LayerShell.Window.scope: "share-notice"
    LayerShell.Window.wantsToBeOnActiveScreen: true
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorRight
    LayerShell.Window.margins.top: 32 + 5 - pad
    LayerShell.Window.margins.right: 5 - pad
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone

    readonly property int pad: 30
    readonly property bool dark: Theme.dark
    readonly property color fg: dark ? "#FFFFFF" : "#1D1D1F"
    readonly property color fg2: dark ? Qt.rgba(1, 1, 1, 0.6) : Qt.rgba(0, 0, 0, 0.55)
    property bool ended: false           // false: empezó · true: terminó
    property var share: ({})
    property string detail: ""
    signal stopRequested(string id)

    function started(s, what) {
        ended = false; share = s; detail = what + (s.audio ? " · con audio" : "")
        show3(6000)
    }
    function finished(s, dur) {
        ended = true; share = s; detail = s.app + " · " + dur
        show3(3000)
    }
    function show3(ms) {
        if (!visible) { Theme.refresh(); visible = true }
        hideTimer.interval = ms
        hideTimer.restart()
        Qt.callLater(regions)
    }
    function regions() {
        if (!visible) return
        if (ended) Sys.setInputRegion(av, 0, 0, 1, 1)
        else Sys.setInputRegion(av, box.x, box.y, box.width, box.height)
        Sys.setBlur(av, box.x, box.y, box.width, box.height, box.radius, Material.contrast, Material.intensity(box.radius), Material.saturation)
    }
    onWidthChanged: Qt.callLater(regions)
    onHeightChanged: Qt.callLater(regions)
    Timer { id: hideTimer; onTriggered: if (!hover.hovered) av.visible = false; else restart() }

    MacPanel {
        id: box
        x: av.pad; y: av.pad
        width: av.ended ? endRow.implicitWidth + 32 : 340
        height: av.ended ? 40 : 100
        radius: av.ended ? 20 : 15
        HoverHandler { id: hover }

        // terminó
        Row {
            id: endRow
            visible: av.ended
            anchors.centerIn: parent
            spacing: 8
            Text { anchors.verticalCenter: parent.verticalCenter; text: "✓"; color: "#30D158"; font.pixelSize: 14; font.weight: Font.Bold }
            Text { anchors.verticalCenter: parent.verticalCenter; text: "Dejaste de compartir"; color: av.fg; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold; renderType: Text.NativeRendering }
            Text { anchors.verticalCenter: parent.verticalCenter; text: av.detail; color: av.fg2; font.family: Theme.font; font.pixelSize: 12; renderType: Text.NativeRendering }
        }

        // empezó
        Item {
            visible: !av.ended
            anchors.fill: parent
            Rectangle {
                x: 12; y: 12; width: 36; height: 36; radius: 9
                color: "#8E44D9"
                Kirigami.Icon { anchors.centerIn: parent; width: 18; height: 18; source: av.share.kind === "window" ? "window-symbolic" : "video-display-symbolic"; fallback: "video-display"; isMask: true; color: "white" }
            }
            Text {
                x: 58; y: 13; width: parent.width - 58 - 12
                text: (av.share.app || "Una app") + " está compartiendo"
                color: av.fg; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold
                elide: Text.ElideRight; renderType: Text.NativeRendering
            }
            Text {
                x: 58; y: 32; width: parent.width - 58 - 12
                text: av.detail
                color: av.fg2; font.family: Theme.font; font.pixelSize: 12
                elide: Text.ElideRight; renderType: Text.NativeRendering
            }
            Row {
                x: 12; y: parent.height - 12 - 28; spacing: 8
                Rectangle {
                    width: (box.width - 24 - 8) / 2; height: 28; radius: 7
                    color: stopMa.containsMouse ? Qt.rgba(1, 0.27, 0.23, 0.26) : Qt.rgba(1, 0.27, 0.23, 0.16)
                    Text { anchors.centerIn: parent; text: "Dejar de compartir"; color: av.dark ? "#FF6961" : "#D70015"; font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; renderType: Text.NativeRendering }
                    MouseArea { id: stopMa; anchors.fill: parent; hoverEnabled: true; onClicked: { av.stopRequested(av.share.id); av.visible = false } }
                }
                Rectangle {
                    width: (box.width - 24 - 8) / 2; height: 28; radius: 7
                    color: okMa.containsMouse ? (av.dark ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(0, 0, 0, 0.10)) : (av.dark ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(0, 0, 0, 0.06))
                    Text { anchors.centerIn: parent; text: "Vale"; color: av.fg; font.family: Theme.font; font.pixelSize: 12; font.weight: Font.DemiBold; renderType: Text.NativeRendering }
                    MouseArea { id: okMa; anchors.fill: parent; hoverEnabled: true; onClicked: av.visible = false }
                }
            }
        }
    }
}
