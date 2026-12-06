#!/usr/bin/env bats

load helpers/harness

setup() {
  harness_setup
  export APPIMAGE_RELEASE_WAIT=0
  export APPIMAGE_EXEC_LOG="$TESTROOT/exec.log"
  : >"$APPIMAGE_EXEC_LOG"
  HANDLER=$DESKTOP_DIR/07dcolem-appimages-open.desktop
  MIMEAPPS=$XDG_CONFIG_HOME/mimeapps.list
  STATE=$XDG_STATE_HOME/07dcolem-appimages/association.json
  MIME_PACKAGE=$XDG_DATA_HOME/mime/packages/07dcolem-appimages.xml
}

teardown() { harness_teardown; }

mime_default() {
  [[ -f $MIMEAPPS ]] || return 0
  awk -v mime="application/vnd.appimage" '
    BEGIN { section = 0 }
    {
      line = $0
      sub(/\r$/, "", line)
      if (substr(line, 1, 1) == "[") {
        section = (line == "[Default Applications]")
        next
      }
      if (section && index(line, mime "=") == 1) {
        print substr(line, length(mime) + 2)
        exit
      }
    }
  ' "$MIMEAPPS"
}

write_mimeapps() {
  mkdir -p "$XDG_CONFIG_HOME"
  printf '%s\n' "$@" >"$MIMEAPPS"
}

assert_handler_file() {
  [ -f "$HANDLER" ]
  [ ! -L "$HANDLER" ]
  grep -qx 'NoDisplay=true' "$HANDLER"
  grep -qx 'MimeType=application/vnd.appimage;' "$HANDLER"
  ! grep -q 'application/octet-stream' "$HANDLER"
  ! grep -q 'application/x-executable' "$HANDLER"
  grep -q 'omarchy-appimage-open' "$HANDLER"
  ! grep -q 'omarchy-launch-appimage' "$HANDLER"
}

@test "switch: a missing config key is off" {
  node --input-type=commonjs - "$REPO_ROOT/Model.js" "$REPO_ROOT/manifest.json" <<'JS'
const fs = require("fs")
const vm = require("vm")
const src = fs.readFileSync(process.argv[2], "utf8").replace(/^\.pragma library\s*/, "")
const context = {}
vm.createContext(context)
vm.runInContext(src, context)
function assert(cond, msg) {
  if (!cond) {
    console.error(msg)
    process.exit(1)
  }
}
const missing = { id: "07dcolem.appimages" }
assert(context.openWithPanelEnabled(missing) === false, "missing key")
assert(context.openWithPanelEnabled({}) === false, "empty settings")
assert(context.openWithPanelEnabled(null) === false, "null")
assert(context.openWithPanelEnabled({ openWithPanel: false }) === false, "false")
assert(context.openWithPanelEnabled({ openWithPanel: "true" }) === false, "string")
assert(context.openWithPanelEnabled({ openWithPanel: 1 }) === false, "number")
assert(context.openWithPanelEnabled({ openWithPanel: true }) === true, "boolean true")
assert(context.dropDuplicateLaunchersEnabled(missing) === false, "duplicates missing")
assert(context.dropDuplicateLaunchersEnabled({ dropDuplicateLaunchers: "true" }) === false, "duplicates string")
assert(context.dropDuplicateLaunchersEnabled({ dropDuplicateLaunchers: true }) === true, "duplicates true")
const shell = {
  version: 1,
  bar: { layout: { left: [], center: [], right: [{ id: "07dcolem.appimages" }] } }
}
const entry = context.layoutEntry(shell, "07dcolem.appimages")
assert(entry && entry.openWithPanel === undefined, "layout entry has no key")
assert(context.openWithPanelEnabled(entry) === false, "layout entry is off")
const named = context.layoutEntry({ layout: { right: ["07dcolem.appimages"] } }, "07dcolem.appimages")
assert(named === "07dcolem.appimages", "string entry")
assert(context.openWithPanelEnabled(named) === false, "string entry is off")
const manifest = JSON.parse(fs.readFileSync(process.argv[3], "utf8"))
assert(manifest.version === "0.1.33", "version")
assert(manifest.barWidget.defaults.openWithPanel === false, "default")
assert(manifest.barWidget.defaults.dropDuplicateLaunchers === false, "duplicates default")
const duplicate = manifest.barWidget.schema.find((item) => item.key === "dropDuplicateLaunchers")
assert(duplicate && duplicate.type === "boolean" && duplicate.defaultValue === false, "duplicates schema")
assert(duplicate.label === "Drop our shortcut if the app added one", "duplicates label")
const schema = manifest.barWidget.schema.find((item) => item.key === "openWithPanel")
assert(schema && schema.type === "boolean" && schema.defaultValue === false, "schema")
assert(schema.label === "Set AppImage File Association", "schema label")
JS
  grep -F 'property bool associationOn: false' "$REPO_ROOT/Panel.qml"
  grep -F 'onSettingsChanged' "$REPO_ROOT/BarWidget.qml"
  ! grep -F 'Component.onCompleted' "$REPO_ROOT/BarWidget.qml"
  grep -F 'Set AppImage File Association' "$REPO_ROOT/Panel.qml"
  grep -F 'Drop our shortcut if the app added one' "$REPO_ROOT/Panel.qml"
  grep -F -e '--drop-duplicates' "$REPO_ROOT/Panel.qml"
  grep -F -e '--show-shortcuts' "$REPO_ROOT/Panel.qml"
  grep -F 'Set AppImage File Association' "$REPO_ROOT/manifest.json"
  sentence='A double-click opens the panel, and the file does not run until Install or Update.'
  grep -F "$sentence" "$REPO_ROOT/README.md"
}

@test "association: release wait is clamped to 0 through 10 seconds" {
  local extract=$TESTROOT/release-wait.bash got
  awk '/^release_wait_seconds\(\)/,/^}/' "$REPO_ROOT/bin/omarchy-appimage-open" >"$extract"
  [ -s "$extract" ]
  # shellcheck disable=SC1090
  source "$extract"
  wait_is() {
    APPIMAGE_RELEASE_WAIT=$1
    got=$(release_wait_seconds)
    [ "$got" = "$2" ]
  }
  wait_is 0 0
  wait_is 0.4 0.4
  wait_is 1.25 1.25
  wait_is 10 10
  wait_is 10.000 10.000
  unset APPIMAGE_RELEASE_WAIT
  [ "$(release_wait_seconds)" = "0.4" ]
  wait_is 11 0.4
  wait_is 30 0.4
  wait_is 10.5 0.4
  wait_is nope 0.4
  wait_is -1 0.4
  wait_is 0.0001 0.4

  write_mimeapps '[Default Applications]' 'application/vnd.appimage=kept.desktop'
  omarchy-appimage-open --apply tokenwaitclamp1 on
  local started elapsed
  started=$(date +%s%N)
  run timeout 3 env APPIMAGE_RELEASE_WAIT=30 omarchy-appimage-open --release tokenwaitclamp1
  [ "$status" -eq 0 ]
  [ "$(mime_default)" = "kept.desktop" ]
  elapsed=$((($(date +%s%N) - started) / 1000000))
  ((elapsed < 2500))

  omarchy-appimage-open --apply tokenwaitclamp2 on
  started=$(date +%s%N)
  run timeout 5 env APPIMAGE_RELEASE_WAIT=1 omarchy-appimage-open --release tokenwaitclamp2
  [ "$status" -eq 0 ]
  [ "$(mime_default)" = "kept.desktop" ]
  elapsed=$((($(date +%s%N) - started) / 1000000))
  ((elapsed >= 900 && elapsed < 4000))
}

@test "association: turning it on sets the MIME default" {
  write_mimeapps \
    '[Default Applications]' \
    'application/vnd.appimage=kept.desktop' \
    'text/plain=editor.desktop' \
    '' \
    '[Added Associations]'
  : >"$STUB_LOG"
  omarchy-appimage-open --on
  [ "$(mime_default)" = "07dcolem-appimages-open.desktop" ]
  grep -qx 'text/plain=editor.desktop' "$MIMEAPPS"
  [ "$(jq -r .previous "$STATE")" = "kept.desktop" ]
  assert_handler_file
  stub_called update-desktop-database
  # The system already ships this type, so no user mime package is added.
  [ ! -e "$MIME_PACKAGE" ]
  ! stub_called update-mime-database

  omarchy-appimage-open --on
  [ "$(jq -r .previous "$STATE")" = "kept.desktop" ]
  [ "$(mime_default)" = "07dcolem-appimages-open.desktop" ]
}

@test "association: turning it off restores the saved handler" {
  write_mimeapps \
    '[Default Applications]' \
    'application/vnd.appimage=kept.desktop;other.desktop' \
    'text/plain=editor.desktop'
  omarchy-appimage-open --on
  [ "$(mime_default)" = "07dcolem-appimages-open.desktop" ]
  omarchy-appimage-open --off
  [ "$(mime_default)" = "kept.desktop;other.desktop" ]
  grep -qx 'text/plain=editor.desktop' "$MIMEAPPS"
  [ ! -e "$HANDLER" ]
  [ ! -e "$STATE" ]
}

@test "association: no previous handler clears the default" {
  write_mimeapps \
    '[Default Applications]' \
    'text/plain=editor.desktop'
  omarchy-appimage-open --on
  [ "$(mime_default)" = "07dcolem-appimages-open.desktop" ]
  omarchy-appimage-open --off
  [ -z "$(mime_default)" ]
  grep -qx 'text/plain=editor.desktop' "$MIMEAPPS"
  [ ! -e "$HANDLER" ]
}

@test "association: a handler we no longer own is left alone" {
  write_mimeapps \
    '[Default Applications]' \
    'application/vnd.appimage=kept.desktop'
  omarchy-appimage-open --on
  write_mimeapps \
    '[Default Applications]' \
    'application/vnd.appimage=other.desktop' \
    'text/plain=editor.desktop'
  omarchy-appimage-open --off
  [ "$(mime_default)" = "other.desktop" ]
  grep -qx 'text/plain=editor.desktop' "$MIMEAPPS"
  [ ! -e "$HANDLER" ]
  [ ! -e "$STATE" ]
}

@test "association: a desktop file we did not write is left alone" {
  local mode sum
  mkdir -p "$DESKTOP_DIR"
  printf 'not our handler\n' >"$HANDLER"
  omarchy-appimage-open --off
  [ "$(cat "$HANDLER")" = "not our handler" ]

  # No recorded checksum. --on must not overwrite it or change the default.
  write_mimeapps '[Default Applications]' 'application/vnd.appimage=kept.desktop'
  mode=$(stat -c '%a' -- "$HANDLER")
  sum=$(sha256sum -- "$HANDLER" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-open --on
  [ "$status" -ne 0 ]
  [ "$(cat "$HANDLER")" = "not our handler" ]
  [ "$(stat -c '%a' -- "$HANDLER")" = "$mode" ]
  [ "$(sha256sum -- "$HANDLER" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ "$(mime_default)" = "kept.desktop" ]
  [ ! -e "$STATE" ]
  [[ $output == *"Left the file in place: this file has no recorded checksum. Delete $HANDLER yourself if you want to turn the association on again."* ]]
  [[ $output != *"omarchy-appimage-open:"* ]]
}

@test "association: plugin remove restores the saved handler" {
  # Disable and remove destroy the bar widget. It --release's its token, which
  # is the same restore as the switch turning off.
  write_mimeapps \
    '[Default Applications]' \
    'application/vnd.appimage=kept.desktop' \
    'text/plain=editor.desktop'
  omarchy-appimage-open --apply tokenremove0001 on
  [ "$(mime_default)" = "07dcolem-appimages-open.desktop" ]
  omarchy-appimage-open --apply tokenremove0002 on 200
  omarchy-appimage-open --release tokenremove0001
  [ "$(mime_default)" = "07dcolem-appimages-open.desktop" ]
  [ -f "$HANDLER" ]
  omarchy-appimage-open --release tokenremove0002
  [ "$(mime_default)" = "kept.desktop" ]
  grep -qx 'text/plain=editor.desktop' "$MIMEAPPS"
  [ ! -e "$HANDLER" ]
  [ ! -e "$STATE" ]
}

@test "association: an older stamp cannot overwrite a newer one" {
  write_mimeapps '[Default Applications]' 'application/vnd.appimage=kept.desktop'
  omarchy-appimage-open --apply tokenstamp000001 on 300
  omarchy-appimage-open --apply tokenstamp000002 off 100
  [ "$(mime_default)" = "07dcolem-appimages-open.desktop" ]
  omarchy-appimage-open --apply tokenstamp000002 off 400
  [ "$(mime_default)" = "kept.desktop" ]
}

@test "association: the handler desktop file is NoDisplay=true" {
  write_mimeapps '[Default Applications]' 'text/plain=editor.desktop'
  omarchy-appimage-open --on
  assert_handler_file
  [ "$(basename "$HANDLER")" = "07dcolem-appimages-open.desktop" ]
  grep -q '%u' "$HANDLER"
}

@test "association: opening via the handler does not execute the file" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  local_path=$HOME/Downloads/Foo.AppImage
  mode=$(stat -c %a "$local_path")
  [ -x "$local_path" ]
  : >"$STUB_LOG"
  : >"$APPIMAGE_EXEC_LOG"
  omarchy-appimage-open "$local_path"
  [ "$(stat -c %a "$local_path")" = "$mode" ]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]
  grep -F "omarchy-shell shell summon 07dcolem.appimages" "$STUB_LOG"
  grep -F "$local_path" "$STUB_LOG"
  ! grep -q 'uwsm-app' "$STUB_LOG"

  : >"$STUB_LOG"
  : >"$APPIMAGE_EXEC_LOG"
  omarchy-appimage-open "file://localhost${local_path}"
  [ "$(stat -c %a "$local_path")" = "$mode" ]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]
  grep -F "$local_path" "$STUB_LOG"

  spaced="$HOME/Downloads/My Files"
  mkdir -p "$spaced"
  make_appimage "$spaced/Bar.AppImage" --name "Bar"
  spaced_path=$spaced/Bar.AppImage
  spaced_mode=$(stat -c %a "$spaced_path")
  uri="file://${spaced_path// /%20}"
  : >"$STUB_LOG"
  : >"$APPIMAGE_EXEC_LOG"
  omarchy-appimage-open "$uri"
  [ "$(stat -c %a "$spaced_path")" = "$spaced_mode" ]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]
  grep -F "$spaced_path" "$STUB_LOG"
}

@test "association: opening does not mark a file executable" {
  plain=$HOME/Downloads/Plain.AppImage
  printf 'not an elf\n' >"$plain"
  chmod 644 "$plain"
  : >"$STUB_LOG"
  omarchy-appimage-open "$plain"
  [ "$(stat -c %a "$plain")" = "644" ]
  [ ! -x "$plain" ]
  grep -F "$plain" "$STUB_LOG"
}

@test "association: a symlink or another scheme is refused" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  ln -s "$HOME/Downloads/Foo.AppImage" "$HOME/Downloads/Link.AppImage"
  : >"$STUB_LOG"
  : >"$APPIMAGE_EXEC_LOG"
  run omarchy-appimage-open "$HOME/Downloads/Link.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"symlink"* ]]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]
  ! grep -q 'omarchy-shell' "$STUB_LOG"

  : >"$STUB_LOG"
  run omarchy-appimage-open "https://example.com/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"refusing that location"* ]]
  ! grep -q 'omarchy-shell' "$STUB_LOG"

  run omarchy-appimage-open "file://example.com$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  run omarchy-appimage-open "file://$HOME/Downloads/Foo.AppImage?x=1"
  [ "$status" -ne 0 ]
  run omarchy-appimage-open "Foo.AppImage"
  [ "$status" -ne 0 ]
  run omarchy-appimage-open "$HOME/Downloads/Foo.AppImage" extra
  [ "$status" -eq 2 ]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]
}

@test "association: a missing MIME type gets our package only" {
  export XDG_DATA_DIRS="$TESTROOT/empty-share"
  mkdir -p "$XDG_DATA_DIRS"
  write_mimeapps '[Default Applications]' 'text/plain=editor.desktop'
  : >"$STUB_LOG"
  omarchy-appimage-open --on
  [ -f "$MIME_PACKAGE" ]
  grep -q 'application/vnd.appimage' "$MIME_PACKAGE"
  ! grep -q 'application/octet-stream' "$MIME_PACKAGE"
  ! grep -q 'application/x-executable' "$MIME_PACKAGE"
  stub_called update-mime-database
  omarchy-appimage-open --off
  [ ! -e "$MIME_PACKAGE" ]
  stub_called update-desktop-database
}

@test "association: a mime package we did not add is left alone" {
  export XDG_DATA_DIRS="$TESTROOT/empty-share"
  mkdir -p "$TESTROOT/empty-share" "$(dirname "$MIME_PACKAGE")"
  printf 'foreign package\n' >"$MIME_PACKAGE"
  write_mimeapps '[Default Applications]' 'text/plain=editor.desktop'
  omarchy-appimage-open --on
  [ "$(cat "$MIME_PACKAGE")" = "foreign package" ]
  omarchy-appimage-open --off
  [ "$(cat "$MIME_PACKAGE")" = "foreign package" ]
}

@test "association: an existing launcher is not rewritten" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo Bar"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  launcher="$DESKTOP_DIR/Foo Bar.desktop"
  payload=$APPS_DIR/Foo.AppImage
  before=$(cat "$launcher")
  [ -e "$payload" ]
  omarchy-appimage-open --on
  [ "$(cat "$launcher")" = "$before" ]
  [ -e "$payload" ]
  [ -f "$HANDLER" ]
  [ "$HANDLER" != "$launcher" ]
  exec_line=$(desktop_key "$launcher" Exec)
  [[ $exec_line == *omarchy-launch-appimage* ]]
  [[ $exec_line != *omarchy-appimage-open* ]]
}

@test "bar: a drag does not map the panel" {
  ! grep -q 'id: spring' "$REPO_ROOT/BarWidget.qml"
  ! grep -q 'drag: true' "$REPO_ROOT/BarWidget.qml"
  ! grep -q 'Timer' "$REPO_ROOT/BarWidget.qml"
  ! grep -F 'payload.drag' "$REPO_ROOT/Panel.qml"
  grep -q 'dragHover' "$REPO_ROOT/BarWidget.qml"
  grep -F 'Qt.callLater' "$REPO_ROOT/BarWidget.qml"
  grep -F 'root.summon({ entries:' "$REPO_ROOT/BarWidget.qml"
  grep -F 'The panel does not open during the drag.' "$REPO_ROOT/README.md"
  ! grep -F 'Hold an' "$REPO_ROOT/README.md"
  ! grep -q 'Qt5Compat' "$REPO_ROOT/BarWidget.qml"
  grep -q 'QtQuick.Shapes' "$REPO_ROOT/BarWidget.qml"
  ! grep -q 'QtQuick.Effects' "$REPO_ROOT/BarWidget.qml"
}

@test "association: nothing catches a direct execution" {
  ! grep -q 'binfmt_misc' "$REPO_ROOT/bin/omarchy-appimage-open"
  ! grep -q 'bashrc' "$REPO_ROOT/bin/omarchy-appimage-open"
  omarchy-appimage-open --on
  [ ! -e "$HOME/.bashrc" ]
  [ ! -e "$HOME/.profile" ]
}

@test "association: --on does not write through a symlink handler" {
  local target mode
  target="$TESTROOT/user-handler"
  printf 'user-handler\n' >"$target"
  chmod 640 "$target"
  mode=$(stat -c '%a' -- "$target")
  ln -s "$target" "$HANDLER"
  run omarchy-appimage-open --on
  [ "$status" -ne 0 ]
  [[ $output == *"refusing a symlink at $HANDLER"* ]]
  [ -L "$HANDLER" ]
  [ "$(readlink "$HANDLER")" = "$target" ]
  [ "$(cat "$target")" = "user-handler" ]
  [ "$(stat -c '%a' -- "$target")" = "$mode" ]
}

@test "association: --off does not remove a symlink handler's target" {
  local target mode
  omarchy-appimage-open --on
  target="$TESTROOT/handler-target"
  printf 'handler-sentinel\n' >"$target"
  chmod 600 "$target"
  mode=$(stat -c '%a' -- "$target")
  rm -f "$HANDLER"
  ln -s "$target" "$HANDLER"
  run omarchy-appimage-open --off
  [ "$status" -ne 0 ]
  [[ $output == *"refusing a symlink at $HANDLER"* ]]
  [ -L "$HANDLER" ]
  [ "$(cat "$target")" = "handler-sentinel" ]
  [ "$(stat -c '%a' -- "$target")" = "$mode" ]
}

@test "association: a symlink state directory is not chmod'd" {
  local dir
  dir="$XDG_STATE_HOME/07dcolem-appimages"
  mkdir -p "$TESTROOT/state-target"
  chmod 755 "$TESTROOT/state-target"
  ln -s "$TESTROOT/state-target" "$dir"
  run omarchy-appimage-open --on
  [ "$status" -ne 0 ]
  [[ $output == *"refusing a symlink at $dir"* ]]
  [ -L "$dir" ]
  [ "$(stat -c '%a' -- "$TESTROOT/state-target")" = "755" ]
}

@test "association: --off does not remove a mime package symlink's target" {
  local target sha state_tmp
  # The type may already be known, so --on does not always write a package.
  # Point the saved record at a symlink whose bytes match that record.
  omarchy-appimage-open --on
  [ -f "$STATE" ]
  target="$TESTROOT/mime-target"
  printf 'mime-sentinel\n' >"$target"
  sha=$(sha256sum -- "$target" | awk 'NR==1 { print $1 }')
  mkdir -p -- "$(dirname -- "$MIME_PACKAGE")"
  rm -f -- "$MIME_PACKAGE"
  ln -s -- "$target" "$MIME_PACKAGE"
  state_tmp="$TESTROOT/state.json"
  jq --arg sha "$sha" '.mimeAdded = "1" | .mimeSha = $sha' "$STATE" >"$state_tmp"
  mv -f -- "$state_tmp" "$STATE"
  run omarchy-appimage-open --off
  [ "$status" -eq 0 ]
  [ -L "$MIME_PACKAGE" ]
  [ "$(readlink "$MIME_PACKAGE")" = "$target" ]
  [ "$(cat "$target")" = "mime-sentinel" ]
}

@test "association: --off leaves a mime package whose bytes changed" {
  local mode sum
  export XDG_DATA_DIRS="$TESTROOT/empty-share"
  mkdir -p "$XDG_DATA_DIRS"
  write_mimeapps '[Default Applications]' 'text/plain=editor.desktop'
  omarchy-appimage-open --on
  [ -f "$MIME_PACKAGE" ]
  printf 'edited\n' >>"$MIME_PACKAGE"
  chmod 640 "$MIME_PACKAGE"
  mode=$(stat -c '%a' -- "$MIME_PACKAGE")
  sum=$(sha256sum -- "$MIME_PACKAGE" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-open --off
  [ "$status" -eq 0 ]
  [ -f "$MIME_PACKAGE" ]
  [ ! -L "$MIME_PACKAGE" ]
  [ "$(stat -c '%a' -- "$MIME_PACKAGE")" = "$mode" ]
  [ "$(sha256sum -- "$MIME_PACKAGE" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ ! -e "$HANDLER" ]
  [ ! -e "$STATE" ]
  [[ $output == *"Left the file in place: it changed since install."* ]]
}

@test "association: --off leaves a handler whose bytes changed" {
  local mode sum
  write_mimeapps '[Default Applications]' 'text/plain=editor.desktop'
  omarchy-appimage-open --on
  assert_handler_file
  printf 'user-note\n' >>"$HANDLER"
  chmod 640 "$HANDLER"
  mode=$(stat -c '%a' -- "$HANDLER")
  sum=$(sha256sum -- "$HANDLER" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-open --off
  [ "$status" -eq 0 ]
  [ -f "$HANDLER" ]
  [ "$(stat -c '%a' -- "$HANDLER")" = "$mode" ]
  [ "$(sha256sum -- "$HANDLER" | awk 'NR==1 { print $1 }')" = "$sum" ]
  grep -qx 'user-note' "$HANDLER"
  [ -z "$(mime_default)" ]
  [ ! -e "$STATE" ]
  [[ $output == *"Left the file in place: it changed since install."* ]]
}

@test "association: --off keeps a handler with no recorded checksum" {
  local mode sum
  write_mimeapps '[Default Applications]' 'application/vnd.appimage=kept.desktop'
  omarchy-appimage-open --on
  assert_handler_file
  mode=$(stat -c '%a' -- "$HANDLER")
  sum=$(sha256sum -- "$HANDLER" | awk 'NR==1 { print $1 }')
  jq 'del(.handlerSha)' "$STATE" >"$TESTROOT/state.json"
  mv -f -- "$TESTROOT/state.json" "$STATE"
  [ -z "$(jq -r '.handlerSha // ""' "$STATE")" ]
  run omarchy-appimage-open --off
  [ "$status" -eq 0 ]
  [ -f "$HANDLER" ]
  [ "$(stat -c '%a' -- "$HANDLER")" = "$mode" ]
  [ "$(sha256sum -- "$HANDLER" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ "$(mime_default)" = "kept.desktop" ]
  [ ! -e "$STATE" ]
  [[ $output == *"Left the file in place: no recorded checksum. Delete $HANDLER yourself if you no longer need it."* ]]
}

@test "association: --off keeps a handler whose checksum is malformed" {
  local mode sum
  write_mimeapps '[Default Applications]' 'application/vnd.appimage=kept.desktop'
  omarchy-appimage-open --on
  assert_handler_file
  mode=$(stat -c '%a' -- "$HANDLER")
  sum=$(sha256sum -- "$HANDLER" | awk 'NR==1 { print $1 }')
  jq '.handlerSha = "ABCD"' "$STATE" >"$TESTROOT/state.json"
  mv -f -- "$TESTROOT/state.json" "$STATE"
  run omarchy-appimage-open --off
  [ "$status" -eq 0 ]
  [ -f "$HANDLER" ]
  [ "$(stat -c '%a' -- "$HANDLER")" = "$mode" ]
  [ "$(sha256sum -- "$HANDLER" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ "$(mime_default)" = "kept.desktop" ]
  [ ! -e "$STATE" ]
  [[ $output == *"Left the file in place: no recorded checksum. Delete $HANDLER yourself if you no longer need it."* ]]
}

@test "association: --off keeps a mime package with no recorded checksum" {
  local mode sum
  export XDG_DATA_DIRS="$TESTROOT/empty-share"
  mkdir -p "$XDG_DATA_DIRS"
  write_mimeapps '[Default Applications]' 'application/vnd.appimage=kept.desktop'
  omarchy-appimage-open --on
  [ -f "$MIME_PACKAGE" ]
  assert_handler_file
  mode=$(stat -c '%a' -- "$MIME_PACKAGE")
  sum=$(sha256sum -- "$MIME_PACKAGE" | awk 'NR==1 { print $1 }')
  jq 'del(.mimeSha)' "$STATE" >"$TESTROOT/state.json"
  mv -f -- "$TESTROOT/state.json" "$STATE"
  [ -z "$(jq -r '.mimeSha // ""' "$STATE")" ]
  run omarchy-appimage-open --off
  [ "$status" -eq 0 ]
  [ -f "$MIME_PACKAGE" ]
  [ "$(stat -c '%a' -- "$MIME_PACKAGE")" = "$mode" ]
  [ "$(sha256sum -- "$MIME_PACKAGE" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ ! -e "$HANDLER" ]
  [ "$(mime_default)" = "kept.desktop" ]
  [ ! -e "$STATE" ]
  [[ $output == *"Left the file in place: no recorded checksum. Delete $MIME_PACKAGE yourself if you no longer need it."* ]]
  [[ $output != *"it changed since install."* ]]
}

@test "association: --off keeps a mime package whose checksum is malformed" {
  local mode sum
  export XDG_DATA_DIRS="$TESTROOT/empty-share"
  mkdir -p "$XDG_DATA_DIRS"
  write_mimeapps '[Default Applications]' 'application/vnd.appimage=kept.desktop'
  omarchy-appimage-open --on
  [ -f "$MIME_PACKAGE" ]
  mode=$(stat -c '%a' -- "$MIME_PACKAGE")
  sum=$(sha256sum -- "$MIME_PACKAGE" | awk 'NR==1 { print $1 }')
  jq '.mimeSha = "abcd"' "$STATE" >"$TESTROOT/state.json"
  mv -f -- "$TESTROOT/state.json" "$STATE"
  run omarchy-appimage-open --off
  [ "$status" -eq 0 ]
  [ -f "$MIME_PACKAGE" ]
  [ "$(stat -c '%a' -- "$MIME_PACKAGE")" = "$mode" ]
  [ "$(sha256sum -- "$MIME_PACKAGE" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ ! -e "$HANDLER" ]
  [ "$(mime_default)" = "kept.desktop" ]
  [ ! -e "$STATE" ]
  [[ $output == *"Left the file in place: no recorded checksum. Delete $MIME_PACKAGE yourself if you no longer need it."* ]]
}

@test "association: --on records a handler checksum and refreshes when it still matches" {
  local sha again file_sha
  write_mimeapps '[Default Applications]' 'application/vnd.appimage=kept.desktop'
  omarchy-appimage-open --on
  assert_handler_file
  sha=$(jq -r '.handlerSha // ""' "$STATE")
  file_sha=$(sha256sum -- "$HANDLER" | awk 'NR==1 { print $1 }')
  [[ $sha =~ ^[0-9a-f]{64}$ ]]
  [ "$sha" = "$file_sha" ]
  [ "$(mime_default)" = "07dcolem-appimages-open.desktop" ]

  omarchy-appimage-open --on
  assert_handler_file
  again=$(jq -r '.handlerSha // ""' "$STATE")
  file_sha=$(sha256sum -- "$HANDLER" | awk 'NR==1 { print $1 }')
  [[ $again =~ ^[0-9a-f]{64}$ ]]
  [ "$again" = "$file_sha" ]
  [ "$(mime_default)" = "07dcolem-appimages-open.desktop" ]
  [ "$(jq -r .previous "$STATE")" = "kept.desktop" ]
}

@test "association: --on leaves a handler that has no recorded checksum" {
  local mode sum state_sum apps_sum
  write_mimeapps '[Default Applications]' 'application/vnd.appimage=kept.desktop'
  omarchy-appimage-open --on
  assert_handler_file
  jq 'del(.handlerSha)' "$STATE" >"$TESTROOT/state.json"
  mv -f -- "$TESTROOT/state.json" "$STATE"
  mode=$(stat -c '%a' -- "$HANDLER")
  sum=$(sha256sum -- "$HANDLER" | awk 'NR==1 { print $1 }')
  state_sum=$(sha256sum -- "$STATE" | awk 'NR==1 { print $1 }')
  apps_sum=$(sha256sum -- "$MIMEAPPS" | awk 'NR==1 { print $1 }')
  : >"$STUB_LOG"
  run omarchy-appimage-open --on
  [ "$status" -ne 0 ]
  [ "$(stat -c '%a' -- "$HANDLER")" = "$mode" ]
  [ "$(sha256sum -- "$HANDLER" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ "$(sha256sum -- "$STATE" | awk 'NR==1 { print $1 }')" = "$state_sum" ]
  [ "$(sha256sum -- "$MIMEAPPS" | awk 'NR==1 { print $1 }')" = "$apps_sum" ]
  [ "$(mime_default)" = "07dcolem-appimages-open.desktop" ]
  [ -z "$(jq -r '.handlerSha // ""' "$STATE")" ]
  ! stub_called update-desktop-database
  [[ $output == *"Left the file in place: this file has no recorded checksum. Delete $HANDLER yourself if you want to turn the association on again."* ]]
  [[ $output != *"no longer need it"* ]]
}

@test "association: --on leaves a handler whose checksum is malformed" {
  local mode sum state_sum apps_sum
  write_mimeapps '[Default Applications]' 'application/vnd.appimage=kept.desktop'
  omarchy-appimage-open --on
  assert_handler_file
  jq '.handlerSha = "ABCD"' "$STATE" >"$TESTROOT/state.json"
  mv -f -- "$TESTROOT/state.json" "$STATE"
  mode=$(stat -c '%a' -- "$HANDLER")
  sum=$(sha256sum -- "$HANDLER" | awk 'NR==1 { print $1 }')
  state_sum=$(sha256sum -- "$STATE" | awk 'NR==1 { print $1 }')
  apps_sum=$(sha256sum -- "$MIMEAPPS" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-open --on
  [ "$status" -ne 0 ]
  [ "$(stat -c '%a' -- "$HANDLER")" = "$mode" ]
  [ "$(sha256sum -- "$HANDLER" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ "$(sha256sum -- "$STATE" | awk 'NR==1 { print $1 }')" = "$state_sum" ]
  [ "$(sha256sum -- "$MIMEAPPS" | awk 'NR==1 { print $1 }')" = "$apps_sum" ]
  [ "$(mime_default)" = "07dcolem-appimages-open.desktop" ]
  [ "$(jq -r .handlerSha "$STATE")" = "ABCD" ]
  [[ $output == *"Left the file in place: this file has no recorded checksum. Delete $HANDLER yourself if you want to turn the association on again."* ]]
}

@test "association: --on leaves a handler whose bytes changed" {
  local mode sum state_sum apps_sum
  write_mimeapps '[Default Applications]' 'application/vnd.appimage=kept.desktop'
  omarchy-appimage-open --on
  assert_handler_file
  printf 'user-note\n' >>"$HANDLER"
  chmod 640 "$HANDLER"
  mode=$(stat -c '%a' -- "$HANDLER")
  sum=$(sha256sum -- "$HANDLER" | awk 'NR==1 { print $1 }')
  state_sum=$(sha256sum -- "$STATE" | awk 'NR==1 { print $1 }')
  apps_sum=$(sha256sum -- "$MIMEAPPS" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-open --on
  [ "$status" -ne 0 ]
  [ "$(stat -c '%a' -- "$HANDLER")" = "$mode" ]
  [ "$(sha256sum -- "$HANDLER" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ "$(sha256sum -- "$STATE" | awk 'NR==1 { print $1 }')" = "$state_sum" ]
  [ "$(sha256sum -- "$MIMEAPPS" | awk 'NR==1 { print $1 }')" = "$apps_sum" ]
  [ "$(mime_default)" = "07dcolem-appimages-open.desktop" ]
  grep -qx 'user-note' "$HANDLER"
  [[ $output == *"Left the file in place: it changed since install. Delete $HANDLER yourself if you want to turn the association on again."* ]]
  [[ $output != *"no longer need it"* ]]
}

@test "association: --on does not overwrite a mime package already at that path" {
  local mode sum mime_sha
  export XDG_DATA_DIRS="$TESTROOT/empty-share"
  mkdir -p "$XDG_DATA_DIRS"
  write_mimeapps '[Default Applications]' 'application/vnd.appimage=kept.desktop'
  omarchy-appimage-open --on
  [ -f "$MIME_PACKAGE" ]
  mime_sha=$(jq -r '.mimeSha // ""' "$STATE")
  [[ $mime_sha =~ ^[0-9a-f]{64}$ ]]
  [ "$mime_sha" = "$(sha256sum -- "$MIME_PACKAGE" | awk 'NR==1 { print $1 }')" ]
  # A later --on that is not already the default still installs the handler,
  # and still does not replace a package that is already there.
  write_mimeapps '[Default Applications]' 'application/vnd.appimage=other.desktop'
  chmod 640 "$MIME_PACKAGE"
  mode=$(stat -c '%a' -- "$MIME_PACKAGE")
  sum=$(sha256sum -- "$MIME_PACKAGE" | awk 'NR==1 { print $1 }')
  omarchy-appimage-open --on
  [ "$(stat -c '%a' -- "$MIME_PACKAGE")" = "$mode" ]
  [ "$(sha256sum -- "$MIME_PACKAGE" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ "$(jq -r .mimeSha "$STATE")" = "$mime_sha" ]
  [ "$(mime_default)" = "07dcolem-appimages-open.desktop" ]
  assert_handler_file
}

# Runs the real ln, then drops read permission on one published path so the
# checksum of those bytes cannot be opened. Not a switch in the association script.
drop_read_on_ln() {
  local match="$1" dir="$TESTROOT/open-hashfail-bin"
  mkdir -p "$dir"
  cat >"$dir/ln" <<EOF
#!/bin/bash
status=0
/usr/bin/ln "\$@" || status=\$?
if [[ \$status -eq 0 ]]; then
  dest="\${@: -1}"
  case "\$dest" in
  "$match") chmod 0 -- "\$dest" ;;
  esac
fi
exit "\$status"
EOF
  chmod +x "$dir/ln"
  printf '%s' "$dir"
}

@test "association: --on stops when the handler checksum cannot be recorded" {
  local dir
  write_mimeapps '[Default Applications]' 'application/vnd.appimage=kept.desktop'
  dir=$(drop_read_on_ln "$HANDLER")
  run env PATH="$dir:$PATH" omarchy-appimage-open --on
  [ "$status" -eq 1 ]
  [[ $output == *"Could not record a checksum of the handler."* ]]
  [ -e "$HANDLER" ]
  [ ! -e "$STATE" ]
  [ "$(mime_default)" = "kept.desktop" ]
  run omarchy-appimage-open --off
  [ "$status" -eq 0 ]
  [ -e "$HANDLER" ]
}

@test "association: --on stops when the mime package checksum cannot be recorded" {
  local dir
  export XDG_DATA_DIRS="$TESTROOT/empty-share"
  mkdir -p "$XDG_DATA_DIRS"
  write_mimeapps '[Default Applications]' 'text/plain=editor.desktop'
  dir=$(drop_read_on_ln "$MIME_PACKAGE")
  run env PATH="$dir:$PATH" omarchy-appimage-open --on
  [ "$status" -eq 1 ]
  [[ $output == *"Could not record a checksum of the mime package."* ]]
  [ -e "$MIME_PACKAGE" ]
  [ ! -e "$HANDLER" ]
  [ ! -e "$STATE" ]
  [ -z "$(mime_default)" ]
  run omarchy-appimage-open --off
  [ "$status" -eq 0 ]
  [ -e "$MIME_PACKAGE" ]
}
