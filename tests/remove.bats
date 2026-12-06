#!/usr/bin/env bats

load helpers/harness

setup() { harness_setup; }
teardown() { harness_teardown; }

install_fixture() {
  local file="${1:-Foo.AppImage}" name="${2:-Foo}"
  make_appimage "$HOME/Downloads/$file" --name "$name"
  omarchy-appimage-install "$HOME/Downloads/$file" >/dev/null
}

@test "remove: --drop-duplicates hides our shortcut and keeps the installed app" {
  install_fixture Foo.AppImage "Foo"
  cat >"$DESKTOP_DIR/foo-own.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Foo
Exec=$APPS_DIR/Foo.AppImage %U
EOF
  cat >"$DESKTOP_DIR/not-foo.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Not Foo
Exec=$APPS_DIR/Foo.AppImage.backup %U
EOF
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [[ $output == *"Hid the shortcut for Foo. It stays in this list."* ]]
  [ -e "$DESKTOP_DIR/Foo.desktop" ]
  grep -qx 'NoDisplay=true' "$DESKTOP_DIR/Foo.desktop"
  grep -qx 'X-AppImage-Suppressed=duplicate' "$DESKTOP_DIR/Foo.desktop"
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [ -e "$DESKTOP_DIR/foo-own.desktop" ]
  [ -e "$DESKTOP_DIR/not-foo.desktop" ]
  [ -n "$(find "$ICON_BASE" -type f -name 'foo.*')" ]
  [ ! -e "$HOME/pwned" ]
  run omarchy-appimage-list
  [ "$status" -eq 0 ]
  [[ $output == *'"name":"Foo"'* ]]
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  grep -qx 'NoDisplay=true' "$DESKTOP_DIR/Foo.desktop"
}

@test "remove: --drop-duplicates ignores a launcher that is the only shortcut" {
  install_fixture Foo.AppImage "Foo"
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -e "$APPS_DIR/Foo.AppImage" ]
}

@test "remove: --drop-duplicates matches a quoted path and does not run an Exec line" {
  install_fixture "My App.AppImage" "My App"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' "Exec=\"$APPS_DIR/My App.AppImage\" %U" >"$DESKTOP_DIR/own.desktop"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Exec=$(touch '"$HOME"'/pwned)' >"$DESKTOP_DIR/trap.desktop"
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [[ $output == *"Hid the shortcut for My App. It stays in this list."* ]]
  [ -e "$DESKTOP_DIR/My App.desktop" ]
  grep -qx 'NoDisplay=true' "$DESKTOP_DIR/My App.desktop"
  [ -e "$APPS_DIR/My App.AppImage" ]
  [ -e "$DESKTOP_DIR/own.desktop" ]
  [ -e "$DESKTOP_DIR/trap.desktop" ]
  [ ! -e "$HOME/pwned" ]
  run omarchy-appimage-list
  [ "$status" -eq 0 ]
  [[ $output == *'"name":"My App"'* ]]
}

@test "remove: --drop-duplicates keeps a desktop action on the hidden launcher" {
  install_fixture Foo.AppImage "Foo"
  printf '\n%s\n' '[Desktop Action Extra]' 'Name=Extra' 'Exec=true' >>"$DESKTOP_DIR/Foo.desktop"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' "Exec=$APPS_DIR/Foo.AppImage" >"$DESKTOP_DIR/own.desktop"
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  grep -qx 'NoDisplay=true' "$DESKTOP_DIR/Foo.desktop"
  grep -qx '\[Desktop Action Extra\]' "$DESKTOP_DIR/Foo.desktop"
  grep -qx 'Name=Extra' "$DESKTOP_DIR/Foo.desktop"
  awk '
    /^\[Desktop Entry\]$/ { entry = 1; next }
    /^\[/ { entry = 0 }
    entry && $0 == "NoDisplay=true" { found = 1 }
    END { exit found ? 0 : 1 }
  ' "$DESKTOP_DIR/Foo.desktop"
  run omarchy-appimage-list
  [[ $output == *'"name":"Foo"'* ]]
}

@test "remove: --drop-duplicates ignores a hidden handler that names the payload" {
  install_fixture Foo.AppImage "Foo"
  cat >"$DESKTOP_DIR/foo-handler.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Foo Handler
NoDisplay=true
Exec=$APPS_DIR/Foo.AppImage %U
EOF
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ -e "$DESKTOP_DIR/Foo.desktop" ]
  ! grep -q '^NoDisplay=' "$DESKTOP_DIR/Foo.desktop"
  run omarchy-appimage-list
  [[ $output == *'"name":"Foo"'* ]]
}

@test "remove: --drop-duplicates hides our shortcut when a foreign Exec is a symlink to the payload" {
  local link mode sum own
  install_fixture Foo.AppImage "Foo"
  mkdir -p "$HOME/.local/share/foo-app"
  link="$HOME/.local/share/foo-app/appimage"
  ln -s "$APPS_DIR/Foo.AppImage" "$link"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Foo' \
    "Exec=$link %U" >"$DESKTOP_DIR/foo-own.desktop"
  own=$(cat "$DESKTOP_DIR/foo-own.desktop")
  mode=$(stat -c '%a' -- "$APPS_DIR/Foo.AppImage")
  sum=$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [[ $output == *"Hid the shortcut for Foo. It stays in this list."* ]]
  [ -f "$DESKTOP_DIR/Foo.desktop" ]
  [ ! -L "$DESKTOP_DIR/Foo.desktop" ]
  grep -qx 'NoDisplay=true' "$DESKTOP_DIR/Foo.desktop"
  grep -qx 'X-AppImage-Suppressed=duplicate' "$DESKTOP_DIR/Foo.desktop"
  [ "$(cat "$DESKTOP_DIR/foo-own.desktop")" = "$own" ]
  [ -L "$link" ]
  [ "$(readlink "$link")" = "$APPS_DIR/Foo.AppImage" ]
  [ -f "$APPS_DIR/Foo.AppImage" ]
  [ ! -L "$APPS_DIR/Foo.AppImage" ]
  [ "$(stat -c '%a' -- "$APPS_DIR/Foo.AppImage")" = "$mode" ]
  [ "$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ -n "$(find "$ICON_BASE" -type f -name 'foo.*')" ]
  run omarchy-appimage-list
  [ "$status" -eq 0 ]
  [[ $output == *'"name":"Foo"'* ]]
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  grep -qx 'NoDisplay=true' "$DESKTOP_DIR/Foo.desktop"
}

@test "remove: --drop-duplicates hides our shortcut when a foreign TryExec is a symlink to the payload" {
  local link own
  install_fixture Foo.AppImage "Foo"
  mkdir -p "$HOME/.local/share/foo-app"
  link="$HOME/.local/share/foo-app/appimage"
  ln -s "$APPS_DIR/Foo.AppImage" "$link"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Foo' \
    'Exec=true' "TryExec=$link" >"$DESKTOP_DIR/foo-own.desktop"
  own=$(cat "$DESKTOP_DIR/foo-own.desktop")
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [[ $output == *"Hid the shortcut for Foo. It stays in this list."* ]]
  grep -qx 'NoDisplay=true' "$DESKTOP_DIR/Foo.desktop"
  grep -qx 'X-AppImage-Suppressed=duplicate' "$DESKTOP_DIR/Foo.desktop"
  [ "$(cat "$DESKTOP_DIR/foo-own.desktop")" = "$own" ]
  [ -L "$link" ]
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [ -n "$(find "$ICON_BASE" -type f -name 'foo.*')" ]
  run omarchy-appimage-list
  [[ $output == *'"name":"Foo"'* ]]
}

@test "remove: --drop-duplicates matches a quoted symlink path and does not run an Exec line" {
  local link own
  install_fixture "My App.AppImage" "My App"
  mkdir -p "$HOME/.local/share/foo app"
  link="$HOME/.local/share/foo app/appimage"
  ln -s "$APPS_DIR/My App.AppImage" "$link"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' "Exec=\"$link\" %U" >"$DESKTOP_DIR/own.desktop"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Exec=$(touch '"$HOME"'/pwned)' >"$DESKTOP_DIR/trap.desktop"
  own=$(cat "$DESKTOP_DIR/own.desktop")
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [[ $output == *"Hid the shortcut for My App. It stays in this list."* ]]
  grep -qx 'NoDisplay=true' "$DESKTOP_DIR/My App.desktop"
  grep -qx 'X-AppImage-Suppressed=duplicate' "$DESKTOP_DIR/My App.desktop"
  [ "$(cat "$DESKTOP_DIR/own.desktop")" = "$own" ]
  [ -e "$APPS_DIR/My App.AppImage" ]
  [ -e "$DESKTOP_DIR/trap.desktop" ]
  [ ! -e "$HOME/pwned" ]
  run omarchy-appimage-list
  [[ $output == *'"name":"My App"'* ]]
}

@test "remove: --drop-duplicates treats a ~/ and a \$HOME symlink Exec as the same payload" {
  local link
  install_fixture Foo.AppImage "Foo"
  mkdir -p "$HOME/.local/share/foo-app"
  link="$HOME/.local/share/foo-app/appimage"
  ln -s "$APPS_DIR/Foo.AppImage" "$link"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Foo' \
    'Exec=~/.local/share/foo-app/appimage %U' >"$DESKTOP_DIR/foo-own.desktop"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' \
    'Exec=$HOME/$(touch '"$HOME"'/pwned)' >"$DESKTOP_DIR/trap.desktop"
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [[ $output == *"Hid the shortcut for Foo. It stays in this list."* ]]
  grep -qx 'NoDisplay=true' "$DESKTOP_DIR/Foo.desktop"
  [ ! -e "$HOME/pwned" ]
  rm -f "$DESKTOP_DIR/foo-own.desktop"
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [[ $output == *"Restored the shortcut for Foo."* ]]
  ! grep -q '^NoDisplay=' "$DESKTOP_DIR/Foo.desktop"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Foo' \
    'Exec=$HOME/.local/share/foo-app/appimage %U' >"$DESKTOP_DIR/foo-own.desktop"
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [[ $output == *"Hid the shortcut for Foo. It stays in this list."* ]]
  grep -qx 'NoDisplay=true' "$DESKTOP_DIR/Foo.desktop"
  grep -qx 'X-AppImage-Suppressed=duplicate' "$DESKTOP_DIR/Foo.desktop"
  [ ! -e "$HOME/pwned" ]
  [ -L "$link" ]
  [ "$(readlink "$link")" = "$APPS_DIR/Foo.AppImage" ]
  [ -e "$APPS_DIR/Foo.AppImage" ]
}

@test "remove: --drop-duplicates does not hide our shortcut when the symlink names a different file" {
  local link own
  install_fixture Foo.AppImage "Foo"
  mkdir -p "$HOME/.local/share/foo-app"
  link="$HOME/.local/share/foo-app/appimage"
  printf 'other\n' >"$HOME/.local/share/foo-app/other"
  ln -s "$HOME/.local/share/foo-app/other" "$link"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Other' \
    "Exec=$link %U" >"$DESKTOP_DIR/foo-own.desktop"
  own=$(cat "$DESKTOP_DIR/foo-own.desktop")
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  ! grep -q '^NoDisplay=' "$DESKTOP_DIR/Foo.desktop"
  ! grep -q '^X-AppImage-Suppressed=' "$DESKTOP_DIR/Foo.desktop"
  [ "$(cat "$DESKTOP_DIR/foo-own.desktop")" = "$own" ]
  [ "$(readlink "$link")" = "$HOME/.local/share/foo-app/other" ]
  [ "$(cat "$HOME/.local/share/foo-app/other")" = "other" ]
  [ -e "$APPS_DIR/Foo.AppImage" ]
}

@test "remove: --drop-duplicates does not hide our shortcut when the symlink is dangling" {
  local link own
  install_fixture Foo.AppImage "Foo"
  mkdir -p "$HOME/.local/share/foo-app"
  link="$HOME/.local/share/foo-app/appimage"
  ln -s "$HOME/.local/share/foo-app/missing" "$link"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Missing' \
    "Exec=$link %U" >"$DESKTOP_DIR/foo-own.desktop"
  own=$(cat "$DESKTOP_DIR/foo-own.desktop")
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  ! grep -q '^NoDisplay=' "$DESKTOP_DIR/Foo.desktop"
  ! grep -q '^X-AppImage-Suppressed=' "$DESKTOP_DIR/Foo.desktop"
  [ "$(cat "$DESKTOP_DIR/foo-own.desktop")" = "$own" ]
  [ -L "$link" ]
  [ ! -e "$link" ]
  [ ! -e "$HOME/.local/share/foo-app/missing" ]
  [ -e "$APPS_DIR/Foo.AppImage" ]
}

@test "remove: --drop-duplicates does not hide our shortcut when the symlink names a directory" {
  local link
  install_fixture Foo.AppImage "Foo"
  mkdir -p "$HOME/.local/share/foo-app/dir"
  link="$HOME/.local/share/foo-app/appimage"
  ln -s "$HOME/.local/share/foo-app/dir" "$link"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Dir' \
    "Exec=$link %U" >"$DESKTOP_DIR/foo-own.desktop"
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  ! grep -q '^NoDisplay=' "$DESKTOP_DIR/Foo.desktop"
  [ -d "$HOME/.local/share/foo-app/dir" ]
  [ -e "$APPS_DIR/Foo.AppImage" ]
}

@test "remove: --drop-duplicates ignores a hidden symlink that names the payload" {
  local link nodisplay hidden
  install_fixture Foo.AppImage "Foo"
  mkdir -p "$HOME/.local/share/foo-app"
  link="$HOME/.local/share/foo-app/appimage"
  ln -s "$APPS_DIR/Foo.AppImage" "$link"
  cat >"$DESKTOP_DIR/foo-nodisplay.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Foo Handler
NoDisplay=true
Exec=$link %U
EOF
  cat >"$DESKTOP_DIR/foo-hidden.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Foo Hidden
Hidden=true
Exec=$link %U
EOF
  nodisplay=$(cat "$DESKTOP_DIR/foo-nodisplay.desktop")
  hidden=$(cat "$DESKTOP_DIR/foo-hidden.desktop")
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  ! grep -q '^NoDisplay=' "$DESKTOP_DIR/Foo.desktop"
  ! grep -q '^X-AppImage-Suppressed=' "$DESKTOP_DIR/Foo.desktop"
  [ "$(cat "$DESKTOP_DIR/foo-nodisplay.desktop")" = "$nodisplay" ]
  [ "$(cat "$DESKTOP_DIR/foo-hidden.desktop")" = "$hidden" ]
  [ -e "$APPS_DIR/Foo.AppImage" ]
  run omarchy-appimage-list
  [[ $output == *'"name":"Foo"'* ]]
}

@test "remove: --drop-duplicates does not hide our shortcut when the Exec path is relative" {
  install_fixture Foo.AppImage "Foo"
  mkdir -p "$HOME/.local/share/foo-app"
  ln -s "$APPS_DIR/Foo.AppImage" "$HOME/.local/share/foo-app/appimage"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Foo' \
    'Exec=appimage %U' >"$DESKTOP_DIR/foo-own.desktop"
  run env -C "$HOME/.local/share/foo-app" omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  ! grep -q '^NoDisplay=' "$DESKTOP_DIR/Foo.desktop"
  [ -e "$APPS_DIR/Foo.AppImage" ]
}

@test "remove: --drop-duplicates restores our shortcut when the other one is gone" {
  install_fixture Foo.AppImage "Foo"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Foo' "Exec=$APPS_DIR/Foo.AppImage" >"$DESKTOP_DIR/foo-own.desktop"
  omarchy-appimage-remove --drop-duplicates
  grep -qx 'NoDisplay=true' "$DESKTOP_DIR/Foo.desktop"
  rm -f "$DESKTOP_DIR/foo-own.desktop"
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [[ $output == *"Restored the shortcut for Foo."* ]]
  ! grep -q '^NoDisplay=' "$DESKTOP_DIR/Foo.desktop"
  ! grep -q '^X-AppImage-Suppressed=' "$DESKTOP_DIR/Foo.desktop"
  run omarchy-appimage-list
  [[ $output == *'"name":"Foo"'* ]]
}

@test "remove: --show-shortcuts restores our shortcut while the app's own stays" {
  install_fixture Foo.AppImage "Foo"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Own Foo' "Exec=$APPS_DIR/Foo.AppImage" >"$DESKTOP_DIR/foo-own.desktop"
  omarchy-appimage-remove --drop-duplicates
  run omarchy-appimage-remove --show-shortcuts
  [ "$status" -eq 0 ]
  [[ $output == *"Restored the shortcut for Foo."* ]]
  ! grep -q '^NoDisplay=' "$DESKTOP_DIR/Foo.desktop"
  [ -e "$DESKTOP_DIR/foo-own.desktop" ]
  [ -e "$APPS_DIR/Foo.AppImage" ]
  run omarchy-appimage-list
  [[ $output == *'"name":"Foo"'* ]]
}

@test "remove: --show-shortcuts leaves a NoDisplay line it did not add" {
  install_fixture Foo.AppImage "Foo"
  printf '\n%s\n' 'NoDisplay=true' >>"$DESKTOP_DIR/Foo.desktop"
  run omarchy-appimage-remove --show-shortcuts
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  grep -qx 'NoDisplay=true' "$DESKTOP_DIR/Foo.desktop"
}

@test "remove: --drop-duplicates refuses to combine with a name" {
  run omarchy-appimage-remove --drop-duplicates --keep-file Foo
  [ "$status" -eq 2 ]
  [[ $output == *"Could not check shortcuts."* ]]
  run omarchy-appimage-remove --show-shortcuts --drop-duplicates
  [ "$status" -eq 2 ]
  run omarchy-appimage-remove --show-shortcuts Foo
  [ "$status" -eq 2 ]
}

@test "remove: deletes launcher, icon and payload together" {
  local icon_sha payload_sha
  install_fixture Foo.AppImage "Foo"
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)" = "$ICONS_DIR/foo.png" ]
  icon_sha=$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon-SHA256)
  payload_sha=$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Payload-SHA256)
  [[ $icon_sha =~ ^[0-9a-f]{64}$ ]]
  [[ $payload_sha =~ ^[0-9a-f]{64}$ ]]
  [ "$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')" = "$icon_sha" ]
  [ "$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$payload_sha" ]
  run omarchy-appimage-remove "Foo"
  [ "$status" -eq 0 ]

  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ ! -e "$APPS_DIR/Foo.AppImage" ]
  [ -z "$(ls -A "$ICONS_DIR")" ]
  [[ $output != *"no recorded icon"* ]]
  [[ $output != *"no recorded checksum"* ]]
  [[ $output != *"it changed since install"* ]]
}

@test "remove: --keep-file preserves the payload only, in either argument order" {
  install_fixture Foo.AppImage "Foo"
  omarchy-appimage-remove --keep-file "Foo"
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  rm -f "$APPS_DIR/Foo.AppImage"

  install_fixture Bar.AppImage "Bar"
  omarchy-appimage-remove "Bar" --keep-file
  [ -e "$APPS_DIR/Bar.AppImage" ]
  [ ! -e "$DESKTOP_DIR/Bar.desktop" ]
}

@test "remove: payload path with metacharacters round-trips and is deleted" {
  nasty='We"ird $ubuntu `x` 100% App.AppImage'
  install_fixture "$nasty" "Nasty"
  [ -e "$APPS_DIR/$nasty" ]

  omarchy-appimage-remove "Nasty"
  [ ! -e "$APPS_DIR/$nasty" ]
  [ -z "$(ls -A "$APPS_DIR")" ]
}

@test "remove: the picker lists only AppImage launchers" {
  install_fixture Foo.AppImage "Foo"
  cat >"$DESKTOP_DIR/A Web App.desktop" <<'DESK'
[Desktop Entry]
Name=A Web App
Exec=omarchy-launch-webapp "https://example.com"
Type=Application
DESK

  MENU_SELECT_CHOICE="Foo" omarchy-appimage-remove
  offered=$(stub_log_for omarchy-menu-select)
  [[ $offered == *"Foo"* ]]
  [[ $offered != *"A Web App"* ]]
  [ -e "$DESKTOP_DIR/A Web App.desktop" ]
}

@test "remove: exits non-zero with a message when nothing is installed" {
  run omarchy-appimage-remove
  [ "$status" -ne 0 ]
  [[ $output == *"No AppImages to remove"* ]]
}

@test "remove: a launcher whose payload is already gone is still cleaned up" {
  install_fixture Foo.AppImage "Foo"
  rm -f "$APPS_DIR/Foo.AppImage"

  run omarchy-appimage-remove "Foo"
  [ "$status" -eq 0 ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -z "$(ls -A "$ICONS_DIR")" ]
}

@test "remove: notifies by default and stays quiet when suppressed" {
  install_fixture Foo.AppImage "Foo"
  omarchy-appimage-remove "Foo"
  stub_called omarchy-notification-send

  : >"$STUB_LOG"
  install_fixture Bar.AppImage "Bar"
  OMARCHY_REMOVE_NOTIFY=false omarchy-appimage-remove "Bar"
  run stub_called omarchy-notification-send
  [ "$status" -ne 0 ]
}

@test "remove: refreshes the desktop database" {
  install_fixture Foo.AppImage "Foo"
  : >"$STUB_LOG"
  omarchy-appimage-remove "Foo"
  stub_called update-desktop-database
}

@test "remove: sweeps icons out of whatever hicolor size they landed in" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --icon-128
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage" >/dev/null
  [ -f "$ICON_BASE/128x128/apps/foo.png" ]

  omarchy-appimage-remove "Foo"
  [ ! -e "$ICON_BASE/128x128/apps/foo.png" ]
  run find "$ICON_BASE" -name 'foo.*' -type f
  [ -z "$output" ]
}

@test "remove: reads the payload from its own key, not from Exec" {
  install_fixture Foo.AppImage "Foo"

  # Corrupt the Exec path. Removal must still find and delete the payload,
  # which it can only do by reading X-AppImage-Payload.
  sed -i 's|^Exec=.*|Exec=omarchy-launch-appimage "/nonexistent/Decoy.AppImage"|' \
    "$DESKTOP_DIR/Foo.desktop"

  omarchy-appimage-remove "Foo"
  [ ! -e "$APPS_DIR/Foo.AppImage" ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
}

@test "remove: a launcher with no recorded icon keeps a same-name icon" {
  local mode sum
  install_fixture Foo.AppImage "Foo"
  # A launcher as an older version of this tool would have written it: the
  # Exec marker, no payload key, and no recorded icon path.
  sed -i '/^X-AppImage-Payload=/d; /^X-AppImage-Icon=/d' "$DESKTOP_DIR/Foo.desktop"
  mode=$(stat -c '%a' -- "$ICONS_DIR/foo.png")
  sum=$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')

  run omarchy-appimage-remove "Foo"
  [ "$status" -eq 0 ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -f "$ICONS_DIR/foo.png" ]
  [ "$(stat -c '%a' -- "$ICONS_DIR/foo.png")" = "$mode" ]
  [ "$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [[ $output == *"Left the icon in place: this launcher has no recorded icon."* ]]
  # The payload cannot be located without the key, so it is left behind.
  [ -e "$APPS_DIR/Foo.AppImage" ]
}

point_payload() {
  local desktop=$1 path=$2
  sed -i "s|^X-AppImage-Payload=.*|X-AppImage-Payload=${path}|" "$desktop"
}

assert_launcher_gone() {
  [ "$status" -eq 0 ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ ! -L "$DESKTOP_DIR/Foo.desktop" ]
  [ -z "$(find "$ICON_BASE" -type f -name 'foo.*')" ]
}

@test "remove: keeps a payload outside Applications and still removes the launcher" {
  local outside
  install_fixture Foo.AppImage "Foo"
  outside="$TESTROOT/kept.AppImage"
  mv "$APPS_DIR/Foo.AppImage" "$outside"
  point_payload "$DESKTOP_DIR/Foo.desktop" "$outside"
  run omarchy-appimage-remove "Foo"
  assert_launcher_gone
  [ -e "$outside" ]
  [[ $output == *"Kept the previous payload $outside: it is outside Applications"* ]]
}

@test "remove: keeps a payload in a subdirectory of Applications" {
  local nested
  install_fixture Foo.AppImage "Foo"
  nested="$APPS_DIR/nested/Foo.AppImage"
  mkdir -p "$APPS_DIR/nested"
  mv "$APPS_DIR/Foo.AppImage" "$nested"
  point_payload "$DESKTOP_DIR/Foo.desktop" "$nested"
  run omarchy-appimage-remove "Foo"
  assert_launcher_gone
  [ -e "$nested" ]
  [[ $output == *"it is outside Applications"* ]]
}

@test "remove: keeps a symlink payload and does not touch its target" {
  local link target mode
  install_fixture Foo.AppImage "Foo"
  target="$TESTROOT/payload-target"
  link="$APPS_DIR/linked.AppImage"
  printf 'target-bytes\n' >"$target"
  chmod 600 "$target"
  mode=$(stat -c '%a' -- "$target")
  ln -s "$target" "$link"
  point_payload "$DESKTOP_DIR/Foo.desktop" "$link"
  run omarchy-appimage-remove "Foo"
  assert_launcher_gone
  [ -L "$link" ]
  [ "$(readlink "$link")" = "$target" ]
  [ "$(cat "$target")" = "target-bytes" ]
  [ "$(stat -c '%a' -- "$target")" = "$mode" ]
  [[ $output == *"it is outside Applications"* ]]
}

@test "remove: keeps a payload another launcher names in Exec" {
  install_fixture Foo.AppImage "Foo"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' "Exec=$APPS_DIR/Foo.AppImage %U" \
    >"$DESKTOP_DIR/other.desktop"
  run omarchy-appimage-remove "Foo"
  assert_launcher_gone
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [ -e "$DESKTOP_DIR/other.desktop" ]
  [[ $output == *"another launcher still uses it"* ]]
}

@test "remove: keeps a payload another launcher names in TryExec" {
  install_fixture Foo.AppImage "Foo"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' "TryExec=$APPS_DIR/Foo.AppImage" \
    >"$DESKTOP_DIR/other.desktop"
  run omarchy-appimage-remove "Foo"
  assert_launcher_gone
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [[ $output == *"another launcher still uses it"* ]]
}

@test "remove: keeps a payload another launcher names through a symlink Exec" {
  local link
  install_fixture Foo.AppImage "Foo"
  mkdir -p "$HOME/.local/share/foo-app"
  link="$HOME/.local/share/foo-app/appimage"
  ln -s "$APPS_DIR/Foo.AppImage" "$link"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' "Exec=$link %U" \
    >"$DESKTOP_DIR/other.desktop"
  run omarchy-appimage-remove "Foo"
  assert_launcher_gone
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [ ! -L "$APPS_DIR/Foo.AppImage" ]
  [ -L "$link" ]
  [ "$(readlink "$link")" = "$APPS_DIR/Foo.AppImage" ]
  [ -e "$DESKTOP_DIR/other.desktop" ]
  [[ $output == *"another launcher still uses it"* ]]
}

@test "remove: keeps a payload another launcher names in X-AppImage-Payload" {
  install_fixture Foo.AppImage "Foo"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' "X-AppImage-Payload=$APPS_DIR/Foo.AppImage" \
    >"$DESKTOP_DIR/other.desktop"
  run omarchy-appimage-remove "Foo"
  assert_launcher_gone
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [[ $output == *"another launcher still uses it"* ]]
}

@test "remove: refuses a name containing .. or a slash and creates no lock" {
  printf 'secret\n' >"$TESTROOT/secret"
  run omarchy-appimage-remove '../Foo'
  [ "$status" -ne 0 ]
  [[ $output == *"no AppImage launcher named ../Foo"* ]]
  [ ! -e "$XDG_RUNTIME_DIR/omarchy-appimage-install.lock" ]
  [ ! -e "$APPS_DIR/.install.lock" ]
  [ "$(cat "$TESTROOT/secret")" = "secret" ]

  run omarchy-appimage-remove 'Foo/Bar'
  [ "$status" -ne 0 ]
  [[ $output == *"no AppImage launcher named Foo/Bar"* ]]
  [ ! -e "$XDG_RUNTIME_DIR/omarchy-appimage-install.lock" ]

  run omarchy-appimage-remove 'Foo..Bar'
  [ "$status" -ne 0 ]
  [[ $output == *"no AppImage launcher named Foo..Bar"* ]]
  [ ! -e "$XDG_RUNTIME_DIR/omarchy-appimage-install.lock" ]
  [ -z "$(ls -A "$DESKTOP_DIR")" ]
  [ -z "$(ls -A "$APPS_DIR")" ]
}

@test "remove: a foreign desktop name is left byte-identical" {
  local mode sum
  printf 'foreign-bytes\n' >"$DESKTOP_DIR/Notes.desktop"
  chmod 640 "$DESKTOP_DIR/Notes.desktop"
  mode=$(stat -c '%a' -- "$DESKTOP_DIR/Notes.desktop")
  sum=$(sha256sum -- "$DESKTOP_DIR/Notes.desktop" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-remove "Notes"
  [ "$status" -ne 0 ]
  [[ $output == *"no AppImage launcher named Notes"* ]]
  [ -f "$DESKTOP_DIR/Notes.desktop" ]
  [ ! -L "$DESKTOP_DIR/Notes.desktop" ]
  [ "$(stat -c '%a' -- "$DESKTOP_DIR/Notes.desktop")" = "$mode" ]
  [ "$(sha256sum -- "$DESKTOP_DIR/Notes.desktop" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ -z "$(ls -A "$APPS_DIR")" ]
  [ -z "$(find "$ICON_BASE" -name 'notes.*' -print -quit)" ]
}

@test "remove: a fifo desktop does not block removal of our launcher" {
  install_fixture Foo.AppImage "Foo"
  mkfifo "$DESKTOP_DIR/block.desktop"
  run timeout 5 omarchy-appimage-remove "Foo"
  [ "$status" -eq 0 ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  # The launcher is gone. A non-regular desktop file means the payload and
  # the recorded icon may still be in use, so both stay.
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [ -f "$ICONS_DIR/foo.png" ]
  [ -p "$DESKTOP_DIR/block.desktop" ]
  [[ $output == *"Kept the previous payload $APPS_DIR/Foo.AppImage: it may still be in use"* ]]
  [[ $output == *"Left the icon in place: it may still be in use"* ]]
}

@test "remove: removal and shortcut edits stop when the install lock is held" {
  local lock holder p1 p2 p3 s1 s2 s3 before i
  install_fixture Foo.AppImage "Foo"
  cp "$DESKTOP_DIR/Foo.desktop" "$TESTROOT/before-desktop"
  before=$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')
  lock="$XDG_RUNTIME_DIR/omarchy-appimage-install.lock"
  [ -f "$lock" ]
  [ "$(stat -c '%a' -- "$lock")" = "600" ]
  flock -x "$lock" -c 'sleep 45' &
  holder=$!
  for i in $(seq 1 50); do
    if ! flock -n "$lock" true; then
      break
    fi
    sleep 0.05
  done
  if flock -n "$lock" true; then
    kill "$holder" 2>/dev/null || true
    wait "$holder" 2>/dev/null || true
    echo "install lock was not held" >&2
    return 1
  fi
  omarchy-appimage-remove "Foo" >"$TESTROOT/rm.out" 2>&1 &
  p1=$!
  omarchy-appimage-remove --drop-duplicates >"$TESTROOT/hide.out" 2>&1 &
  p2=$!
  omarchy-appimage-remove --show-shortcuts >"$TESTROOT/show.out" 2>&1 &
  p3=$!
  s1=0
  s2=0
  s3=0
  wait "$p1" || s1=$?
  wait "$p2" || s2=$?
  wait "$p3" || s3=$?
  kill "$holder" 2>/dev/null || true
  wait "$holder" 2>/dev/null || true
  [ "$s1" -ne 0 ]
  [ "$s2" -ne 0 ]
  [ "$s3" -ne 0 ]
  [[ $(cat "$TESTROOT/rm.out") == *"Another install or removal is running."* ]]
  [[ $(cat "$TESTROOT/hide.out") == *"Another install or removal is running."* ]]
  [[ $(cat "$TESTROOT/show.out") == *"Another install or removal is running."* ]]
  cmp -s "$TESTROOT/before-desktop" "$DESKTOP_DIR/Foo.desktop"
  [ "$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$before" ]
  [ -n "$(find "$ICON_BASE" -type f -name 'foo.*')" ]
}

@test "remove: rewrite_launcher does not replace a launcher that became a symlink" {
  local dir sentinel
  install_fixture Foo.AppImage "Foo"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' "Exec=$APPS_DIR/Foo.AppImage" \
    >"$DESKTOP_DIR/own.desktop"
  sentinel="$TESTROOT/launcher-sentinel"
  cp "$DESKTOP_DIR/Foo.desktop" "$sentinel"
  dir="$TESTROOT/mktemp-bin"
  mkdir -p "$dir"
  cat >"$dir/mktemp" <<EOF
#!/bin/bash
if [[ \$* == *.appimage-desktop* ]]; then
  out=\$(/usr/bin/mktemp "\$@") || exit \$?
  rm -f -- "$DESKTOP_DIR/Foo.desktop"
  ln -s -- "$sentinel" "$DESKTOP_DIR/Foo.desktop"
  printf '%s\n' "\$out"
  exit 0
fi
exec /usr/bin/mktemp "\$@"
EOF
  chmod +x "$dir/mktemp"
  cp "$sentinel" "$TESTROOT/sentinel-before"
  run env PATH="$dir:$PATH" omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [ -L "$DESKTOP_DIR/Foo.desktop" ]
  [ "$(readlink "$DESKTOP_DIR/Foo.desktop")" = "$sentinel" ]
  cmp -s "$TESTROOT/sentinel-before" "$sentinel"
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [ -z "$(find "$DESKTOP_DIR" -name '.appimage-desktop.*' -print -quit)" ]
  ! grep -qx 'NoDisplay=true' "$sentinel"
}

restore_launcher_modes() {
  chmod u+rwx -- "$DESKTOP_DIR/locked.desktop" 2>/dev/null || true
  chmod u+rwx -- "$DESKTOP_DIR/locked-dir" 2>/dev/null || true
}

@test "remove: keeps the payload when another launcher is unreadable" {
  install_fixture Foo.AppImage "Foo"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' >"$DESKTOP_DIR/locked.desktop"
  chmod 000 "$DESKTOP_DIR/locked.desktop"
  run timeout 5 omarchy-appimage-remove "Foo"
  restore_launcher_modes
  [ "$status" -eq 0 ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [ -f "$ICONS_DIR/foo.png" ]
  [[ $output == *"Kept the previous payload $APPS_DIR/Foo.AppImage: it may still be in use"* ]]
}

@test "remove: keeps the payload when another launcher is oversized" {
  install_fixture Foo.AppImage "Foo"
  dd if=/dev/zero of="$DESKTOP_DIR/big.desktop" bs=65537 count=1 status=none
  run timeout 5 omarchy-appimage-remove "Foo"
  [ "$status" -eq 0 ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [[ $output == *"Kept the previous payload $APPS_DIR/Foo.AppImage: it may still be in use"* ]]
}

@test "remove: keeps the payload when another launcher is a symlink" {
  install_fixture Foo.AppImage "Foo"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' >"$DESKTOP_DIR/real-other.desktop"
  ln -s "$DESKTOP_DIR/real-other.desktop" "$DESKTOP_DIR/link.desktop"
  run timeout 5 omarchy-appimage-remove "Foo"
  [ "$status" -eq 0 ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [ -L "$DESKTOP_DIR/link.desktop" ]
  [[ $output == *"Kept the previous payload $APPS_DIR/Foo.AppImage: it may still be in use"* ]]
}

@test "remove: keeps the payload when the launcher directory cannot be listed" {
  install_fixture Foo.AppImage "Foo"
  mkdir -p "$DESKTOP_DIR/locked-dir"
  chmod 000 "$DESKTOP_DIR/locked-dir"
  run timeout 5 omarchy-appimage-remove "Foo"
  restore_launcher_modes
  [ "$status" -eq 0 ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [[ $output == *"Kept the previous payload $APPS_DIR/Foo.AppImage: it may still be in use"* ]]
}

# Functions only. The helper's argument loop starts at ARGS=() and is left out,
# so sourcing does not run a removal.
source_check_functions() {
  local src=$1
  local extract="$TESTROOT/check-fns.bash"
  if ! awk '/^ARGS=\(\)/ { found = 1; exit } { print } END { if (!found) exit 1 }' "$src" >"$extract"; then
    echo "could not extract helper functions from $src" >&2
    return 1
  fi
  # shellcheck disable=SC1090
  source "$extract"
}

foreign_exec() {
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Foreign' \
    "Exec=$1" >"$DESKTOP_DIR/foreign.desktop"
}

assert_shortcut_visible() {
  ! grep -q '^NoDisplay=' "$DESKTOP_DIR/Foo.desktop"
  ! grep -q '^X-AppImage-Suppressed=' "$DESKTOP_DIR/Foo.desktop"
}

@test "remove: a dangling symlink that names the payload keeps the file" {
  local link
  install_fixture Foo.AppImage "Foo"
  link="$APPS_DIR/Foo.AppImage.link"
  ln -s "$APPS_DIR/missing/Foo.AppImage" "$link"
  foreign_exec "$link %U"
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  assert_shortcut_visible
  [ -L "$link" ]
  [ ! -e "$link" ]
  run omarchy-appimage-remove "Foo"
  assert_launcher_gone
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [ ! -L "$APPS_DIR/Foo.AppImage" ]
  [ -e "$DESKTOP_DIR/foreign.desktop" ]
  [ -L "$link" ]
  [[ $output == *"Kept the previous payload $APPS_DIR/Foo.AppImage: it may still be in use"* ]]
  [[ $output != *"another launcher still uses it"* ]]
}

# A finished walk of this symlink names the payload. Status 2 is what a failed
# or timed-out /usr/bin/readlink returns. The shipped check calls that binary
# under /usr/bin/timeout, and this test cannot stall it, so the override exists
# only here and forces that status.
@test "remove: a failed resolve keeps the payload and does not hide our shortcut" {
  local link
  install_fixture Foo.AppImage "Foo"
  mkdir -p "$HOME/.local/share/foo-app"
  link="$HOME/.local/share/foo-app/appimage"
  ln -s "$APPS_DIR/Foo.AppImage" "$link"
  foreign_exec "$link %U"
  source_check_functions "$REPO_ROOT/bin/omarchy-appimage-remove"
  run payload_kept_reason "$APPS_DIR/Foo.AppImage" "$DESKTOP_DIR/Foo.desktop"
  [ "$status" -eq 0 ]
  [ "$output" = "another launcher still uses it" ]
  : >"$TESTROOT/resolve-calls"
  exec_resolve_regular() {
    printf '%s\n' "$1" >>"$TESTROOT/resolve-calls"
    return 2
  }
  run reconcile_shortcuts hide
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  assert_shortcut_visible
  run payload_kept_reason "$APPS_DIR/Foo.AppImage" "$DESKTOP_DIR/Foo.desktop"
  [ "$status" -eq 0 ]
  [ "$output" = "it may still be in use" ]
  grep -Fqx -- "$link" "$TESTROOT/resolve-calls"
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [ -L "$link" ]
  [ "$(readlink "$link")" = "$APPS_DIR/Foo.AppImage" ]
  [ -e "$DESKTOP_DIR/foreign.desktop" ]
  [ -e "$DESKTOP_DIR/Foo.desktop" ]
}

@test "remove: a permission-denied resolve keeps the payload and does not hide our shortcut" {
  local blocked link
  install_fixture Foo.AppImage "Foo"
  mkdir -p "$HOME/.local/share/foo-app"
  blocked="$HOME/.local/share/foo-blocked"
  mkdir -p "$blocked"
  printf 'secret\n' >"$blocked/target"
  link="$HOME/.local/share/foo-app/appimage"
  ln -s "$blocked/target" "$link"
  chmod 000 "$blocked"
  foreign_exec "$link %U"
  run omarchy-appimage-remove --drop-duplicates
  chmod u+rwx "$blocked"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  assert_shortcut_visible
  chmod 000 "$blocked"
  run omarchy-appimage-remove "Foo"
  chmod u+rwx "$blocked"
  assert_launcher_gone
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [ -L "$link" ]
  [ "$(readlink "$link")" = "$blocked/target" ]
  [ "$(cat "$blocked/target")" = "secret" ]
  [[ $output == *"Kept the previous payload $APPS_DIR/Foo.AppImage: it may still be in use"* ]]
  [[ $output != *"another launcher still uses it"* ]]
}

@test "remove: a foreign Exec that cannot be classified keeps the payload" {
  install_fixture Foo.AppImage "Foo"
  foreign_exec "/no/such/omarchy-appimage-ref"
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  assert_shortcut_visible
  run omarchy-appimage-remove "Foo"
  assert_launcher_gone
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [[ $output == *"Kept the previous payload $APPS_DIR/Foo.AppImage: it may still be in use"* ]]
}

@test "remove: deletes the payload when a foreign Exec is a different regular file" {
  install_fixture Foo.AppImage "Foo"
  mkdir -p "$HOME/.local/share/foo-app"
  printf 'other\n' >"$HOME/.local/share/foo-app/other"
  foreign_exec "$HOME/.local/share/foo-app/other %U"
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  assert_shortcut_visible
  run omarchy-appimage-remove "Foo"
  assert_launcher_gone
  [ ! -e "$APPS_DIR/Foo.AppImage" ]
  [ "$(cat "$HOME/.local/share/foo-app/other")" = "other" ]
  [[ $output != *"may still be in use"* ]]
  [[ $output != *"another launcher still uses it"* ]]
}

@test "remove: deletes the payload when a foreign Exec symlink names a different file" {
  local link
  install_fixture Foo.AppImage "Foo"
  mkdir -p "$HOME/.local/share/foo-app"
  printf 'other\n' >"$HOME/.local/share/foo-app/other"
  link="$HOME/.local/share/foo-app/appimage"
  ln -s "$HOME/.local/share/foo-app/other" "$link"
  foreign_exec "$link %U"
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  assert_shortcut_visible
  run omarchy-appimage-remove "Foo"
  assert_launcher_gone
  [ ! -e "$APPS_DIR/Foo.AppImage" ]
  [ -L "$link" ]
  [ "$(cat "$HOME/.local/share/foo-app/other")" = "other" ]
  [[ $output != *"may still be in use"* ]]
  [[ $output != *"another launcher still uses it"* ]]
}

@test "remove: deletes the payload when the only other Exec is a relative path" {
  install_fixture Foo.AppImage "Foo"
  foreign_exec "appimage %U"
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  assert_shortcut_visible
  run omarchy-appimage-remove "Foo"
  assert_launcher_gone
  [ ! -e "$APPS_DIR/Foo.AppImage" ]
  [[ $output != *"may still be in use"* ]]
  [[ $output != *"another launcher still uses it"* ]]
}

@test "remove: keeps a recorded icon named by another launcher" {
  local icon
  install_fixture Foo.AppImage "Foo"
  icon=$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)
  printf '%s\n' '[Desktop Entry]' 'Type=Application' "X-AppImage-Icon=$icon" \
    >"$DESKTOP_DIR/other.desktop"
  run omarchy-appimage-remove "Foo"
  [ "$status" -eq 0 ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -f "$icon" ]
  [[ $output == *"Left the icon in place: another launcher still uses it"* ]]
}

@test "remove: keeps a recorded icon named by another launcher Icon key" {
  local icon
  install_fixture Foo.AppImage "Foo"
  icon=$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)
  printf '%s\n' '[Desktop Entry]' 'Type=Application' "Icon=$icon" \
    >"$DESKTOP_DIR/other.desktop"
  run omarchy-appimage-remove "Foo"
  [ "$status" -eq 0 ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -f "$icon" ]
  [[ $output == *"Left the icon in place: another launcher still uses it"* ]]
}

@test "remove: does not delete a recorded icon that is a symlink" {
  local target mode
  install_fixture Foo.AppImage "Foo"
  target="$TESTROOT/icon-target"
  printf 'target-bytes\n' >"$target"
  chmod 600 "$target"
  mode=$(stat -c '%a' -- "$target")
  rm -f "$ICONS_DIR/foo.png"
  ln -s "$target" "$ICONS_DIR/foo.png"
  run omarchy-appimage-remove "Foo"
  [ "$status" -eq 0 ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -L "$ICONS_DIR/foo.png" ]
  [ "$(readlink "$ICONS_DIR/foo.png")" = "$target" ]
  [ "$(cat "$target")" = "target-bytes" ]
  [ "$(stat -c '%a' -- "$target")" = "$mode" ]
  [[ $output == *"Left the icon in place: it is outside the icon directory"* ]]
}

@test "remove: does not delete a recorded icon outside the icon directory" {
  local outside mode sum icon_mode icon_sum
  install_fixture Foo.AppImage "Foo"
  outside="$TESTROOT/outside.png"
  printf 'outside-bytes\n' >"$outside"
  chmod 600 "$outside"
  mode=$(stat -c '%a' -- "$outside")
  sum=$(sha256sum -- "$outside" | awk 'NR==1 { print $1 }')
  icon_mode=$(stat -c '%a' -- "$ICONS_DIR/foo.png")
  icon_sum=$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')
  sed -i "s|^X-AppImage-Icon=.*|X-AppImage-Icon=${outside}|" "$DESKTOP_DIR/Foo.desktop"
  run omarchy-appimage-remove "Foo"
  [ "$status" -eq 0 ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ "$(cat "$outside")" = "outside-bytes" ]
  [ "$(stat -c '%a' -- "$outside")" = "$mode" ]
  [ "$(sha256sum -- "$outside" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ "$(stat -c '%a' -- "$ICONS_DIR/foo.png")" = "$icon_mode" ]
  [ "$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')" = "$icon_sum" ]
  [[ $output == *"Left the icon in place: it is outside the icon directory"* ]]
}

@test "remove: leaves an icon whose bytes changed" {
  local icon mode sum
  install_fixture Foo.AppImage "Foo"
  icon="$ICONS_DIR/foo.png"
  printf 'user-replaced-icon\n' >"$icon"
  chmod 640 "$icon"
  mode=$(stat -c '%a' -- "$icon")
  sum=$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-remove "Foo"
  [ "$status" -eq 0 ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -f "$icon" ]
  [ "$(stat -c '%a' -- "$icon")" = "$mode" ]
  [ "$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ "$(cat "$icon")" = "user-replaced-icon" ]
  [[ $output == *"Left the icon in place: it changed since install."* ]]
}

@test "remove: leaves an icon that has no recorded checksum" {
  local icon mode sum
  install_fixture Foo.AppImage "Foo"
  icon="$ICONS_DIR/foo.png"
  sed -i '/^X-AppImage-Icon-SHA256=/d' "$DESKTOP_DIR/Foo.desktop"
  [ -n "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)" ]
  mode=$(stat -c '%a' -- "$icon")
  sum=$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-remove "Foo"
  [ "$status" -eq 0 ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ "$(stat -c '%a' -- "$icon")" = "$mode" ]
  [ "$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [[ $output == *"Left the icon in place: this launcher has no recorded checksum."* ]]
}

@test "remove: leaves an icon whose recorded checksum is malformed" {
  local icon mode sum
  install_fixture Foo.AppImage "Foo"
  icon="$ICONS_DIR/foo.png"
  sed -i 's|^X-AppImage-Icon-SHA256=.*|X-AppImage-Icon-SHA256=ABCD|' "$DESKTOP_DIR/Foo.desktop"
  mode=$(stat -c '%a' -- "$icon")
  sum=$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-remove "Foo"
  [ "$status" -eq 0 ]
  [ "$(stat -c '%a' -- "$icon")" = "$mode" ]
  [ "$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [[ $output == *"Left the icon in place: this launcher has no recorded checksum."* ]]
}

@test "remove: keeps a payload whose bytes changed" {
  local mode sum
  install_fixture Foo.AppImage "Foo"
  printf 'changed-payload\n' >>"$APPS_DIR/Foo.AppImage"
  mode=$(stat -c '%a' -- "$APPS_DIR/Foo.AppImage")
  sum=$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-remove "Foo"
  [ "$status" -eq 0 ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -f "$APPS_DIR/Foo.AppImage" ]
  [ "$(stat -c '%a' -- "$APPS_DIR/Foo.AppImage")" = "$mode" ]
  [ "$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [[ $output == *"Left the app file in place: it changed since install."* ]]
}

@test "remove: a launcher with no payload checksum keeps the payload" {
  local mode sum
  install_fixture Foo.AppImage "Foo"
  sed -i '/^X-AppImage-Payload-SHA256=/d' "$DESKTOP_DIR/Foo.desktop"
  [ -n "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Payload)" ]
  [ -z "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Payload-SHA256)" ]
  mode=$(stat -c '%a' -- "$APPS_DIR/Foo.AppImage")
  sum=$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-remove "Foo"
  [ "$status" -eq 0 ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -f "$APPS_DIR/Foo.AppImage" ]
  [ "$(stat -c '%a' -- "$APPS_DIR/Foo.AppImage")" = "$mode" ]
  [ "$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [[ $output == *"Left the app file in place: this launcher has no recorded checksum. Delete $APPS_DIR/Foo.AppImage yourself if you no longer need it."* ]]
  [[ $output != *"it changed since install"* ]]
}

@test "remove: a launcher with a malformed payload checksum keeps the payload" {
  local mode sum
  install_fixture Foo.AppImage "Foo"
  sed -i 's|^X-AppImage-Payload-SHA256=.*|X-AppImage-Payload-SHA256=ABCD|' "$DESKTOP_DIR/Foo.desktop"
  mode=$(stat -c '%a' -- "$APPS_DIR/Foo.AppImage")
  sum=$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-remove "Foo"
  [ "$status" -eq 0 ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -f "$APPS_DIR/Foo.AppImage" ]
  [ "$(stat -c '%a' -- "$APPS_DIR/Foo.AppImage")" = "$mode" ]
  [ "$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [[ $output == *"Left the app file in place: this launcher has no recorded checksum. Delete $APPS_DIR/Foo.AppImage yourself if you no longer need it."* ]]
}
