import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import org.kde.kirigami as Kirigami

// Aviso de volumen de la app activa (Super + teclas de volumen), en la esquina superior derecha bajo la barra
// de menús, como el de macOS Tahoe. No recibe clics ni teclado: se ve encima de un juego a pantalla completa
// sin quitarle el foco.
Window {
    id: osd
    visible: false
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
    title: "vitrum-volumen#r" + box.radius
    width: box.width + 2 * pad
    height: box.height + 2 * pad
    LayerShell.Window.scope: "volume-osd"
    LayerShell.Window.wantsToBeOnActiveScreen: true
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorRight
    LayerShell.Window.margins.top: 32 + 5 - pad
    LayerShell.Window.margins.right: 5 - pad
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone

    readonly property int pad: 30            // sitio para la sombra del material
    readonly property bool dark: Theme.dark
    readonly property color fg: dark ? "#FFFFFF" : "#1D1D1F"
    readonly property color fg2: dark ? Qt.rgba(1, 1, 1, 0.55) : Qt.rgba(0, 0, 0, 0.5)
    property string name: ""
    property var icon: ""
    property int vol: 0
    property bool mute: false
    property bool none: false                // la app activa no está sonando

    function show2(g, activeName) {
        none = !g
        name = g ? g.title : (activeName || "Ninguna app")
        icon = g ? g.icon : "audio-volume-muted-symbolic"
        vol = g ? g.vol : 0
        mute = g ? g.mute : false
        if (!visible) { Theme.refresh(); visible = true }
        Qt.callLater(regions)
        hideTimer.restart()
    }
    function regions() {
        if (!visible) return
        Sys.setInputRegion(osd, 0, 0, 1, 1)
        Sys.setBlur(osd, box.x, box.y, box.width, box.height, box.radius, Material.contrast, Material.intensity(box.radius), Material.saturation)
    }
    Timer { id: hideTimer; interval: 1600; onTriggered: osd.visible = false }

    MacPanel {
        id: box
        x: osd.pad; y: osd.pad
        width: 280; height: 62
        radius: 15
        Kirigami.Icon {
            x: 12; anchors.verticalCenter: parent.verticalCenter
            width: 32; height: 32
            source: osd.icon; fallback: "audio-volume-high-symbolic"
        }
        Text {
            x: 54; y: 11; width: parent.width - 54 - 14
            text: osd.name
            color: osd.fg; font.family: Theme.font; font.pixelSize: 13; font.weight: Font.DemiBold
            elide: Text.ElideRight; renderType: Text.NativeRendering
        }
        Text {
            visible: osd.none
            x: 54; y: 31; width: parent.width - 54 - 14
            text: "No está reproduciendo sonido"
            color: osd.fg2; font.family: Theme.font; font.pixelSize: 12
            elide: Text.ElideRight; renderType: Text.NativeRendering
        }
        Item {
            visible: !osd.none
            x: 54; y: 36; width: parent.width - 54 - 14; height: 14
            Rectangle {
                id: track
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 54; height: 6; radius: 3
                color: osd.dark ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(0, 0, 0, 0.10)
                Rectangle {
                    width: parent.width * (osd.mute ? 0 : osd.vol) / 100; height: parent.height; radius: 3
                    color: osd.fg
                    Behavior on width { NumberAnimation { duration: 90 } }
                }
            }
            Text {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                text: osd.mute ? "Silencio" : osd.vol + " %"
                color: osd.fg2; font.family: Theme.font; font.pixelSize: 11
                renderType: Text.NativeRendering
            }
        }
    }
}
