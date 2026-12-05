.pragma library

function isAppImagePath(path) {
  var text = String(path || "")
  if (!text || text.charAt(text.length - 1) === "/") return false
  return /\.appimage$/i.test(text)
}

function fileUrlToPath(value) {
  var text = String(value || "").trim()
  if (text.slice(0, 7) === "file://") {
    var rest = text.slice(7)
    var slash = rest.indexOf("/")
    if (slash > 0) rest = rest.slice(slash)
    try { return decodeURIComponent(rest) } catch (e) { return rest }
  }
  if (text.charAt(0) === "/") return text
  return ""
}

function baseName(path) {
  var parts = String(path || "").split("/")
  return parts.length ? parts[parts.length - 1] : ""
}

function destination(home, path) {
  var root = String(home || "")
  if (root.charAt(root.length - 1) === "/") root = root.slice(0, -1)
  return root + "/Applications/" + baseName(path)
}

function parseList(text) {
  try {
    var data = JSON.parse(String(text || ""))
    if (!data || !Array.isArray(data.apps))
      return { ok: false, fuse: true, python: true, unsquashfs: true, apps: [], error: "Could not read installed AppImages" }
    return {
      ok: true,
      fuse: data.fuse !== false,
      python: data.python !== false,
      unsquashfs: data.unsquashfs !== false,
      apps: data.apps,
      error: ""
    }
  } catch (e) {
    return { ok: false, fuse: true, python: true, unsquashfs: true, apps: [], error: "Could not read installed AppImages" }
  }
}

function fileUrl(path) {
  var text = String(path || "")
  if (!text) return ""
  return "file://" + encodeURI(text)
}

function clip(value, max) {
  var text = String(value == null ? "" : value)
  if (text.length > max) return text.slice(0, max)
  return text
}

function parseInspect(text) {
  var lines = String(text || "").split("\n")
  var line = ""
  for (var i = lines.length - 1; i >= 0; i--) {
    var candidate = lines[i].replace(/^\s+|\s+$/g, "")
    if (candidate.length && candidate.charAt(0) === "{") {
      line = candidate
      break
    }
  }
  if (!line) return { ok: false }
  try {
    var data = JSON.parse(line)
    if (!data || data.ok !== true || typeof data.name !== "string" || typeof data.source !== "string")
      return { ok: false }
    return data
  } catch (e) {
    return { ok: false }
  }
}

function attachWarning(plan, data) {
  if (!data || typeof data.warning !== "string" || !data.warning) return plan
  var warning = clip(data.warning, 240)
  if (!plan.detail) plan.detail = warning
  else if (plan.detail.indexOf(warning) < 0) plan.detail = clip(plan.detail + " " + warning, 480)
  return plan
}

function filenameNote(newFromFile, oldFromFile) {
  if (newFromFile && oldFromFile) return " Both versions are from the filename."
  if (newFromFile) return " The new version is from the filename."
  if (oldFromFile) return " The installed version is from the filename."
  return ""
}

function planFromInspect(data) {
  var install = {
    replace: false,
    enabled: true,
    title: "Install this AppImage?",
    detail: "",
    note: "The original is removed only after a verified copy is in Applications.",
    button: "Install"
  }
  if (!data || data.ok !== true) return install

  var name = clip(data.name, 120)
  var newFromFile = data.versionSource === "filename"
  var oldFromFile = data.oldVersionSource === "filename"

  if (data.payloadConflict === true) {
    return attachWarning({
      replace: false,
      enabled: false,
      title: "Cannot install this file",
      detail: "That path already exists in Applications and is not this app's current payload.",
      note: "Rename the file you are installing, or remove the one already there.",
      button: "Install"
    }, data)
  }

  if (data.sameFile === true && data.existing === true) {
    return attachWarning({
      replace: false,
      enabled: false,
      title: "Already installed",
      detail: (name || "This app") + " is already this file.",
      note: "",
      button: "Install"
    }, data)
  }

  // Relist: the file is already at its destination and no launcher of ours
  // names it. Install takes the "Already in place" path and does not copy it.
  if (data.sameFile === true) {
    return attachWarning({
      replace: false,
      enabled: true,
      title: "Relist this AppImage?",
      detail: (name || "This file") + " is already in Applications.",
      note: "Relist writes the launcher and the icon. The file stays where it is.",
      button: "Relist"
    }, data)
  }

  if (data.existing === true) {
    var oldVersion = clip(data.oldVersion, 80)
    var newVersion = clip(data.version, 80)
    var subject = name || "the installed app"
    var detail = "Updates " + subject + "."
    if (oldVersion && newVersion) detail = "Updates " + subject + " from " + oldVersion + " to " + newVersion + "."
    else if (newVersion) detail = "Updates " + subject + " to " + newVersion + "."
    else if (oldVersion) detail = "Updates " + subject + " (" + oldVersion + ")."
    detail += filenameNote(newFromFile && newVersion !== "", oldFromFile && oldVersion !== "")
    if (data.oldPayload && data.target && data.oldPayload === data.target)
      detail += " The file in Applications is replaced."
    else
      detail += " The previous file is removed."
    return attachWarning({
      replace: true,
      enabled: true,
      title: "Update this AppImage?",
      detail: detail,
      note: "Update replaces the installed launcher.",
      button: "Update"
    }, data)
  }

  if (newFromFile) {
    var named = clip(data.version, 80)
    if (named) install.detail = "Version " + named + " is from the filename."
  }
  return attachWarning(install, data)
}

// Only a real boolean true turns the association on. A missing key, false,
// or a string such as "true" stays off, including after an upgrade that
// never wrote the key.
function openWithPanelEnabled(settings) {
  if (!settings || typeof settings !== "object" || Array.isArray(settings)) return false
  return settings.openWithPanel === true
}

// Same rule as the file-association switch. A missing key stays off.
function dropDuplicateLaunchersEnabled(settings) {
  if (!settings || typeof settings !== "object" || Array.isArray(settings)) return false
  return settings.dropDuplicateLaunchers === true
}

// Accepts a shell.json document or the bar object inside it. A string layout
// entry has no settings, which is the same as the key being absent.
function layoutEntry(config, id) {
  var layout = null
  if (config && config.bar && config.bar.layout) layout = config.bar.layout
  else if (config && config.layout) layout = config.layout
  if (!layout) return null
  var names = ["left", "center", "right"]
  var wanted = String(id || "")
  for (var s = 0; s < names.length; s++) {
    var entries = layout[names[s]]
    if (!entries || !entries.length) continue
    for (var i = 0; i < entries.length; i++) {
      var entry = entries[i]
      var entryId = ""
      if (typeof entry === "string") entryId = entry
      else if (entry && entry.id != null) entryId = String(entry.id)
      if (entryId === wanted) return entry
    }
  }
  return null
}

// none: hidden, a file drop is still mapping the panel, or the chooser is up.
// exclusive: a click-opened panel's first beat, so it actually receives keys.
// ondemand: the steady state. Exclusive left in place keeps the panel stuck
// above other windows after Install.
function keyboardFocusMode(opened, dragging, picking, focusPrimed) {
  if (!opened || dragging || picking) return "none"
  if (focusPrimed) return "ondemand"
  return "exclusive"
}

function positiveSize(value) {
  var n = Number(value)
  if (!isFinite(n) || n <= 0) return 0
  return n
}

// Room left inside the card after the header, notes, and the switches under
// the list. A non-positive chrome height is a row that is not shown.
function listRoom(innerMax, chromeHeights, spacing, includeList) {
  var inner = positiveSize(innerMax)
  var gap = Number(spacing)
  if (!isFinite(gap) || gap < 0) gap = 0
  var heights = Array.isArray(chromeHeights) ? chromeHeights : []
  var used = 0
  var count = includeList ? 1 : 0
  for (var i = 0; i < heights.length; i++) {
    var h = positiveSize(heights[i])
    if (h <= 0) continue
    used += h
    count += 1
  }
  var gaps = Math.max(0, count - 1) * gap
  return Math.max(0, inner - used - gaps)
}

function listContentHeight(count, rowHeight, spacing) {
  var n = Math.floor(positiveSize(count))
  var row = positiveSize(rowHeight)
  if (n <= 0 || row <= 0) return 0
  var gap = Number(spacing)
  if (!isFinite(gap) || gap < 0) gap = 0
  return (n * row) + ((n - 1) * gap)
}

// The list stays at its content height until that would push the switches
// past the card. After that the viewport is the leftover room and the rows scroll.
function listViewport(contentHeight, room) {
  var content = positiveSize(contentHeight)
  var space = positiveSize(room)
  if (content <= 0 || space <= 0) return 0
  return Math.min(content, space)
}

// Hidden view toggle. Anything other than the hidden list opens it.
function hiddenToggleMode(mode) {
  return mode === "hidden" ? "list" : "hidden"
}

function hiddenButtonLabel(mode) {
  return mode === "hidden" ? "Back" : "Hidden"
}

// close: leave the panel. list or hidden: that list is what Esc returns to.
// A confirm opened from Hidden returns to Hidden.
function escapeMode(mode, listMode) {
  if (mode === "list") return "close"
  if (mode === "hidden") return "list"
  if (listMode === "hidden") return "hidden"
  return "list"
}

// Local install pins the digest the panel showed. A missing or unfinished
// hash is not a pin. Replace stays a separate flag. The path is last.
function installCommand(installBin, path, replace, hash) {
  var command = [String(installBin || "")]
  if (replace === true) command.push("--replace")
  var digest = String(hash || "")
  if (/^[0-9a-f]{64}$/.test(digest)) command.push("--sha256=" + digest)
  command.push(String(path || ""))
  return command
}
