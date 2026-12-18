import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support

// Píldora morada en la barra de menús mientras una app comparte tu pantalla: quién y qué ("Vesktop · LG TV").
// Sin compartir no ocupa sitio. Clic: vista «compartir» del Centro de Control (lo dibuja vitrum-shell), con cada
// app, qué comparte, desde cuándo y «Dejar de compartir».
PlasmoidItem {
    id: root
    preferredRepresentation: compactRepresentation
    activationTogglesExpanded: false
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    Plasmoid.status: shown ? PlasmaCore.Types.ActiveStatus : PlasmaCore.Types.HiddenStatus

    property var shares: []
    readonly property bool shown: shares.length > 0
    readonly property bool window: shares.length === 1 && shares[0].kind === "window"
    readonly property string label: shares.length === 0 ? "" : shares.length > 1 ? shares.length + " compartiendo"
        : shares[0].app + " · " + shares[0].what

    P5Support.DataSource {
        id: poll
        engine: "executable"
        interval: 2000
        connectedSources: ["\"$HOME/.local/bin/vitrum-compartir\" estado"]
        onNewData: (src, data) => { try { root.shares = JSON.parse(data.stdout).shares || [] } catch (e) {} }
    }
    P5Support.DataSource { id: sh; property int n: 0; engine: "executable"; onNewData: (s) => disconnectSource(s) }
    function toggle() {
        sh.connectSource("dbus-send --session --print-reply --type=method_call --dest=org.vitrum.Shell /Shell org.vitrum.Shell.ControlCenterView string:compartir #" + (sh.n = (sh.n + 1) % 16))
    }
    Connections { target: Plasmoid; function onActivated() { root.toggle() } }

    compactRepresentation: MouseArea {
        readonly property int w: root.shown ? Math.min(pill.implicitWidth, 220) + 8 : 0
        Layout.preferredWidth: w
        Layout.minimumWidth: w
        Layout.maximumWidth: w
        visible: root.shown
        clip: !root.shown
        onClicked: root.toggle()
        Rectangle {
            id: pill
            visible: root.shown
            anchors.centerIn: parent; anchors.horizontalCenterOffset: -3
            implicitWidth: row.implicitWidth + 18
            width: Math.min(implicitWidth, 220); height: 22; radius: 6
            color: parent.pressed ? "#7A35C4" : "#8E44D9"
            Row {
                id: row
                anchors.verticalCenter: parent.verticalCenter
                x: 9
                spacing: 6
                // pantalla (monitor) o ventana
                Item {
                    width: 13; height: 13; anchors.verticalCenter: parent.verticalCenter
                    Rectangle { visible: !root.window; x: 0.5; y: 1; width: 12; height: 8.5; radius: 1.5; color: "transparent"; border.width: 1.4; border.color: "white" }
                    Rectangle { visible: !root.window; x: 4; y: 11; width: 5; height: 1.4; color: "white" }
                    Rectangle { visible: root.window; x: 0.5; y: 1; width: 12; height: 11; radius: 2; color: "transparent"; border.width: 1.4; border.color: "white" }
                    Rectangle { visible: root.window; x: 1; y: 4; width: 11; height: 1.4; color: "white" }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, 220 - 18 - 13 - 6)
                    text: root.label
                    color: "white"; font.pixelSize: 12; font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
            }
        }
    }
    fullRepresentation: Item {}
}
