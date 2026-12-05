import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Install, list, and remove AppImages. The shell summons this panel; the bar
// widget is a separate entry point and only opens it.
Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool opened: false
  property bool dragging: false
  property bool focusPrimed: false
  property bool busy: false
  property bool fuseOk: true
  property bool pythonOk: true
  property bool squashfsOk: true
  property string mode: "list" // list | confirm | remove | unlist
  property bool removeLauncherOnly: false
  property int pickSerial: 0
  property string status: ""
  property var apps: []
  property int cursor: 0

  property string pendingPath: ""
  property string pendingName: ""
  property string pendingDest: ""
  property string hash: ""
  property bool hashPending: false
  property bool canReplace: false
  property bool inspectPending: false
  property bool confirmEnabled: true
  property string confirmTitle: "Install this AppImage?"
  property string confirmDetail: ""
  property string confirmNote: "Install moves the file into Applications."
  property string confirmButton: "Install"
  property var pendingRemove: null

  readonly property string pluginId: (manifest && manifest.id) || "07dcolem.appimages"
  readonly property string home: Quickshell.env("HOME")
  readonly property string binDir: scriptDir()
  readonly property string listBin: binDir + "/omarchy-appimage-list"
  readonly property string installBin: binDir + "/omarchy-appimage-install"
  readonly property string removeBin: binDir + "/omarchy-appimage-remove"
  readonly property string launchBin: binDir + "/omarchy-launch-appimage"
  readonly property string openBin: binDir + "/omarchy-appimage-open"
  readonly property string pickBin: binDir + "/omarchy-appimage-pick"

  // Off until a saved boolean true is read. The host does not write this key
  // on upgrade, and a missing key must not turn the association on.
  property bool associationOn: false
  property bool associationBusy: false
  property int associationSerial: 0
  property string associationErr: ""
  property string associationOut: ""
  // Off until a saved boolean true is read, same as the association switch.
  property bool dropDuplicatesOn: false

  readonly property var barState: shell && shell.bar ? shell.bar : null
  readonly property string barPosition: barState && barState.position ? String(barState.position) : "top"
  readonly property real barThickness: barState && barState.barSize ? Number(barState.barSize) : Style.space(36)
  readonly property real gap: Style.gapsOut
  readonly property real cardW: 520
  // The card stops at 520, or sooner when the screen is shorter. The app
  // list scrolls in the leftover space so the switches stay on the card.
  readonly property real maxCardH: {
    var cap = 520
    var screenH = window.screen ? Number(window.screen.height) : 0
    if (screenH > 0) {
      var fit = screenH - root.barThickness - (root.gap * 2)
      if (fit > 0) cap = Math.min(cap, fit)
    }
    return Math.max(160, cap)
  }
  readonly property real innerMax: Math.max(0,
    root.maxCardH - card.contentTopInset - card.contentBottomInset)
  readonly property real cardH: Math.min(root.maxCardH, Math.max(240,
    body.implicitHeight + card.contentTopInset + card.contentBottomInset))
  readonly property color textColor: Commons.Color.popups.text
  readonly property color cardBg: Commons.Color.popups.background
  readonly property color muted: Commons.Color.muted
  readonly property string fontFamily: Style.font.family

  function scriptDir() {
    var url = Qt.resolvedUrl("bin/omarchy-appimage-list").toString()
    if (url.indexOf("file://") === 0) url = url.substring(7)
    try { url = decodeURIComponent(url) } catch (e) {}
    var slash = url.lastIndexOf("/")
    return slash >= 0 ? url.substring(0, slash) : url
  }

  // A drop maps this layer after the drop handler returns. Stay without a
  // keyboard grab until that map has settled, then use on-demand. The old
  // path flipped to exclusive inside the drop and left the panel stuck on top.
  function takeFocus() {
    Qt.callLater(function () {
      if (!root.opened) return
      dragSettle.restart()
    })
  }

  function releaseDragGrab() {
    dragSettle.stop()
    root.dragging = false
    if (!root.opened) return
    prime.stop()
    root.focusPrimed = true
    if (!pickProc.running) keys.forceActiveFocus()
  }

  function open(payloadJson) {
    var payload = {}
    try { payload = JSON.parse(payloadJson || "{}") || {} } catch (e) {}
    var fromDrop = !!(payload.path || payload.entries)
    root.opened = true
    // Keep the keyboard grab off while the drop's layer maps. Drop enter
    // and exit must not write this. That flip is what stuck the window.
    root.dragging = fromDrop
    if (!fromDrop) {
      root.focusPrimed = false
      prime.restart()
    }
    refresh()
    root.pullAssociation()
    if (root.dropDuplicatesOn) root.dedupeLaunchers()
    if (payload.path) considerPath(String(payload.path))
    else if (payload.entries) considerEntries(payload.entries)
    else {
      Qt.callLater(function () {
        if (root.opened) keys.forceActiveFocus()
      })
    }
  }

  function close() {
    root.opened = false
    root.dragging = false
    dragSettle.stop()
    root.busy = false
    root.mode = "list"
    root.clearConfirm()
    prime.stop()
    listProc.running = false
    installProc.running = false
    removeProc.running = false
    hashProc.running = false
    inspectProc.running = false
    root.associationSerial = root.associationSerial + 1
    root.associationBusy = false
    associationProc.running = false
    dedupeProc.running = false
    // A late chooser result must not install into a panel that has gone away.
    root.pickSerial = root.pickSerial + 1
    pickProc.running = false
  }

  function configText() {
    try { return String(shellConfigFile.text() || "") } catch (e) { return "" }
  }

  // shell.json is the live entry. updateEntryInline replaces the whole entry,
  // so the copy has to include every existing key. barConfig is a snapshot
  // and is only the fallback before the file has loaded.
  function currentEntry() {
    var text = root.configText().trim()
    if (text) {
      try { return Model.layoutEntry(JSON.parse(text), root.pluginId) } catch (e) { return null }
    }
    var bar = root.shell && root.shell.barConfig ? root.shell.barConfig : null
    return bar ? Model.layoutEntry(bar, root.pluginId) : null
  }

  function copyEntry() {
    var entry = root.currentEntry()
    var next = { id: root.pluginId }
    if (entry && typeof entry === "object" && !Array.isArray(entry)) {
      for (var key in entry) {
        if (key !== "id" && Object.prototype.hasOwnProperty.call(entry, key))
          next[key] = entry[key]
      }
    }
    return next
  }

  function pullAssociation() {
    if (root.associationBusy) return
    var entry = root.currentEntry()
    root.associationOn = Model.openWithPanelEnabled(entry)
    root.dropDuplicatesOn = Model.dropDuplicateLaunchersEnabled(entry)
  }

  function settingsLoaded() {
    var before = root.dropDuplicatesOn
    root.pullAssociation()
    if (root.opened && root.dropDuplicatesOn && !before) root.dedupeLaunchers()
  }

  function setDropDuplicates(enabled) {
    if (dedupeProc.running) return
    var next = root.copyEntry()
    if (enabled) next.dropDuplicateLaunchers = true
    else delete next.dropDuplicateLaunchers
    var seen = root.currentEntry() !== null
    var wrote = false
    if (root.shell && typeof root.shell.updateEntryInline === "function")
      wrote = root.shell.updateEntryInline(root.pluginId, next) === true
    if (!(wrote || seen)) {
      root.status = "Could not save the switch."
      return
    }
    root.dropDuplicatesOn = enabled === true
    if (enabled) root.dedupeLaunchers()
    else root.showLaunchers()
  }

  function runShortcutPass(flag) {
    if (!root.opened || dedupeProc.running) return
    dedupeProc.out = ""
    dedupeProc.err = ""
    dedupeProc.command = ["/usr/bin/env", "OMARCHY_REMOVE_NOTIFY=false", removeBin, flag]
    dedupeProc.running = true
  }

  function dedupeLaunchers() {
    if (!root.dropDuplicatesOn) return
    runShortcutPass("--drop-duplicates")
  }

  function showLaunchers() {
    runShortcutPass("--show-shortcuts")
  }

  function finishDedupe(code, stdout, stderr) {
    if (!root.opened) return
    if (code !== 0) {
      var err = String(stderr || "").replace(/\n/g, " ").trim()
      root.status = Model.clip(err || "Could not check shortcuts.", 400)
      return
    }
    var text = String(stdout || "").trim()
    if (!text) return
    root.status = Model.clip(text.split("\n")[0], 400)
    refresh()
  }

  function setAssociation(enabled) {
    if (root.associationBusy || associationProc.running) return
    root.associationBusy = true
    root.associationErr = ""
    root.associationOut = ""
    associationProc.serial = root.associationSerial
    associationProc.wanted = enabled
    associationProc.rollingBack = false
    associationProc.command = [root.openBin, enabled ? "--on" : "--off"]
    associationProc.running = true
  }

  function finishAssociation(code) {
    if (associationProc.rollingBack) {
      root.associationBusy = false
      root.status = "Could not save the switch."
      return
    }
    if (code !== 0) {
      root.associationBusy = false
      var err = Model.clip(String(root.associationErr || "").replace(/\n/g, " "), 180)
      root.status = err || "Could not change the file association."
      return
    }
    var next = root.copyEntry()
    if (associationProc.wanted) next.openWithPanel = true
    else delete next.openWithPanel
    var seen = root.currentEntry() !== null
    var wrote = false
    if (root.shell && typeof root.shell.updateEntryInline === "function")
      wrote = root.shell.updateEntryInline(root.pluginId, next) === true
    if (wrote || seen) {
      root.associationOn = associationProc.wanted
      root.associationBusy = false
      return
    }
    associationProc.rollingBack = true
    associationProc.serial = root.associationSerial
    associationProc.command = [root.openBin, associationProc.wanted ? "--off" : "--on"]
    associationProc.running = true
  }

  function dismiss() {
    if (root.mode !== "list") {
      cancelDialog()
      return
    }
    if (shell && typeof shell.hide === "function") shell.hide(pluginId)
    else close()
  }

  function refresh() {
    if (listProc.running) listProc.running = false
    listProc.command = [listBin]
    listProc.running = true
  }

  function applyList(code, text) {
    var parsed = Model.parseList(text)
    if (code !== 0 || !parsed.ok) {
      root.status = parsed.error || "Could not read installed AppImages"
      return
    }
    root.fuseOk = parsed.fuse
    root.pythonOk = parsed.python
    root.squashfsOk = parsed.unsquashfs
    root.apps = parsed.apps
    if (root.cursor >= root.apps.length) root.cursor = Math.max(0, root.apps.length - 1)
  }

  function considerEntries(entries) {
    var paths = []
    var list = entries || []
    for (var i = 0; i < list.length; i++) {
      var path = Model.fileUrlToPath(list[i])
      if (Model.isAppImagePath(path)) paths.push(path)
    }
    if (paths.length === 0) {
      root.status = "Drop a single .AppImage file."
      root.mode = "list"
      root.takeFocus()
      return
    }
    if (paths.length > 1) root.status = "Installing the first AppImage. Drop one file at a time."
    considerPath(paths[0])
  }

  function considerPath(path) {
    if (!Model.isAppImagePath(path)) {
      root.status = "Only .AppImage files can be installed."
      root.mode = "list"
      return
    }
    root.pendingPath = path
    root.pendingName = Model.baseName(path)
    root.pendingDest = Model.destination(home, path)
    root.hash = ""
    root.hashPending = true
    root.canReplace = false
    root.confirmEnabled = false
    root.confirmTitle = "Install this AppImage?"
    root.confirmDetail = "Reading the AppImage…"
    root.confirmNote = "Install moves the file into Applications."
    root.confirmButton = "Install"
    root.inspectPending = true
    root.mode = "confirm"
    if (hashProc.running) hashProc.running = false
    hashProc.command = ["/usr/bin/sha256sum", "--", path]
    hashProc.running = true
    root.startInspect()
    root.takeFocus()
  }

  function clearConfirm() {
    root.inspectPending = false
    root.canReplace = false
    root.confirmEnabled = true
    root.confirmTitle = "Install this AppImage?"
    root.confirmDetail = ""
    root.confirmNote = "Install moves the file into Applications."
    root.confirmButton = "Install"
  }

  function startInspect() {
    if (root.mode !== "confirm" || !root.pendingPath) {
      root.inspectPending = false
      return
    }
    // A drop that arrives while a read is in progress stops that read. Its
    // exit starts the read for the path now pending.
    if (inspectProc.running) {
      inspectProc.running = false
      return
    }
    inspectProc.startedPath = root.pendingPath
    inspectProc.command = [installBin, "--inspect", root.pendingPath]
    inspectProc.running = true
  }

  function finishInspect(code, stdout, stderr) {
    root.inspectPending = false
    if (root.mode !== "confirm") return
    var parsed = Model.parseInspect(stdout)
    if (code !== 0 || !parsed.ok || parsed.source !== root.pendingPath) {
      root.confirmEnabled = true
      root.confirmDetail = ""
      if (code !== 0) {
        var err = String(stderr || "").trim()
        root.status = Model.clip(err || "Could not read this AppImage.", 400)
      }
      return
    }
    var plan = Model.planFromInspect(parsed)
    root.canReplace = plan.replace === true
    root.confirmEnabled = plan.enabled === true
    root.confirmTitle = plan.title
    root.confirmDetail = plan.detail
    root.confirmNote = plan.note
    root.confirmButton = plan.button
  }

  // The chooser is a separate process. A Qt file dialog inside this shell
  // aborts Quickshell: the GTK platform theme calls gvfs on the shell's main loop.
  function pickFile() {
    if (root.busy || pickProc.running) {
      root.status = "A file chooser is already open."
      return
    }
    root.pickSerial = root.pickSerial + 1
    pickProc.serial = root.pickSerial
    root.status = "Choose an AppImage in the file chooser."
    pickProc.command = [root.pickBin, root.home + "/Downloads"]
    pickProc.running = true
  }

  function finishPick(serial, code, stdout, stderr) {
    if (serial !== root.pickSerial || !root.opened) return
    var text = String(stdout || "")
    var cut = text.indexOf("\n")
    var path = cut >= 0 ? text.slice(0, cut) : text
    if (path.length && path.charAt(path.length - 1) === "\r") path = path.slice(0, path.length - 1)
    if (code === 0 && path) {
      root.status = ""
      considerPath(path)
      return
    }
    if (code === 1) {
      root.status = ""
      return
    }
    var err = String(stderr || "").replace(/\n/g, " ").trim()
    root.status = Model.clip(err || "Could not open the file chooser.", 400)
  }

  function install(replace) {
    if (root.busy || !root.pendingPath) return
    root.busy = true
    root.canReplace = false
    root.status = replace ? "Updating…" : "Installing…"
    if (installProc.running) installProc.running = false
    var command = [installBin, root.pendingPath]
    if (replace) command.push("--replace")
    installProc.command = command
    installProc.running = true
  }

  function finishInstall(code, stdout, stderr) {
    root.releaseDragGrab()
    root.busy = false
    var err = String(stderr || "").trim()
    var out = String(stdout || "").trim()
    if (code !== 0) {
      // "already exists and is used by" is a different app's payload. --replace
      // cannot fix that, so only a launcher-name collision becomes an update.
      var launcherExists = err.indexOf("A launcher named") !== -1
      root.canReplace = launcherExists
      root.confirmEnabled = true
      if (launcherExists) {
        root.confirmTitle = "Update this AppImage?"
        root.confirmButton = "Update"
        root.confirmNote = "Update replaces the installed launcher."
        root.confirmDetail = ""
      }
      root.status = Model.clip(err || "Install failed.", 400)
      return
    }
    root.mode = "list"
    root.clearConfirm()
    root.status = Model.clip(out.split("\n")[0] || "Installed.", 400)
    refresh()
  }

  function askRemove(app) {
    root.pendingRemove = app
    root.mode = "remove"
    root.clearConfirm()
    Qt.callLater(function () { if (root.opened) keys.forceActiveFocus() })
  }

  function askUnlist(app) {
    root.pendingRemove = app
    root.mode = "unlist"
    root.clearConfirm()
    Qt.callLater(function () { if (root.opened) keys.forceActiveFocus() })
  }

  function removeApp(keepFile) {
    var app = root.pendingRemove
    if (root.busy || !app) return
    root.busy = true
    root.removeLauncherOnly = keepFile === true
    root.status = keepFile ? "Removing launcher…" : "Removing…"
    if (removeProc.running) removeProc.running = false
    var command = ["/usr/bin/env", "OMARCHY_REMOVE_NOTIFY=false", removeBin]
    if (keepFile) command.push("--keep-file")
    command.push(String(app.name || ""))
    removeProc.command = command
    removeProc.running = true
  }

  function finishRemove(code, stdout, stderr) {
    root.busy = false
    var err = String(stderr || "").trim()
    if (code !== 0) {
      root.status = err || String(stdout || "").trim() || "Remove failed."
      return
    }
    root.mode = "list"
    root.pendingRemove = null
    root.status = root.removeLauncherOnly
      ? "Removed the desktop entry. The AppImage file is still in Applications."
      : "Removed."
    root.removeLauncherOnly = false
    refresh()
  }

  function launchApp(app) {
    if (!app || !app.payload) return
    Quickshell.execDetached([launchBin, String(app.payload)])
    root.status = "Opening " + String(app.name || "app") + "."
  }

  function launchCursor() {
    if (root.mode !== "list" || root.apps.length === 0) return
    if (root.cursor < 0 || root.cursor >= root.apps.length) return
    launchApp(root.apps[root.cursor])
  }

  function acceptDialog() {
    if (root.mode === "confirm") {
      if (root.busy || root.inspectPending || !root.confirmEnabled) return
      install(root.canReplace)
      return
    }
    if (root.mode === "remove") removeApp(false)
    else if (root.mode === "unlist") removeApp(true)
  }

  function cancelDialog() {
    root.mode = "list"
    root.clearConfirm()
    root.pendingRemove = null
    inspectProc.running = false
  }

  function chromeHeights() {
    var items = [headerRow, fuseNote, pythonNote, squashfsNote, emptyNote, confirmCol, removeCol, unlistCol, statusText, associationRow, duplicateRow]
    var heights = []
    for (var i = 0; i < items.length; i++) {
      var item = items[i]
      if (!item || !item.visible) continue
      var h = Math.max(Number(item.height) || 0, Number(item.implicitHeight) || 0)
      if (h > 0) heights.push(h)
    }
    return heights
  }

  function moveCursor(delta) {
    if (root.mode !== "list" || root.apps.length === 0) return
    var next = root.cursor + delta
    if (next < 0) next = 0
    if (next >= root.apps.length) next = root.apps.length - 1
    root.cursor = next
    Qt.callLater(appList.reveal)
  }

  Process {
    id: pickProc
    property int serial: 0
    stdout: StdioCollector { id: pickOut; waitForEnd: true }
    stderr: StdioCollector { id: pickErr; waitForEnd: true }
    onExited: function (code) {
      var serial = pickProc.serial
      var out = String(pickOut.text || "")
      var err = String(pickErr.text || "")
      if (out.length > 4097) out = ""
      if (err.length > 400) err = err.slice(0, 400)
      Qt.callLater(function () { root.finishPick(serial, code, out, err) })
    }
  }

  Process {
    id: listProc
    stdout: StdioCollector { id: listOut; waitForEnd: true }
    onExited: function (code) {
      Qt.callLater(function () { root.applyList(code, listOut.text) })
    }
  }

  Process {
    id: installProc
    stdout: StdioCollector { id: installOut; waitForEnd: true }
    stderr: StdioCollector { id: installErr; waitForEnd: true }
    onExited: function (code) {
      Qt.callLater(function () { root.finishInstall(code, installOut.text, installErr.text) })
    }
  }

  Process {
    id: removeProc
    stdout: StdioCollector { id: removeOut; waitForEnd: true }
    stderr: StdioCollector { id: removeErr; waitForEnd: true }
    onExited: function (code) {
      Qt.callLater(function () { root.finishRemove(code, removeOut.text, removeErr.text) })
    }
  }

  Process {
    id: inspectProc
    property string startedPath: ""
    stdout: StdioCollector { id: inspectOut; waitForEnd: true }
    stderr: StdioCollector { id: inspectErr; waitForEnd: true }
    onExited: function (code) {
      var started = inspectProc.startedPath
      var out = String(inspectOut.text || "")
      var err = String(inspectErr.text || "")
      Qt.callLater(function () {
        if (started !== root.pendingPath || root.mode !== "confirm") {
          if (root.mode === "confirm" && started !== root.pendingPath) root.startInspect()
          else root.inspectPending = false
          return
        }
        root.finishInspect(code, out, err)
      })
    }
  }

  Process {
    id: hashProc
    stdout: StdioCollector { id: hashOut; waitForEnd: true }
    onExited: function (code) {
      Qt.callLater(function () {
        root.hashPending = false
        if (code === 0) {
          var hashed = String(hashOut.text || "").trim()
          var cut = hashed.indexOf(" ")
          root.hash = cut >= 0 ? hashed.slice(0, cut) : hashed
        }
      })
    }
  }

  Process {
    id: associationProc
    property int serial: 0
    property bool wanted: false
    property bool rollingBack: false
    stdout: SplitParser {
      onRead: function (line) {
        if (root.associationOut.length >= 2000) return
        root.associationOut = root.associationOut + line + "\n"
      }
    }
    stderr: SplitParser {
      onRead: function (line) {
        if (root.associationErr.length >= 2000) return
        root.associationErr = root.associationErr + line + "\n"
      }
    }
    onExited: function (code) {
      var serial = associationProc.serial
      Qt.callLater(function () {
        if (serial !== root.associationSerial) return
        root.finishAssociation(code)
      })
    }
  }

  Process {
    id: dedupeProc
    property string out: ""
    property string err: ""
    stdout: SplitParser {
      onRead: function (line) {
        if (dedupeProc.out.length >= 400) return
        var next = dedupeProc.out ? dedupeProc.out + " " + line : String(line)
        dedupeProc.out = next.length > 400 ? next.slice(0, 400) : next
      }
    }
    stderr: SplitParser {
      onRead: function (line) {
        if (dedupeProc.err.length >= 400) return
        var next = dedupeProc.err ? dedupeProc.err + " " + line : String(line)
        dedupeProc.err = next.length > 400 ? next.slice(0, 400) : next
      }
    }
    onExited: function (code) {
      var out = dedupeProc.out
      var err = dedupeProc.err
      Qt.callLater(function () { root.finishDedupe(code, out, err) })
    }
  }

  FileView {
    id: shellConfigFile
    path: {
      var base = Quickshell.env("XDG_CONFIG_HOME")
      if (!base) base = (Quickshell.env("HOME") || "") + "/.config"
      return base + "/omarchy/shell.json"
    }
    watchChanges: true
    printErrors: false
    onLoaded: root.settingsLoaded()
    onLoadFailed: root.settingsLoaded()
    onFileChanged: reload()
  }

  Component.onDestruction: {
    root.pickSerial = root.pickSerial + 1
    pickProc.running = false
    dedupeProc.running = false
  }

  Connections {
    target: root.shell
    function onBarConfigChanged() { root.settingsLoaded() }
  }

  Timer {
    id: prime
    interval: 75
    onTriggered: root.focusPrimed = true
  }

  Timer {
    id: dragSettle
    interval: 50
    onTriggered: root.releaseDragGrab()
  }

  component TextButton: Rectangle {
    id: button
    property string label: ""
    property bool primary: false
    signal clicked()
    implicitWidth: labelText.implicitWidth + Style.space(20)
    implicitHeight: Style.space(28)
    radius: Style.cornerRadius
    color: button.primary ? Commons.Color.accent : Style.hoverFill
    opacity: button.enabled ? 1 : 0.45

    Text {
      id: labelText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: button.label
      color: button.primary ? Commons.Color.background : Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }

    MouseArea {
      anchors.fill: parent
      enabled: button.enabled
      onClicked: button.clicked()
    }
  }

  PanelWindow {
    id: window
    visible: root.opened
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "07dcolem-appimages"
    WlrLayershell.layer: WlrLayer.Top
    // Drop the keyboard grab while the portal dialog is up so it can take focus.
    // dragging stays true only while a drop is mapping this layer. Enter and
    // exit must not change it. Exclusive left on after Install stuck the panel
    // above other windows.
    WlrLayershell.keyboardFocus: {
      var mode = Model.keyboardFocusMode(root.opened, root.dragging, pickProc.running, root.focusPrimed)
      if (mode === "none") return WlrKeyboardFocus.None
      if (mode === "ondemand") return WlrKeyboardFocus.OnDemand
      return WlrKeyboardFocus.Exclusive
    }

    implicitWidth: root.cardW
    implicitHeight: root.cardH

    anchors {
      top: true
      left: true
    }

    margins {
      top: {
        if (root.barPosition === "bottom")
          return Math.max(root.gap, (window.screen ? window.screen.height : root.cardH) - root.barThickness - root.cardH - root.gap)
        if (root.barPosition === "left" || root.barPosition === "right") return root.gap
        return root.barThickness + root.gap
      }
      left: {
        var screenW = window.screen ? window.screen.width : root.cardW
        if (root.barPosition === "left") return root.barThickness + root.gap
        if (root.barPosition === "right")
          return Math.max(root.gap, screenW - root.barThickness - root.cardW - root.gap)
        return Math.max(root.gap, screenW - root.cardW - root.gap)
      }
    }

    BorderSurface {
      id: card
      anchors.fill: parent
      color: Commons.Color.popups.background
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))
      padding: Style.space(14)
      radius: Style.cornerRadius

      FocusScope {
        id: keys
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset
        focus: true
        // Before the list sees the key. A Flickable with focus scrolls on
        // Up and Down and never moves this cursor.
        Keys.priority: Keys.BeforeItem

        Keys.onEscapePressed: function (event) { root.dismiss(); event.accepted = true }
        Keys.onUpPressed: function (event) { root.moveCursor(-1); event.accepted = true }
        Keys.onDownPressed: function (event) { root.moveCursor(1); event.accepted = true }
        Keys.onReturnPressed: function (event) {
          if (root.mode === "list") root.launchCursor()
          else root.acceptDialog()
          event.accepted = true
        }
        Keys.onEnterPressed: function (event) {
          if (root.mode === "list") root.launchCursor()
          else root.acceptDialog()
          event.accepted = true
        }

        Column {
          id: body
          width: parent.width
          spacing: Style.space(10)

          Item {
            id: headerRow
            width: parent.width
            height: Style.space(28)

            Image {
              id: headerIcon
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(18)
              height: Style.space(18)
              source: Qt.resolvedUrl("assets/icon.svg")
              sourceSize.width: width
              sourceSize.height: height
              fillMode: Image.PreserveAspectFit
            }

            Text {
              anchors.left: headerIcon.right
              anchors.leftMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: "AppImages"
              color: root.textColor
              font.family: root.fontFamily
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }

            Row {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(8)

              TextButton {
                label: "Add"
                enabled: !root.busy
                onClicked: root.pickFile()
              }

              TextButton {
                label: "Close"
                onClicked: {
                  root.mode = "list"
                  if (root.shell && typeof root.shell.hide === "function") root.shell.hide(root.pluginId)
                  else root.close()
                }
              }
            }
          }

          Text {
            id: fuseNote
            visible: !root.fuseOk
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: "libfuse.so.2 is missing. Install can still proceed. An AppImage may not start until you install it (omarchy pkg add fuse2)."
            color: Commons.Color.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Text {
            id: pythonNote
            visible: !root.pythonOk
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: "python is missing. Confirm shows the filename until you install it (omarchy pkg add python)."
            color: Commons.Color.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Text {
            id: squashfsNote
            visible: !root.squashfsOk
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: "squashfs-tools is missing. Confirm shows the filename until you install it (omarchy pkg add squashfs-tools)."
            color: Commons.Color.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Text {
            id: emptyNote
            visible: root.mode === "list" && root.apps.length === 0
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: "Nothing installed yet. Drop an AppImage on the bar icon, or use Add."
            color: root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
          }

          Item {
            id: listFrame
            width: parent.width
            visible: appList.viewport > 0
            height: appList.viewport
            implicitHeight: height

            ListView {
            id: appList
            // ListView.contentHeight stays 0 until the view has a height, so
            // the viewport is the row count clamped to the room under the card.
            readonly property real rowHeight: Style.space(48)
            readonly property real viewport: {
              if (root.mode !== "list" || root.apps.length === 0) return 0
              var content = Model.listContentHeight(root.apps.length, appList.rowHeight, appList.spacing)
              var room = Model.listRoom(root.innerMax, root.chromeHeights(), body.spacing, true)
              return Model.listViewport(content, room)
            }
            readonly property bool moreBelow: contentHeight > height + 0.5 && contentY + height < contentHeight - 2
            readonly property real scrollPad: {
              if (contentHeight <= height + 0.5) return 0
              var bar = appScroll.implicitWidth
              if (!(bar > 0)) bar = Style.space(8)
              return bar + Style.space(4)
            }
            anchors.fill: parent
            spacing: Style.space(4)
            clip: true
            // The panel cursor owns Up and Down. The view's own key handling
            // would move currentIndex, drop the binding, and scroll away from
            // the highlighted row.
            keyNavigationEnabled: false
            activeFocusOnTab: false
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick
            interactive: contentHeight > height + 0.5
            model: root.apps
            currentIndex: root.apps.length === 0 ? -1 : root.cursor
            // If the view itself has focus, accept the keys before Flickable
            // scrolls. The panel handler covers the case where the scope does.
            Keys.priority: Keys.BeforeItem
            Keys.onUpPressed: function (event) { root.moveCursor(-1); event.accepted = true }
            Keys.onDownPressed: function (event) { root.moveCursor(1); event.accepted = true }
            Keys.onEscapePressed: function (event) { root.dismiss(); event.accepted = true }
            Keys.onReturnPressed: function (event) {
              if (root.mode === "list") root.launchCursor()
              else root.acceptDialog()
              event.accepted = true
            }
            Keys.onEnterPressed: function (event) {
              if (root.mode === "list") root.launchCursor()
              else root.acceptDialog()
              event.accepted = true
            }
            onCurrentIndexChanged: Qt.callLater(reveal)
            onCountChanged: Qt.callLater(reveal)
            function reveal() {
              if (root.mode !== "list" || count < 1 || height < 1) return
              var index = root.cursor
              if (index < 0 || index >= count) return
              positionViewAtIndex(index, ListView.Contain)
            }

            ScrollBar.vertical: ScrollBar {
              id: appScroll
              policy: ScrollBar.AsNeeded
              activeFocusOnTab: false
              focusPolicy: Qt.NoFocus
            }

            delegate: Rectangle {
              id: row
              required property int index
              required property var modelData
              width: appList.width - appList.scrollPad
              height: appList.rowHeight
              radius: Style.cornerRadius
              color: index === root.cursor ? Style.selectedFill : "transparent"

                MouseArea {
                  anchors.fill: parent
                  onClicked: root.cursor = row.index
                }

                Image {
                  id: rowIcon
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(28)
                  height: Style.space(28)
                  visible: row.modelData.icon !== ""
                  source: Model.fileUrl(row.modelData.icon)
                  fillMode: Image.PreserveAspectFit
                }

                Column {
                  anchors.left: rowIcon.right
                  anchors.leftMargin: Style.space(8)
                  anchors.right: rowActions.left
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: 1

                  Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: row.modelData.name
                    color: root.textColor
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    elide: Text.ElideRight
                  }

                  Text {
                    width: parent.width
                    visible: row.modelData.comment && row.modelData.comment !== row.modelData.name
                    textFormat: Text.PlainText
                    text: row.modelData.comment || ""
                    color: root.muted
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                  }
                }

                Row {
                  id: rowActions
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(6)

                  TextButton {
                    label: "Open"
                    onClicked: root.launchApp(row.modelData)
                  }

                  TextButton {
                    label: "Unlist"
                    enabled: !root.busy
                    onClicked: root.askUnlist(row.modelData)
                  }

                  TextButton {
                    label: "Remove"
                    enabled: !root.busy
                    onClicked: root.askRemove(row.modelData)
                  }
                }
              }
            }

            // Sits on the list, not in the scroll content. Hidden once the
            // last row is on screen, and it does not take clicks or keys.
            Item {
              id: scrollHint
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              height: Style.space(22)
              visible: appList.moreBelow
              z: 2

              Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                  GradientStop { position: 0; color: Qt.rgba(root.cardBg.r, root.cardBg.g, root.cardBg.b, 0) }
                  GradientStop { position: 1; color: Qt.rgba(root.cardBg.r, root.cardBg.g, root.cardBg.b, 0.5) }
                }
              }

              Canvas {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Style.space(2)
                width: Style.space(12)
                height: Style.space(6)
                onPaint: {
                  var ctx = getContext("2d")
                  ctx.clearRect(0, 0, width, height)
                  ctx.strokeStyle = root.muted
                  ctx.globalAlpha = 0.55
                  ctx.lineWidth = Math.max(1, Style.space(1))
                  ctx.lineCap = "round"
                  ctx.lineJoin = "round"
                  ctx.beginPath()
                  ctx.moveTo(ctx.lineWidth, ctx.lineWidth)
                  ctx.lineTo(width / 2, height - ctx.lineWidth)
                  ctx.lineTo(width - ctx.lineWidth, ctx.lineWidth)
                  ctx.stroke()
                }
                Component.onCompleted: requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
              }
            }
          }

          Column {
            id: confirmCol
            visible: root.mode === "confirm"
            width: parent.width
            spacing: Style.space(6)

            Text {
              text: root.confirmTitle
              textFormat: Text.PlainText
              color: root.textColor
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              font.bold: true
            }

            Text {
              width: parent.width
              wrapMode: Text.WrapAnywhere
              text: "File  " + root.pendingName
              textFormat: Text.PlainText
              color: root.textColor
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Text {
              width: parent.width
              wrapMode: Text.WrapAnywhere
              text: "To  " + root.pendingDest
              textFormat: Text.PlainText
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Text {
              width: parent.width
              wrapMode: Text.WrapAnywhere
              text: root.hashPending ? "sha256  hashing…" : (root.hash ? "sha256  " + root.hash : "sha256  unavailable")
              textFormat: Text.PlainText
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }

            Text {
              width: parent.width
              visible: root.confirmDetail !== ""
              wrapMode: Text.WordWrap
              text: root.confirmDetail
              textFormat: Text.PlainText
              color: root.textColor
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Text {
              width: parent.width
              visible: root.confirmNote !== ""
              wrapMode: Text.WordWrap
              text: root.confirmNote
              textFormat: Text.PlainText
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }

            Row {
              spacing: Style.space(8)
              TextButton {
                label: root.confirmButton
                primary: true
                visible: root.inspectPending || root.confirmEnabled
                enabled: !root.busy && root.confirmEnabled && !root.inspectPending
                onClicked: root.install(root.canReplace)
              }
              TextButton {
                label: "Cancel"
                enabled: !root.busy
                onClicked: root.cancelDialog()
              }
            }
          }

          Column {
            id: removeCol
            visible: root.mode === "remove"
            width: parent.width
            spacing: Style.space(8)

            Text {
              width: parent.width
              wrapMode: Text.WordWrap
              textFormat: Text.PlainText
              text: "Remove " + ((root.pendingRemove && root.pendingRemove.name) || "this app") + "? The launcher and icon are deleted. Remove also deletes the file in Applications."
              color: root.textColor
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
            }

            Row {
              spacing: Style.space(8)
              TextButton {
                label: "Remove"
                primary: true
                enabled: !root.busy
                onClicked: root.removeApp(false)
              }
              TextButton {
                label: "Keep file"
                enabled: !root.busy
                onClicked: root.removeApp(true)
              }
              TextButton {
                label: "Cancel"
                enabled: !root.busy
                onClicked: root.cancelDialog()
              }
            }
          }

          Column {
            id: unlistCol
            visible: root.mode === "unlist"
            width: parent.width
            spacing: Style.space(8)

            Text {
              width: parent.width
              wrapMode: Text.WordWrap
              textFormat: Text.PlainText
              text: "Remove the desktop entry for " + ((root.pendingRemove && root.pendingRemove.name) || "this app") + "? This deletes the launcher and icon this plugin added. The AppImage file stays in Applications. A shortcut the app installed itself is left alone."
              color: root.textColor
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
            }

            Row {
              spacing: Style.space(8)
              TextButton {
                label: "Remove entry"
                primary: true
                enabled: !root.busy
                onClicked: root.removeApp(true)
              }
              TextButton {
                label: "Cancel"
                enabled: !root.busy
                onClicked: root.cancelDialog()
              }
            }
          }

          Text {
            id: statusText
            visible: root.status !== ""
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: root.status
            color: root.textColor
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Item {
            id: associationRow
            width: parent.width
            implicitHeight: Math.max(associationText.implicitHeight, associationSwitch.implicitHeight)

            Text {
              id: associationText
              width: parent.width - associationSwitch.implicitWidth - Style.space(12)
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              wrapMode: Text.WordWrap
              textFormat: Text.PlainText
              text: "Set AppImage File Association"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            ToggleSwitch {
              id: associationSwitch
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              checked: root.associationOn
              busy: root.associationBusy
              onToggled: root.setAssociation(!root.associationOn)
            }
          }

          Item {
            id: duplicateRow
            width: parent.width
            implicitHeight: Math.max(duplicateText.implicitHeight, duplicateSwitch.implicitHeight)

            Text {
              id: duplicateText
              width: parent.width - duplicateSwitch.implicitWidth - Style.space(12)
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              wrapMode: Text.WordWrap
              textFormat: Text.PlainText
              text: "Drop our shortcut if the app added one"
              color: root.muted
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            ToggleSwitch {
              id: duplicateSwitch
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              checked: root.dropDuplicatesOn
              busy: dedupeProc.running
              onToggled: root.setDropDuplicates(!root.dropDuplicatesOn)
            }
          }
        }
      }

      DropArea {
        z: -1
        anchors.fill: parent
        onEntered: function (drag) {
          if (!drag.hasUrls && !drag.hasText) return
          drag.accept(Qt.CopyAction)
        }
        onDropped: function (drop) {
          var entries = []
          if (drop.hasUrls && drop.urls) {
            for (var i = 0; i < drop.urls.length; i++) entries.push(String(drop.urls[i]))
          } else if (drop.text) {
            var lines = String(drop.text).split("\n")
            for (var j = 0; j < lines.length; j++) if (lines[j]) entries.push(lines[j])
          }
          if (entries.length > 0) drop.accept(Qt.CopyAction)
          var captured = entries
          Qt.callLater(function () {
            if (root.opened) root.considerEntries(captured)
          })
        }
      }
    }
  }
}
