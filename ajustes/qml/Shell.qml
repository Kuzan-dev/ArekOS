import QtQuick
import org.kde.taskmanager as TaskManager

// Escritorio de Vitrum: dock, Launchpad y Spotlight en un solo proceso (se abren al instante).
QtObject {
    id: shell
    property var dock: Dock { visible: true }
    property var launchpad: Launchpad {}
    property var spotlight: Spotlight {}
    property var controlCenter: ControlCenter { mixer: shell.mezclador; onAgarreRequested: agarre.open2() }
    // volumen por app: lista compartida por el Centro de Control y el atajo Super + teclas de volumen
    property var mezclador: Mezclador {}
    property var volumenOsd: VolumenOsd {}
    property var agarre: Agarre {}
    property var portapapeles: Portapapeles {}
    // Las peticiones que llegan mientras las ventanas aún se crean (arranque por D-Bus) se aplazan
    property bool ready: false
    property var pending: null
    property var startup: Timer { interval: 600; running: true; onTriggered: { ready = true; if (pending) pending(); pending = null } }
    function later(f) { if (ready) f(); else pending = f }
    property var bus: Connections {
        target: ShellBus
        function onLaunchpadRequested() {
            later(() => {
                place(launchpad)
                launchpad.toggle()
            })
        }
        function onSpotlightRequested() { later(() => { place(spotlight); spotlight.toggle() }) }
        function onPreviewRequested(app) { dock.debugPreview(app) }
        function onControlCenterViewRequested(v) {
            // el icono de la barra (mandos) abre su vista; otro clic la cierra, como los iconos de macOS
            if (controlCenter.visible && controlCenter.view === v) { controlCenter.close2(); return }
            if (!controlCenter.visible) { place(controlCenter); controlCenter.open2() }
            controlCenter.open(v)
        }
        function onControlCenterRequested() { later(() => { place(controlCenter); controlCenter.toggle() }) }
        function onAppVolumeRequested(delta) {
            const g = mezclador.adjustActive(delta)
            volumenOsd.show2(g, mezclador.activeName)
        }
        function onSyncBarsRequested() { shell.syncBars() }
        function onSearchRequested(text) { later(() => { place(spotlight); spotlight.search(text) }) }
    }
    property var dockOverLaunchpad: Binding { target: dock; property: "overLaunchpad"; value: launchpad.shown }
    // Pantalla principal (Ajustes → Pantallas): el dock vive en ella y Launchpad/Spotlight se abren en ella
    property var primary: null
    // Spotlight, Launchpad y el Centro de Control los coloca KWin en la pantalla activa
    // (LayerShell wantsToBeOnActiveScreen); antes se fijaba aquí la pantalla y, tras cambiar la principal,
    // la primera apertura salía en la anterior
    function place(w) {}
    property var primaryPoll: Timer {
        interval: 2500; running: true; repeat: true; triggeredOnStart: true
        onTriggered: Sys.runAsync("vitrum-primaria", "kscreen-doctor", ["-j"])
    }
    // Pantallas que desaparecen y vuelven (KVM, monitor apagado o desenchufado): cuando la lista de pantallas se
    // estabiliza, se vuelve a colocar el dock en la principal recreando su superficie
    property bool remapPending: false
    property var screensWatch: Connections {
        target: Qt.application
        function onScreensChanged() { screensSettle.restart() }
    }
    property var screensSettle: Timer {
        interval: 1200
        onTriggered: {
            if (!Qt.application.screens.length) return
            remapPending = true
            Sys.runAsync("vitrum-primaria", "kscreen-doctor", ["-j"])
        }
    }
    // Barras de menús de las pantallas secundarias (vitrum-barras): al iniciar y cada vez que cambian las
    // pantallas o la principal (con margen para que Plasma ya haya colocado sus paneles)
    function syncBars() { barsTimer.restart() }
    property var barsTimer: Timer { interval: 3000; onTriggered: Sys.runAsync("vitrum-barras", Sys.home() + "/.local/bin/vitrum-barras") }
    property var barsStart: Timer { interval: 8000; running: true; onTriggered: Sys.runAsync("vitrum-barras", Sys.home() + "/.local/bin/vitrum-barras") }
    property var primaryWatch: Connections {
        target: Sys
        function onFinished(tag, code, out) {
            if (tag !== "vitrum-primaria" || code !== 0) return
            try {
                const o = JSON.parse(out).outputs.filter(x => x.enabled).sort((a, b) => a.priority - b.priority)[0]
                const s = o ? Qt.application.screens.find(x => x.name === o.name) : null
                if (s && (!primary || primary.name !== s.name || remapPending)) {
                    if (primary) shell.syncBars()
                    primary = s
                    dock.moveTo(s, remapPending)
                    syncDocks(remapPending)
                    remapPending = false
                }
            } catch (e) {}
        }
    }
    // Docks de las pantallas secundarias: ocultos siempre, salen al llevar el puntero al borde de su pantalla
    // (para cambiar de app sin ir hasta la principal). Donde ese borde está pegado a otra pantalla el puntero pasa
    // de largo: ahí solo sale si se deja quieto un momento (Dock.sharedSpans).
    property var dockComp: Component { Dock { secondary: true } }
    property var extraDocks: ({})
    // tramos del borde del dock de s pegados a otra pantalla, en coordenada global a lo largo del borde
    function sharedSpans(s) {
        const pos = dock.position, out = []
        for (const o of Qt.application.screens) {
            if (o === s) continue
            const touch = pos === "bottom" ? o.virtualY === s.virtualY + s.height
                        : pos === "left" ? o.virtualX + o.width === s.virtualX : o.virtualX === s.virtualX + s.width
            if (!touch) continue
            const a = pos === "bottom" ? Math.max(o.virtualX, s.virtualX) : Math.max(o.virtualY, s.virtualY)
            const b = pos === "bottom" ? Math.min(o.virtualX + o.width, s.virtualX + s.width) : Math.min(o.virtualY + o.height, s.virtualY + s.height)
            if (b > a) out.push([a, b])
        }
        return out
    }
    function syncDocks(force) {
        // extraDocks se copia al leerlo (property var): se trabaja sobre una copia y se vuelve a asignar
        const docks = Object.assign({}, extraDocks), want = {}
        if (primary) for (const s of Qt.application.screens) if (s.name !== primary.name) want[s.name] = s
        for (const n of Object.keys(docks)) {
            if (force || !want[n] || docks[n].target.name !== n) { docks[n].visible = false; docks[n].destroy(); delete docks[n] }
        }
        for (const n of Object.keys(want)) {
            if (docks[n]) continue
            const d = dockComp.createObject(shell)
            d.target = want[n]
            d.visible = true
            d.moveTo(want[n], true)
            docks[n] = d
        }
        for (const n of Object.keys(docks)) {
            const sp = sharedSpans(want[n])
            if (JSON.stringify(sp) !== JSON.stringify(docks[n].sharedSpans)) docks[n].sharedSpans = sp
        }
        extraDocks = docks
    }
    // Spectacle (captura de pantalla): Launchpad está en la capa superior y Spotlight/Centro de Control en la de
    // superposición, con el teclado: tapaban el editor de Spectacle y se quedaban con Esc (que cerraba la captura).
    // Al arrancar Spectacle o aparecer una ventana suya se cierran, con un pequeño retraso para que la captura
    // los incluya (como en macOS).
    // ── Avisos de los mandos (Joy-Con 2): conectado, juntos/separados, batería baja, desconectado.
    // Nunca encima de un juego o de Pocket Dock a pantalla completa: ahí avisa Pocket Dock con su propio estilo.
    property string mandosPrev: ""     // (el estado anterior como texto: las listas guardadas en una propiedad var pierden sus métodos)
    property bool fullscreenActive: false
    property var lowWarned: ({})
    property var mandosPoll: Timer {
        interval: 3000; running: true; repeat: true
        onTriggered: Sys.runAsync("mandos-bg", Sys.home() + "/.local/bin/vitrum-mandos")
    }
    function mandosNotify(title, body) {
        if (fullscreenActive) return
        Sys.detached("notify-send", ["-a", "Mandos", "-i", "input-gamepad", title, body])
    }
    function padName(p) { return p.kind === "pair" ? "Joy-Con 2" : "Joy-Con 2 (" + p.kind + ")" }
    function mandosChanged(st) {
        const now = st.controllers || [], prev = mandosPrev ? (JSON.parse(mandosPrev).controllers || []) : null
        mandosPrev = JSON.stringify(st)
        if (prev === null) return                           // primera lectura: sin avisos de lo que ya estaba
        const sides = l => { const r = []; for (const p of l) for (const j of p.joycons) r.push(j.addr + ":" + j.side); return r }
        const was = sides(prev), is = sides(now)
        const added = is.filter(x => was.indexOf(x) < 0), gone = was.filter(x => is.indexOf(x) < 0)
        const kinds = l => l.map(p => p.kind).sort().join(",")
        if (added.length && !gone.length) {
            const p = now.find(p => p.joycons.some(j => added.indexOf(j.addr + ":" + j.side) >= 0))
            if (p) mandosNotify(padName(p) + " conectado" + (p.kind === "pair" ? "s" : ""),
                                "Jugador " + p.player + (p.kind === "pair" ? " · juntos" : " · de lado"))
        } else if (gone.length && !added.length) {
            for (const g of gone) mandosNotify("Joy-Con (" + g.split(":").pop() + ") desconectado", "Presiona un botón o el de sincronizar para volver")
        } else if (kinds(prev) !== kinds(now) && is.length === was.length) {
            mandosNotify(now.length > prev.length ? "Separados en " + now.length + " mandos" : "Joy-Con 2 juntos",
                         now.map(p => (p.kind === "pair" ? "" : "(" + p.kind + ") ") + "Jugador " + p.player).join(" · "))
        }
        const lw = Object.assign({}, lowWarned)
        for (const p of now) for (const j of p.joycons) {
            if (j.battery >= 0 && j.battery <= 15 && !lw[j.addr]) { lw[j.addr] = true; mandosNotify("Batería baja: Joy-Con (" + j.side + ")", "Queda " + j.battery + " %. Cárgalo pronto.") }
            else if (j.battery > 25) delete lw[j.addr]
        }
        lowWarned = lw
    }
    property var mandosWatch: Connections {
        target: Sys
        function onFinished(tag, code, out) {
            if (tag !== "mandos-bg") return
            try { const st = JSON.parse(out); if (st.driver) shell.mandosChanged(st) } catch (e) { console.warn("mandos: error", e) }
        }
    }
    property var fullscreenWatch: Instantiator {
        model: TaskManager.TasksModel { groupMode: TaskManager.TasksModel.GroupDisabled; filterByScreen: false; filterByVirtualDesktop: false; filterByActivity: false }
        delegate: QtObject {
            required property var model
            readonly property bool full: model.IsActive === true && (model.IsFullScreen === true || /pocketdock/i.test(String(model.AppId || "")))
            onFullChanged: if (full) shell.fullscreenActive = true; else Qt.callLater(shell.recheckFullscreen)
            Component.onCompleted: if (full) shell.fullscreenActive = true
        }
    }
    function recheckFullscreen() {
        let f = false
        for (let i = 0; i < fullscreenWatch.count; i++) if (fullscreenWatch.objectAt(i).full) f = true
        fullscreenActive = f
    }

    function closeOverlays() {
        if (launchpad.shown) launchpad.close2()
        if (spotlight.visible) spotlight.close2()
        if (controlCenter.visible) controlCenter.close2()
    }
    property var spectacleTimer: Timer { interval: 700; onTriggered: closeOverlays() }
    property var spectacleWatch: Connections {
        target: Sys
        function onServiceRegistered(name) { if (name === "org.kde.spectacle") spectacleTimer.restart() }
    }
    property var spectacleWindows: Instantiator {
        model: TaskManager.TasksModel { groupMode: TaskManager.TasksModel.GroupDisabled; filterByScreen: false; filterByVirtualDesktop: false; filterByActivity: false }
        delegate: QtObject {
            required property var model
            readonly property bool spectacle: /spectacle/i.test(String(model.AppId || ""))
            readonly property bool active: spectacle && model.IsActive === true
            Component.onCompleted: if (spectacle) spectacleTimer.restart()
            onActiveChanged: if (active) spectacleTimer.restart()
        }
    }
    // El esquema de color puede cambiar en cualquier momento (modo claro/oscuro)
    property var themeWatch: Timer { interval: 1500; running: true; repeat: true; onTriggered: {
        Theme.refresh(); dock.reload()
        for (const n of Object.keys(extraDocks)) extraDocks[n].reload()
        syncDocks(false)        // por si cambió el borde del dock
    } }
    Component.onCompleted: { Theme.refresh(); Sys.watchService("org.kde.spectacle") }
}
