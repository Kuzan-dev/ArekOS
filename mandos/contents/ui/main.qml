import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

// Icono de los mandos en la barra de menús (Joy-Con 2 del driver de Pocket Dock). Solo se ve con mandos
// conectados, como el de AirPods en macOS. El panel lo dibuja vitrum-shell: vista «mandos» del Centro de Control.
//   juntos: dos Joy-Con pegados · separados: separados con el número de mandos · batería baja: naranja
PlasmoidItem {
    id: root
    preferredRepresentation: compactRepresentation
    activationTogglesExpanded: false
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    Plasmoid.status: shown ? PlasmaCore.Types.ActiveStatus : PlasmaCore.Types.HiddenStatus   // (sin mandos: ni sitio ni dibujo)

    property var st: ({})
    readonly property var pads: st.controllers || []
    readonly property bool shown: pads.length > 0
    readonly property bool apart: pads.length > 1 || (pads.length === 1 && pads[0].kind !== "pair")
    readonly property bool low: pads.some(p => p.joycons.some(j => j.battery >= 0 && j.battery <= 15))

    P5Support.DataSource {
        id: poll
        engine: "executable"
        interval: 2000
        connectedSources: ["\"$HOME/.local/bin/vitrum-mandos\" estado"]
        onNewData: (src, data) => { try { root.st = JSON.parse(data.stdout) } catch (e) {} }
    }
    P5Support.DataSource { id: sh; property int n: 0; engine: "executable"; onNewData: (s) => disconnectSource(s) }
    function toggle() {
        pressedLook.restart()
        sh.connectSource("dbus-send --session --print-reply --type=method_call --dest=org.vitrum.Shell /Shell org.vitrum.Shell.ControlCenterView string:mandos #" + (sh.n = (sh.n + 1) % 16))
    }
    Connections { target: Plasmoid; function onActivated() { root.toggle() } }
    Timer { id: pressedLook; interval: 180 }

    compactRepresentation: MouseArea {
        // (medido en la barra: con esto queda a 16 px de la bandeja y de la lupa, como los demás)
        readonly property int w: root.shown ? (root.apart ? (root.pads.length > 1 ? 40 : 29) : 27) : 0
        Layout.preferredWidth: w
        Layout.minimumWidth: w
        Layout.maximumWidth: w
        visible: root.shown
        clip: !root.shown   // (oculto, el panel le da 0 px: sin esto el dibujo caía encima de la lupa)
        onClicked: root.toggle()
        Rectangle {
            visible: root.shown
            anchors.centerIn: parent; anchors.horizontalCenterOffset: -3
            width: parent.width - 2; height: 20; radius: 5
            color: parent.pressed || pressedLook.running ? Qt.rgba(1, 1, 1, 0.25) : "transparent"
            Row {
                anchors.centerIn: parent
                spacing: 4
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: root.apart ? 3 : 1
                    Repeater {
                        model: 2
                        Rectangle {
                            width: 6; height: 14; radius: 3
                            color: "transparent"
                            border.width: 1.3
                            border.color: root.low ? "#FF9F0A" : Kirigami.Theme.textColor
                            Rectangle {
                                width: 2.4; height: 2.4; radius: 1.2
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: index === 0 ? 3 : parent.height - 3 - height
                                color: root.low ? "#FF9F0A" : Kirigami.Theme.textColor
                            }
                        }
                    }
                }
                Text {
                    visible: root.apart && root.pads.length > 1
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.pads.length
                    color: Kirigami.Theme.textColor
                    font.pixelSize: 11; font.weight: Font.DemiBold
                }
            }
        }
    }
    fullRepresentation: Item {}
}
