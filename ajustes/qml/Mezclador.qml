import QtQuick
import org.kde.taskmanager as TaskManager

// Volumen por aplicación (como el Mezclador de volumen de Windows). Lo usan el Centro de Control, el atajo
// Super + teclas de volumen (aviso VolumenOsd) y Ajustes › Sonido (salida distinta por app).
// Los flujos de audio llegan de vitrum-mezclador (PipeWire vía pactl) y se actualizan con «pactl subscribe»;
// («pactl subscribe» va con LC_ALL=C: en español escribe «Evento «nuevo» en entrada…» y no se reconocería)
// se agrupan por app y se juntan con su ventana (nombre, icono y si es la activa):
//   · Flatpak: por su id (el pid que da un Flatpak es el de su sandbox, no el real)
//   · resto: por el pid del proceso o de sus padres con el mismo ejecutable (Electron, Firefox…)
// Un juego de Proton sin nombre propio (steam_app_123, juego.exe) usa el título de su ventana.
QtObject {
    id: mx
    readonly property string bin: Sys.home() + "/.local/bin/"
    property var streams: []
    property var sinks: []
    property string defaultSink: ""
    property var groups: []            // [{key, title, icon, active, vol, mute, ids:[…], sink}]
    // claves de los grupos en orden: es lo que usan los Repeater como modelo. Solo cambia cuando entra,
    // sale o se reordena una app; si el modelo fuera «groups» (que cambia con cada cambio de volumen)
    // el Repeater rehace las filas y la barra que se está arrastrando desaparece bajo el ratón.
    property var keys: []
    function group(k) { return groups.find(g => g.key === k) || null }
    readonly property var activeGroup: groups.find(g => g.active) || null
    // nombre de la app activa aunque no esté sonando (el aviso del atajo lo dice)
    property string activeName: ""

    function refresh() { Sys.runAsync("mezclador-lista", bin + "vitrum-mezclador", ["lista"]) }
    property Timer debounce: Timer { interval: 120; onTriggered: mx.refresh() }
    property Timer regroup: Timer { interval: 0; onTriggered: mx.rebuild() }

    property Connections sysWatch: Connections {
        target: Sys
        function onLine(tag, text) {
            if (tag === "mezclador-sub" && /sink-input|on sink #|on server/.test(text)) mx.debounce.restart()
        }
        function onFinished(tag, code, out) {
            if (tag === "mezclador-lista") {
                try {
                    const o = JSON.parse(out)
                    mx.streams = o.streams || []; mx.sinks = o.sinks || []; mx.defaultSink = o["default"] || ""
                } catch (e) { mx.streams = [] }
                mx.rebuild()
            } else if (tag === "mezclador-act") mx.debounce.restart()
        }
    }

    // ventanas abiertas (todas las pantallas y escritorios)
    property var tasks: Instantiator {
        model: TaskManager.TasksModel {
            groupMode: TaskManager.TasksModel.GroupDisabled
            filterByScreen: false; filterByVirtualDesktop: false; filterByActivity: false
        }
        delegate: QtObject {
            required property var model
            readonly property string appId: String(model.AppId || "").replace(/\.desktop$/, "")
            readonly property int pid: Number(model.AppPid || 0)
            readonly property string appName: String(model.AppName || "")
            readonly property string title: String(model.display || "")
            readonly property var icon: model.decoration
            readonly property bool active: model.IsActive === true
            onActiveChanged: mx.regroup.restart()
            onAppIdChanged: mx.regroup.restart()
        }
        onObjectAdded: mx.regroup.restart()
        onObjectRemoved: mx.regroup.restart()
    }

    function niceName(t) {
        const n = t.appName
        if (!n || /^steam_app_\d+$/i.test(n) || /\.exe$/i.test(n) || /^wine/i.test(n)) return t.title || n || t.appId
        return n
    }
    function pretty(s) {
        // «vesktop» → «Vesktop»; «Waywallen Renderer» se queda igual
        return s ? s.charAt(0).toUpperCase() + s.slice(1) : "App"
    }
    function taskFor(st) {
        const list = []
        for (let i = 0; i < tasks.count; i++) { const t = tasks.objectAt(i); if (t) list.push(t) }
        if (st.appId) {
            const a = st.appId.toLowerCase()
            return list.find(t => t.appId.toLowerCase() === a) || null
        }
        for (const p of st.pids) {
            const t = list.find(t => t.pid === p)
            if (t) return t
        }
        return null
    }
    function rebuild() {
        const by = {}, order = []
        let activeT = null
        for (let i = 0; i < tasks.count; i++) { const t = tasks.objectAt(i); if (t && t.active) activeT = t }
        activeName = activeT ? niceName(activeT) : ""
        for (const st of streams) {
            const t = taskFor(st)
            const key = t ? "t:" + (t.appId || t.pid) : "s:" + (st.appId || st.binary || st.name)
            let g = by[key]
            if (!g) {
                g = by[key] = { key: key, title: t ? niceName(t) : pretty(st.name), icon: t ? t.icon : st.icon,
                                active: false, vol: 0, mute: true, ids: [], sink: st.sink, playing: false, pinned: false }
                order.push(g)
            }
            if (t && activeT && (t === activeT || (t.appId && t.appId === activeT.appId))) g.active = true
            g.ids.push(st.id)
            g.vol = Math.max(g.vol, st.vol)
            g.mute = g.mute && st.mute
            if (!st.corked) g.playing = true
            if (st.pinned) g.pinned = true
        }
        order.sort((a, b) => (b.active - a.active) || (b.playing - a.playing) || a.title.localeCompare(b.title))
        groups = order
        const nk = order.map(g => g.key)
        if (nk.join("\n") !== keys.join("\n")) keys = nk
    }

    // al arrastrar llegan muchos valores seguidos: se aplica el último cada 60 ms como mucho
    property var pendingVol: ({})
    property Timer volTimer: Timer {
        interval: 60
        onTriggered: {
            const p = mx.pendingVol; mx.pendingVol = {}
            for (const ids in p) Sys.runAsync("mezclador-act", mx.bin + "vitrum-mezclador", ["vol", ids, String(p[ids])])
        }
    }
    function setVol(g, v) {
        v = Math.max(0, Math.min(100, Math.round(v)))
        pendingVol[g.ids.join(",")] = v
        if (!volTimer.running) volTimer.start()
        patch(g.key, { vol: v, mute: false })
    }
    function toggleMute(g) {
        Sys.runAsync("mezclador-act", bin + "vitrum-mezclador", ["mute", g.ids.join(","), g.mute ? "0" : "1"])
        patch(g.key, { mute: !g.mute })
    }
    function moveTo(g, sinkName) {
        Sys.runAsync("mezclador-act", bin + "vitrum-mezclador", ["mover", g.ids.join(","), sinkName])
    }
    function followDefault(g) {
        Sys.runAsync("mezclador-act", bin + "vitrum-mezclador", ["seguir", g.ids.join(",")])
    }
    function sinkTitle(index) { const s = sinks.find(x => x.index === index); return s ? s.title : "" }
    function patch(key, changes) {
        groups = groups.map(g => g.key === key ? Object.assign({}, g, changes) : g)
    }
    // Super + teclas de volumen: delta en %, 0 = silenciar/activar. Devuelve el grupo ya cambiado (o null).
    function adjustActive(delta) {
        const g = activeGroup
        if (!g) return null
        if (delta === 0) toggleMute(g)
        else setVol(g, (g.mute ? 0 : g.vol) + delta)
        return groups.find(x => x.key === g.key)
    }

    property Timer starter: Timer {
        interval: 50; running: true
        onTriggered: { mx.refresh(); Sys.watchLines("mezclador-sub", "env", ["LC_ALL=C", "pactl", "subscribe"]) }
    }
}
