import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell

// «Cambiar agarre/orden» (como la pantalla de la Switch): mientras está abierta, SL + SR separa un Joy-Con de su
// pareja y L + R los junta; el driver no deja pasar los botones a la app o el juego de detrás y A la cierra.
// Fuera de esta pantalla el agarre nunca cambia (para que no se junten o separen a mitad de partida).
Window {
    id: ag
    visible: false
    color: "transparent"
    flags: Qt.FramelessWindowHint
    title: "vitrum-agarre"
    LayerShell.Window.scope: "agarre"
    LayerShell.Window.wantsToBeOnActiveScreen: true
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityExclusive

    readonly property string bin: Sys.home() + "/.local/bin/"
    property var st: ({})
    readonly property var pads: st.controllers || []
    property bool sawAssign: false

    function open2() {
        st = {}; sawAssign = false
        Sys.runAsync("ag", bin + "vitrum-mandos", ["agarre", "on"])
        showFullScreen()
    }
    function close2() {
        if (!visible) return
        Sys.runAsync("ag-off", bin + "vitrum-mandos", ["agarre", "off"])
        hide()
    }
    // el driver deja la pantalla por abierta 10 s: se renueva mientras se ve
    Timer { interval: 3000; repeat: true; running: ag.visible; onTriggered: Sys.runAsync("ag", ag.bin + "vitrum-mandos", ["agarre", "on"]) }
    Timer { interval: 400; repeat: true; running: ag.visible; onTriggered: Sys.runAsync("ag", ag.bin + "vitrum-mandos") }
    Connections {
        target: Sys
        function onFinished(tag, code, out) {
            if (tag !== "ag" || !ag.visible) return
            try { ag.st = JSON.parse(out) } catch (e) { return }
            if (ag.st.assign) ag.sawAssign = true
            else if (ag.sawAssign) ag.hide()          // A en un Joy-Con: el driver la dio por cerrada
        }
    }

    Rectangle { anchors.fill: parent; color: Qt.rgba(0.07, 0.075, 0.09, 0.94) }
    Item { focus: ag.visible; Keys.onEscapePressed: ag.close2(); Keys.onReturnPressed: ag.close2() }

    Column {
        anchors.centerIn: parent
        width: Math.min(ag.width - 120, 1180)
        spacing: 36
        Column {
            spacing: 8
            Text { text: "Cambiar agarre/orden"; color: "white"; font.family: Theme.font; font.pixelSize: 34; font.weight: Font.Bold }
            Text {
                text: "Solo aquí cambian los mandos. Durante un juego nunca se juntan ni se separan solos."
                color: Qt.rgba(1, 1, 1, 0.7); font.family: Theme.font; font.pixelSize: 16
            }
        }
        Row {
            id: slots
            spacing: 20
            readonly property real cw: (parent.width - 3 * spacing) / 4
            Repeater {
                model: 4
                Rectangle {
                    id: slotCard
                    required property int index
                    readonly property var pad: ag.pads.find(p => p.player === index + 1)
                    width: slots.cw; height: 330; radius: 20
                    color: pad ? Qt.rgba(0.04, 0.52, 1, 0.12) : Qt.rgba(1, 1, 1, 0.04)
                    border.width: 2
                    border.color: pad ? "#0A84FF" : Qt.rgba(1, 1, 1, 0.08)
                    Column {
                        anchors.centerIn: parent
                        spacing: 18
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Jugador " + (index + 1); color: Qt.rgba(1, 1, 1, 0.75); font.family: Theme.font; font.pixelSize: 15; font.weight: Font.DemiBold }
                        Item {
                            width: 150; height: 150
                            anchors.horizontalCenter: parent.horizontalCenter
                            Row {
                                visible: !!pad
                                anchors.centerIn: parent
                                spacing: 8
                                Big { visible: !!pad && pad.kind !== "R"; isRight: false; rotation: pad && pad.kind === "L" ? -90 : 0 }
                                Big { visible: !!pad && pad.kind !== "L"; isRight: true; rotation: pad && pad.kind === "R" ? 90 : 0 }
                            }
                            Rectangle {
                                visible: !pad
                                anchors.centerIn: parent; width: 110; height: 140; radius: 24
                                color: "transparent"; border.width: 2; border.color: Qt.rgba(1, 1, 1, 0.2)
                            }
                        }
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 5
                            Repeater {
                                model: 4
                                Rectangle { required property int index; width: 10; height: 10; radius: 3; color: pad && index <= slotCard.index ? "#30D158" : Qt.rgba(1, 1, 1, 0.16) }
                            }
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: !pad ? "Libre" : pad.kind === "pair" ? "Joy-Con 2 juntos" : "Joy-Con (" + pad.kind + ") de lado"
                            color: "white"; font.family: Theme.font; font.pixelSize: 14
                        }
                    }
                }
            }
        }
        Item {
            width: parent.width; height: 48
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 30
                Hint { key: "SL + SR"; what: "en un Joy-Con: separar" }
                Hint { key: "L + R"; what: "a la vez: juntar" }
                Hint { key: "Sincronizar"; what: "en el riel: conectar uno nuevo" }
            }
            Rectangle {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                width: listo.implicitWidth + 52; height: 48; radius: 12; color: "#0A84FF"
                Text { id: listo; anchors.centerIn: parent; text: "Listo (A)"; color: "white"; font.family: Theme.font; font.pixelSize: 15; font.weight: Font.DemiBold }
                MouseArea { anchors.fill: parent; onClicked: ag.close2() }
            }
        }
    }

    component Hint: Row {
        property string key
        property string what
        spacing: 6
        Text { text: key; color: "white"; font.family: Theme.font; font.pixelSize: 15; font.weight: Font.Bold }
        Text { text: what; color: Qt.rgba(1, 1, 1, 0.75); font.family: Theme.font; font.pixelSize: 15 }
    }
    // Joy-Con grande: el izquierdo azul con la palanca arriba, el derecho rojo con la palanca abajo
    component Big: Rectangle {
        property bool isRight: false
        width: 54; height: 140; radius: 25
        color: "#2E3139"; border.width: 3; border.color: isRight ? "#FF6B6B" : "#5AA9FF"
        Rectangle { width: 22; height: 22; radius: 11; color: "#14161A"; anchors.horizontalCenter: parent.horizontalCenter; y: parent.isRight ? 89 : 27 }
        Column {
            anchors.horizontalCenter: parent.horizontalCenter; y: parent.isRight ? 30 : 75
            spacing: 10
            Rectangle { width: 10; height: 10; radius: 5; color: "#8B8D96" }
            Rectangle { width: 10; height: 10; radius: 5; color: "#8B8D96" }
        }
    }
}
