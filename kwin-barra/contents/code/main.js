// Barra de menús en varias pantallas (vitrum-barras): como en macOS, la barra de la pantalla donde está la
// ventana activa se ve normal y las demás atenuadas. Sin ventana activa (escritorio) manda la pantalla activa
// de KWin. Se desactiva con kwinrc [Script-vitrumbarra] Atenuar=false (Ajustes › Barra de menús).
var DIM = 0.55;

function enabled() { return String(readConfig("Atenuar", "true")) !== "false"; }

// barra de menús = panel de plasmashell pegado al borde superior de su pantalla y casi tan ancho como ella
function isBar(w) {
    if (!w || !w.dock || w.resourceClass != "plasmashell" || !w.output) return false;
    var g = w.frameGeometry, o = w.output.geometry;
    return Math.abs(g.y - o.y) < 2 && g.height <= 48 && g.width >= o.width * 0.5;
}

function activeOutput() {
    var a = workspace.activeWindow;
    if (a && a.output && !a.desktopWindow && !a.dock && !a.specialWindow) return a.output;
    return workspace.activeScreen;
}

function update() {
    var on = enabled(), out = activeOutput();
    var bars = workspace.windowList().filter(isBar);
    bars.forEach(function (w) {
        var op = (!on || bars.length < 2 || w.output == out) ? 1.0 : DIM;
        if (w.opacity != op) w.opacity = op;
    });
}

function watch(w) {
    if (!w) return;
    w.outputChanged.connect(update);
    w.frameGeometryChanged.connect(update);
}

workspace.windowList().forEach(watch);
workspace.windowAdded.connect(function (w) { watch(w); update(); });
workspace.windowRemoved.connect(update);
workspace.windowActivated.connect(update);
workspace.screensChanged.connect(update);
options.configChanged.connect(update);
update();
