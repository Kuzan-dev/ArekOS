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
    property var compartirAviso: CompartirAviso { onStopRequested: (id) => Sys.runAsync("compartir-parar", Sys.home() + "/.local/bin/vitrum-compartir", ["parar", id]) }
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
                    const force = remapPending
                    remapPending = false      // (antes de nada: si algo falla no se recrea el dock en cada consulta)
                    if (primary) shell.syncBars()
                    primary = s
                    dock.moveTo(s, force)
                    syncDocks(force)
                }
            } catch (e) { console.warn("pantallas: error", e) }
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
    // Al desconectarse una pantalla su objeto muere y las referencias quedan a null (o el propio dock, ya destruido,
    // sigue en la lista): los docks se siguen por el nombre de su pantalla y uno muerto se olvida sin más. Antes un
    // error aquí dejaba la lista a medias para siempre: sin dock en las secundarias y otro de más en la principal.
    function dockAlive(d) { try { return !!d && d.secondary === true } catch (e) { return false } }
    function syncDocks(force) {
        // extraDocks se copia al leerlo (property var): se trabaja sobre una copia y se vuelve a asignar
        const docks = Object.assign({}, extraDocks), want = {}
        if (primary) for (const s of Qt.application.screens) if (s.name !== primary.name) want[s.name] = s
        for (const n of Object.keys(docks)) {
            const d = docks[n], alive = dockAlive(d)
            if (alive && !force && want[n] && d.targetName === n) continue
            delete docks[n]
            if (alive) { d.visible = false; d.destroy() }
        }
        extraDocks = docks
        for (const n of Object.keys(want)) {
            if (docks[n]) continue
            const d = dockComp.createObject(shell)
            d.targetName = n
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
    // ── Pantalla compartida (vitrum-compartir): aviso al empezar y al terminar, y el borde opcional.
    // La píldora de la barra es el plasmoide org.vitrum.compartir; su panel, la vista «compartir» del Centro de Control.
    property var compartiendo: []
    property bool compartirListo: false   // (la primera lectura solo cuenta lo que ya había: sin aviso)
    property var compartirPoll: Timer {
        interval: 2000; running: true; repeat: true
        onTriggered: Sys.runAsync("compartir-bg", Sys.home() + "/.local/bin/vitrum-compartir")
    }
    function queComparte(x) { return x.kind === "screen" ? "Pantalla completa · " + x.what : x.kind === "window" ? "Una ventana · " + x.what : x.what }
    function duracion(ms) { const t = Math.max(0, Math.floor((Date.now() - ms) / 1000)); const h = Math.floor(t / 3600), m = Math.floor(t / 60) % 60, s = t % 60
        return (h ? h + ":" + String(m).padStart(2, "0") : m) + ":" + String(s).padStart(2, "0") }
    function compartirCambio(now) {
        const prev = compartiendo, ids = now.map(x => x.id), old = prev.map(x => x.id)
        compartiendo = now
        if (compartirListo && Sys.readConf("vitrumrc", ["Compartir"], "Avisar", "true") === "true") {
            const nuevo = now.find(x => old.indexOf(x.id) < 0)
            const fin = prev.find(x => ids.indexOf(x.id) < 0)
            if (nuevo) compartirAviso.started(nuevo, queComparte(nuevo))
            else if (fin && now.length === 0) compartirAviso.finished(fin, duracion(fin.since))
        }
        syncBordes()
    }
    property var compartirWatch: Connections {
        target: Sys
        function onFinished(tag, code, out) {
            if (tag !== "compartir-bg" || code !== 0) return
            try {
                const now = JSON.parse(out).shares || []
                if (!shell.compartirListo) { shell.compartiendo = now; shell.compartirListo = true; shell.syncBordes(); return }
                if (JSON.stringify(now.map(x => x.id)) !== JSON.stringify(shell.compartiendo.map(x => x.id))) shell.compartirCambio(now)
                else if (now.length || Object.keys(shell.bordes).length) shell.syncBordes()   // (el borde se activó o se quitó en Ajustes)
            } catch (e) { console.warn("compartir: error", e) }
        }
    }
    // borde: una superficie por pantalla con algo compartido
    property var bordeComp: Component { CompartirBorde {} }
    property var bordes: ({})
    property var ventanas: Instantiator {   // (para el marco de una ventana compartida: su sitio y si se ve)
        model: TaskManager.TasksModel { groupMode: TaskManager.TasksModel.GroupDisabled; filterByScreen: false; filterByVirtualDesktop: false; filterByActivity: false }
        delegate: QtObject {
            required property var model
            readonly property string appId: String(model.AppId || "").replace(/\.desktop$/, "")
            readonly property rect geo: model.Geometry || Qt.rect(0, 0, 0, 0)
            readonly property bool shownNow: model.IsMinimized !== true
            readonly property bool active: model.IsActive === true
            onGeoChanged: if (shell.compartiendo.length) Qt.callLater(shell.syncBordes)
            onShownNowChanged: if (shell.compartiendo.length) Qt.callLater(shell.syncBordes)
        }
    }
    function ventanaDe(appId) {
        let best = null
        for (let i = 0; i < ventanas.count; i++) {
            const w = ventanas.objectAt(i)
            if (!w || w.appId.toLowerCase() !== appId.toLowerCase() || !w.shownNow) continue
            if (!best || w.active) best = w
        }
        return best
    }
    function syncBordes() {
        const on = Sys.readConf("vitrumrc", ["Compartir"], "Borde", "false") === "true"
        const want = {}
        if (on) for (const x of compartiendo) {
            if (x.kind === "screen") { want[x.src] = { whole: true, screen: Qt.application.screens.find(s => s.name === x.src) } }
            else if (x.kind === "window") {
                const w = ventanaDe(x.src)
                if (!w) continue
                const g = w.geo
                const s = Qt.application.screens.find(s => g.x + g.width / 2 >= s.virtualX && g.x + g.width / 2 < s.virtualX + s.width
                                                         && g.y + g.height / 2 >= s.virtualY && g.y + g.height / 2 < s.virtualY + s.height)
                if (s && !want[s.name]) want[s.name] = { whole: false, screen: s, area: Qt.rect(g.x - s.virtualX, g.y - s.virtualY, g.width, g.height) }
            }
        }
        const b = Object.assign({}, bordes)
        for (const n of Object.keys(b)) if (!want[n] || !want[n].screen) { b[n].visible = false; b[n].destroy(); delete b[n] }
        for (const n of Object.keys(want)) {
            const w = want[n]
            if (!w.screen) continue
            if (!b[n]) { b[n] = bordeComp.createObject(shell); b[n].place(w.screen) }
            b[n].whole = w.whole
            if (!w.whole) b[n].area = w.area
            b[n].visible = true
        }
        bordes = b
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
        for (const d of Object.values(extraDocks)) if (dockAlive(d)) d.reload()
        syncDocks(false)        // por si cambió el borde del dock
    } }
    Component.onCompleted: { Theme.refresh(); Sys.watchService("org.kde.spectacle") }
}
