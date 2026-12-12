pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "owl/Owl.js" as OwlJs

// Widgets: your OWL widgets on a board, and the store to get more and to
// publish yours to: the board, or the store. The Omarchy plugin hosts it in a
// bar panel (plugin/Panel.qml), shell.qml in a window of its own.
//
// Drawn in the Omarchy theme: its colors.toml, read directly, so the app
// needs Quickshell and not the Omarchy shell, and changes with the theme.
// What needs a shell -- installing from the store, publishing, sudo pacman --
// is bin/omarchy-widgets, which also works on its own in a terminal.
Item {
  id: app

  property bool opened: false
  signal closed()
  // Escape with nothing left to step back from: the panel closes on it.
  signal dismissed()

  // Set (the bar panel), cells keep this size and the width decides how many
  // columns the board has; unset (the window), its twelve fill the width.
  property real cellPitch: 0
  // The bar panel's card color there.
  property color background: app.ink("background")
  // The shell's own button, when there is a shell around the app (the Omarchy panel); Btn draws its own without.
  property Component button: null
  // The board's IPC target (see BoardView); namespaced in the shell.
  property string ipcTarget: "widgets"
  readonly property Item keyTarget: keys

  // ------------------------------------------------------------ places

  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || app.home + "/.config"
  readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || app.home + "/.local/state"
  readonly property string dir: (Quickshell.env("OWL_WIDGETS") || app.configHome + "/omarchy-widgets").replace(/\/+$/, "")
  readonly property string stateDir: app.stateHome + "/omarchy-widgets"
  // Share codes hold a whole widget: a private folder, in memory if it can be.
  readonly property string shareDir: Quickshell.env("XDG_RUNTIME_DIR")
    ? Quickshell.env("XDG_RUNTIME_DIR") + "/omarchy-widgets" : app.stateDir + "/share"
  readonly property string store: (Quickshell.env("OMARCHY_WIDGETS_STORE") || "https://simonschubert.github.io/omarchy-widgets").replace(/\/+$/, "")
  readonly property string repo: "SimonSchubert/omarchy-widgets"
  readonly property string bin: Quickshell.env("OMARCHY_WIDGETS_BIN") || app.localPath(Qt.resolvedUrl("bin/omarchy-widgets"))

  // The app's version, the plugin manifest's: widgets see it as the launcher's.
  property string version: ""
  FileView {
    path: app.localPath(Qt.resolvedUrl("manifest.json"))
    printErrors: false
    onLoaded: { try { app.version = JSON.parse(text()).version || "" } catch (e) {} }
  }

  function localPath(url) {
    var u = String(url)
    return u.indexOf("file://") === 0 ? decodeURIComponent(u.slice(7)) : u
  }
  function tilde(path) { return app.home && path.indexOf(app.home) === 0 ? "~" + path.slice(app.home.length) : path }

  // ------------------------------------------------------------ text

  // The app's strings (i18n/<lang>.json); drawn through ui.t().
  readonly property Strings strings: Strings {}

  // ------------------------------------------------------------ theme

  // OWL's names for the Omarchy palette, for the widgets and for the app.
  property var palette: OwlJs.themeFromToml("")
  property string themeName: ""

  FileView {
    path: app.stateHome + "/omarchy/current/theme/colors.toml"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: app.palette = OwlJs.themeFromToml(text())
  }
  FileView {
    path: app.stateHome + "/omarchy/current/theme.name"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: app.themeName = text().trim()
  }

  function ink(name) {
    var v = app.palette[name]
    return v === undefined || v === null ? "#888888" : OwlJs.hex8(v)
  }

  readonly property QtObject ui: QtObject {
    readonly property color bg: app.background
    readonly property color fg: app.ink("foreground")
    readonly property color muted: app.ink("muted")
    readonly property color accent: app.ink("accent")
    readonly property color red: app.ink("red")
    readonly property color green: app.ink("green")
    readonly property color yellow: app.ink("yellow")
    readonly property color surface: app.ink("lighter_background")
    readonly property color border: alpha(muted, 0.5)
    readonly property Component button: app.button
    readonly property color onAccent: (0.2126 * accent.r + 0.7152 * accent.g + 0.0722 * accent.b) > 0.55 ? "#111111" : "#ffffff"
    // Omarchy sets the fontconfig monospace alias with `omarchy font set`.
    readonly property string font: "monospace"
    readonly property int radius: 0
    readonly property int space: 12
    readonly property int control: 28
    readonly property QtObject fs: QtObject {
      readonly property int caption: 11
      readonly property int small: 12
      readonly property int body: 13
      readonly property int title: 15
      readonly property int heading: 20
    }
    // The string `key` in the app's language, args in place of its %1, %2.
    function t(key, args) { return app.strings.t(key, args) }
    function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
  }

  // ------------------------------------------------------------ store records

  // What came from the store: { "<author/name>": { file, version, commands, requires } }.
  property var records: ({})
  FileView {
    id: recordsFile
    path: app.stateDir + "/installed.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { try { app.records = JSON.parse(text()) || {} } catch (e) { app.records = {} } }
    onLoadFailed: app.records = {}
  }

  function storeIdFor(file) {
    for (var id in app.records) if (app.records[id].file === file) return id
    return ""
  }

  // ------------------------------------------------------------ commands

  // A line at the bottom of the window: what just happened, or went wrong.
  property string message: ""
  property bool messageIsError: false
  function say(text, error) {
    app.message = text
    app.messageIsError = !!error
    messageTimer.restart()
  }
  Timer { id: messageTimer; interval: 8000; onTriggered: app.message = "" }

  // Runs a command; then(code, stdout, stderr). input, if given, goes to its
  // stdin, never into an argument other local users can read.
  function run(command, then, input) {
    var p = runner.createObject(app, { command: command })
    p.then = then || null
    if (input !== undefined) { p.input = input; p.stdinEnabled = true }
    p.running = true
  }
  Component {
    id: runner
    Process {
      id: proc
      property var then: null
      property var input: null
      onStarted: {
        if (proc.input === null) return
        proc.write(proc.input)
        proc.stdinEnabled = false
      }
      stdout: StdioCollector { id: out }
      stderr: StdioCollector { id: err }
      onExited: (code) => {
        if (proc.then) proc.then(code, out.text, err.text)
        proc.destroy(1000)
      }
    }
  }

  // Runs bin/omarchy-widgets; then(ok, out, error): what it printed, or what
  // it said went wrong.
  function runBin(args, then) {
    app.run([app.bin].concat(args), function(code, out, err) {
      if (then) then(code === 0, out.trim(), app.errorText(err))
    })
  }
  // A command's stderr as a message: without the command's own name in front.
  function errorText(err) { return String(err || "").replace(/^omarchy-widgets: /, "").trim() }

  function openUrl(url) { Quickshell.execDetached(["xdg-open", url]) }

  // ------------------------------------------------------------ store files

  // What the store sends is fetched by curl in a process of its own, never by
  // Qt in this one (XMLHttpRequest, an Image's URL): the shell would hold an
  // answer of any size, for as long as it came. curl stops at a size and at a
  // time, here as for the widgets' own requests (owl/OwlWidget.qml).
  readonly property var curlLimits: ["--proto", "=http,https", "--proto-redir", "=http,https", "--max-redirs", "5"]
  readonly property int maxCatalog: 16 << 20
  readonly property int maxPreview: 4 << 20

  // The store's catalog; then(text, error), one of them "". In the app's
  // language: a copy whose names and descriptions are translated, or the
  // English one when the store has none.
  function fetchCatalog(then) {
    var lang = app.strings.language
    if (lang === "en") return app.fetchIndex("index.json", then)
    app.fetchIndex(lang + "/index.json", function(text, error, missing) {
      if (missing) app.fetchIndex("index.json", then)
      else then(text, error)
    })
  }

  // One of the store's files; then(text, error, whether the store answered
  // with an error, as it does for a file it doesn't have).
  function fetchIndex(file, then) {
    app.run(["curl", "-q", "-fsSLg"].concat(app.curlLimits, ["--max-time", "20", "--max-filesize", String(app.maxCatalog), "--", app.store + "/" + file]),
      function(code, out, err) {
        if (code === 0) return then(out, "", false)
        then("", code === 63 ? app.ui.t("store.reasonTooBig", [app.maxCatalog >> 20])
          : code === 28 ? app.ui.t("store.reasonTimeout")
          : code === 22 ? err.replace(/^.*error: /, "").trim() || app.ui.t("store.reasonError")
          : app.ui.t("store.reasonOffline"), code === 22)
      })
  }

  // A preview's picture as a file in the cache; then(file URL), "" when it
  // can't be had (and is asked for again the next time). A few at a time, each
  // URL once however many cards ask, and a copy from before is asked for again
  // only if the store's is newer (-z) and stays when it can't be reached.
  readonly property string previewDir: (Quickshell.env("XDG_CACHE_HOME") || app.home + "/.cache") + "/omarchy-widgets/previews"
  readonly property int maxPreviewing: 4
  property int previewing: 0
  property var previewQueue: []
  property var previewAsked: ({})
  property var previewFiles: ({})
  readonly property string previewScript: [
    'mkdir -p "$3" || exit 1',
    'tmp=$(mktemp "$3/.part.XXXXXX") || exit 1',
    'trap \'rm -f "$tmp"\' EXIT',
    'newer=()',
    '[ -s "$1" ] && newer=(-z "$1")',
    'curl -q -fsSLg --proto =http,https --proto-redir =http,https --max-redirs 5 --max-time 30 --max-filesize "$4" "${newer[@]}" -o "$tmp" -- "$2" 2>/dev/null &&',
    '  [ -s "$tmp" ] && mv "$tmp" "$1"',
    '[ -s "$1" ]'].join("\n")

  function preview(url, then) {
    if (app.previewFiles[url]) return then(app.previewFiles[url])
    if (app.previewAsked[url]) { app.previewAsked[url].push(then); return }
    app.previewAsked[url] = [then]
    app.previewQueue.push(url)
    app.nextPreview()
  }

  function nextPreview() {
    while (app.previewing < app.maxPreviewing && app.previewQueue.length) {
      app.previewing++
      app.fetchPreview(app.previewQueue.shift())
    }
  }

  function fetchPreview(url) {
    var kind = /\.(png|jpe?g|webp)$/i.exec(url.replace(/[?#].*/, ""))
    var file = app.previewDir + "/" + Qt.md5(url) + "." + (kind ? kind[1].toLowerCase() : "img")
    app.run(["bash", "-c", app.previewScript, "preview", file, url, app.previewDir, String(app.maxPreview)], function(code) {
      app.previewing--
      var got = code === 0 ? "file://" + file : ""
      var asked = app.previewAsked[url] || []
      delete app.previewAsked[url]
      if (got) app.previewFiles[url] = got
      // A card that asked may have scrolled away since.
      asked.forEach(function(then) { try { then(got) } catch (e) {} })
      app.nextPreview()
    })
  }

  // ------------------------------------------------------------ view

  property string tab: "board"

  function open() {
    app.opened = true
    // A new board gets its starter widgets first (`omarchy-widgets starter`,
    // which does nothing after the first time).
    app.runBin(["starter"], function(ok, out, error) {
      if (!ok) app.say(error || app.ui.t("app.starterFailed"), true)
      // The first time, this made the folder the records are in; a file in a
      // folder that isn't there yet can't be watched, so it's read again here.
      recordsFile.reload()
      board.rescan()
    })
    Qt.callLater(function() { keys.forceActiveFocus() })
  }

  function close() {
    if (!app.opened) return
    app.opened = false
    app.closed()
  }

  function setTab(t) {
    app.tab = t
    if (t === "store") storeView.load(false)
    else board.rescan()
    keys.forceActiveFocus()
  }

  function showStorePage(id) {
    app.setTab("store")
    storeView.show(id)
  }

  // Escape steps back one level, from the store's catalog to the board, and
  // from the bare board out of the app.
  function back() {
    if (app.tab === "board") { if (!board.back()) app.dismissed() }
    else if (!storeView.back()) app.setTab("board")
  }

  Rectangle {
    anchors.fill: parent
    color: app.ui.bg
  }

  Item {
    id: keys
    anchors.fill: parent
    focus: true

    Keys.onPressed: function(event) {
      var ctrl = event.modifiers & Qt.ControlModifier
      if (event.key === Qt.Key_Escape) app.back()
      else if (ctrl && event.key === Qt.Key_1) app.setTab("board")
      else if (ctrl && event.key === Qt.Key_2) app.setTab("store")
      else if (app.tab === "board" && board.key(event)) {}
      else if (app.tab === "store" && storeView.key(event)) {}
      else return
      event.accepted = true
    }

    BoardView {
      id: board
      app: app
      cellPitch: app.cellPitch
      anchors { top: parent.top; left: parent.left; right: parent.right; bottom: status.top }
      visible: app.tab === "board"
      active: app.opened && app.tab === "board"
    }

    StoreView {
      id: storeView
      app: app
      anchors { top: parent.top; left: parent.left; right: parent.right; bottom: status.top }
      visible: app.tab === "store"
      onInstalled: board.rescan()
    }

    Rectangle {
      id: status
      anchors.bottom: parent.bottom
      width: parent.width
      height: app.message ? 28 : 0
      visible: height > 0
      color: app.messageIsError ? app.ui.alpha(app.ui.red, 0.16) : app.ui.surface

      Label {
        ui: app.ui
        anchors.fill: parent
        anchors.leftMargin: app.ui.space
        anchors.rightMargin: app.ui.space
        verticalAlignment: Text.AlignVCenter
        text: app.message
        color: app.messageIsError ? app.ui.red : app.ui.fg
        elide: Text.ElideRight
      }
    }
  }
}
