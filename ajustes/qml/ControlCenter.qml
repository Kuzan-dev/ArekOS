import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import org.kde.layershell as LayerShell
import org.kde.kirigami as Kirigami
import org.kde.plasma.private.mpris as Mpris

// Centro de Control de Vitrum, con las medidas y el material del de macOS Monterey: panel flotante de 300 px
// (contorno incluido) a 5 px de la barra de menús y del borde derecho, esquinas de 15 px, módulos a 10 px del
// borde. Cada detalle (Wi‑Fi, Bluetooth, Sonido, Concentración) cambia el panel al tamaño de su contenido.
// Es una superficie transparente de pantalla completa: un clic fuera del panel lo cierra.
Window {
    id: cc
    visible: false
    color: "transparent"
    flags: Qt.FramelessWindowHint
    title: "vitrum-centro-control#r" + panel.radius   // el radio lo usa el desenfoque de Vitrum (esquinas suavizadas)
    LayerShell.Window.scope: "control-center"
    // KWin la abre en la pantalla activa (la del puntero) al mostrarla, como macOS
    LayerShell.Window.wantsToBeOnActiveScreen: true
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityExclusive

    readonly property int barHeight: 32
    readonly property bool dark: Theme.dark
    readonly property color fg: dark ? "#FFFFFF" : "#1D1D1F"
    readonly property color fg2: dark ? Qt.rgba(1, 1, 1, 0.55) : Qt.rgba(0, 0, 0, 0.5)
    readonly property color off: dark ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(0, 0, 0, 0.09)
    readonly property color accent: Theme.accent
    readonly property color sep: dark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.10)
    readonly property string bin: Sys.home() + "/.local/bin/"

    // ── Estado ─────────────────────────────────────────────────────────────
    property var st: ({})
    property string view: ""                 // "" | "wifi" | "bt" | "sonido" | "concentracion"
    property var redes: []
    property var dispositivos: []
    property var salidas: []
    property string pidiendoClave: ""
    property var mixer: null                 // Mezclador (volumen por app), lo pone Shell.qml
    property bool qrVisible: false
    property string qrSource: ""
    property string qrState: ""
    property var clima: null
    property string ciudad: ""
    property double climaHora: 0
    property date calHoy: new Date()
    property date calMes: new Date(calHoy.getFullYear(), calHoy.getMonth(), 1)
    readonly property int calPrimerDia: Qt.locale().firstDayOfWeek
    readonly property int calDesfase: (calMes.getDay() - calPrimerDia % 7 + 7) % 7
    readonly property int calDiasMes: new Date(calMes.getFullYear(), calMes.getMonth() + 1, 0).getDate()
    readonly property bool calMesActual: calMes.getFullYear() === calHoy.getFullYear() && calMes.getMonth() === calHoy.getMonth()
    // Mandos (Joy-Con 2, driver de Pocket Dock): estado de vitrum-mandos
    property var mandos: ({})
    readonly property var pads: mandos.controllers || []
    signal agarreRequested()
    readonly property bool dnd: st.dnd !== undefined && st.dnd !== "" && new Date(st.dnd) > new Date()

    function calMover(n) { calMes = new Date(calMes.getFullYear(), calMes.getMonth() + n, 1) }
    function pedirClima() {
        const c = Sys.readConf("vitrumrc", ["Clima"], "Ciudad", "Lima")
        if (clima && ciudad === c && Date.now() - climaHora < 900000) return
        ciudad = c
        const lat = Sys.readConf("vitrumrc", ["Clima"], "Latitud", "-12.0464")
        const lon = Sys.readConf("vitrumrc", ["Clima"], "Longitud", "-77.0428")
        Sys.runAsync("clima", "curl", ["-s", "--max-time", "8",
            "https://api.open-meteo.com/v1/forecast?latitude=" + lat + "&longitude=" + lon
            + "&current=temperature_2m,weather_code,is_day&daily=temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=1"])
    }
    function leerClima(code, out) {
        if (code !== 0 || !out) return
        try {
            const j = JSON.parse(out)
            clima = {
                temp: Math.round(j.current.temperature_2m),
                codigo: j.current.weather_code,
                dia: j.current.is_day === 1,
                max: Math.round(j.daily.temperature_2m_max[0]),
                min: Math.round(j.daily.temperature_2m_min[0])
            }
            climaHora = Date.now()
        } catch (e) {}
    }
    function climaIcono(c, dia) {
        if (c === 0) return dia ? "weather-clear" : "weather-clear-night"
        if (c <= 2) return dia ? "weather-few-clouds" : "weather-few-clouds-night"
        if (c === 3) return "weather-clouds"
        if (c === 45 || c === 48) return "weather-fog"
        if (c >= 51 && c <= 67) return "weather-showers"
        if (c >= 71 && c <= 77) return "weather-snow"
        if (c >= 80 && c <= 82) return "weather-showers-scattered"
        if (c >= 95) return "weather-storm"
        return "weather-clouds"
    }
    function climaTexto(c) {
        if (c === 0) return "Despejado"
        if (c <= 2) return "Parcialmente nublado"
        if (c === 3) return "Nublado"
        if (c === 45 || c === 48) return "Niebla"
        if (c >= 51 && c <= 57) return "Llovizna"
        if (c >= 61 && c <= 67) return "Lluvia"
        if (c >= 71 && c <= 77) return "Nieve"
        if (c >= 80 && c <= 82) return "Chubascos"
        if (c >= 95) return "Tormenta"
        return "Nublado"
    }

    function cfgTel(k, d) { return Sys.readConf("vitrumrc", ["Telefono"], k, d) }
    function setCfgTel(k, v) { Sys.writeConf("vitrumrc", ["Telefono"], k, v) }
    function startQr() {
        qrVisible = true
        qrState = "Esperando escaneo…"
        Sys.runAsync("cc-qr-gen", "python3", [bin + "vitrum-telefono-qr.py", "generar"])
    }
    function stopQr() {
        if (!qrVisible) return
        qrVisible = false
        qrState = ""
        Sys.runAsync("cc-qr-stop", "pkill", ["-f", "vitrum-telefono-qr.py esperar"])
    }

    function toggle() { visible ? close2() : open2() }
    function open2() {
        view = ""; pidiendoClave = ""; stopQr()
        Theme.refresh()
        refresh()
        showFullScreen()
        Qt.callLater(updateRegions)
    }
    function close2() { stopQr(); hide(); view = "" }
    function open(v) {
        view = v; pidiendoClave = ""; stopQr(); redes = []; dispositivos = []
        if (v === "calendario") { calHoy = new Date(); calMes = new Date(calHoy.getFullYear(), calHoy.getMonth(), 1); pedirClima() }
        refresh()
    }

    function refresh() {
        Sys.runAsync("cc-estado", bin + "vitrum-cc-estado")
        Sys.runAsync("cc-mandos", bin + "vitrum-mandos")
        if (view === "wifi") Sys.runAsync("cc-wifi", bin + "vitrum-cc-detalle", ["wifi"])
        if (view === "bt") Sys.runAsync("cc-bt", bin + "vitrum-cc-detalle", ["bt"])
        if (view === "sonido") Sys.runAsync("cc-sonido", "pactl", ["-f", "json", "list", "sinks"])
        if (view === "sonido" && cc.mixer) cc.mixer.refresh()
    }
    function sinkName(sk) {
        const p = sk.properties || {}
        const d = sk.description && sk.description !== "(null)" ? sk.description : ""
        return p["node.nick"] || d || p["device.description"] || p["device.product.name"] || sk.name
    }
    function act(cmd) { Sys.runAsync("cc-act", "bash", ["-c", cmd]) }
    function ajustes(page) { Sys.detached(bin + "vitrum-ajustes", [page]); close2() }
    Timer { interval: 3000; repeat: true; running: cc.visible; onTriggered: cc.refresh() }
    // en la vista de mandos el estado cambia en cuanto se conecta, se separa o se apoya un Joy-Con
    Timer { interval: 700; repeat: true; running: cc.visible && cc.view === "mandos"; onTriggered: Sys.runAsync("cc-mandos", cc.bin + "vitrum-mandos") }
    function mandosAct(args) { Sys.runAsync("cc-mandos", bin + "vitrum-mandos", args) }
    // Pantalla compartida (vitrum-compartir): qué apps reciben la imagen, qué y desde cuándo
    property var compartir: []
    property double ahora: Date.now()
    Timer { interval: 1000; repeat: true; running: cc.visible && cc.view === "compartir"; triggeredOnStart: true
        onTriggered: { cc.ahora = Date.now(); Sys.runAsync("cc-compartir", cc.bin + "vitrum-compartir") } }
    function duracion(ms) { const t = Math.max(0, Math.floor((ahora - ms) / 1000)); const h = Math.floor(t / 3600), m = Math.floor(t / 60) % 60, s2 = t % 60
        return (h ? h + ":" + String(m).padStart(2, "0") : m) + ":" + String(s2).padStart(2, "0") }
    function queComparte(x) { return x.kind === "screen" ? "Pantalla completa · " + x.what : x.kind === "window" ? "Una ventana · " + x.what : x.what }
    property bool silenciarAlCompartir: Sys.readConf("plasmanotifyrc", ["DoNotDisturb"], "WhenScreenSharing", "true") === "true"
    function padTitle(p) { return p.kind === "pair" ? "Joy-Con 2" : "Joy-Con 2 (" + p.kind + ")" }
    function padSub(p) {
        const b = p.joycons.filter(j => j.battery >= 0).map(j => (p.joycons.length > 1 ? j.side + " " : "") + j.battery + " %").join(" · ")
        const m = p.joycons.some(j => j.mouse) ? " · mouse" : ""
        return "Jugador " + p.player + " · " + (p.kind === "pair" ? "juntos" : "de lado") + (b ? " · " + b : "") + m
    }
    Connections {
        target: Sys
        function onFinished(tag, code, out) {
            if (tag === "cc-estado") {
                const s = {}
                for (const line of out.split("\n")) { const i = line.indexOf("="); if (i > 0) s[line.slice(0, i)] = line.slice(i + 1) }
                cc.st = s
            } else if (tag === "cc-wifi") cc.redes = out.split("\n").filter(l => l.indexOf("|") > 0).map(l => l.split("|"))
            else if (tag === "cc-bt") cc.dispositivos = out.split("\n").filter(l => l.indexOf("|") > 0).map(l => l.split("|"))
            else if (tag === "cc-sonido") { try { cc.salidas = JSON.parse(out) } catch (e) { cc.salidas = [] } }
            else if (tag === "cc-act") cc.refresh()
            else if (tag === "clima") cc.leerClima(code, out)
            else if (tag === "cc-qr-gen" && code === 0) {
                const kv = {}
                for (const line of out.split("\n")) { const i = line.indexOf("="); if (i > 0) kv[line.slice(0, i)] = line.slice(i + 1) }
                if (kv.svg) {
                    cc.qrSource = "file://" + kv.svg + "?t=" + Date.now()
                    Sys.runAsync("cc-qr-wait", "python3", [cc.bin + "vitrum-telefono-qr.py", "esperar", kv.service, kv.password, "90"])
                }
            } else if (tag === "cc-qr-wait") {
                if (code === 0) { cc.qrVisible = false; cc.qrState = ""; cc.refresh() }
                else if (cc.qrVisible) cc.qrState = "Código expirado"
            }
            else if (tag === "cc-mandos") { try { cc.mandos = JSON.parse(out) } catch (e) { cc.mandos = {} } }
            else if (tag === "cc-compartir") {
                try { cc.compartir = JSON.parse(out).shares || [] } catch (e) { cc.compartir = [] }
                if (cc.view === "compartir" && cc.compartir.length === 0 && cc.visible) cc.close2()   // (ya no comparte nada)
            }
        }
    }

    Mpris.Mpris2Model { id: mpris }
    readonly property var player: mpris.currentPlayer

    // ── Superficie ─────────────────────────────────────────────────────────
    function updateRegions() {
        if (!visible) return
        // todo el ratón llega a la superficie (para cerrar al hacer clic fuera); el desenfoque, solo al panel
        Sys.setInputRegion(cc, 0, 0, width, height)
        Sys.setBlur(cc, panel.x, panel.y, panel.width, panel.height, panel.radius, Material.contrast, Material.intensity(panel.radius), Material.saturation)
    }
    onWidthChanged: Qt.callLater(updateRegions)
    MouseArea { anchors.fill: parent; onClicked: cc.close2() }
    Item { focus: cc.visible; Keys.onEscapePressed: cc.view !== "" ? cc.view = "" : cc.close2() }

    MacPanel {
        id: panel
        radius: 15
        width: 298
        x: cc.width - 5 - 1 - width
        y: cc.barHeight + 5 + 1
        height: cc.view === "" ? main.fullH : detail.fullH
        onHeightChanged: cc.updateRegions()
        onXChanged: cc.updateRegions()
        MouseArea { anchors.fill: parent }   // los clics dentro no cierran

        // Vista principal: dos columnas de 135 px, módulos de 61 px (el de red, 133)
        Column {
            id: main
            visible: cc.view === ""
            x: 9; y: 9
            width: parent.width - 18
            spacing: 10
            readonly property real fullH: childrenRect.height + 18
            Row {
                spacing: 10
                Module {
                    width: 135; height: 133
                    Column {
                        x: 10; y: 13
                        width: parent.width - 20
                        spacing: 14
                        Toggle {
                            width: parent.width
                            icon: cc.st.wifi_dev ? "network-wireless-symbolic" : "network-wired-symbolic"
                            title: cc.st.wifi_dev ? "Wi‑Fi" : "Red"
                            subtitle: cc.st.wifi_dev ? (cc.st.wifi_on === "enabled" ? (cc.st.wifi_dev.split(":")[1] || "Activado") : "Desactivado")
                                                     : (cc.st.ethernet ? "Ethernet" : "Sin conexión")
                            on: cc.st.wifi_dev ? cc.st.wifi_on === "enabled" : !!cc.st.ethernet
                            onToggle: cc.st.wifi_dev ? cc.act("nmcli radio wifi " + (on ? "off" : "on")) : cc.ajustes("red")
                            onOpen: cc.st.wifi_dev ? cc.open("wifi") : cc.ajustes("red")
                        }
                        Toggle {
                            width: parent.width
                            icon: "network-bluetooth-symbolic"
                            title: "Bluetooth"
                            subtitle: cc.st.bt === "1" ? (cc.st.bt_on === "yes" ? "Activado" : "Desactivado") : "No disponible"
                            on: cc.st.bt_on === "yes"
                            enabledToggle: cc.st.bt === "1"
                            onToggle: cc.act("timeout 3 bluetoothctl power " + (on ? "off" : "on"))
                            onOpen: cc.open("bt")
                        }
                        Toggle {
                            width: parent.width
                            icon: "smartphone-symbolic"
                            fallbackIcon: "kdeconnect-tray-symbolic"
                            title: "Teléfono"
                            subtitle: cc.st.phone_connected === "1"
                                      ? ((cc.st.phone_model || "Conectado") + (cc.st.phone_battery ? " · " + cc.st.phone_battery + "%" : ""))
                                      : (cc.st.phone_mdns === "1" ? "Disponible" : "Sin conexión")
                            on: cc.st.phone_running === "1" || cc.st.phone_connected === "1"
                            onToggle: {
                                if (cc.st.phone_running === "1") cc.act(cc.bin + "vitrum-telefono cerrar")
                                else { Sys.detached(cc.bin + "vitrum-telefono"); cc.close2() }
                            }
                            onOpen: cc.open("telefono")
                        }
                    }
                }
                Column {
                    spacing: 11
                    Module {
                        width: 135; height: 61
                        BigButton {
                            anchors.fill: parent
                            glyph: "☾"
                            title: "Concentra-\nción"
                            on: cc.dnd
                            onClicked: cc.open("concentracion")
                        }
                    }
                    Module {
                        width: 135; height: 61
                        BigButton {
                            anchors.fill: parent
                            plainIcon: "preferences-desktop-display-randr-symbolic"
                            title: "Duplicar\npantalla"
                            onClicked: { cc.act("dbus-send --session --type=method_call --dest=org.kde.kscreen.osdService /org/kde/kscreen/osdService org.kde.kscreen.osdService.showActionSelector"); cc.close2() }
                        }
                    }
                }
            }
            // Pantalla: una barra por monitor
            Module {
                width: 280
                height: pantalla.implicitHeight + 19
                Column {
                    id: pantalla
                    x: 10; y: 9
                    width: parent.width - 20
                    spacing: 6
                    T { text: "Pantalla"; font.weight: Font.DemiBold }
                    Repeater {
                        model: cc.st.disp ? cc.st.disp.split(";").map(d => d.split("|")) : []
                        Column {
                            required property var modelData
                            width: pantalla.width
                            spacing: 3
                            T { visible: cc.st.disp.indexOf(";") > 0; width: parent.width; text: parent.modelData[1]; color: cc.fg2; font.pixelSize: 11 }
                            CCSlider {
                                width: parent.width
                                glyph: "☀"
                                value: Number(parent.modelData[2] || 0)
                                onMoved: (v) => cc.act("qdbus-qt6 org.kde.ScreenBrightness /org/kde/ScreenBrightness/" + parent.modelData[0]
                                                       + " org.kde.ScreenBrightness.Display.SetBrightness " + Math.round(v * Number(parent.modelData[3] || 100) / 100) + " 0")
                            }
                        }
                    }
                }
            }
            // Sonido: barra y botón de salida (abre la lista de salidas, como AirPlay en macOS)
            Module {
                width: 280; height: 61
                HoverHandler { id: sonidoHover }
                T { x: 10; y: 9; text: "Sonido"; font.weight: Font.DemiBold }
                // salida actual y flecha › al pasar el ratón: abre la lista de salidas (altavoces, auriculares…)
                T {
                    anchors.right: parent.right; anchors.rightMargin: 10; y: 9
                    width: parent.width - 90; horizontalAlignment: Text.AlignRight
                    visible: sonidoHover.hovered
                    text: (cc.st.sink && cc.st.sink !== "(null)" ? cc.st.sink + "  " : "") + "›"
                    color: cc.fg2; font.pixelSize: 11
                }
                MouseArea { x: 0; y: 0; width: parent.width; height: 28; onClicked: cc.open("sonido") }
                CCSlider {
                    x: 10; y: 30
                    width: parent.width - 20 - 26 - 8
                    glyph: cc.st.mute === "yes" ? "🔇" : "🔈"
                    value: cc.st.mute === "yes" ? 0 : Number(cc.st.vol || 0)
                    onMoved: (v) => cc.act("pactl set-sink-mute @DEFAULT_SINK@ 0; pactl set-sink-volume @DEFAULT_SINK@ " + Math.round(v) + "%")
                }
                Circle {
                    x: parent.width - 10 - width; y: 27
                    icon: "audio-speakers-symbolic"
                    MouseArea { anchors.fill: parent; onClicked: cc.open("sonido") }
                }
            }
            // Mandos (solo con el driver de Pocket Dock instalado)
            Module {
                visible: cc.mandos.driver === true
                width: 280; height: visible ? 61 : 0
                HoverHandler { id: mandosHover }
                Circle {
                    x: 10; anchors.verticalCenter: parent.verticalCenter
                    on: cc.pads.length > 0
                    JoyGlyph { anchors.centerIn: parent; l: true; r: true; ink: parent.on ? "white" : cc.fg; scale: 0.8 }
                }
                Column {
                    x: 44; anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 44 - 24
                    T { width: parent.width; text: "Mandos"; font.weight: Font.DemiBold }
                    T {
                        width: parent.width; color: cc.fg2; font.pixelSize: 11
                        text: cc.pads.length === 0 ? "Ninguno conectado"
                            : cc.pads.length === 1 ? cc.padTitle(cc.pads[0]) + " · Jugador " + cc.pads[0].player
                            : cc.pads.length + " mandos · separados"
                    }
                }
                T { visible: mandosHover.hovered; anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; text: "›"; font.pixelSize: 18; color: cc.fg2 }
                MouseArea { anchors.fill: parent; onClicked: cc.open("mandos") }
            }
            // Música
            Module {
                width: 280; height: 61
                Rectangle {
                    x: 10; anchors.verticalCenter: parent.verticalCenter
                    width: 42; height: 42; radius: 6; clip: true
                    color: cc.player && cc.player.artUrl ? "transparent" : cc.off
                    Image { anchors.fill: parent; source: cc.player ? cc.player.artUrl : ""; fillMode: Image.PreserveAspectCrop; visible: status === Image.Ready }
                    Rectangle {
                        anchors.centerIn: parent; width: 20; height: 20; radius: 5; color: "#FA2D48"
                        visible: !cc.player || !cc.player.artUrl
                        T { anchors.centerIn: parent; text: "♫"; color: "white"; font.pixelSize: 13 }
                    }
                }
                Column {
                    x: 60; anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 60 - 64
                    T { width: parent.width; text: cc.player && cc.player.track ? cc.player.track : "Música"; font.weight: Font.DemiBold }
                    T { width: parent.width; visible: !!(cc.player && cc.player.artist); text: cc.player ? cc.player.artist : ""; color: cc.fg2; font.pixelSize: 11 }
                }
                Row {
                    anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                    spacing: 14
                    T {
                        text: cc.player && cc.player.playbackStatus === Mpris.PlaybackStatus.Playing ? "❚❚" : "▶"
                        font.pixelSize: 16; color: cc.player ? cc.fg : cc.fg2
                        MouseArea { anchors.fill: parent; anchors.margins: -6; enabled: !!cc.player; onClicked: cc.player.PlayPause() }
                    }
                    T {
                        text: "▶▶"; font.pixelSize: 12; color: cc.player && cc.player.canGoNext ? cc.fg : cc.fg2
                        anchors.verticalCenter: parent.verticalCenter
                        MouseArea { anchors.fill: parent; anchors.margins: -6; enabled: !!(cc.player && cc.player.canGoNext); onClicked: cc.player.Next() }
                    }
                }
            }
        }

        // Vistas de detalle (como los menús de macOS): título, contenido, separador y acceso a Ajustes
        Column {
            id: detail
            visible: cc.view !== ""
            x: 0; y: 6
            width: parent.width
            readonly property real fullH: childrenRect.height + 12
            // cabecera
            Item {
                width: parent.width; height: 34
                T { x: 14; anchors.verticalCenter: parent.verticalCenter; font.weight: Font.Bold
                    text: ({ wifi: "Wi‑Fi", bt: "Bluetooth", sonido: "Sonido", concentracion: "Concentración", telefono: "Teléfono", calendario: "Calendario", mandos: "Mandos", compartir: "Compartiendo pantalla" })[cc.view] || "" }
                Switch2 {
                    visible: cc.view === "wifi" || cc.view === "bt"
                    anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                    on: cc.view === "wifi" ? cc.st.wifi_on === "enabled" : cc.st.bt_on === "yes"
                    onToggled: cc.view === "wifi" ? cc.act("nmcli radio wifi " + (on ? "off" : "on")) : cc.act("timeout 3 bluetoothctl power " + (on ? "off" : "on"))
                }
            }
            // Sonido: barra de volumen bajo el título
            Item {
                visible: cc.view === "sonido"
                width: parent.width; height: visible ? 30 : 0
                CCSlider {
                    x: 14; width: parent.width - 28; anchors.verticalCenter: parent.verticalCenter
                    glyph: "🔈"
                    value: cc.st.mute === "yes" ? 0 : Number(cc.st.vol || 0)
                    onMoved: (v) => cc.act("pactl set-sink-mute @DEFAULT_SINK@ 0; pactl set-sink-volume @DEFAULT_SINK@ " + Math.round(v) + "%")
                }
            }
            // Sonido: volumen de cada app (como el Mezclador de volumen de Windows). La app activa va arriba y
            // resaltada; clic en su icono = silenciar. Ver Mezclador.qml.
            Sep { visible: cc.view === "sonido" }
            Header { visible: cc.view === "sonido"; text: "Aplicaciones" }
            Txt2 {
                visible: cc.view === "sonido" && (!cc.mixer || cc.mixer.groups.length === 0)
                text: "Ninguna app está reproduciendo sonido"
            }
            Repeater {
                model: cc.view === "sonido" && cc.mixer ? cc.mixer.keys : []
                AppVolumeRow { required property var modelData; g: cc.mixer.group(modelData) || ({}) }
            }
            Sep { visible: cc.view !== "bt" || cc.dispositivos.length > 0 }
            Header { visible: cc.view === "wifi" && cc.redes.some(r => r[0] === "1"); text: "Red preferida" }
            Header { visible: cc.view === "bt" && cc.dispositivos.length > 0; text: "Dispositivos" }
            Header { visible: cc.view === "sonido"; text: "Salida" }
            Txt2 {
                visible: cc.view === "wifi" && cc.redes.length === 0
                text: cc.st.wifi_on === "enabled" ? "Buscando redes…" : "Wi‑Fi desactivado"
            }
            Repeater {
                model: cc.view === "wifi" ? cc.redes.filter(r => r[0] === "1").concat(cc.redes.filter(r => r[0] !== "1")) : []
                Column {
                    required property var modelData
                    required property int index
                    width: detail.width
                    // macOS: la red conectada bajo «Red preferida» y el resto bajo «Otras redes»
                    Header { visible: modelData[0] !== "1" && index === cc.redes.filter(r => r[0] === "1").length; text: "Otras redes" }
                    ListRow {
                        on: modelData[0] === "1"
                        icon: "network-wireless-symbolic"
                        title: modelData[1]
                        lock: modelData[3] && modelData[3] !== "--"
                        onClicked: {
                            if (on) return
                            const id = modelData[1].replace(/'/g, "")
                            cc.pidiendoClave = ""
                            cc.act("nmcli -t -f NAME con show | grep -qxF '" + id + "' && nmcli con up id '" + id + "' || "
                                   + (lock ? "exit 3" : "nmcli dev wifi connect '" + id + "'"))
                            if (lock) cc.pidiendoClave = modelData[1]
                        }
                    }
                    Rectangle {
                        visible: cc.pidiendoClave === modelData[1] && modelData[0] !== "1"
                        x: 48; width: parent.width - 62; height: visible ? 24 : 0; radius: 6
                        color: cc.dark ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.8)
                        border.width: 1; border.color: cc.accent
                        TextInput {
                            anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
                            verticalAlignment: TextInput.AlignVCenter
                            echoMode: TextInput.Password; color: cc.fg; font.pixelSize: 12
                            focus: parent.visible
                            Keys.onEscapePressed: { text = ""; cc.pidiendoClave = "" }
                            onAccepted: { cc.act("nmcli dev wifi connect '" + modelData[1].replace(/'/g, "") + "' password '" + text.replace(/'/g, "") + "'"); cc.pidiendoClave = ""; text = "" }
                            Text { visible: !parent.text; text: "Contraseña"; color: cc.fg2; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                        }
                    }
                }
            }
            Repeater {
                model: cc.view === "bt" ? cc.dispositivos : []
                ListRow {
                    required property var modelData
                    on: modelData[2] === "1"
                    icon: modelData[3].indexOf("audio") >= 0 ? "audio-headphones-symbolic"
                        : modelData[3].indexOf("keyboard") >= 0 ? "input-keyboard-symbolic"
                        : modelData[3].indexOf("mouse") >= 0 ? "input-mouse-symbolic"
                        : modelData[3].indexOf("phone") >= 0 ? "smartphone-symbolic" : "network-bluetooth-symbolic"
                    title: modelData[1]
                    trailing: on ? "Conectado" : ""
                    onClicked: cc.act("timeout 10 bluetoothctl " + (on ? "disconnect " : "connect ") + modelData[0])
                }
            }
            Repeater {
                // (las del mezclador: el JSON de pactl deja en «(null)» los nombres con tildes)
                model: cc.view === "sonido" ? (cc.mixer && cc.mixer.sinks.length ? cc.mixer.sinks : cc.salidas) : []
                ListRow {
                    required property var modelData
                    on: modelData.name === (cc.mixer && cc.mixer.defaultSink ? cc.mixer.defaultSink : cc.st.sink_name)
                    icon: /hdmi|displayport/i.test(modelData.name) ? "video-display-symbolic"
                        : /headphone|headset|usb|aud[ií]fono/i.test((modelData.description || "") + (modelData.title || "") + modelData.name) ? "audio-headphones-symbolic" : "audio-speakers-symbolic"
                    // PipeWire deja la descripción en "(null)": el nombre útil está en node.nick
                    title: modelData.title || cc.sinkName(modelData)
                    onClicked: cc.act("pactl set-default-sink '" + modelData.name + "'")
                }
            }
            // Concentración: No molestar y sus duraciones
            ListRow {
                visible: cc.view === "concentracion"
                on: cc.dnd
                glyph: "☾"
                title: "No molestar"
                onClicked: cc.act(cc.dnd ? "kwriteconfig6 --notify --file plasmanotifyrc --group DoNotDisturb --key Until --delete"
                                          : "kwriteconfig6 --notify --file plasmanotifyrc --group DoNotDisturb --key Until 2099-01-01T00:00:00")
            }
            ListRow {
                visible: cc.view === "concentracion"; plain: true; indent: 48
                title: "Durante 1 hora"
                onClicked: cc.act("kwriteconfig6 --notify --file plasmanotifyrc --group DoNotDisturb --key Until " + new Date(Date.now() + 3600000).toISOString().slice(0, 19))
            }
            ListRow {
                visible: cc.view === "concentracion"; plain: true; indent: 48
                title: "Hasta esta noche"
                onClicked: { const d = new Date(); d.setHours(23, 59, 0, 0); cc.act("kwriteconfig6 --notify --file plasmanotifyrc --group DoNotDisturb --key Until " + new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 19)) }
            }
            // Duplicar pantalla: teléfono (USB/Wi-Fi/QR) + monitor
            Header {
                visible: cc.view === "telefono"
                text: cc.st.phone_connected === "1"
                      ? ((cc.st.phone_model || "Teléfono") + " · " + (cc.st.phone_mode === "wifi" ? "Wi‑Fi" : "USB") + (cc.st.phone_battery ? " · " + cc.st.phone_battery + "%" : ""))
                      : (cc.st.phone_mdns === "1" ? "Disponible en Wi‑Fi" : "Teléfono")
            }
            ListRow {
                visible: cc.view === "telefono"
                on: cc.st.phone_running === "1"
                icon: "smartphone-symbolic"
                title: cc.st.phone_running === "1" ? "Cerrar duplicación" : "Duplicar teléfono"
                trailing: cc.st.phone_mode === "usb" ? "USB" : (cc.st.phone_mode === "wifi" ? "Wi‑Fi" : "")
                onClicked: {
                    if (cc.st.phone_running === "1") cc.act(cc.bin + "vitrum-telefono cerrar")
                    else { Sys.detached(cc.bin + "vitrum-telefono"); cc.close2() }
                }
            }
            ListRow {
                visible: cc.view === "telefono" && cc.st.phone_mode === "usb"
                icon: "network-wireless-symbolic"
                title: "Cambiar a Wi‑Fi"
                onClicked: { Sys.detached(cc.bin + "vitrum-telefono", ["wifi"]); cc.close2() }
            }
            ListRow {
                visible: cc.view === "telefono"
                on: cc.qrVisible
                icon: "view-barcode-qr-symbolic"
                title: cc.qrVisible ? "Ocultar QR" : "Vincular con QR"
                onClicked: cc.qrVisible ? cc.stopQr() : cc.startQr()
            }
            Item {
                visible: cc.view === "telefono" && cc.qrVisible
                width: detail.width
                height: visible ? 184 : 0
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 6; spacing: 6
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 148; height: 148; radius: 12; color: "#FFFFFF"
                        Image {
                            anchors.fill: parent; anchors.margins: 8
                            source: cc.qrSource
                            fillMode: Image.PreserveAspectFit
                            cache: false
                        }
                    }
                    T {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: cc.qrState
                        color: cc.fg2; font.pixelSize: 11
                    }
                }
            }
            Item {
                visible: cc.view === "telefono"
                width: detail.width; height: visible ? 30 : 0
                T { x: 14; anchors.verticalCenter: parent.verticalCenter; text: "Apagar pantalla del teléfono"; font.pixelSize: 12 }
                Switch2 {
                    anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                    on: cc.cfgTel("ApagarPantalla", "true") === "true"
                    onToggled: { cc.setCfgTel("ApagarPantalla", on ? "false" : "true"); on = !on }
                }
            }
            Item {
                visible: cc.view === "telefono"
                width: detail.width; height: visible ? 30 : 0
                T { x: 14; anchors.verticalCenter: parent.verticalCenter; text: "Audio en este equipo"; font.pixelSize: 12 }
                Switch2 {
                    anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                    on: cc.cfgTel("Audio", "true") === "true"
                    onToggled: { cc.setCfgTel("Audio", on ? "false" : "true"); on = !on }
                }
            }
            ListRow {
                visible: cc.view === "telefono" && cc.st.phone_connected === "1"
                icon: "network-disconnect-symbolic"
                title: "Desconectar"
                onClicked: cc.act(cc.bin + "vitrum-telefono desconectar")
            }
            ListRow {
                visible: cc.view === "telefono" && (cc.st.phone_connected === "1" || cc.st.phone_paired === "true")
                icon: "edit-delete-symbolic"
                title: "Desemparejar"
                onClicked: cc.act(cc.bin + "vitrum-telefono desemparejar")
            }
            Sep { visible: cc.view === "telefono" }
            ListRow {
                visible: cc.view === "telefono"
                icon: "kdeconnect-tray-symbolic"
                title: "KDE Connect"
                onClicked: { Sys.detached("kdeconnect-app"); cc.close2() }
            }
            // Calendario y clima (estilo Sequoia dentro de MacPanel)
            Column {
                visible: cc.view === "calendario"
                x: 14; width: detail.width - 28
                spacing: 8
                T {
                    width: parent.width
                    text: { const t = Qt.locale().toString(cc.calHoy, "dddd, d 'de' MMMM"); return t.charAt(0).toUpperCase() + t.slice(1) }
                    font.weight: Font.DemiBold
                }
                Item {
                    visible: !!cc.clima
                    width: parent.width; height: visible ? 42 : 0
                    Kirigami.Icon {
                        id: climaIco
                        anchors.verticalCenter: parent.verticalCenter
                        width: 30; height: 30
                        source: cc.clima ? cc.climaIcono(cc.clima.codigo, cc.clima.dia) : ""
                        fallback: "weather-clouds"
                    }
                    T {
                        id: climaTemp
                        anchors.left: climaIco.right; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter
                        text: cc.clima ? cc.clima.temp + "°" : ""
                        font.pixelSize: 26; font.weight: Font.Light
                    }
                    Column {
                        anchors.left: climaTemp.right; anchors.leftMargin: 10; anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        T { width: parent.width; text: cc.clima ? cc.climaTexto(cc.clima.codigo) : ""; font.weight: Font.DemiBold; font.pixelSize: 12 }
                        T { width: parent.width; text: cc.clima ? cc.ciudad + " · Máx.: " + cc.clima.max + "°  Mín.: " + cc.clima.min + "°" : ""; color: cc.fg2; font.pixelSize: 11 }
                    }
                }
                Rectangle { visible: !!cc.clima; width: parent.width; height: 1; color: cc.sep }
                Item {
                    width: parent.width; height: 22
                    T {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 56
                        text: Qt.locale().standaloneMonthName(cc.calMes.getMonth()).toUpperCase()
                              + (cc.calMes.getFullYear() !== cc.calHoy.getFullYear() ? " " + cc.calMes.getFullYear() : "")
                        color: "#FF3B30"; font.pixelSize: 12; font.weight: Font.Bold
                        MouseArea { anchors.fill: parent; onClicked: cc.calMes = new Date(cc.calHoy.getFullYear(), cc.calHoy.getMonth(), 1) }
                    }
                    Row {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                        Repeater {
                            model: [-1, 1]
                            Rectangle {
                                required property int modelData
                                width: 22; height: 22; radius: 11
                                color: calArrHov.hovered ? cc.off : "transparent"
                                HoverHandler { id: calArrHov }
                                T { anchors.centerIn: parent; text: parent.modelData < 0 ? "‹" : "›"; font.pixelSize: 15 }
                                MouseArea { anchors.fill: parent; onClicked: cc.calMover(parent.modelData) }
                            }
                        }
                    }
                }
                Grid {
                    width: parent.width; columns: 7
                    readonly property real cw: width / 7
                    Repeater {
                        model: 7
                        T {
                            required property int index
                            width: parent.cw; height: 18; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                            text: Qt.locale().dayName((cc.calPrimerDia + index) % 7, Locale.NarrowFormat).toUpperCase()
                            color: cc.fg2; font.pixelSize: 10; font.weight: Font.DemiBold
                        }
                    }
                    Repeater {
                        model: cc.calDesfase + cc.calDiasMes
                        Item {
                            required property int index
                            readonly property int dia: index - cc.calDesfase + 1
                            readonly property bool esHoy: dia > 0 && cc.calMesActual && dia === cc.calHoy.getDate()
                            width: parent.cw; height: 24
                            Rectangle {
                                visible: parent.esHoy
                                anchors.centerIn: parent; width: 22; height: 22; radius: 11
                                color: "#FF3B30"
                            }
                            T {
                                anchors.centerIn: parent
                                text: parent.dia > 0 ? String(parent.dia) : ""
                                color: parent.esHoy ? "white" : cc.fg
                                font.pixelSize: 12; font.weight: parent.esHoy ? Font.Bold : Font.Normal
                            }
                        }
                    }
                }
            }
            // Mandos: los conectados, cómo se usan y el modo mouse (como el menú de AirPods de macOS)
            Txt2 {
                visible: cc.view === "mandos" && cc.pads.length === 0
                text: cc.mandos.error === "permiso" ? "Sin permiso para usar los mandos" : cc.mandos.held_by ? "Los Joy-Con están en " + cc.mandos.held_by : cc.mandos.driver ? "Ningún mando conectado" : "El driver de mandos no está en marcha"
            }
            ListRow {   // (otro aparato de Pocket Dock los tiene: traerlos a esta PC)
                visible: cc.view === "mandos" && cc.pads.length === 0 && !!cc.mandos.held_by; plain: true
                title: "Traer aquí"
                onClicked: cc.mandosAct(["traer"])
            }
            T {
                visible: cc.view === "mandos" && !!cc.mandos.pending
                x: 14; width: parent.width - 28; bottomPadding: 6
                wrapMode: Text.WordWrap; elide: Text.ElideNone
                color: cc.fg2; font.pixelSize: 11
                text: (cc.mandos.pending || "") + " pide los Joy-Con: presiona A en uno para dárselos."
            }
            T {
                visible: cc.view === "mandos" && cc.pads.length === 0 && cc.mandos.driver === true && !cc.mandos.held_by
                x: 14; width: parent.width - 28; bottomPadding: 6
                wrapMode: Text.WordWrap; elide: Text.ElideNone
                color: cc.fg2; font.pixelSize: 11
                text: "Para conectar un Joy-Con, mantén el botón de sincronizar de su riel hasta que las luces se muevan."
            }
            Repeater {
                model: cc.view === "mandos" ? cc.pads : []
                Item {
                    required property var modelData
                    width: detail.width; height: 44
                    Rectangle {
                        x: 14; anchors.verticalCenter: parent.verticalCenter
                        width: 26; height: 26; radius: 13; color: cc.accent
                        JoyGlyph { anchors.centerIn: parent; l: modelData.kind !== "R"; r: modelData.kind !== "L"; ink: "white"; scale: 0.8 }
                    }
                    Column {
                        x: 48; anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 48 - 52
                        T { width: parent.width; text: cc.padTitle(modelData) }
                        T { width: parent.width; text: cc.padSub(modelData); color: cc.fg2; font.pixelSize: 11 }
                    }
                    // luces de jugador, como las del propio Joy-Con
                    Row {
                        anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                        spacing: 3
                        Repeater {
                            model: 4
                            Rectangle {
                                required property int index
                                width: 5; height: 5; radius: 1.5
                                color: index < modelData.player ? "#30D158" : cc.off
                            }
                        }
                    }
                }
            }
            Header { visible: cc.view === "mandos" && cc.mandos.driver === true; text: "Cómo se usan" }
            Seg {
                visible: cc.view === "mandos" && cc.mandos.driver === true
                options: [["together", "Juntos"], ["apart", "Separados"]]
                current: cc.mandos.mode || "together"
                onPicked: (id) => cc.mandosAct([id === "together" ? "juntos" : "separados"])
            }
            Item { visible: cc.view === "mandos" && cc.mandos.driver === true; width: 1; height: 6 }
            Header { visible: cc.view === "mandos" && cc.mandos.driver === true; text: "Modo mouse" }
            Seg {
                visible: cc.view === "mandos" && cc.mandos.driver === true
                options: [["off", "Apagado"], ["auto", "Automático"], ["on", "Siempre"]]
                current: cc.mandos.mouse || "auto"
                onPicked: (id) => cc.mandosAct(["raton", id])
            }
            T {
                visible: cc.view === "mandos" && cc.mandos.driver === true
                x: 14; width: parent.width - 28
                topPadding: 5; bottomPadding: 3
                wrapMode: Text.WordWrap; elide: Text.ElideNone
                color: cc.fg2; font.pixelSize: 11
                text: ({ off: "El sensor del riel nunca mueve el puntero.",
                         auto: "Apoya un Joy-Con de lado en la mesa y será un mouse (R y ZR hacen clic); al levantarlo vuelve a ser mando.",
                         on: "El sensor del riel siempre mueve el puntero." })[cc.mandos.mouse || "auto"]
            }
            Header { visible: cc.view === "mandos" && cc.mandos.driver === true && cc.mandos.mouse !== "off"; text: "Velocidad del mouse" }
            Item {   // (el "DPI" del sensor del riel: de 0,2 a 3 veces)
                visible: cc.view === "mandos" && cc.mandos.driver === true && cc.mandos.mouse !== "off"
                width: parent.width; height: 28
                CCSlider {
                    x: 14; y: 4; width: parent.width - 28 - 44
                    value: (Number(cc.mandos.mouse_speed || 1) - 0.2) / 2.8 * 100
                    onMoved: (v) => cc.mandosAct(["velocidad", (0.2 + v / 100 * 2.8).toFixed(2)])
                }
                T {
                    anchors.right: parent.right; anchors.rightMargin: 14; y: 5
                    color: cc.fg2; font.pixelSize: 11
                    text: Number(cc.mandos.mouse_speed || 1).toFixed(1).replace(".", ",") + "×"
                }
            }
            ListRow {
                visible: cc.view === "mandos" && cc.pads.length > 0; plain: true
                title: "Probar vibración"
                onClicked: cc.mandosAct(["vibrar"])
            }
            // Pantalla compartida: cada app, qué comparte, si va con audio, desde cuándo y cómo cortarla
            Repeater {
                model: cc.view === "compartir" ? cc.compartir : []
                Item {
                    required property var modelData
                    width: detail.width; height: 104
                    Module {
                        x: 10; y: 2; width: parent.width - 20; height: parent.height - 6
                        Kirigami.Icon { x: 10; y: 10; width: 32; height: 32; source: modelData.icon; fallback: "application-x-executable" }
                        Column {
                            x: 52; y: 9; width: parent.width - 52 - 10
                            Item {
                                width: parent.width; height: 17
                                T { width: parent.width - 50; text: modelData.app; font.weight: Font.DemiBold }
                                T { anchors.right: parent.right; text: cc.duracion(modelData.since); color: cc.fg2; font.pixelSize: 11; font.features: { "tnum": 1 } }
                            }
                            T { width: parent.width; text: cc.queComparte(modelData); font.pixelSize: 12 }
                            T { width: parent.width; text: modelData.audio ? "Con el audio del equipo" : "Sin audio"; color: cc.fg2; font.pixelSize: 11 }
                        }
                        Rectangle {
                            x: 10; width: parent.width - 20; height: 24; y: parent.height - height - 8
                            radius: 6
                            color: stopMa.containsMouse ? Qt.rgba(1, 0.27, 0.23, 0.26) : Qt.rgba(1, 0.27, 0.23, 0.16)
                            T { anchors.centerIn: parent; text: "Dejar de compartir"; color: cc.dark ? "#FF6961" : "#D70015"; font.pixelSize: 12; font.weight: Font.DemiBold }
                            MouseArea { id: stopMa; anchors.fill: parent; hoverEnabled: true; onClicked: Sys.runAsync("cc-compartir-parar", cc.bin + "vitrum-compartir", ["parar", modelData.id]) }
                        }
                    }
                }
            }
            Item {
                visible: cc.view === "compartir"
                width: parent.width; height: visible ? 40 : 0
                Column {
                    x: 14; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 14 - 66
                    T { width: parent.width; text: "Silenciar notificaciones"; font.weight: Font.DemiBold; font.pixelSize: 12 }
                    T { width: parent.width; text: "No salen mientras compartes"; color: cc.fg2; font.pixelSize: 11 }
                }
                Switch2 {
                    anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                    on: cc.silenciarAlCompartir
                    onToggled: {
                        const v = !cc.silenciarAlCompartir
                        Sys.writeConf("plasmanotifyrc", ["DoNotDisturb"], "WhenScreenSharing", v ? "true" : "false")
                        Sys.writeConf("plasmanotifyrc", ["DoNotDisturb"], "WhenScreensMirrored", v ? "true" : "false")
                        cc.silenciarAlCompartir = v
                    }
                }
            }
            Sep {}
            ListRow {
                plain: true
                title: ({ wifi: "Ajustes de Wi‑Fi…", bt: "Ajustes de Bluetooth…", sonido: "Ajustes de Sonido…", concentracion: "Ajustes de Concentración…", telefono: "Ajustes de Teléfono…", calendario: "Ajustes de Fecha y hora…", mandos: "Cambiar agarre/orden…", compartir: "Ajustes de Privacidad…" })[cc.view] || ""
                onClicked: {
                    if (cc.view === "mandos") { cc.agarreRequested(); cc.close2(); return }
                    cc.ajustes(({ wifi: "wifi", bt: "bluetooth", sonido: "sonido", concentracion: "concentracion", telefono: "telefono", calendario: "fecha", compartir: "privacidad" })[cc.view])
                }
            }
        }
    }

    // ── Piezas ─────────────────────────────────────────────────────────────
    component T: Text {
        color: cc.fg
        font.family: Theme.font
        font.pixelSize: 13
        elide: Text.ElideRight
        renderType: Text.NativeRendering
    }
    component Txt2: T { x: 14; height: 28; verticalAlignment: Text.AlignVCenter; color: cc.fg2 }
    component Header: T { x: 14; height: 24; verticalAlignment: Text.AlignVCenter; font.pixelSize: 12; font.weight: Font.DemiBold; color: cc.fg2 }
    component Sep: Item {
        width: parent ? parent.width : 0; height: 11
        Rectangle { x: 14; width: parent.width - 28; height: 1; anchors.verticalCenter: parent.verticalCenter; color: cc.sep }
    }
    // módulo medido en macOS sobre el material del panel: una sola línea de 1 px (negro al 25 % en oscuro) y
    // relleno negro al 16 % (oscuro) o blanco al 35 % (claro); sin filo claro
    component Module: Rectangle {
        radius: 10
        antialiasing: true
        color: cc.dark ? Qt.rgba(0, 0, 0, 0.16) : Qt.rgba(1, 1, 1, 0.35)
        border.width: 1
        border.color: Qt.rgba(0, 0, 0, cc.dark ? 0.25 : 0.06)
    }
    component Circle: Rectangle {
        property string icon: ""
        property string fallbackIcon: ""
        property string glyph: ""
        property bool on: false
        property bool dim: false
        width: 26; height: 26; radius: 13
        color: on ? cc.accent : cc.off
        opacity: dim ? 0.5 : 1
        Kirigami.Icon { anchors.centerIn: parent; width: 14; height: 14; visible: parent.icon !== ""; source: parent.icon; fallback: parent.fallbackIcon; isMask: true; color: parent.on ? "white" : cc.fg }
        Text { anchors.centerIn: parent; visible: parent.glyph !== ""; text: parent.glyph; color: parent.on ? "white" : cc.fg; font.pixelSize: 14 }
    }
    component Switch2: Rectangle {
        id: sw
        property bool on: false
        signal toggled()
        width: 38; height: 22; radius: 11
        color: on ? cc.accent : cc.off
        Rectangle { width: 20; height: 20; radius: 10; y: 1; x: sw.on ? sw.width - width - 1 : 1; color: "white"; Behavior on x { NumberAnimation { duration: 120 } } }
        MouseArea { anchors.fill: parent; onClicked: sw.toggled() }
    }
    // fila de red: círculo (activa/desactiva) y texto (abre el detalle); al pasar el ratón aparece la flecha ›,
    // como en macOS
    component Toggle: Item {
        id: tg
        property string icon: ""
        property string fallbackIcon: ""
        property string title: ""
        property string subtitle: ""
        property bool on: false
        property bool enabledToggle: true
        signal toggle()
        signal open()
        height: 26
        Circle {
            icon: tg.icon; fallbackIcon: tg.fallbackIcon; on: tg.on; dim: !tg.enabledToggle
            MouseArea { anchors.fill: parent; enabled: tg.enabledToggle; onClicked: tg.toggle() }
        }
        Column {
            x: 34; anchors.verticalCenter: parent.verticalCenter
            width: tg.width - 34 - (tgHover.hovered ? 14 : 0)
            spacing: -1
            T { width: parent.width; text: tg.title; font.weight: Font.DemiBold }
            T { width: parent.width; text: tg.subtitle; color: cc.fg2; font.pixelSize: 11 }
        }
        T { visible: tgHover.hovered; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: "›"; font.pixelSize: 18; color: cc.fg2 }
        HoverHandler { id: tgHover }
        MouseArea { x: 30; width: tg.width - 30; height: tg.height; onClicked: tg.open() }
    }
    // módulo de 61 px: círculo (o icono suelto) a 10 px y texto de dos líneas a 44 px
    component BigButton: Item {
        id: bb
        property string icon: ""
        property string plainIcon: ""
        property string glyph: ""
        property string title: ""
        property bool on: false
        signal clicked()
        Circle { visible: bb.plainIcon === ""; x: 10; anchors.verticalCenter: parent.verticalCenter; icon: bb.icon; glyph: bb.glyph; on: bb.on }
        Kirigami.Icon { visible: bb.plainIcon !== ""; x: 12; anchors.verticalCenter: parent.verticalCenter; width: 22; height: 22; source: bb.plainIcon; isMask: true; color: cc.fg }
        T {
            x: 44; width: parent.width - 44 - 8
            anchors.verticalCenter: parent.verticalCenter
            text: bb.title; font.weight: Font.DemiBold
            elide: Text.ElideNone; lineHeight: 0.95
        }
        MouseArea { anchors.fill: parent; onClicked: bb.clicked() }
    }
    // fila de los menús de detalle: círculo azul si está activa, texto, candado o dato a la derecha
    component ListRow: Item {
        id: lr
        property string icon: ""
        property string glyph: ""
        property string title: ""
        property string trailing: ""
        property bool on: false
        property bool lock: false
        property bool plain: false
        property int indent: 14
        signal clicked()
        width: parent ? parent.width : 0
        height: visible ? (plain ? 26 : 34) : 0
        Rectangle {
            anchors.fill: parent; anchors.leftMargin: 5; anchors.rightMargin: 5
            radius: 5
            color: lrHover.hovered ? (cc.dark ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(0, 0, 0, 0.06)) : "transparent"
        }
        Circle {
            visible: !lr.plain
            x: lr.indent; anchors.verticalCenter: parent.verticalCenter
            icon: lr.icon; glyph: lr.glyph; on: lr.on
        }
        T {
            x: lr.plain ? lr.indent : lr.indent + 34
            width: parent.width - x - 40
            anchors.verticalCenter: parent.verticalCenter
            text: lr.title
        }
        T {
            visible: lr.trailing !== "" && !lr.lock
            anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
            text: lr.trailing
            color: cc.fg2; font.pixelSize: 11
        }
        Kirigami.Icon {
            visible: lr.lock
            anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
            width: 12; height: 12; source: "object-locked-symbolic"; isMask: true; color: cc.fg2
        }
        HoverHandler { id: lrHover }
        MouseArea { anchors.fill: parent; onClicked: lr.clicked() }
    }
    // fila del mezclador: icono de la app (clic = silenciar), nombre, barra y porcentaje
    component AppVolumeRow: Item {
        id: av
        property var g: ({})
        width: parent ? parent.width : 0
        height: 44
        Rectangle {
            visible: av.g.active === true
            anchors.fill: parent; anchors.leftMargin: 5; anchors.rightMargin: 5
            radius: 8
            color: Qt.rgba(cc.accent.r, cc.accent.g, cc.accent.b, cc.dark ? 0.28 : 0.16)
        }
        Item {
            id: avIcon
            x: 14; anchors.verticalCenter: parent.verticalCenter
            width: 26; height: 26
            Kirigami.Icon {
                anchors.fill: parent
                source: av.g.icon || ""; fallback: "application-x-executable"
                opacity: av.g.mute ? 0.4 : 1
            }
            Rectangle {   // tachado rojo cuando está silenciada
                visible: av.g.mute === true
                anchors.centerIn: parent
                width: 32; height: 2.5; radius: 1.25; rotation: -45
                color: "#FF453A"
            }
            MouseArea { anchors.fill: parent; anchors.margins: -4; onClicked: cc.mixer.toggleMute(av.g) }
        }
        T {
            x: 48; y: 4
            width: parent.width - 48 - 14 - 34
            text: av.g.title || ""
            font.pixelSize: 12; font.weight: av.g.active ? Font.DemiBold : Font.Normal
        }
        T {
            anchors.right: parent.right; anchors.rightMargin: 14; y: 4
            text: av.g.mute ? "—" : (av.g.vol || 0) + " %"
            color: cc.fg2; font.pixelSize: 11
        }
        CCSlider {
            x: 48; y: 21
            width: parent.width - 48 - 14
            height: 16
            value: av.g.mute ? 0 : (av.g.vol || 0)
            onMoved: (v) => cc.mixer.setVol(av.g, v)
        }
    }
    // control segmentado (como el de macOS): la opción elegida en una pastilla clara
    component Seg: Rectangle {
        id: seg
        property var options: []
        property string current: ""
        signal picked(string id)
        x: 14; width: parent ? parent.width - 28 : 0; height: visible ? 26 : 0
        radius: 7
        color: cc.dark ? Qt.rgba(0, 0, 0, 0.22) : Qt.rgba(0, 0, 0, 0.07)
        Row {
            anchors.fill: parent; anchors.margins: 2
            Repeater {
                model: seg.options
                Rectangle {
                    required property var modelData
                    width: (seg.width - 4) / seg.options.length; height: seg.height - 4
                    radius: 5
                    readonly property bool sel: modelData[0] === seg.current
                    color: sel ? (cc.dark ? Qt.rgba(1, 1, 1, 0.24) : "white") : "transparent"
                    border.width: sel && !cc.dark ? 0.5 : 0; border.color: Qt.rgba(0, 0, 0, 0.12)
                    T { anchors.centerIn: parent; text: modelData[1]; font.pixelSize: 12; font.weight: parent.sel ? Font.DemiBold : Font.Normal }
                    MouseArea { anchors.fill: parent; onClicked: seg.picked(modelData[0]) }
                }
            }
        }
    }
    // dibujo de los Joy-Con: el izquierdo con la palanca arriba, el derecho con la palanca abajo
    component JoyGlyph: Row {
        property bool l: true
        property bool r: true
        property color ink: cc.fg
        spacing: 1.5
        Repeater {
            model: [parent.l, parent.r]
            Rectangle {
                required property var modelData
                required property int index
                visible: modelData
                width: 6; height: 15; radius: 3
                color: "transparent"; border.width: 1.3; border.color: parent.ink
                Rectangle { width: 2.6; height: 2.6; radius: 1.3; anchors.horizontalCenter: parent.horizontalCenter; y: index === 0 ? 3 : parent.height - 3 - height; color: parent.parent.ink }
            }
        }
    }
    component CCSlider: Item {
        id: sl
        property real value: 50
        property string glyph: ""
        signal moved(real v)
        height: 20
        property real shown: value
        onValueChanged: if (!drag.pressed) shown = value
        Rectangle {
            anchors.fill: parent; radius: height / 2
            color: cc.dark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.08)
            border.width: cc.dark ? 0 : 0.5; border.color: Qt.rgba(0, 0, 0, 0.08)
        }
        Rectangle { width: Math.max(height, sl.width * sl.shown / 100); height: parent.height; radius: height / 2; color: "white" }
        Rectangle {
            width: parent.height; height: parent.height; radius: height / 2
            x: Math.max(0, sl.width * sl.shown / 100 - width)
            color: "white"; border.width: 0.5; border.color: Qt.rgba(0, 0, 0, 0.2)
        }
        Text { x: 6; anchors.verticalCenter: parent.verticalCenter; text: sl.glyph; font.pixelSize: 11; color: "#6E6E73" }
        MouseArea {
            id: drag
            anchors.fill: parent
            function upd(mx) { sl.shown = Math.max(0, Math.min(100, mx / sl.width * 100)) }
            onPressed: (e) => upd(e.x)
            onPositionChanged: (e) => { if (pressed) { upd(e.x); if (!liveTimer.running) liveTimer.start() } }
            onReleased: { liveTimer.stop(); sl.moved(sl.shown) }
            Timer { id: liveTimer; interval: 120; onTriggered: sl.moved(sl.shown) }
        }
    }
}
