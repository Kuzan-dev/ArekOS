import QtQuick
import QtQuick.Layouts

Page {
    id: p
    title: "Teléfono"

    readonly property string bin: Sys.home() + "/.local/bin/"
    property var st: ({})
    property bool busy: false
    property bool qrVisible: false
    property string qrSource: ""
    property string qrState: ""

    function cfg(key, def) { return Sys.readConf("vitrumrc", ["Telefono"], key, def) }
    function setCfg(key, val) { Sys.writeConf("vitrumrc", ["Telefono"], key, val) }

    function refresh() {
        Sys.runAsync("tel-estado", bin + "vitrum-telefono", ["estado"])
    }

    function startQr() {
        qrVisible = true
        qrState = "Esperando escaneo…"
        Sys.runAsync("tel-qr-gen", "python3", [bin + "vitrum-telefono-qr.py", "generar"])
    }

    function stopQr() {
        qrVisible = false
        qrState = ""
        Sys.runAsync("tel-qr-stop", "pkill", ["-f", "vitrum-telefono-qr.py esperar"])
    }

    Connections {
        target: Sys
        function onFinished(tag, code, out) {
            if (tag === "tel-estado") {
                const s = {}
                for (const line of out.split("\n")) {
                    const i = line.indexOf("=")
                    if (i > 0) s[line.slice(0, i)] = line.slice(i + 1)
                }
                p.st = s
            } else if (tag === "tel-instalar" || tag === "tel-act") {
                p.busy = false
                p.refresh()
            } else if (tag === "tel-qr-gen" && code === 0) {
                const kv = {}
                for (const line of out.split("\n")) {
                    const i = line.indexOf("=")
                    if (i > 0) kv[line.slice(0, i)] = line.slice(i + 1)
                }
                if (kv.svg) {
                    p.qrSource = "file://" + kv.svg + "?t=" + Date.now()
                    Sys.runAsync("tel-qr-wait", "python3", [p.bin + "vitrum-telefono-qr.py", "esperar", kv.service, kv.password, "90"])
                }
            } else if (tag === "tel-qr-wait") {
                if (code === 0) {
                    p.qrState = "Vinculado"
                    p.qrVisible = false
                    p.refresh()
                } else if (p.qrVisible) {
                    p.qrState = "Código expirado"
                }
            }
        }
    }

    Timer { interval: 4000; repeat: true; running: true; onTriggered: p.refresh() }
    Component.onCompleted: p.refresh()

    Card {
        RowItem {
            tileIcon: "smartphone-symbolic"
            tileColor: p.st.connected === "1" ? Theme.tile.green : Theme.tile.grey
            title: p.st.connected === "1"
                   ? ((p.st.model || "Teléfono") + (p.st.battery ? "  ·  " + p.st.battery + "%" : ""))
                   : (p.st.model ? p.st.model : "Sin conexión")
            subtitle: p.st.connected === "1"
                      ? ((p.st.mode === "wifi" ? "Wi‑Fi" : "USB") + (p.st.running === "1" ? "  ·  En uso" : ""))
                      : (p.st.mdns === "1" ? "Disponible en la red" : "Conecta por USB o vincula con QR")
            MacButton {
                text: p.st.running === "1" ? "Cerrar" : "Duplicar"
                primary: p.st.running !== "1"
                onClicked: {
                    if (p.st.running === "1") Sys.runAsync("tel-act", p.bin + "vitrum-telefono", ["cerrar"])
                    else Sys.detached(p.bin + "vitrum-telefono")
                    Qt.callLater(p.refresh)
                }
            }
            MacButton {
                visible: p.st.mode === "usb"
                text: "Wi‑Fi"
                onClicked: Sys.detached(p.bin + "vitrum-telefono", ["wifi"])
            }
        }
        RowItem {
            visible: p.st.installed === "0"
            title: "scrcpy no instalado"
            MacButton {
                text: p.busy ? "Instalando…" : "Instalar"
                primary: true
                onClicked: {
                    if (p.busy) return
                    p.busy = true
                    Sys.runAsync("tel-instalar", p.bin + "vitrum-telefono", ["instalar"])
                }
            }
        }
        RowItem {
            title: "Vincular con código QR"
            subtitle: p.qrVisible ? "Depuración inalámbrica → Vincular con código QR" : ""
            MacButton {
                text: p.qrVisible ? "Cancelar" : "Mostrar QR"
                onClicked: p.qrVisible ? p.stopQr() : p.startQr()
            }
        }
        Item {
            visible: p.qrVisible
            Layout.fillWidth: true
            implicitHeight: visible ? 186 : 0
            RowLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 16
                Rectangle {
                    width: 156; height: 156; radius: 12
                    color: "#FFFFFF"
                    Image {
                        anchors.fill: parent; anchors.margins: 8
                        source: p.qrSource
                        fillMode: Image.PreserveAspectFit
                        cache: false
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Txt { text: "Escanea desde tu teléfono"; font.weight: Font.DemiBold }
                    Txt {
                        Layout.fillWidth: true
                        text: "Ajustes → Opciones de desarrollador → Depuración inalámbrica → Vincular con código QR."
                        color: Theme.secondary; font.pixelSize: Theme.smallSize; wrapMode: Text.WordWrap
                    }
                    Txt { text: p.qrState; color: Theme.accent; font.pixelSize: Theme.smallSize }
                }
            }
        }
        RowItem {
            title: "KDE Connect"
            subtitle: "Notificaciones y archivos"
            MacButton { text: "Abrir"; onClicked: Sys.detached("kdeconnect-app") }
        }
    }

    SectionHeader { text: "Duplicación" }
    Card {
        RowItem {
            title: "Apagar pantalla del teléfono"
            MacSwitch {
                checked: p.cfg("ApagarPantalla", "true") === "true"
                onToggled: (v) => p.setCfg("ApagarPantalla", v ? "true" : "false")
            }
        }
        RowItem {
            title: "Audio en este equipo"
            MacSwitch {
                checked: p.cfg("Audio", "true") === "true"
                onToggled: (v) => p.setCfg("Audio", v ? "true" : "false")
            }
        }
        RowItem {
            title: "Ventana sin bordes"
            MacSwitch {
                checked: p.cfg("SinBordes", "false") === "true"
                onToggled: (v) => p.setCfg("SinBordes", v ? "true" : "false")
            }
        }
        RowItem {
            title: "Mantener siempre encima"
            MacSwitch {
                checked: p.cfg("AlwaysOnTop", "false") === "true"
                onToggled: (v) => p.setCfg("AlwaysOnTop", v ? "true" : "false")
            }
        }
        RowItem {
            title: "Mantener despierto"
            MacSwitch {
                checked: p.cfg("MantenerDespierto", "true") === "true"
                onToggled: (v) => p.setCfg("MantenerDespierto", v ? "true" : "false")
            }
        }
    }

    SectionHeader { text: "Pantalla virtual" }
    Card {
        RowItem {
            title: "Abrir aplicación"
            MacButton { text: "WhatsApp"; onClicked: Sys.detached(p.bin + "vitrum-telefono", ["app", "com.whatsapp"]) }
            MacButton { text: "Instagram"; onClicked: Sys.detached(p.bin + "vitrum-telefono", ["app", "com.instagram.android"]) }
            MacButton { text: "Spotify"; onClicked: Sys.detached(p.bin + "vitrum-telefono", ["app", "com.spotify.music"]) }
        }
    }

    SectionHeader { visible: p.st.connected === "1" || p.st.paired === "true"; text: "Dispositivo" }
    Card {
        visible: p.st.connected === "1" || p.st.paired === "true"
        RowItem {
            visible: p.st.connected === "1"
            title: "Desconectar"
            MacButton {
                text: "Desconectar"
                onClicked: Sys.runAsync("tel-act", p.bin + "vitrum-telefono", ["desconectar"])
            }
        }
        RowItem {
            title: "Desemparejar teléfono"
            MacButton {
                text: "Desemparejar"
                onClicked: Sys.runAsync("tel-act", p.bin + "vitrum-telefono", ["desemparejar"])
            }
        }
    }
}
