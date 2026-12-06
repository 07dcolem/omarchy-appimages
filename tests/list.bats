#!/usr/bin/env bats

load helpers/harness

setup() { harness_setup; }
teardown() { harness_teardown; }

# The shipped list script has no switch for a missing tool. This wrapper
# sources it, overrides the readiness helpers, and calls main.
run_list_missing() {
  local miss_python=$1 miss_squash=$2
  local dir="$TESTROOT/missing-list"
  shift 2
  mkdir -p "$dir"
  {
    printf '%s\n' '#!/bin/bash'
    printf 'source %q\n' "$REPO_ROOT/bin/omarchy-appimage-list"
    if [[ $miss_python == 1 ]]; then
      printf '%s\n' 'python_ready() { return 1; }'
    fi
    if [[ $miss_squash == 1 ]]; then
      printf '%s\n' 'unsquashfs_ready() { return 1; }'
    fi
    printf '%s\n' 'main "$@"'
  } >"$dir/omarchy-appimage-list"
  chmod 755 "$dir/omarchy-appimage-list"
  PATH="$dir:$PATH" run omarchy-appimage-list "$@"
}

@test "list: prints installers only, as JSON, and ignores other launchers" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo Bar" --comment "A fixture"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage" >/dev/null

  cat >"$DESKTOP_DIR/A Web App.desktop" <<'DESK'
[Desktop Entry]
Name=A Web App
Exec=omarchy-launch-webapp "https://example.com"
Type=Application
DESK

  run omarchy-appimage-list
  [ "$status" -eq 0 ]
  [[ $output == *'"name":"Foo Bar"'* ]]
  [[ $output == *'"payload":"'"$APPS_DIR/Foo.AppImage"'"'* ]]
  [[ $output != *"A Web App"* ]]
  [[ $output == *'"fuse":true'* ]]
  [[ $output == *'"python":true'* ]]
  [[ $output == *'"unsquashfs":true'* ]]
}

@test "list: an empty desktop dir is an empty app list" {
  run omarchy-appimage-list
  [ "$status" -eq 0 ]
  [[ $output == *'"apps":[]'* ]]
}

@test "list: reports fuse missing when ldconfig has no libfuse.so.2" {
  FAKE_NO_FUSE=1 run omarchy-appimage-list
  [ "$status" -eq 0 ]
  [[ $output == *'"fuse":false'* ]]
  [[ $output == *'"python":true'* ]]
  [[ $output == *'"unsquashfs":true'* ]]
}

@test "list: reports python missing without hiding unsquashfs" {
  run_list_missing 1 0
  [ "$status" -eq 0 ]
  [[ $output == *'"python":false'* ]]
  [[ $output == *'"unsquashfs":true'* ]]
}

@test "list: reports unsquashfs missing without hiding python" {
  run_list_missing 0 1
  [ "$status" -eq 0 ]
  [[ $output == *'"unsquashfs":false'* ]]
  [[ $output == *'"python":true'* ]]
}

@test "list: shipped scripts have no preview test switch" {
  local script
  for script in "$REPO_ROOT"/bin/*; do
    ! grep -q 'FAKE_NO_PYTHON' "$script"
    ! grep -q 'FAKE_NO_UNSQUASHFS' "$script"
  done
}

@test "list: --unlisted includes an orphan and skips listed, hidden, and non-regular names" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage" >/dev/null
  make_appimage "$APPS_DIR/Orphan.AppImage" --name "Orphan"
  make_appimage "$APPS_DIR/.Hidden.AppImage" --name "Hidden"
  ln -s "$APPS_DIR/Orphan.AppImage" "$APPS_DIR/Link.AppImage"
  mkdir -p "$APPS_DIR/.download.fixture"
  touch "$APPS_DIR/.payload.staging.fixture"
  mkdir -p "$APPS_DIR/Dir.AppImage"
  mkfifo "$APPS_DIR/Wait.AppImage"
  touch "$APPS_DIR/$(printf 'bad\tname.AppImage')"

  run /usr/bin/timeout 5 omarchy-appimage-list --unlisted
  [ "$status" -eq 0 ]
  jq -e --arg payload "$APPS_DIR/Orphan.AppImage" \
    '.apps == [{name:"Orphan",comment:"",payload:$payload,desktop:"",icon:""}]' <<<"$output"
}

@test "list: --unlisted still treats a duplicate-suppressed launcher as listed" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage" >/dev/null
  cat >"$DESKTOP_DIR/foo-own.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Foo
Exec=$APPS_DIR/Foo.AppImage %U
EOF
  run omarchy-appimage-remove --drop-duplicates
  [ "$status" -eq 0 ]
  grep -qx 'NoDisplay=true' "$DESKTOP_DIR/Foo.desktop"
  grep -qx 'X-AppImage-Suppressed=duplicate' "$DESKTOP_DIR/Foo.desktop"

  run omarchy-appimage-list --unlisted
  [ "$status" -eq 0 ]
  jq -e '.apps == []' <<<"$output"

  run omarchy-appimage-list
  [ "$status" -eq 0 ]
  [[ $output == *'"name":"Foo"'* ]]
}

@test "list: --unlisted stops at 400 names" {
  local i
  for i in $(seq 1 401); do
    touch "$APPS_DIR/n${i}.AppImage"
  done
  run omarchy-appimage-list --unlisted
  [ "$status" -eq 0 ]
  jq -e '.apps | length == 400' <<<"$output"
}

@test "list: --unlisted ignores a symlinked Applications directory" {
  make_appimage "$TESTROOT/elsewhere/Foo.AppImage" --name "Foo"
  rm -rf "$APPS_DIR"
  ln -s "$TESTROOT/elsewhere" "$APPS_DIR"
  run omarchy-appimage-list --unlisted
  [ "$status" -eq 0 ]
  jq -e '.apps == []' <<<"$output"
}

@test "list: relist installs a file that is already in Applications" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage" >/dev/null
  run omarchy-appimage-remove --keep-file Foo
  [ "$status" -eq 0 ]
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]

  run omarchy-appimage-list --unlisted
  [ "$status" -eq 0 ]
  jq -e --arg payload "$APPS_DIR/Foo.AppImage" \
    '.apps == [{name:"Foo",comment:"",payload:$payload,desktop:"",icon:""}]' <<<"$output"

  local inode
  inode=$(stat -c '%i' -- "$APPS_DIR/Foo.AppImage")
  run omarchy-appimage-install "$APPS_DIR/Foo.AppImage"
  [ "$status" -eq 0 ]
  [[ $output == *"Already in place"* ]]
  [ "$(stat -c '%i' -- "$APPS_DIR/Foo.AppImage")" = "$inode" ]
  [ -f "$DESKTOP_DIR/Foo.desktop" ]
  [ -n "$(find "$ICON_BASE" -type f -name 'foo.*')" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Payload)" = "$APPS_DIR/Foo.AppImage" ]

  run omarchy-appimage-list --unlisted
  [ "$status" -eq 0 ]
  jq -e '.apps == []' <<<"$output"
}
