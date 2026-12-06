#!/usr/bin/env bats

load helpers/harness

setup() { harness_setup; }
teardown() { harness_teardown; }

# The shipped installer has no switch for a missing tool. This wrapper
# sources it, overrides the readiness helpers, and calls main.
run_install_missing() {
  local miss_python=$1 miss_squash=$2
  local dir="$TESTROOT/missing-install"
  shift 2
  mkdir -p "$dir"
  {
    printf '%s\n' '#!/bin/bash'
    printf 'source %q\n' "$REPO_ROOT/bin/omarchy-appimage-install"
    if [[ $miss_python == 1 ]]; then
      printf '%s\n' 'python_ready() { return 1; }'
    fi
    if [[ $miss_squash == 1 ]]; then
      printf '%s\n' 'unsquashfs_ready() { return 1; }'
    fi
    printf '%s\n' 'main "$@"'
  } >"$dir/omarchy-appimage-install"
  chmod 755 "$dir/omarchy-appimage-install"
  PATH="$dir:$PATH" run omarchy-appimage-install "$@"
}

@test "install: local path lands the payload and a valid launcher" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo Bar"
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]

  [ -x "$APPS_DIR/Foo.AppImage" ]
  [ ! -e "$HOME/Downloads/Foo.AppImage" ]
  [ -f "$DESKTOP_DIR/Foo Bar.desktop" ]
  [ -f "$ICONS_DIR/foo-bar.png" ]
  [[ $output == *"Moved"* ]]
  payload_sha=$(desktop_key "$DESKTOP_DIR/Foo Bar.desktop" X-AppImage-Payload-SHA256)
  [[ $payload_sha =~ ^[0-9a-f]{64}$ ]]
  [ "$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$payload_sha" ]

  run desktop-file-validate "$DESKTOP_DIR/Foo Bar.desktop"
  [ "$status" -eq 0 ]
}

@test "install: Exec starts with the routing marker and quotes the payload" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo Bar"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"

  exec_line=$(desktop_key "$DESKTOP_DIR/Foo Bar.desktop" Exec)
  # Exec quotes the launch script next to the installer. The plugin bin is not
  # on $PATH, so the desktop file cannot call a bare command name.
  launch_bin="$(cd "$REPO_ROOT/bin" && pwd)/omarchy-launch-appimage"
  [[ $exec_line == \"$launch_bin\"\ \"* ]]
}

@test "install: carries Categories and StartupWMClass from the bundle" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" \
    --categories "Development;IDE;" --wmclass "foo-class"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"

  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Categories)" = "Development;IDE;" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" StartupWMClass)" = "foo-class" ]
}

@test "install: omits Categories entirely when the bundle has none" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --categories "" --wmclass ""
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"

  run grep -c '^Categories=' "$DESKTOP_DIR/Foo.desktop"
  [ "$status" -ne 0 ]
  run grep -c '^StartupWMClass=' "$DESKTOP_DIR/Foo.desktop"
  [ "$status" -ne 0 ]
}

@test "install: explicit name argument overrides the bundled name" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Bundled Name"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage" "Chosen Name"

  [ -f "$DESKTOP_DIR/Chosen Name.desktop" ]
  [ ! -e "$DESKTOP_DIR/Bundled Name.desktop" ]
}

@test "install: a file already in Applications is left in place" {
  make_appimage "$APPS_DIR/Foo.AppImage" --name "Foo"
  run omarchy-appimage-install "$APPS_DIR/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ -x "$APPS_DIR/Foo.AppImage" ]
  [[ $output == *"Already in place"* ]]
  payload_sha=$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Payload-SHA256)
  [[ $payload_sha =~ ^[0-9a-f]{64}$ ]]
  [ "$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$payload_sha" ]
}

@test "install: rejects a file that is not an AppImage without moving it" {
  make_not_an_appimage "$HOME/Downloads/plain"
  run omarchy-appimage-install "$HOME/Downloads/plain"
  [ "$status" -ne 0 ]
  [[ $output == *"Not an AppImage"* ]]
  [ -e "$HOME/Downloads/plain" ]
  [ -z "$(ls -A "$APPS_DIR")" ]
}

@test "install: rejects a name containing a slash and writes nothing" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage" "bad/name"
  [ "$status" -ne 0 ]
  [[ $output == *"cannot contain"* ]]
  [ -z "$(ls -A "$DESKTOP_DIR")" ]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
}

@test "install: refuses a second app under an existing launcher name" {
  make_appimage "$HOME/Downloads/One.AppImage" --name "Same"
  omarchy-appimage-install "$HOME/Downloads/One.AppImage"

  make_appimage "$HOME/Downloads/Two.AppImage" --name "Same"
  run omarchy-appimage-install "$HOME/Downloads/Two.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"already exists"* ]]
  [ -e "$HOME/Downloads/Two.AppImage" ]
}

@test "install: a newline in the given name is refused outright" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage" "$(printf 'Evil\nExec=false')"
  [ "$status" -ne 0 ]
  [[ $output == *"cannot contain a tab"* ]]
  [ -z "$(ls -A "$DESKTOP_DIR")" ]
}

@test "install: a backslash and leading space in the name are escaped, not injected" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage" ' Back\slash App'

  launcher="$DESKTOP_DIR/ Back\slash App.desktop"
  [ -f "$launcher" ]
  [ "$(count_key "$launcher" Name)" -eq 1 ]
  [ "$(count_key "$launcher" Exec)" -eq 1 ]
  # Backslash doubled, and the leading space replaced by \s (which consumes it).
  [ "$(desktop_key "$launcher" Name)" = '\sBack\\slash App' ]
  run desktop-file-validate "$launcher"
  [ "$status" -eq 0 ]
}

@test "install: a payload path with shell metacharacters survives validation" {
  nasty='We"ird $ubuntu `x` 100% App.AppImage'
  make_appimage "$HOME/Downloads/$nasty" --name "Nasty"
  omarchy-appimage-install "$HOME/Downloads/$nasty"

  [ -x "$APPS_DIR/$nasty" ]
  run desktop-file-validate "$DESKTOP_DIR/Nasty.desktop"
  [ "$status" -eq 0 ]
}

@test "install: falls back to a generic icon when the bundle has none" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --no-icon
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [[ $output == *"No icon found"* ]]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Icon)" = "application-x-executable" ]
}

@test "install: type-1 bundle uses the filename and a generic icon" {
  make_appimage "$HOME/Downloads/Legacy.AppImage" --type 1
  run omarchy-appimage-install "$HOME/Downloads/Legacy.AppImage"
  [ "$status" -eq 0 ]
  [ -f "$DESKTOP_DIR/Legacy.desktop" ]
  [ "$(desktop_key "$DESKTOP_DIR/Legacy.desktop" Icon)" = "application-x-executable" ]
}

@test "install: picks one bundled desktop entry deterministically" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Chosen" --extra-desktop
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ -f "$DESKTOP_DIR/Chosen.desktop" ]
}

@test "install: URL strips the query string and appends .AppImage" {
  make_appimage "$TESTROOT/remote-payload" --name "Remote App"
  sha=$(sha256sum -- "$TESTROOT/remote-payload" | awk 'NR==1 { print $1 }')
  CURL_FIXTURE="$TESTROOT/remote-payload" \
    omarchy-appimage-install --sha256="$sha" --confirm-exec \
    "https://example.com/Downloads/Bar?token=abc123"

  [ -x "$APPS_DIR/Bar.AppImage" ]
  [ -f "$DESKTOP_DIR/Remote App.desktop" ]
  payload_sha=$(desktop_key "$DESKTOP_DIR/Remote App.desktop" X-AppImage-Payload-SHA256)
  [[ $payload_sha =~ ^[0-9a-f]{64}$ ]]
  [ "$payload_sha" = "$sha" ]
  [ "$(sha256sum -- "$APPS_DIR/Bar.AppImage" | awk 'NR==1 { print $1 }')" = "$payload_sha" ]
}

@test "install: a failed download leaves nothing at the final payload path" {
  sha=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
  run env CURL_FAIL=1 omarchy-appimage-install --sha256="$sha" --confirm-exec \
    "https://example.com/Bar.AppImage"
  [ "$status" -ne 0 ]
  [ ! -e "$APPS_DIR/Bar.AppImage" ]
  [ -z "$(ls -A "$APPS_DIR")" ]
}

@test "install: rejects non-https URLs before downloading" {
  sha=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
  for url in \
    "http://example.com/Bar.AppImage" \
    "HTTP://example.com/Bar.AppImage" \
    "ftp://example.com/Bar.AppImage"; do
    run omarchy-appimage-install "$url" --sha256="$sha" --confirm-exec
    [ "$status" -ne 0 ]
    [[ $output == *"https://"* ]]
  done
  ! stub_called curl
  [ -z "$(ls -A "$APPS_DIR")" ]
}

@test "install: rejects an https URL without a digest" {
  run omarchy-appimage-install --confirm-exec "https://example.com/Bar.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"SHA-256"* ]]
  ! stub_called curl

  run omarchy-appimage-install --confirm-exec --sha256=abcd \
    "https://example.com/Bar.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"lowercase"* ]]
  ! stub_called curl
}

@test "install: rejects a URL whose digest does not match" {
  make_appimage "$TESTROOT/remote-payload" --name "Remote App"
  sha=$(sha256sum -- "$TESTROOT/remote-payload" | awk 'NR==1 { print $1 }')
  bad=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
  [ "$bad" != "$sha" ]
  export APPIMAGE_EXEC_LOG="$TESTROOT/exec.log"
  : >"$APPIMAGE_EXEC_LOG"

  run env CURL_FIXTURE="$TESTROOT/remote-payload" \
    omarchy-appimage-install --sha256="$bad" --confirm-exec \
    "https://example.com/Bar.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"mismatch"* ]]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]
  [ ! -e "$APPS_DIR/Bar.AppImage" ]
  [ -z "$(ls -A "$APPS_DIR")" ]
}

@test "install: URL with a matching digest does not execute before confirm" {
  make_appimage "$TESTROOT/remote-payload" --name "Remote App"
  sha=$(sha256sum -- "$TESTROOT/remote-payload" | awk 'NR==1 { print $1 }')
  export APPIMAGE_EXEC_LOG="$TESTROOT/exec.log"
  : >"$APPIMAGE_EXEC_LOG"

  run env CURL_FIXTURE="$TESTROOT/remote-payload" \
    omarchy-appimage-install --sha256="$sha" \
    "https://example.com/Downloads/Bar.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"--confirm-exec"* ]]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]
  [ ! -e "$APPS_DIR/Bar.AppImage" ]
  [ -z "$(ls -A "$APPS_DIR")" ]
  [[ $output != *"You can now find"* ]]

  : >"$APPIMAGE_EXEC_LOG"
  run env CURL_FIXTURE="$TESTROOT/remote-payload" \
    omarchy-appimage-install --sha256="$sha" --confirm-exec \
    "https://example.com/Downloads/Bar.AppImage"
  [ "$status" -eq 0 ]
  [ -x "$APPS_DIR/Bar.AppImage" ]
  [ -f "$DESKTOP_DIR/Remote App.desktop" ]
  [[ $(cat "$APPIMAGE_EXEC_LOG") == *"--appimage-extract"* ]]

  log=$(stub_log_for curl)
  [[ $log == *"--fail --location --proto =https --proto-redir =https --tlsv1.2 --connect-timeout 15 --max-time 120 --max-filesize 524288000"* ]]
  [[ $log == *"-o "* ]]
}

@test "install: a download larger than the byte cap is deleted" {
  make_appimage "$TESTROOT/remote-payload" --name "Remote App"
  sha=$(sha256sum -- "$TESTROOT/remote-payload" | awk 'NR==1 { print $1 }')
  run env CURL_FIXTURE="$TESTROOT/remote-payload" OMARCHY_APPIMAGE_URL_MAX_BYTES=32 \
    omarchy-appimage-install --sha256="$sha" --confirm-exec \
    "https://example.com/Bar.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"exceeded the size cap"* ]]
  [ ! -e "$APPS_DIR/Bar.AppImage" ]
  [ -z "$(ls -A "$APPS_DIR")" ]
}

@test "install: OMARCHY_APPIMAGE_SHA256 satisfies the digest requirement" {
  make_appimage "$TESTROOT/remote-payload" --name "Remote App"
  sha=$(sha256sum -- "$TESTROOT/remote-payload" | awk 'NR==1 { print $1 }')
  CURL_FIXTURE="$TESTROOT/remote-payload" \
    OMARCHY_APPIMAGE_SHA256="$sha" \
    run omarchy-appimage-install --confirm-exec "https://example.com/Env.AppImage"
  [ "$status" -eq 0 ]
  [ -x "$APPS_DIR/Env.AppImage" ]
  [ -f "$DESKTOP_DIR/Remote App.desktop" ]
}

@test "install: interactive URL install asks for the digest and confirms before exec" {
  make_appimage "$TESTROOT/remote-payload" --name "Remote App"
  sha=$(sha256sum -- "$TESTROOT/remote-payload" | awk 'NR==1 { print $1 }')
  bytes=$(stat -c '%s' "$TESTROOT/remote-payload")
  export APPIMAGE_EXEC_LOG="$TESTROOT/exec.log"
  : >"$APPIMAGE_EXEC_LOG"

  CURL_FIXTURE="$TESTROOT/remote-payload" \
    GUM_INPUT="https://example.com/Downloads/Bar.AppImage" \
    GUM_SHA256="$sha" \
    GUM_CONFIRM=no \
    run omarchy-appimage-install
  [ "$status" -ne 0 ]
  [[ $output == *"Refusing to execute"* ]]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]
  [ -z "$(ls -A "$APPS_DIR")" ]
  offered=$(stub_log_for gum)
  [[ $offered == *"SHA-256"* ]]
  [[ $offered == *"https://example.com/Downloads/Bar.AppImage"* ]]
  [[ $offered == *"Bar.AppImage"* ]]
  [[ $offered == *"(${bytes} bytes)"* ]]
  [[ $offered == *"sha256 ${sha}"* ]]

  : >"$APPIMAGE_EXEC_LOG"
  CURL_FIXTURE="$TESTROOT/remote-payload" \
    GUM_INPUT="https://example.com/Downloads/Bar.AppImage" \
    GUM_SHA256="$sha" \
    GUM_CONFIRM=yes \
    run omarchy-appimage-install
  [ "$status" -eq 0 ]
  [ -f "$DESKTOP_DIR/Remote App.desktop" ]
  [[ $(cat "$APPIMAGE_EXEC_LOG") == *"--appimage-extract"* ]]
}

@test "install: cross-filesystem source still lands the payload whole" {
  if [ ! -w /dev/shm ]; then skip "/dev/shm not writable"; fi
  other=$(mktemp -d /dev/shm/appimage-test-XXXXXX)
  make_appimage "$other/Foo.AppImage" --name "Foo"
  before=$(stat -c %s "$other/Foo.AppImage")

  run omarchy-appimage-install "$other/Foo.AppImage"
  status_copy=$status
  after=$(stat -c %s "$APPS_DIR/Foo.AppImage" 2>/dev/null || echo -1)
  rm -rf "$other"

  [ "$status_copy" -eq 0 ]
  [ "$before" = "$after" ]
}

@test "install: warns but succeeds when libfuse.so.2 is missing" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  run env FAKE_NO_FUSE=1 omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [[ $output == *"libfuse.so.2 is missing"* ]]
  run desktop-file-validate "$DESKTOP_DIR/Foo.desktop"
  [ "$status" -eq 0 ]
}

@test "install: extraction directory is cleaned up after success and failure" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ -z "$(ls -A "$XDG_CACHE_HOME/omarchy-appimage" 2>/dev/null)" ]

  make_appimage "$HOME/Downloads/Bad.AppImage" --name "Foo"
  run omarchy-appimage-install "$HOME/Downloads/Bad.AppImage"
  [ "$status" -ne 0 ]
  [ -z "$(ls -A "$XDG_CACHE_HOME/omarchy-appimage" 2>/dev/null)" ]
}

@test "install: extraction does not use tmpfs /tmp" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  TMPDIR=/nonexistent-on-purpose omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ -f "$DESKTOP_DIR/Foo.desktop" ]
}

@test "install: carries MimeType through so URL scheme handlers survive" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" \
    --mime "x-scheme-handler/foo;x-scheme-handler/bar;"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"

  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" MimeType)" = "x-scheme-handler/foo;x-scheme-handler/bar;" ]
  run desktop-file-validate "$DESKTOP_DIR/Foo.desktop"
  [ "$status" -eq 0 ]
}

@test "install: omits MimeType when the bundle declares none" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  run grep -c '^MimeType=' "$DESKTOP_DIR/Foo.desktop"
  [ "$status" -ne 0 ]
}

@test "install: uses the bundle's Comment, falling back to the name" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --comment "A real description"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Comment)" = "A real description" ]

  make_appimage "$HOME/Downloads/Bar.AppImage" --name "Bar"
  omarchy-appimage-install "$HOME/Downloads/Bar.AppImage"
  [ "$(desktop_key "$DESKTOP_DIR/Bar.desktop" Comment)" = "Bar" ]
}

@test "install: files the icon under the hicolor size matching its resolution" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --icon-128
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"

  [ -f "$ICON_BASE/128x128/apps/foo.png" ]
  [ ! -e "$ICONS_DIR/foo.png" ]
}

@test "install: falls back to 256x256 for icons hicolor does not declare" {
  # hicolor's index.theme declares apps directories only up to 512x512, so an
  # icon filed under 1024x1024 is never found by freedesktop icon lookup.
  make_appimage "$HOME/Downloads/Big.AppImage" --name "Big" --icon-1024
  omarchy-appimage-install "$HOME/Downloads/Big.AppImage"

  [ -f "$ICON_BASE/256x256/apps/big.png" ]
  [ ! -e "$ICON_BASE/1024x1024/apps/big.png" ]
}

@test "install: warns loudly when a type-2 bundle will not extract" {
  make_appimage "$HOME/Downloads/Broken.AppImage" --type 2 --refuse-extract
  run omarchy-appimage-install "$HOME/Downloads/Broken.AppImage"
  [ "$status" -eq 0 ]
  [[ $output == *"could not extract"* ]]
  [[ $output == *"libfuse"* ]]
  [ -f "$DESKTOP_DIR/Broken.desktop" ]
  [ "$(desktop_key "$DESKTOP_DIR/Broken.desktop" Icon)" = "application-x-executable" ]
}

@test "install: a hung extract stops at the deadline and its descendant dies" {
  make_appimage "$HOME/Downloads/Hung.AppImage" --name "Hung App"
  # The outer timeout is only a backstop. The installer itself must stop the extract.
  run /usr/bin/timeout -k 2 15 env OMARCHY_APPIMAGE_EXTRACT_TIMEOUT=1 APPIMAGE_EXTRACT_HANG=1 \
    omarchy-appimage-install "$HOME/Downloads/Hung.AppImage"
  [ "$status" -eq 0 ]
  [[ $output == *"stopped extracting"* ]]
  [[ $output == *"after 1s"* ]]
  [ -f "$DESKTOP_DIR/Hung.desktop" ]
  [ ! -e "$DESKTOP_DIR/Hung App.desktop" ]
  [ -x "$APPS_DIR/Hung.AppImage" ]
  [ -z "$(ls -A "$XDG_CACHE_HOME/omarchy-appimage" 2>/dev/null)" ]
  run pgrep -f 'omarchy-appimage-extract-descendant'
  [ "$status" -ne 0 ]
}

@test "install: cancel during extract kills the descendant and writes nothing" {
  make_appimage "$HOME/Downloads/Hung.AppImage" --name "Hung App"
  OMARCHY_APPIMAGE_EXTRACT_TIMEOUT=30 APPIMAGE_EXTRACT_HANG=1 \
    omarchy-appimage-install "$HOME/Downloads/Hung.AppImage" \
    >"$TESTROOT/cancel.out" 2>&1 &
  install_pid=$!
  found=0
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    if ! kill -0 "$install_pid" 2>/dev/null; then
      break
    fi
    if pgrep -f 'omarchy-appimage-extract-descendant' >/dev/null; then
      found=1
      break
    fi
    /usr/bin/sleep 0.25
  done
  if [ "$found" -ne 1 ]; then
    kill -KILL "$install_pid" 2>/dev/null || true
    wait "$install_pid" 2>/dev/null || true
    echo "descendant never appeared" >&2
    cat "$TESTROOT/cancel.out" >&2
    return 1
  fi
  kill -TERM "$install_pid"
  wait "$install_pid" || cancel_status=$?
  [ "$cancel_status" -eq 130 ]
  [ ! -e "$APPS_DIR/Hung.AppImage" ]
  [ ! -e "$DESKTOP_DIR/Hung.desktop" ]
  [ ! -e "$DESKTOP_DIR/Hung App.desktop" ]
  [ -e "$HOME/Downloads/Hung.AppImage" ]
  [ -z "$(ls -A "$XDG_CACHE_HOME/omarchy-appimage" 2>/dev/null)" ]
  /usr/bin/sleep 0.3
  run pgrep -f 'omarchy-appimage-extract-descendant'
  [ "$status" -ne 0 ]
}

@test "install: killing the installer kills a descendant that left the process group" {
  make_appimage "$HOME/Downloads/Hung.AppImage" --name "Hung App"
  OMARCHY_APPIMAGE_EXTRACT_TIMEOUT=30 APPIMAGE_EXTRACT_HANG=1 \
    omarchy-appimage-install "$HOME/Downloads/Hung.AppImage" \
    >"$TESTROOT/kill.out" 2>&1 &
  install_pid=$!
  found=0
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    if ! kill -0 "$install_pid" 2>/dev/null; then
      break
    fi
    if pgrep -f 'omarchy-appimage-extract-descendant' >/dev/null; then
      found=1
      break
    fi
    /usr/bin/sleep 0.25
  done
  if [ "$found" -ne 1 ]; then
    kill -KILL "$install_pid" 2>/dev/null || true
    wait "$install_pid" 2>/dev/null || true
    echo "descendant never appeared" >&2
    cat "$TESTROOT/kill.out" >&2
    return 1
  fi
  # SIGKILL skips the trap. The namespace still has to die with the installer.
  kill -KILL "$install_pid"
  wait "$install_pid" 2>/dev/null || true
  /usr/bin/sleep 0.5
  run pgrep -f 'omarchy-appimage-extract-descendant'
  [ "$status" -ne 0 ]
  [ ! -e "$APPS_DIR/Hung.AppImage" ]
  [ ! -e "$DESKTOP_DIR/Hung.desktop" ]
  # The trap did not run, so drop a partial extract the test itself created.
  rm -rf "$XDG_CACHE_HOME/omarchy-appimage"
}

@test "install: an extract that fails to start is reaped and still installs" {
  make_appimage "$HOME/Downloads/Broken.AppImage" --name "Broken App"
  run env APPIMAGE_EXTRACT_MISSING=1 omarchy-appimage-install "$HOME/Downloads/Broken.AppImage"
  [ "$status" -eq 0 ]
  [[ $output == *"could not extract"* ]]
  [[ $output == *"libfuse"* ]]
  [ -f "$DESKTOP_DIR/Broken.desktop" ]
  [ ! -e "$DESKTOP_DIR/Broken App.desktop" ]
  [ -x "$APPS_DIR/Broken.AppImage" ]
  [ -z "$(ls -A "$XDG_CACHE_HOME/omarchy-appimage" 2>/dev/null)" ]
  run pgrep -f 'nonexistent-omarchy-appimage-extract'
  [ "$status" -ne 0 ]
}

@test "install: a bad extract deadline falls back to 120 seconds" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  run env OMARCHY_APPIMAGE_EXTRACT_TIMEOUT=nope \
    omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [[ $output == *"using 120"* ]]
  [ -f "$DESKTOP_DIR/Foo.desktop" ]
}

@test "install: an extract deadline above 120 seconds falls back to 120" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  run env OMARCHY_APPIMAGE_EXTRACT_TIMEOUT=999 \
    omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [[ $output == *"using 120"* ]]
  [ -f "$DESKTOP_DIR/Foo.desktop" ]
}

@test "install: the extract deadline is clamped to 1 through 120 seconds" {
  local err=$TESTROOT/extract-limit.err
  source_check_functions "$REPO_ROOT/bin/omarchy-appimage-install"

  unset OMARCHY_APPIMAGE_EXTRACT_TIMEOUT
  : >"$err"
  [ "$(extract_limit_seconds 2>"$err")" = "120" ]
  [ ! -s "$err" ]

  OMARCHY_APPIMAGE_EXTRACT_TIMEOUT=45
  : >"$err"
  [ "$(extract_limit_seconds 2>"$err")" = "45" ]
  [ ! -s "$err" ]

  OMARCHY_APPIMAGE_EXTRACT_TIMEOUT=1
  [ "$(extract_limit_seconds 2>/dev/null)" = "1" ]
  OMARCHY_APPIMAGE_EXTRACT_TIMEOUT=120
  [ "$(extract_limit_seconds 2>/dev/null)" = "120" ]

  OMARCHY_APPIMAGE_EXTRACT_TIMEOUT=0
  : >"$err"
  [ "$(extract_limit_seconds 2>"$err")" = "120" ]
  grep -F 'using 120' "$err"

  OMARCHY_APPIMAGE_EXTRACT_TIMEOUT=nope
  : >"$err"
  [ "$(extract_limit_seconds 2>"$err")" = "120" ]
  grep -F 'using 120' "$err"

  OMARCHY_APPIMAGE_EXTRACT_TIMEOUT=121
  : >"$err"
  [ "$(extract_limit_seconds 2>"$err")" = "120" ]
  grep -F 'using 120' "$err"

  OMARCHY_APPIMAGE_EXTRACT_TIMEOUT=999
  : >"$err"
  [ "$(extract_limit_seconds 2>"$err")" = "120" ]
  grep -F 'using 120' "$err"
}

@test "install: a startup cancel is recorded before the supervisor pid is published" {
  local src record spawn published restored honored
  src=$(sed -n '/^run_bounded_extract()/,/^}/p' "$REPO_ROOT/bin/omarchy-appimage-install")
  ! grep -q 'OMARCHY_APPIMAGE_EXTRACT_CANCEL_AFTER_SPAWN' "$REPO_ROOT/bin/omarchy-appimage-install"
  record=${src%%"trap 'CANCEL_PENDING=1' INT TERM HUP"*}
  spawn=${src%%'/usr/bin/setpriv --pdeathsig SIGKILL'*}
  published=${src%%'EXTRACT_PID=$pid'*}
  restored=${src%%'trap on_cancel INT TERM HUP'*}
  honored=${src%%'CANCEL_PENDING == 1'*}
  [ "$record" != "$src" ]
  [ "$spawn" != "$src" ]
  [ "$published" != "$src" ]
  [ "$restored" != "$src" ]
  [ "$honored" != "$src" ]
  [ "${#record}" -lt "${#spawn}" ]
  [ "${#spawn}" -lt "${#published}" ]
  [ "${#published}" -lt "${#restored}" ]
  [ "${#restored}" -lt "${#honored}" ]
}

@test "install: the parent-death guard exits before unshare on a wrong pid" {
  local marker=$TESTROOT/guard-ran src before
  # Same one-liner as the installer. Pid 1 is not this shell, so the guard
  # must exit before unshare runs the touch.
  run /usr/bin/setpriv --pdeathsig SIGKILL -- \
    /usr/bin/bash -c '[ "$PPID" = "$1" ] || exit 1; shift; exec /usr/bin/unshare "$@"' \
    _ 1 \
    --user --map-root-user --pid --fork --mount-proc --kill-child -- \
    /usr/bin/bash -c 'touch "$1"' _ "$marker"
  [ "$status" -eq 1 ]
  [ ! -e "$marker" ]

  ! grep -q 'OMARCHY_APPIMAGE_EXTRACT_EXPECT_PPID' "$REPO_ROOT/bin/omarchy-appimage-install"
  src=$(sed -n '/^run_bounded_extract()/,/^}/p' "$REPO_ROOT/bin/omarchy-appimage-install")
  [[ $src == *'[ "$PPID" = "$1" ] || exit 1; shift; exec /usr/bin/unshare "$@"'* ]]
  [[ $src == *'_ "$$"'* ]]
  # The availability check names unshare first. This is the spawn: the
  # parent check is ahead of the unshare it execs.
  before=${src#*'[ "$PPID" = "$1" ] || exit 1'}
  [[ $before == *'/usr/bin/unshare'* ]]
}

@test "install: the interactive picker supplies the path without typing" {
  make_appimage "$HOME/Downloads/Picked.AppImage" --name "Picked App"
  GUM_FILE="$HOME/Downloads/Picked.AppImage" run omarchy-appimage-install
  [ "$status" -eq 0 ]
  [ -f "$DESKTOP_DIR/Picked App.desktop" ]
  [ -x "$APPS_DIR/Picked.AppImage" ]
}

@test "install: escaping out of the picker falls through to the text prompt" {
  make_appimage "$HOME/Downloads/Typed.AppImage" --name "Typed App"
  GUM_INPUT="$HOME/Downloads/Typed.AppImage" run omarchy-appimage-install
  [ "$status" -eq 0 ]
  [ -f "$DESKTOP_DIR/Typed App.desktop" ]
}

@test "install: the picker lists AppImages newest first, not a filesystem browser" {
  # Noise the picker must not offer, of the kind a real Downloads folder is full of.
  touch "$HOME/Downloads/notes.pdf" "$HOME/Downloads/archive.tar.gz"
  make_appimage "$HOME/Downloads/Older.AppImage" --name "Older"
  sleep 0.01
  make_appimage "$HOME/Downloads/Newer.AppImage" --name "Newer"

  GUM_FILE="$HOME/Downloads/Newer.AppImage" run omarchy-appimage-install
  [ "$status" -eq 0 ]
  [ -f "$DESKTOP_DIR/Newer.desktop" ]

  offered=$(stub_log_for gum)
  [[ $offered == *"filter"* ]]
  [[ $offered != *"notes.pdf"* ]]
}

@test "install: with no AppImages lying around it goes straight to the prompt" {
  make_appimage "$TESTROOT/elsewhere/Hidden.AppImage" --name "Hidden"
  GUM_INPUT="$TESTROOT/elsewhere/Hidden.AppImage" run omarchy-appimage-install
  [ "$status" -eq 0 ]
  [ -f "$DESKTOP_DIR/Hidden.desktop" ]
}

@test "install: choosing 'Enter a path or URL' falls through to the prompt" {
  make_appimage "$HOME/Downloads/Listed.AppImage" --name "Listed"
  make_appimage "$TESTROOT/elsewhere/Typed.AppImage" --name "Typed"

  GUM_FILE="Enter a path or URL..." GUM_INPUT="$TESTROOT/elsewhere/Typed.AppImage" \
    run omarchy-appimage-install
  [ "$status" -eq 0 ]
  [ -f "$DESKTOP_DIR/Typed.desktop" ]
  [ ! -e "$DESKTOP_DIR/Listed.desktop" ]
}

@test "install: records X-AppImage-Version so an upgrade can name it" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.2.3"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Version)" = "1.2.3" ]
}

@test "install: --replace upgrades in place and retires the old payload" {
  make_appimage "$HOME/Downloads/App-1.0.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/App-1.0.AppImage"
  [ -e "$APPS_DIR/App-1.0.AppImage" ]

  make_appimage "$HOME/Downloads/App-2.0.AppImage" --name "Same App" --version "2.0"
  run omarchy-appimage-install "$HOME/Downloads/App-2.0.AppImage" --replace
  [ "$status" -eq 0 ]

  # The differently-named old payload must not be left behind.
  [ ! -e "$APPS_DIR/App-1.0.AppImage" ]
  [ -e "$APPS_DIR/App-2.0.AppImage" ]
  [ "$(ls -A "$APPS_DIR" | wc -l)" -eq 1 ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Version)" = "2.0" ]
  [[ $output == *"Removed the previous payload"* ]]
}

@test "install: --replace works when the new build keeps the same filename" {
  make_appimage "$HOME/Downloads/App.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/App.AppImage"

  make_appimage "$HOME/Downloads/App.AppImage" --name "Same App" --version "2.0"
  local sum
  sum=$(sha256sum -- "$HOME/Downloads/App.AppImage" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-install "$HOME/Downloads/App.AppImage" --replace
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/Downloads/App.AppImage" ]
  [ "$(sha256sum -- "$APPS_DIR/App.AppImage" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Version)" = "2.0" ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Payload)" = "$APPS_DIR/App.AppImage" ]
  payload_sha=$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Payload-SHA256)
  [[ $payload_sha =~ ^[0-9a-f]{64}$ ]]
  [ "$payload_sha" = "$sum" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.backup.*' -print -quit)" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
}

@test "install: --replace sweeps an old icon of a different resolution" {
  make_appimage "$HOME/Downloads/App-1.0.AppImage" --name "Same App" --icon-128
  omarchy-appimage-install "$HOME/Downloads/App-1.0.AppImage"
  [ -f "$ICON_BASE/128x128/apps/same-app.png" ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Icon)" = "$ICON_BASE/128x128/apps/same-app.png" ]

  make_appimage "$HOME/Downloads/App-2.0.AppImage" --name "Same App"
  omarchy-appimage-install "$HOME/Downloads/App-2.0.AppImage" --replace

  [ ! -e "$ICON_BASE/128x128/apps/same-app.png" ]
  [ -f "$ICONS_DIR/same-app.png" ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Icon)" = "$ICONS_DIR/same-app.png" ]
  [ "$(find "$ICON_BASE" -name 'same-app.*' -type f | wc -l)" -eq 1 ]
}

@test "install: the interactive prompt offers to replace, and declining aborts" {
  make_appimage "$HOME/Downloads/App-1.0.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/App-1.0.AppImage"

  make_appimage "$HOME/Downloads/App-2.0.AppImage" --name "Same App" --version "2.0"

  # Declining leaves the old install untouched.
  GUM_FILE="$HOME/Downloads/App-2.0.AppImage" GUM_CONFIRM=no run omarchy-appimage-install
  [ "$status" -ne 0 ]
  [ -e "$APPS_DIR/App-1.0.AppImage" ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Version)" = "1.0" ]

  # Accepting upgrades, and names both versions in the prompt.
  GUM_FILE="$HOME/Downloads/App-2.0.AppImage" GUM_CONFIRM=yes run omarchy-appimage-install
  [ "$status" -eq 0 ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Version)" = "2.0" ]
  [ ! -e "$APPS_DIR/App-1.0.AppImage" ]
  [[ $(stub_log_for gum) == *"1.0 with 2.0"* ]]
}

@test "install: still refuses a collision non-interactively without --replace" {
  make_appimage "$HOME/Downloads/One.AppImage" --name "Same App"
  omarchy-appimage-install "$HOME/Downloads/One.AppImage"

  make_appimage "$HOME/Downloads/Two.AppImage" --name "Same App"
  run omarchy-appimage-install "$HOME/Downloads/Two.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"--replace"* ]]
  [ -e "$HOME/Downloads/Two.AppImage" ]
}

@test "install: records the payload path in its own key, unescaped for plain paths" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Payload)" = "$APPS_DIR/Foo.AppImage" ]
}

@test "install: the payload key round-trips shell metacharacters" {
  nasty='We"ird $ubuntu `x` 100% (1).AppImage'
  make_appimage "$HOME/Downloads/$nasty" --name "Nasty"
  omarchy-appimage-install "$HOME/Downloads/$nasty"

  # No escaping is needed for these: only backslash and a leading space are
  # transformed by desktop-entry string escaping.
  [ "$(desktop_key "$DESKTOP_DIR/Nasty.desktop" X-AppImage-Payload)" = "$APPS_DIR/$nasty" ]
  run desktop-file-validate "$DESKTOP_DIR/Nasty.desktop"
  [ "$status" -eq 0 ]
}

@test "install: a plain .DirIcon with no extension installs as a usable png" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --diricon-plain
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]

  # The extension comes from content, not the path: ${path##*.} on
  # .../extract-XXXX/squashfs-root/.DirIcon yields "DirIcon", which no icon
  # loader would ever find.
  [ -z "$(find "$ICON_BASE" -name 'foo.DirIcon')" ]
  [ -n "$(find "$ICON_BASE" -name 'foo.png' -type f)" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Icon)" = "foo" ]
}

@test "install: an icon symlink outside the extract is not installed" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  sentinel="$TESTROOT/not-an-icon"
  printf 'sentinel-bytes\n' >"$sentinel"
  run env APPIMAGE_EXTRACT_ESCAPE_ICON="$sentinel" \
    omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Icon)" = "application-x-executable" ]
  [ "$(cat "$sentinel")" = "sentinel-bytes" ]
  ! grep -R -q sentinel-bytes "$ICON_BASE"
}

@test "install: an icon that cannot be installed does not strand the payload" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  # Block only the size subdirectory, not $ICON_BASE itself: install creates
  # the base early, before the payload is published, so breaking that would
  # fail for a different reason. The 1x1 fixture icon resolves to 256x256.
  rm -rf "$ICON_BASE/256x256"
  : >"$ICON_BASE/256x256"

  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [[ $output == *"Could not install the bundle's icon"* ]]

  # The install still completed rather than aborting under set -e with the
  # user's file relocated and nothing pointing at it.
  [ -x "$APPS_DIR/Foo.AppImage" ]
  [ -f "$DESKTOP_DIR/Foo.desktop" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Icon)" = "application-x-executable" ]
  run desktop-file-validate "$DESKTOP_DIR/Foo.desktop"
  [ "$status" -eq 0 ]
}

@test "install: a non-executable download still yields the bundle's metadata" {
  # Browsers save AppImages without the executable bit. Extraction executes the
  # bundle, so without chmod first the metadata is silently lost and the app is
  # named after its filename.
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Real Name" \
    --categories "Network;" --version "9.9"
  chmod -x "$HOME/Downloads/Foo.AppImage"

  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [[ $output != *"could not extract"* ]]

  [ -f "$DESKTOP_DIR/Real Name.desktop" ]
  [ "$(desktop_key "$DESKTOP_DIR/Real Name.desktop" Categories)" = "Network;" ]
  [ "$(desktop_key "$DESKTOP_DIR/Real Name.desktop" X-AppImage-Version)" = "9.9" ]
  [ -x "$APPS_DIR/Foo.AppImage" ]
}

inspect_json() {
  printf '%s\n' "$output" | awk '/^\{/{line=$0} END{print line}'
}

@test "install: --inspect reports an update and leaves both files in place" {
  export APPIMAGE_EXEC_LOG="$TESTROOT/exec.log"
  make_appimage "$HOME/Downloads/App-1.0.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/App-1.0.AppImage"

  make_appimage "$HOME/Downloads/App-2.0.AppImage" --name "Same App" --version "2.0"
  : >"$APPIMAGE_EXEC_LOG"
  run omarchy-appimage-install --inspect "$HOME/Downloads/App-2.0.AppImage"
  [ ! -s "$APPIMAGE_EXEC_LOG" ]
  [ "$status" -eq 0 ]
  [ -e "$HOME/Downloads/App-2.0.AppImage" ]
  [ -e "$APPS_DIR/App-1.0.AppImage" ]
  [ ! -e "$APPS_DIR/App-2.0.AppImage" ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Version)" = "1.0" ]

  json=$(inspect_json)
  jq -e --arg target "$APPS_DIR/App-2.0.AppImage" --arg old "$APPS_DIR/App-1.0.AppImage" \
    '.ok == true and .existing == true and .sameFile == false and .payloadConflict == false and .name == "Same App" and .version == "2.0" and .oldVersion == "1.0" and .target == $target and .oldPayload == $old and .warning == ""' <<<"$json"
}

@test "install: --inspect of a new app installs nothing" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.0"
  run omarchy-appimage-install --inspect "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ ! -e "$APPS_DIR/Foo.AppImage" ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]

  json=$(inspect_json)
  jq -e '.existing == false and .sameFile == false and .payloadConflict == false and .name == "Foo" and .version == "1.0"' <<<"$json"
}

@test "install: --inspect of the installed payload reports sameFile" {
  local before
  make_appimage "$HOME/Downloads/App.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/App.AppImage"

  before=$(sha256sum -- "$DESKTOP_DIR/Same App.desktop" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-install --inspect "$APPS_DIR/App.AppImage"
  [ "$status" -eq 0 ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Version)" = "1.0" ]
  [ "$(sha256sum -- "$DESKTOP_DIR/Same App.desktop" | awk 'NR==1 { print $1 }')" = "$before" ]

  json=$(inspect_json)
  jq -e --arg path "$APPS_DIR/App.AppImage" \
    '.existing == true and .sameFile == true and .payloadConflict == false and .target == $path and .oldPayload == $path' <<<"$json"
}

@test "install: --inspect of a same-name file reports an in-place update" {
  make_appimage "$HOME/Downloads/App.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/App.AppImage"

  make_appimage "$HOME/Downloads/App.AppImage" --name "Same App" --version "2.0"
  run omarchy-appimage-install --inspect "$HOME/Downloads/App.AppImage"
  [ "$status" -eq 0 ]
  [ -e "$HOME/Downloads/App.AppImage" ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Version)" = "1.0" ]

  json=$(inspect_json)
  jq -e --arg target "$APPS_DIR/App.AppImage" \
    '.existing == true and .sameFile == false and .payloadConflict == false and .version == "2.0" and .oldVersion == "1.0" and .target == $target and .oldPayload == $target' <<<"$json"
}

@test "install: --inspect reports a destination owned by a different app" {
  make_appimage "$HOME/Downloads/Other.AppImage" --name "Other"
  omarchy-appimage-install "$HOME/Downloads/Other.AppImage"

  make_appimage "$HOME/Downloads/Other.AppImage" --name "Different"
  run omarchy-appimage-install --inspect "$HOME/Downloads/Other.AppImage"
  [ "$status" -eq 0 ]
  [ -e "$APPS_DIR/Other.AppImage" ]
  [ -e "$HOME/Downloads/Other.AppImage" ]
  [ ! -e "$DESKTOP_DIR/Different.desktop" ]

  json=$(inspect_json)
  jq -e '.existing == false and .payloadConflict == true and .name == "Different"' <<<"$json"
}

@test "install: an unlisted file with the same basename and different bytes is left untouched" {
  make_appimage "$APPS_DIR/Foo.AppImage" --name "Unlisted" --version "1.0"
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Incoming" --version "2.0"
  local occupant source mode
  occupant=$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')
  source=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  mode=$(stat -c %a -- "$APPS_DIR/Foo.AppImage")
  [ "$occupant" != "$source" ]

  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"already exists in Applications"* ]]
  [[ $output == *"not this app's current payload"* ]]
  [ "$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$occupant" ]
  [ "$(stat -c %a -- "$APPS_DIR/Foo.AppImage")" = "$mode" ]
  [ "$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$source" ]
  [ -z "$(ls -A "$DESKTOP_DIR")" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
  # make_appimage leaves a sidecar script beside the fixture. Nothing else may.
  [ "$(find "$APPS_DIR" -mindepth 1 -maxdepth 1 -printf '%f\n' | sort)" = $'Foo.AppImage\nFoo.AppImage.behaviour' ]
}

@test "install: --inspect reports an unlisted same-basename file as a payload conflict" {
  make_appimage "$APPS_DIR/Foo.AppImage" --name "Unlisted" --version "1.0"
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Incoming" --version "2.0"
  local occupant
  occupant=$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')

  run omarchy-appimage-install --inspect "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ "$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$occupant" ]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ -z "$(ls -A "$DESKTOP_DIR")" ]

  json=$(inspect_json)
  jq -e --arg target "$APPS_DIR/Foo.AppImage" \
    '.ok == true and .existing == false and .sameFile == false and .payloadConflict == true and .name == "Incoming" and .target == $target' <<<"$json"
}

@test "install: identical bytes at an unlisted same basename stay in place" {
  make_appimage "$APPS_DIR/Foo.AppImage" --name "Foo" --version "1.0"
  cp -- "$APPS_DIR/Foo.AppImage" "$HOME/Downloads/Foo.AppImage"
  local inode sum
  inode=$(stat -c %i -- "$APPS_DIR/Foo.AppImage")
  sum=$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')
  [[ ! $HOME/Downloads/Foo.AppImage -ef $APPS_DIR/Foo.AppImage ]]

  run omarchy-appimage-install --inspect "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  json=$(inspect_json)
  jq -e --arg target "$APPS_DIR/Foo.AppImage" \
    '.existing == false and .sameFile == true and .payloadConflict == false and .target == $target' <<<"$json"

  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [[ $output == *"Already in place"* ]]
  [ "$(stat -c %i -- "$APPS_DIR/Foo.AppImage")" = "$inode" ]
  [ "$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ "$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ -f "$DESKTOP_DIR/Foo.desktop" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Payload)" = "$APPS_DIR/Foo.AppImage" ]
  payload_sha=$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Payload-SHA256)
  [[ $payload_sha =~ ^[0-9a-f]{64}$ ]]
  [ "$payload_sha" = "$sum" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
}

@test "install: a destination owned by a different launcher is not overwritten" {
  make_appimage "$HOME/Downloads/Other.AppImage" --name "Other" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/Other.AppImage"
  make_appimage "$HOME/Downloads/Other.AppImage" --name "Different" --version "2.0"
  local occupant source
  occupant=$(sha256sum -- "$APPS_DIR/Other.AppImage" | awk 'NR==1 { print $1 }')
  source=$(sha256sum -- "$HOME/Downloads/Other.AppImage" | awk 'NR==1 { print $1 }')

  run omarchy-appimage-install "$HOME/Downloads/Other.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"not this app's current payload"* ]]
  [ "$(sha256sum -- "$APPS_DIR/Other.AppImage" | awk 'NR==1 { print $1 }')" = "$occupant" ]
  [ "$(sha256sum -- "$HOME/Downloads/Other.AppImage" | awk 'NR==1 { print $1 }')" = "$source" ]
  [ ! -e "$DESKTOP_DIR/Different.desktop" ]
  [ "$(desktop_key "$DESKTOP_DIR/Other.desktop" X-AppImage-Version)" = "1.0" ]
}

@test "install: --replace does not overwrite an unlisted file when the old payload is a different path" {
  make_appimage "$HOME/Downloads/App-1.0.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/App-1.0.AppImage"
  make_appimage "$APPS_DIR/App-2.0.AppImage" --name "Unlisted" --version "9.0"
  make_appimage "$HOME/Downloads/App-2.0.AppImage" --name "Same App" --version "2.0"
  local occupant old source mode
  occupant=$(sha256sum -- "$APPS_DIR/App-2.0.AppImage" | awk 'NR==1 { print $1 }')
  old=$(sha256sum -- "$APPS_DIR/App-1.0.AppImage" | awk 'NR==1 { print $1 }')
  source=$(sha256sum -- "$HOME/Downloads/App-2.0.AppImage" | awk 'NR==1 { print $1 }')
  mode=$(stat -c %a -- "$APPS_DIR/App-2.0.AppImage")

  run omarchy-appimage-install --replace "$HOME/Downloads/App-2.0.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"not this app's current payload"* ]]
  [ "$(sha256sum -- "$APPS_DIR/App-2.0.AppImage" | awk 'NR==1 { print $1 }')" = "$occupant" ]
  [ "$(stat -c %a -- "$APPS_DIR/App-2.0.AppImage")" = "$mode" ]
  [ "$(sha256sum -- "$APPS_DIR/App-1.0.AppImage" | awk 'NR==1 { print $1 }')" = "$old" ]
  [ "$(sha256sum -- "$HOME/Downloads/App-2.0.AppImage" | awk 'NR==1 { print $1 }')" = "$source" ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Version)" = "1.0" ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Payload)" = "$APPS_DIR/App-1.0.AppImage" ]
  [ ! -e "$DESKTOP_DIR/Unlisted.desktop" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
}

@test "install: a URL whose basename is an unlisted different file is refused" {
  make_appimage "$APPS_DIR/Bar.AppImage" --name "Sitting" --version "1.0"
  make_appimage "$TESTROOT/remote-payload" --name "Remote App" --version "2.0"
  local occupant mode sha
  occupant=$(sha256sum -- "$APPS_DIR/Bar.AppImage" | awk 'NR==1 { print $1 }')
  mode=$(stat -c %a -- "$APPS_DIR/Bar.AppImage")
  sha=$(sha256sum -- "$TESTROOT/remote-payload" | awk 'NR==1 { print $1 }')
  [ "$occupant" != "$sha" ]

  run env CURL_FIXTURE="$TESTROOT/remote-payload" \
    omarchy-appimage-install --sha256="$sha" --confirm-exec \
    "https://example.com/Bar.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"not this app's current payload"* ]]
  [ "$(sha256sum -- "$APPS_DIR/Bar.AppImage" | awk 'NR==1 { print $1 }')" = "$occupant" ]
  [ "$(stat -c %a -- "$APPS_DIR/Bar.AppImage")" = "$mode" ]
  [ -e "$TESTROOT/remote-payload" ]
  [ -z "$(ls -A "$DESKTOP_DIR")" ]
  [ -z "$(find "$APPS_DIR" -name '.download.*' -print -quit)" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
  # make_appimage leaves a sidecar script beside the fixture. Nothing else may.
  [ "$(find "$APPS_DIR" -mindepth 1 -maxdepth 1 -printf '%f\n' | sort)" = $'Bar.AppImage\nBar.AppImage.behaviour' ]
}

@test "install: --inspect does not mark a non-executable file executable" {
  export APPIMAGE_EXEC_LOG="$TESTROOT/exec.log"
  : >"$APPIMAGE_EXEC_LOG"
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "3.0"
  chmod -x "$HOME/Downloads/Foo.AppImage"
  before=$(stat -c %a "$HOME/Downloads/Foo.AppImage")

  run omarchy-appimage-install --inspect "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ "$(stat -c %a "$HOME/Downloads/Foo.AppImage")" = "$before" ]
  [ ! -x "$HOME/Downloads/Foo.AppImage" ]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -z "$(find "$XDG_CACHE_HOME/omarchy-appimage" -mindepth 1 -print -quit 2>/dev/null || true)" ]

  json=$(inspect_json)
  jq -e '.name == "Foo" and .version == "3.0" and .existing == false and .warning == ""' <<<"$json"
}

@test "install: --inspect of a type-1 bundle uses the filename and does not execute" {
  export APPIMAGE_EXEC_LOG="$TESTROOT/exec.log"
  : >"$APPIMAGE_EXEC_LOG"
  make_appimage "$HOME/Downloads/Legacy.AppImage" --type 1 --name "Real"
  chmod -x "$HOME/Downloads/Legacy.AppImage"

  run omarchy-appimage-install --inspect "$HOME/Downloads/Legacy.AppImage"
  [ "$status" -eq 0 ]
  [ ! -x "$HOME/Downloads/Legacy.AppImage" ]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]

  json=$(inspect_json)
  jq -e '.name == "Legacy" and .version == "" and .versionSource == "" and .warning == "This is a type-1 AppImage. Confirm shows the filename."' <<<"$json"
}

@test "install: --inspect does not follow a symlink into the bundle" {
  export APPIMAGE_EXEC_LOG="$TESTROOT/exec.log"
  : >"$APPIMAGE_EXEC_LOG"
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.0"
  ln -s "Foo.AppImage" "$HOME/Downloads/Link.AppImage"

  run omarchy-appimage-install --inspect "$HOME/Downloads/Link.AppImage"
  [ "$status" -eq 0 ]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]
  [ -x "$HOME/Downloads/Foo.AppImage" ]

  json=$(inspect_json)
  jq -e '.name == "Link" and .version == "" and .warning == "This path is a symlink. Confirm shows the filename."' <<<"$json"
}

@test "install: --inspect names python when python3 is missing and does not execute" {
  export APPIMAGE_EXEC_LOG="$TESTROOT/exec.log"
  : >"$APPIMAGE_EXEC_LOG"
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "3.0"
  chmod -x "$HOME/Downloads/Foo.AppImage"
  before=$(stat -c %a "$HOME/Downloads/Foo.AppImage")

  run_install_missing 1 0 --inspect "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ "$(stat -c %a "$HOME/Downloads/Foo.AppImage")" = "$before" ]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]

  json=$(inspect_json)
  jq -e '.name == "Foo" and .version == "" and (.warning | contains("omarchy pkg add python")) and (.warning | contains("squashfs-tools") | not)' <<<"$json"
}

@test "install: --inspect names squashfs-tools when unsquashfs is missing and does not execute" {
  export APPIMAGE_EXEC_LOG="$TESTROOT/exec.log"
  : >"$APPIMAGE_EXEC_LOG"
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "3.0"
  chmod -x "$HOME/Downloads/Foo.AppImage"

  run_install_missing 0 1 --inspect "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]

  json=$(inspect_json)
  jq -e '.name == "Foo" and .version == "" and (.warning | contains("omarchy pkg add squashfs-tools")) and (.warning | contains("python") | not)' <<<"$json"
}

@test "install: --inspect names both preview packages when both are missing" {
  export APPIMAGE_EXEC_LOG="$TESTROOT/exec.log"
  : >"$APPIMAGE_EXEC_LOG"
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "3.0"

  run_install_missing 1 1 --inspect "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]

  json=$(inspect_json)
  jq -e '.warning | contains("omarchy pkg add python squashfs-tools")' <<<"$json"
}

@test "install: --inspect keeps a missing-python warning on an update" {
  export APPIMAGE_EXEC_LOG="$TESTROOT/exec.log"
  make_appimage "$HOME/Downloads/Old.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/Old.AppImage"
  # The filename stem matches the installed launcher, so this is an update even
  # though the preview cannot read the bundled name.
  make_appimage "$HOME/Downloads/Same App.AppImage" --name "Same App" --version "2.0"
  : >"$APPIMAGE_EXEC_LOG"

  run_install_missing 1 0 --inspect "$HOME/Downloads/Same App.AppImage"
  [ "$status" -eq 0 ]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]
  [ -e "$APPS_DIR/Old.AppImage" ]
  [ ! -e "$APPS_DIR/Same App.AppImage" ]

  json=$(inspect_json)
  jq -e '.existing == true and .name == "Same App" and .version == "" and (.warning | contains("omarchy pkg add python"))' <<<"$json"
}

@test "install: --inspect of a large file does not copy it and does not run it" {
  export APPIMAGE_EXEC_LOG="$TESTROOT/exec.log"
  : >"$APPIMAGE_EXEC_LOG"
  make_appimage "$HOME/Downloads/Big-3.1.4.AppImage" --name "Big" --version "9.0"
  chmod -x "$HOME/Downloads/Big-3.1.4.AppImage"
  truncate -s 600M "$HOME/Downloads/Big-3.1.4.AppImage"
  [ "$(stat -c %s "$HOME/Downloads/Big-3.1.4.AppImage")" -gt 524288000 ]

  preview_tmp="$TESTROOT/preview-tmp"
  mkdir -p "$preview_tmp"
  before=$(find /tmp -name 'omarchy-appimage-*' -print 2>/dev/null | sort)

  run env TMPDIR="$preview_tmp" omarchy-appimage-install --inspect "$HOME/Downloads/Big-3.1.4.AppImage"
  [ "$status" -eq 0 ]
  [ ! -x "$HOME/Downloads/Big-3.1.4.AppImage" ]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]
  [ -z "$(find "$preview_tmp" -mindepth 1 -print)" ]
  after=$(find /tmp -name 'omarchy-appimage-*' -print 2>/dev/null | sort)
  [ "$before" = "$after" ]

  json=$(inspect_json)
  jq -e '.name == "Big" and .version == "9.0" and .versionSource == "desktop" and .warning == ""' <<<"$json"
}

@test "install: --inspect labels a filename version and ignores Version=" {
  export APPIMAGE_EXEC_LOG="$TESTROOT/exec.log"
  : >"$APPIMAGE_EXEC_LOG"
  make_appimage "$HOME/Downloads/Northwind-2.4.1.AppImage" --name "Northwind" --spec-version "1.0"
  chmod -x "$HOME/Downloads/Northwind-2.4.1.AppImage"

  run omarchy-appimage-install --inspect "$HOME/Downloads/Northwind-2.4.1.AppImage"
  [ "$status" -eq 0 ]
  [ ! -x "$HOME/Downloads/Northwind-2.4.1.AppImage" ]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]

  json=$(inspect_json)
  jq -e '.name == "Northwind" and .version == "2.4.1" and .versionSource == "filename" and .warning == ""' <<<"$json"
}

@test "install: --inspect keeps X-AppImage-Version ahead of the filename" {
  make_appimage "$HOME/Downloads/App-1.0.AppImage" --name "Same App" --version "9.9" --spec-version "1.0"
  run omarchy-appimage-install --inspect "$HOME/Downloads/App-1.0.AppImage"
  [ "$status" -eq 0 ]
  json=$(inspect_json)
  jq -e '.version == "9.9" and .versionSource == "desktop"' <<<"$json"
}

@test "install: --inspect labels filename versions on an update" {
  make_appimage "$HOME/Downloads/Old-1.0.AppImage" --name "Same App"
  omarchy-appimage-install "$HOME/Downloads/Old-1.0.AppImage"
  make_appimage "$HOME/Downloads/Same App-2.5.0.AppImage" --name "Same App"
  run omarchy-appimage-install --inspect "$HOME/Downloads/Same App-2.5.0.AppImage"
  [ "$status" -eq 0 ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Version)" = "" ]
  json=$(inspect_json)
  jq -e '.existing == true and .name == "Same App" and .version == "2.5.0" and .versionSource == "filename" and .oldVersion == "1.0" and .oldVersionSource == "filename" and .warning == ""' <<<"$json"
}

@test "install: --inspect names a type-1 file on an update and does not run it" {
  export APPIMAGE_EXEC_LOG="$TESTROOT/exec.log"
  make_appimage "$HOME/Downloads/Old.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/Old.AppImage"
  make_appimage "$HOME/Downloads/Same App.AppImage" --type 1 --name "Real"
  chmod -x "$HOME/Downloads/Same App.AppImage"
  : >"$APPIMAGE_EXEC_LOG"

  run omarchy-appimage-install --inspect "$HOME/Downloads/Same App.AppImage"
  [ "$status" -eq 0 ]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]
  [ ! -x "$HOME/Downloads/Same App.AppImage" ]
  json=$(inspect_json)
  jq -e '.existing == true and .name == "Same App" and .version == "" and .warning == "This is a type-1 AppImage. Confirm shows the filename."' <<<"$json"
}

@test "install: --inspect says when the embedded filesystem size is out of range" {
  export APPIMAGE_EXEC_LOG="$TESTROOT/exec.log"
  : >"$APPIMAGE_EXEC_LOG"
  make_appimage "$HOME/Downloads/Fat.AppImage" --name "Fat" --version "1.0"
  chmod -x "$HOME/Downloads/Fat.AppImage"
  /usr/bin/python3 -I -S - "$HOME/Downloads/Fat.AppImage" <<'PY'
import pathlib, struct, sys
path = pathlib.Path(sys.argv[1])
data = bytearray(path.read_bytes())
idx = data.find(b"hsqs")
if idx < 0:
    raise SystemExit("no squashfs")
struct.pack_into("<Q", data, idx + 40, len(data))
path.write_bytes(data)
PY

  run omarchy-appimage-install --inspect "$HOME/Downloads/Fat.AppImage"
  [ "$status" -eq 0 ]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]
  [ ! -x "$HOME/Downloads/Fat.AppImage" ]
  json=$(inspect_json)
  jq -e '.name == "Fat" and .warning == "The embedded filesystem size is out of range. Confirm shows the filename."' <<<"$json"
}

@test "install: --inspect says when a bundle has no root desktop entry" {
  export APPIMAGE_EXEC_LOG="$TESTROOT/exec.log"
  : >"$APPIMAGE_EXEC_LOG"
  make_appimage "$HOME/Downloads/Empty.AppImage" --bare-squashfs
  chmod -x "$HOME/Downloads/Empty.AppImage"

  run omarchy-appimage-install --inspect "$HOME/Downloads/Empty.AppImage"
  [ "$status" -eq 0 ]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]
  json=$(inspect_json)
  jq -e '.name == "Empty" and .warning == "This AppImage has no root desktop entry. Confirm shows the filename."' <<<"$json"
}

@test "install: --inspect prefers a visible AppRun desktop over an earlier handler" {
  export APPIMAGE_EXEC_LOG="$TESTROOT/exec.log"
  : >"$APPIMAGE_EXEC_LOG"
  make_appimage "$HOME/Downloads/Chosen.AppImage" --name "Chosen" --decoy-set
  chmod -x "$HOME/Downloads/Chosen.AppImage"

  run omarchy-appimage-install --inspect "$HOME/Downloads/Chosen.AppImage"
  [ "$status" -eq 0 ]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]
  json=$(inspect_json)
  jq -e '.name == "Chosen" and .warning == ""' <<<"$json"

  run omarchy-appimage-install "$HOME/Downloads/Chosen.AppImage"
  [ "$status" -eq 0 ]
  [ -f "$DESKTOP_DIR/Chosen.desktop" ]
  [ ! -e "$DESKTOP_DIR/Url Handler.desktop" ]
  [ ! -e "$DESKTOP_DIR/Hidden Handler.desktop" ]
}

@test "install: --inspect still reads a bundle whose ELF section count is zero" {
  export APPIMAGE_EXEC_LOG="$TESTROOT/exec.log"
  : >"$APPIMAGE_EXEC_LOG"
  make_appimage "$HOME/Downloads/Counted.AppImage" --name "Counted" --version "4.0"
  chmod -x "$HOME/Downloads/Counted.AppImage"
  /usr/bin/python3 -I -S - "$HOME/Downloads/Counted.AppImage" <<'PY'
import pathlib, struct, sys
path = pathlib.Path(sys.argv[1])
data = bytearray(path.read_bytes())
if data[4] != 2:
    raise SystemExit("expected ELF64")
e_shoff = struct.unpack_from("<Q", data, 40)[0]
e_shentsize = struct.unpack_from("<H", data, 58)[0]
e_shnum = struct.unpack_from("<H", data, 60)[0]
if e_shnum == 0 or e_shentsize < 64:
    raise SystemExit("fixture is not a normal ELF64")
struct.pack_into("<Q", data, e_shoff + 32, e_shnum)
struct.pack_into("<H", data, 60, 0)
path.write_bytes(data)
PY

  run omarchy-appimage-install --inspect "$HOME/Downloads/Counted.AppImage"
  [ "$status" -eq 0 ]
  [ ! -s "$APPIMAGE_EXEC_LOG" ]
  [ ! -x "$HOME/Downloads/Counted.AppImage" ]
  json=$(inspect_json)
  jq -e '.name == "Counted" and .version == "4.0" and .versionSource == "desktop" and .warning == ""' <<<"$json"
}

@test "install: --inspect rejects a URL and a missing path" {
  run omarchy-appimage-install --inspect "https://example.com/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"does not download"* ]]

  run omarchy-appimage-install --inspect "$HOME/Downloads/Missing.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"No such file"* ]]
}

# A PATH stand-in, not a switch in the installer. It runs the real cp or ln,
# then signals the installer at that step.
signal_on_staging() {
  local tool="$1" dir="$TESTROOT/signal-bin"
  mkdir -p "$dir"
  cat >"$dir/$tool" <<EOF
#!/bin/bash
for arg in "\$@"; do
  case \$arg in
  *.payload.staging.*)
    /usr/bin/$tool "\$@"
    kill -TERM "\$PPID"
    exit 0
    ;;
  esac
done
exec /usr/bin/$tool "\$@"
EOF
  chmod +x "$dir/$tool"
  printf '%s' "$dir"
}

@test "install: cancel during the staging copy leaves the original and no staging file" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  local before dir
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  dir=$(signal_on_staging cp)
  run env PATH="$dir:$PATH" omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 130 ]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ "$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$before" ]
  [ ! -e "$APPS_DIR/Foo.AppImage" ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
}

@test "install: cancel after publish leaves the original in place" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  local before dir
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  dir=$(signal_on_staging ln)
  run env PATH="$dir:$PATH" omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 130 ]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ "$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$before" ]
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [ "$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$before" ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
}

@test "install: a directory at the destination leaves the original and no staging file" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  local before
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  mkdir -p "$APPS_DIR/Foo.AppImage"
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"not this app's current payload"* ]]
  [[ $output != *"Could not publish"* ]]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ "$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$before" ]
  [ -d "$APPS_DIR/Foo.AppImage" ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
}

@test "install: a read-only Applications directory leaves the original untouched" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  local before mode
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  mode=$(stat -c '%a' -- "$HOME/Downloads/Foo.AppImage")
  chmod a-w "$APPS_DIR"
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  local status_install=$status
  chmod u+w "$APPS_DIR"
  [ "$status_install" -ne 0 ]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ "$(stat -c '%a' -- "$HOME/Downloads/Foo.AppImage")" = "$mode" ]
  [ "$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$before" ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
}

@test "install: removes the original only after the published file matches it" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  local before
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [[ $output == *"Moved"* ]]
  [ ! -e "$HOME/Downloads/Foo.AppImage" ]
  [ -x "$APPS_DIR/Foo.AppImage" ]
  [ ! -L "$APPS_DIR/Foo.AppImage" ]
  [ "$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$before" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
}

@test "install: a wrong confirmed digest does not publish or remove the original" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  local before
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-install --sha256=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef \
    "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"SHA-256 mismatch"* ]]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ "$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$before" ]
  [ ! -e "$APPS_DIR/Foo.AppImage" ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
}

@test "install: a local file ignores OMARCHY_APPIMAGE_SHA256" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  run env OMARCHY_APPIMAGE_SHA256=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef \
    omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [[ $output == *"Moved"* ]]
  [ ! -e "$HOME/Downloads/Foo.AppImage" ]
  [ -x "$APPS_DIR/Foo.AppImage" ]
}

@test "install: a confirmed digest must match the published file" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  local before
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-install --sha256="$before" "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/Downloads/Foo.AppImage" ]
  [ "$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$before" ]
}

@test "install: failing to remove the original still finishes the install" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  chmod a-w "$HOME/Downloads"
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  local status_install=$status
  chmod u+w "$HOME/Downloads"
  [ "$status_install" -eq 0 ]
  [[ $output == *"Could not remove the original"* ]]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ -x "$APPS_DIR/Foo.AppImage" ]
  [ -f "$DESKTOP_DIR/Foo.desktop" ]
  cmp -s "$HOME/Downloads/Foo.AppImage" "$APPS_DIR/Foo.AppImage"
}

@test "install: --replace of a file already in Applications keeps that file" {
  make_appimage "$APPS_DIR/Old.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$APPS_DIR/Old.AppImage"
  make_appimage "$APPS_DIR/New.AppImage" --name "Same App" --version "2.0"
  local inode
  inode=$(stat -c '%i' -- "$APPS_DIR/New.AppImage")
  run omarchy-appimage-install --replace "$APPS_DIR/New.AppImage"
  [ "$status" -eq 0 ]
  [[ $output == *"Already in place"* ]]
  [ "$(stat -c '%i' -- "$APPS_DIR/New.AppImage")" = "$inode" ]
  [ ! -e "$APPS_DIR/Old.AppImage" ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Version)" = "2.0" ]
}

@test "install: a wrong digest does not remove a file that is already the payload" {
  make_appimage "$APPS_DIR/Old.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$APPS_DIR/Old.AppImage"
  make_appimage "$APPS_DIR/New.AppImage" --name "Same App" --version "2.0"
  local inode
  inode=$(stat -c '%i' -- "$APPS_DIR/New.AppImage")
  run omarchy-appimage-install --replace --sha256=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef \
    "$APPS_DIR/New.AppImage"
  [ "$status" -ne 0 ]
  [ "$(stat -c '%i' -- "$APPS_DIR/New.AppImage")" = "$inode" ]
  [ -e "$APPS_DIR/Old.AppImage" ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Version)" = "1.0" ]
}

@test "install: replacing the installed file itself leaves that file in place" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  local inode
  inode=$(stat -c '%i' -- "$APPS_DIR/Foo.AppImage")
  run omarchy-appimage-install --replace "$APPS_DIR/Foo.AppImage"
  [ "$status" -eq 0 ]
  [[ $output == *"Already in place"* ]]
  [ "$(stat -c '%i' -- "$APPS_DIR/Foo.AppImage")" = "$inode" ]
  [ -f "$DESKTOP_DIR/Foo.desktop" ]
}

@test "install: a hard link of the previous payload is not the only copy we delete" {
  make_appimage "$APPS_DIR/Old.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$APPS_DIR/Old.AppImage"
  ln "$APPS_DIR/Old.AppImage" "$HOME/Downloads/New.AppImage"
  run omarchy-appimage-install --replace "$HOME/Downloads/New.AppImage"
  [ "$status" -eq 0 ]
  [ -e "$APPS_DIR/New.AppImage" ]
  [ ! -L "$APPS_DIR/New.AppImage" ]
  [ ! -e "$HOME/Downloads/New.AppImage" ]
  [ ! -e "$APPS_DIR/Old.AppImage" ]
  [ -f "$DESKTOP_DIR/Same App.desktop" ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Version)" = "1.0" ]
}

# Plants an occupant at the publish link's destination, then runs the real ln.
# The installer still calls ln, still holds the lock, and still decides what a
# failed link means. This does not skip any of those.
plant_on_publish_ln() {
  local kind="$1" dir="$TESTROOT/plant-bin" sentinel="$TESTROOT/sentinel"
  mkdir -p "$dir"
  printf 'sentinel\n' >"$sentinel"
  cat >"$dir/ln" <<EOF
#!/bin/bash
planted=0
for arg in "\$@"; do
  case \$arg in
  *.payload.staging.*) planted=1 ;;
  esac
done
if [[ \$planted -eq 1 ]]; then
  dest="\${@: -1}"
  case "$kind" in
  file)
    printf 'not-the-payload\n' >"\$dest"
    ;;
  symlink)
    /usr/bin/ln -s -- "$sentinel" "\$dest"
    ;;
  esac
fi
exec /usr/bin/ln "\$@"
EOF
  chmod +x "$dir/ln"
  printf '%s' "$dir"
}

@test "install: a destination created between the check and publish is not overwritten" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.0"
  local before dir
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  dir=$(plant_on_publish_ln file)
  run env PATH="$dir:$PATH" omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"already exists in Applications"* ]]
  [[ $output == *"not this app's current payload"* ]]
  [ "$(cat "$APPS_DIR/Foo.AppImage")" = "not-the-payload" ]
  [ ! -L "$APPS_DIR/Foo.AppImage" ]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ "$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$before" ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
}

@test "install: a symlink appearing at the destination is not followed or replaced" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.0"
  local before dir
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  dir=$(plant_on_publish_ln symlink)
  run env PATH="$dir:$PATH" omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"not this app's current payload"* ]]
  [ -L "$APPS_DIR/Foo.AppImage" ]
  [ "$(readlink "$APPS_DIR/Foo.AppImage")" = "$TESTROOT/sentinel" ]
  [ "$(cat "$TESTROOT/sentinel")" = "sentinel" ]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ "$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$before" ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
}

@test "install: a symlink already at the destination is left untouched" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.0"
  printf 'sentinel\n' >"$TESTROOT/sentinel"
  ln -s "$TESTROOT/sentinel" "$APPS_DIR/Foo.AppImage"
  local before
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"not this app's current payload"* ]]
  [ -L "$APPS_DIR/Foo.AppImage" ]
  [ "$(readlink "$APPS_DIR/Foo.AppImage")" = "$TESTROOT/sentinel" ]
  [ "$(cat "$TESTROOT/sentinel")" = "sentinel" ]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ "$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$before" ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
}

@test "install: two concurrent installs of the same basename cannot clobber a payload" {
  mkdir -p "$TESTROOT/a" "$TESTROOT/b"
  make_appimage "$TESTROOT/a/Foo.AppImage" --name "One" --version "1.0"
  make_appimage "$TESTROOT/b/Foo.AppImage" --name "Two" --version "2.0"
  local sum_a sum_b size_a size_b pid_a pid_b st_a st_b pub pub_size
  sum_a=$(sha256sum -- "$TESTROOT/a/Foo.AppImage" | awk 'NR==1 { print $1 }')
  sum_b=$(sha256sum -- "$TESTROOT/b/Foo.AppImage" | awk 'NR==1 { print $1 }')
  size_a=$(stat -c '%s' -- "$TESTROOT/a/Foo.AppImage")
  size_b=$(stat -c '%s' -- "$TESTROOT/b/Foo.AppImage")
  [ "$sum_a" != "$sum_b" ]

  /usr/bin/timeout 60 omarchy-appimage-install "$TESTROOT/a/Foo.AppImage" >"$TESTROOT/out-a" 2>&1 &
  pid_a=$!
  /usr/bin/timeout 60 omarchy-appimage-install "$TESTROOT/b/Foo.AppImage" >"$TESTROOT/out-b" 2>&1 &
  pid_b=$!
  st_a=0
  st_b=0
  wait "$pid_a" || st_a=$?
  wait "$pid_b" || st_b=$?

  [ -f "$APPS_DIR/Foo.AppImage" ]
  [ ! -L "$APPS_DIR/Foo.AppImage" ]
  pub=$(sha256sum -- "$APPS_DIR/Foo.AppImage" | awk 'NR==1 { print $1 }')
  pub_size=$(stat -c '%s' -- "$APPS_DIR/Foo.AppImage")
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
  [ "$(find "$APPS_DIR" -mindepth 1 -maxdepth 1 -printf '%f\n' | sort)" = "Foo.AppImage" ]

  if [[ $pub == "$sum_a" && $st_a -eq 0 && $st_b -ne 0 ]]; then
    [ "$pub_size" = "$size_a" ]
    [ ! -e "$TESTROOT/a/Foo.AppImage" ]
    [ -e "$TESTROOT/b/Foo.AppImage" ]
    [ "$(stat -c '%s' -- "$TESTROOT/b/Foo.AppImage")" = "$size_b" ]
    [ "$(sha256sum -- "$TESTROOT/b/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$sum_b" ]
    [[ $(cat "$TESTROOT/out-a") == *"Moved"* ]]
    [[ $(cat "$TESTROOT/out-b") == *"not this app's current payload"* ]]
    [ -f "$DESKTOP_DIR/One.desktop" ]
    [ ! -e "$DESKTOP_DIR/Two.desktop" ]
    [ "$(desktop_key "$DESKTOP_DIR/One.desktop" X-AppImage-Version)" = "1.0" ]
    [ "$(desktop_key "$DESKTOP_DIR/One.desktop" X-AppImage-Payload)" = "$APPS_DIR/Foo.AppImage" ]
  elif [[ $pub == "$sum_b" && $st_b -eq 0 && $st_a -ne 0 ]]; then
    [ "$pub_size" = "$size_b" ]
    [ ! -e "$TESTROOT/b/Foo.AppImage" ]
    [ -e "$TESTROOT/a/Foo.AppImage" ]
    [ "$(stat -c '%s' -- "$TESTROOT/a/Foo.AppImage")" = "$size_a" ]
    [ "$(sha256sum -- "$TESTROOT/a/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$sum_a" ]
    [[ $(cat "$TESTROOT/out-b") == *"Moved"* ]]
    [[ $(cat "$TESTROOT/out-a") == *"not this app's current payload"* ]]
    [ -f "$DESKTOP_DIR/Two.desktop" ]
    [ ! -e "$DESKTOP_DIR/One.desktop" ]
    [ "$(desktop_key "$DESKTOP_DIR/Two.desktop" X-AppImage-Version)" = "2.0" ]
    [ "$(desktop_key "$DESKTOP_DIR/Two.desktop" X-AppImage-Payload)" = "$APPS_DIR/Foo.AppImage" ]
  else
    echo "concurrent installs did not produce one intact winner and one refusal" >&2
    echo "status a=$st_a b=$st_b pub=$pub" >&2
    echo "---- a ----" >&2
    cat "$TESTROOT/out-a" >&2
    echo "---- b ----" >&2
    cat "$TESTROOT/out-b" >&2
    return 1
  fi
}

@test "install: the install lock is private, kept, and not skipped by an environment variable" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  run env OMARCHY_APPIMAGE_SKIP_LOCK=1 OMARCHY_APPIMAGE_NO_FLOCK=1 \
    omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ -x "$APPS_DIR/Foo.AppImage" ]
  [ -f "$XDG_RUNTIME_DIR/omarchy-appimage-install.lock" ]
  [ ! -L "$XDG_RUNTIME_DIR/omarchy-appimage-install.lock" ]
  [ "$(stat -c '%a' -- "$XDG_RUNTIME_DIR/omarchy-appimage-install.lock")" = "600" ]
  [ ! -e "$APPS_DIR/.install.lock" ]
  [ ! -e /tmp/omarchy-appimage-install.lock ]
}

@test "install: a missing runtime dir locks inside Applications and not in /tmp" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  run env XDG_RUNTIME_DIR=/no/such/omarchy-runtime omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ -x "$APPS_DIR/Foo.AppImage" ]
  [ ! -d /no/such/omarchy-runtime ]
  [ ! -e /tmp/omarchy-appimage-install.lock ]
  [ -f "$APPS_DIR/.install.lock" ]
  [ ! -L "$APPS_DIR/.install.lock" ]
  [ "$(stat -c '%a' -- "$APPS_DIR/.install.lock")" = "600" ]
}

@test "install: a symlink lock file is refused and not followed" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  local before
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  printf 'sentinel\n' >"$TESTROOT/lock-target"
  ln -s "$TESTROOT/lock-target" "$XDG_RUNTIME_DIR/omarchy-appimage-install.lock"
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"symlink"* ]]
  [ -L "$XDG_RUNTIME_DIR/omarchy-appimage-install.lock" ]
  [ "$(readlink "$XDG_RUNTIME_DIR/omarchy-appimage-install.lock")" = "$TESTROOT/lock-target" ]
  [ "$(cat "$TESTROOT/lock-target")" = "sentinel" ]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ "$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$before" ]
  [ ! -e "$APPS_DIR/Foo.AppImage" ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
}

@test "install: --inspect does not take the install lock" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.0"
  run omarchy-appimage-install --inspect "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ ! -e "$XDG_RUNTIME_DIR/omarchy-appimage-install.lock" ]
  [ ! -e "$APPS_DIR/.install.lock" ]
  [ ! -e /tmp/omarchy-appimage-install.lock ]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ ! -e "$APPS_DIR/Foo.AppImage" ]
  [ ! -e "$ICONS_DIR/foo.png" ]
  [ -z "$(find "$DESKTOP_DIR" -name '.appimage-launcher.*' -print -quit)" ]
  [ -z "$(find "$HOME/.cache/omarchy-appimage" -mindepth 1 -print -quit 2>/dev/null)" ]
}

# Lock refusal is before publish. The download (the only copy) stays put.
assert_foo_unpublished() {
  local before=$1
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ "$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$before" ]
  [ ! -e "$APPS_DIR/Foo.AppImage" ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
  [ ! -e /tmp/omarchy-appimage-install.lock ]
}

@test "install: a hard-linked lock is refused and the other name is unchanged" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  local before lock other
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  other="$TESTROOT/not-the-lock"
  lock="$XDG_RUNTIME_DIR/omarchy-appimage-install.lock"
  printf 'keep-these-bytes\n' >"$other"
  chmod 644 "$other"
  ln -- "$other" "$lock"
  [ "$lock" -ef "$other" ]
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"hard link"* ]]
  [ "$lock" -ef "$other" ]
  [ "$(stat -c '%a' -- "$other")" = "644" ]
  [ "$(stat -c '%a' -- "$lock")" = "644" ]
  [ "$(cat "$other")" = "keep-these-bytes" ]
  [ "$(cat "$lock")" = "keep-these-bytes" ]
  assert_foo_unpublished "$before"
}

@test "install: a foreign-owned lock is refused and left unchanged" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  local before lock owner
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  lock="$XDG_RUNTIME_DIR/omarchy-appimage-install.lock"
  printf 'foreign-sentinel\n' >"$TESTROOT/foreign-body"
  # A subordinate uid from /etc/subuid, mapped through a user namespace. No sudo.
  /usr/bin/unshare --user --map-auto --map-root-user /usr/bin/bash -c \
    "/usr/bin/cp -- '$TESTROOT/foreign-body' '$lock' && /usr/bin/chown -- 1:1 '$lock' && /usr/bin/chmod -- 644 '$lock'"
  owner=$(stat -c '%u' -- "$lock")
  [ "$owner" != "$(id -u)" ]
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"not owned by this user"* ]]
  [ "$(stat -c '%u' -- "$lock")" = "$owner" ]
  [ "$(stat -c '%a' -- "$lock")" = "644" ]
  [ "$(cat "$lock")" = "foreign-sentinel" ]
  assert_foo_unpublished "$before"
}

@test "install: an existing lock that is not mode 0600 is refused and not chmod'd" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  local before lock
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  lock="$XDG_RUNTIME_DIR/omarchy-appimage-install.lock"
  printf 'plain-lock\n' >"$lock"
  chmod 644 "$lock"
  [ "$(stat -c '%h' -- "$lock")" = "1" ]
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"0600"* ]]
  [ "$(stat -c '%a' -- "$lock")" = "644" ]
  [ "$(stat -c '%h' -- "$lock")" = "1" ]
  [ "$(cat "$lock")" = "plain-lock" ]
  assert_foo_unpublished "$before"
}

@test "install: a directory at the lock path is refused and left a directory" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  local before lock mode
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  lock="$XDG_RUNTIME_DIR/omarchy-appimage-install.lock"
  mkdir -p "$lock/kept"
  printf 'inside\n' >"$lock/kept/file"
  chmod 700 "$lock"
  mode=$(stat -c '%a' -- "$lock")
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"not a regular file"* ]]
  [ -d "$lock" ]
  [ ! -f "$lock" ]
  [ ! -L "$lock" ]
  [ "$(stat -c '%a' -- "$lock")" = "$mode" ]
  [ "$(cat "$lock/kept/file")" = "inside" ]
  assert_foo_unpublished "$before"
}

@test "install: a fifo at the lock path is refused and left a fifo" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  local before lock
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  lock="$XDG_RUNTIME_DIR/omarchy-appimage-install.lock"
  /usr/bin/mkfifo "$lock"
  chmod 644 "$lock"
  run /usr/bin/timeout 15 omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [ "$status" -ne 124 ]
  [[ $output == *"not a regular file"* ]]
  [ -p "$lock" ]
  [ "$(stat -c '%a' -- "$lock")" = "644" ]
  assert_foo_unpublished "$before"
}

@test "install: a symlink runtime dir is refused and not used as the lock parent" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  local before
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  mkdir -p "$TESTROOT/real-run"
  chmod 700 "$TESTROOT/real-run"
  ln -s "$TESTROOT/real-run" "$TESTROOT/linked-run"
  run env XDG_RUNTIME_DIR="$TESTROOT/linked-run" omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"symlink"* ]]
  [ -L "$TESTROOT/linked-run" ]
  [ ! -e "$TESTROOT/real-run/omarchy-appimage-install.lock" ]
  [ ! -e "$APPS_DIR/.install.lock" ]
  assert_foo_unpublished "$before"
}

@test "install: a symlink Applications dir is refused as the lock parent" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  local before
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  mv "$APPS_DIR" "$TESTROOT/real-apps"
  ln -s "$TESTROOT/real-apps" "$APPS_DIR"
  run env XDG_RUNTIME_DIR=/no/such/omarchy-runtime omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"symlink"* ]]
  [ -L "$APPS_DIR" ]
  [ "$(readlink "$APPS_DIR")" = "$TESTROOT/real-apps" ]
  [ ! -e "$TESTROOT/real-apps/.install.lock" ]
  [ ! -e "$TESTROOT/real-apps/Foo.AppImage" ]
  [ -z "$(find "$TESTROOT/real-apps" -name '.payload.staging.*' -print -quit)" ]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ "$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$before" ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ ! -e /tmp/omarchy-appimage-install.lock ]
}

@test "install: an Applications dir owned by another user is refused as the lock parent" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  local before owner
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  /usr/bin/unshare --user --map-auto --map-root-user /usr/bin/bash -c \
    "/usr/bin/chown -- 1:1 '$APPS_DIR' && /usr/bin/chmod -- 777 '$APPS_DIR'"
  owner=$(stat -c '%u' -- "$APPS_DIR")
  [ "$owner" != "$(id -u)" ]
  run env XDG_RUNTIME_DIR=/no/such/omarchy-runtime omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"not owned by this user"* ]]
  [ "$(stat -c '%u' -- "$APPS_DIR")" = "$owner" ]
  [ "$(stat -c '%a' -- "$APPS_DIR")" = "777" ]
  [ ! -e "$APPS_DIR/.install.lock" ]
  assert_foo_unpublished "$before"
}

@test "install: a group-writable Applications dir is refused as the lock parent" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  local before
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  chmod 775 "$APPS_DIR"
  run env XDG_RUNTIME_DIR=/no/such/omarchy-runtime omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"writable"* ]]
  [ "$(stat -c '%a' -- "$APPS_DIR")" = "775" ]
  [ ! -e "$APPS_DIR/.install.lock" ]
  assert_foo_unpublished "$before"
}

@test "install: the lock is a private leftover and an existing 0600 lock is not chmod'd" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  local lock stamp
  lock="$XDG_RUNTIME_DIR/omarchy-appimage-install.lock"
  [ -f "$lock" ]
  [ ! -L "$lock" ]
  [ "$(stat -c '%a' -- "$lock")" = "600" ]
  [ "$(stat -c '%h' -- "$lock")" = "1" ]
  [ "$(stat -c '%u' -- "$lock")" = "$(id -u)" ]
  [ ! -e "$APPS_DIR/.install.lock" ]
  [ ! -e /tmp/omarchy-appimage-install.lock ]
  printf 'kept\n' >"$lock"
  [ "$(stat -c '%a' -- "$lock")" = "600" ]
  stamp=$(stat -c '%z' -- "$lock")
  make_appimage "$HOME/Downloads/Bar.AppImage" --name "Bar"
  run omarchy-appimage-install "$HOME/Downloads/Bar.AppImage"
  [ "$status" -eq 0 ]
  [ -f "$lock" ]
  [ "$(cat "$lock")" = "kept" ]
  [ "$(stat -c '%z' -- "$lock")" = "$stamp" ]
  [ "$(stat -c '%a' -- "$lock")" = "600" ]
  [ "$(stat -c '%h' -- "$lock")" = "1" ]
  [ "$(stat -c '%u' -- "$lock")" = "$(id -u)" ]
  [ -x "$APPS_DIR/Bar.AppImage" ]
}

point_payload() {
  local desktop=$1 path=$2
  sed -i "s|^X-AppImage-Payload=.*|X-AppImage-Payload=${path}|" "$desktop"
}

install_same_app() {
  make_appimage "$HOME/Downloads/App-1.0.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/App-1.0.AppImage" >/dev/null
}

replace_same_app() {
  make_appimage "$HOME/Downloads/App-2.0.AppImage" --name "Same App" --version "2.0"
  run omarchy-appimage-install --replace "$HOME/Downloads/App-2.0.AppImage"
}

assert_same_app_replaced() {
  [ "$status" -eq 0 ]
  [ -e "$APPS_DIR/App-2.0.AppImage" ]
  [ -f "$DESKTOP_DIR/Same App.desktop" ]
  [ ! -L "$DESKTOP_DIR/Same App.desktop" ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Version)" = "2.0" ]
  [ -z "$(find "$DESKTOP_DIR" -name '.appimage-launcher.*' -print -quit)" ]
}

@test "install: --replace keeps a previous payload outside Applications" {
  local outside
  install_same_app
  outside="$TESTROOT/kept.AppImage"
  mv "$APPS_DIR/App-1.0.AppImage" "$outside"
  point_payload "$DESKTOP_DIR/Same App.desktop" "$outside"
  replace_same_app
  assert_same_app_replaced
  [ -e "$outside" ]
  [[ $output == *"Kept the previous payload $outside: it is outside Applications"* ]]
}

@test "install: --replace keeps a previous payload in a subdirectory of Applications" {
  local nested
  install_same_app
  nested="$APPS_DIR/nested/App-1.0.AppImage"
  mkdir -p "$APPS_DIR/nested"
  mv "$APPS_DIR/App-1.0.AppImage" "$nested"
  point_payload "$DESKTOP_DIR/Same App.desktop" "$nested"
  replace_same_app
  assert_same_app_replaced
  [ -e "$nested" ]
  [[ $output == *"Kept the previous payload $nested: it is outside Applications"* ]]
}

@test "install: --replace keeps a symlink payload and does not touch its target" {
  local link target mode
  install_same_app
  target="$TESTROOT/payload-target"
  link="$APPS_DIR/linked.AppImage"
  printf 'target-bytes\n' >"$target"
  chmod 600 "$target"
  mode=$(stat -c '%a' -- "$target")
  ln -s "$target" "$link"
  point_payload "$DESKTOP_DIR/Same App.desktop" "$link"
  replace_same_app
  assert_same_app_replaced
  [ -L "$link" ]
  [ "$(readlink "$link")" = "$target" ]
  [ "$(cat "$target")" = "target-bytes" ]
  [ "$(stat -c '%a' -- "$target")" = "$mode" ]
  [[ $output == *"Kept the previous payload $link: it is outside Applications"* ]]
}

@test "install: --replace keeps a payload another launcher names in Exec" {
  install_same_app
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Other' \
    "Exec=$APPS_DIR/App-1.0.AppImage %U" >"$DESKTOP_DIR/other.desktop"
  replace_same_app
  assert_same_app_replaced
  [ -e "$APPS_DIR/App-1.0.AppImage" ]
  [[ $output == *"Kept the previous payload $APPS_DIR/App-1.0.AppImage: another launcher still uses it"* ]]
}

@test "install: --replace keeps a payload another launcher names through a symlink Exec" {
  local link
  install_same_app
  mkdir -p "$HOME/.local/share/same-app"
  link="$HOME/.local/share/same-app/appimage"
  ln -s "$APPS_DIR/App-1.0.AppImage" "$link"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Other' \
    "Exec=$link %U" >"$DESKTOP_DIR/other.desktop"
  replace_same_app
  assert_same_app_replaced
  [ -e "$APPS_DIR/App-1.0.AppImage" ]
  [ ! -L "$APPS_DIR/App-1.0.AppImage" ]
  [ -L "$link" ]
  [ "$(readlink "$link")" = "$APPS_DIR/App-1.0.AppImage" ]
  [[ $output == *"Kept the previous payload $APPS_DIR/App-1.0.AppImage: another launcher still uses it"* ]]
}

@test "install: --replace keeps a payload another launcher names in TryExec" {
  install_same_app
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Other' \
    "TryExec=$APPS_DIR/App-1.0.AppImage" >"$DESKTOP_DIR/other.desktop"
  replace_same_app
  assert_same_app_replaced
  [ -e "$APPS_DIR/App-1.0.AppImage" ]
  [[ $output == *"another launcher still uses it"* ]]
}

@test "install: --replace keeps a payload another launcher names in X-AppImage-Payload" {
  install_same_app
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Other' \
    "X-AppImage-Payload=$APPS_DIR/App-1.0.AppImage" >"$DESKTOP_DIR/other.desktop"
  replace_same_app
  assert_same_app_replaced
  [ -e "$APPS_DIR/App-1.0.AppImage" ]
  [[ $output == *"another launcher still uses it"* ]]
}

@test "install: a symlink at the launcher is not replaced and strands no payload" {
  local target mode sum
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  target="$TESTROOT/user-desktop"
  printf 'user-bytes\n' >"$target"
  chmod 640 "$target"
  mode=$(stat -c '%a' -- "$target")
  sum=$(sha256sum -- "$target" | awk 'NR==1 { print $1 }')
  ln -s "$target" "$DESKTOP_DIR/Foo.desktop"
  run omarchy-appimage-install --replace "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"is not an AppImage launcher from this plugin; refusing to replace it"* ]]
  [ -L "$DESKTOP_DIR/Foo.desktop" ]
  [ "$(readlink "$DESKTOP_DIR/Foo.desktop")" = "$target" ]
  [ "$(stat -c '%a' -- "$target")" = "$mode" ]
  [ "$(sha256sum -- "$target" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ ! -e "$APPS_DIR/Foo.AppImage" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
  [ -z "$(find "$DESKTOP_DIR" -name '.appimage-launcher.*' -print -quit)" ]
}

@test "install: a dangling launcher symlink is refused" {
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  ln -s "$TESTROOT/missing-desktop" "$DESKTOP_DIR/Foo.desktop"
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"is not an AppImage launcher from this plugin; refusing to replace it"* ]]
  [ -L "$DESKTOP_DIR/Foo.desktop" ]
  [ "$(readlink "$DESKTOP_DIR/Foo.desktop")" = "$TESTROOT/missing-desktop" ]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ ! -e "$APPS_DIR/Foo.AppImage" ]
  run omarchy-appimage-install --replace "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"refusing to replace it"* ]]
  [ -L "$DESKTOP_DIR/Foo.desktop" ]
  [ ! -e "$APPS_DIR/Foo.AppImage" ]
}

@test "install: --replace leaves a foreign desktop file byte-identical" {
  local mode sum
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  printf 'foreign desktop bytes\n' >"$DESKTOP_DIR/Foo.desktop"
  chmod 640 "$DESKTOP_DIR/Foo.desktop"
  mode=$(stat -c '%a' -- "$DESKTOP_DIR/Foo.desktop")
  sum=$(sha256sum -- "$DESKTOP_DIR/Foo.desktop" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-install --replace "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"is not an AppImage launcher from this plugin; refusing to replace it"* ]]
  [ -f "$DESKTOP_DIR/Foo.desktop" ]
  [ ! -L "$DESKTOP_DIR/Foo.desktop" ]
  [ "$(stat -c '%a' -- "$DESKTOP_DIR/Foo.desktop")" = "$mode" ]
  [ "$(sha256sum -- "$DESKTOP_DIR/Foo.desktop" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ ! -e "$APPS_DIR/Foo.AppImage" ]
  [ -z "$(find "$DESKTOP_DIR" -name '.appimage-launcher.*' -print -quit)" ]
}

@test "install: --replace rewrites our launcher as a regular mode 0644 file" {
  make_appimage "$HOME/Downloads/App-1.0.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/App-1.0.AppImage" >/dev/null
  make_appimage "$HOME/Downloads/App-2.0.AppImage" --name "Same App" --version "2.0"
  run omarchy-appimage-install --replace "$HOME/Downloads/App-2.0.AppImage"
  [ "$status" -eq 0 ]
  [ -f "$DESKTOP_DIR/Same App.desktop" ]
  [ ! -L "$DESKTOP_DIR/Same App.desktop" ]
  [ "$(stat -c '%a' -- "$DESKTOP_DIR/Same App.desktop")" = "644" ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Version)" = "2.0" ]
  grep -q 'omarchy-launch-appimage' "$DESKTOP_DIR/Same App.desktop"
  grep -q '^X-AppImage-Payload=' "$DESKTOP_DIR/Same App.desktop"
  [ -z "$(find "$DESKTOP_DIR" -name '.appimage-launcher.*' -print -quit)" ]
  run desktop-file-validate "$DESKTOP_DIR/Same App.desktop"
  [ "$status" -eq 0 ]
}

@test "install: a new launcher is published with ln and leaves no temp file" {
  local dir log
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  dir="$TESTROOT/ln-bin"
  log="$TESTROOT/ln.log"
  mkdir -p "$dir"
  cat >"$dir/ln" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >>"$log"
exec /usr/bin/ln "\$@"
EOF
  chmod +x "$dir/ln"
  run env PATH="$dir:$PATH" omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ -f "$DESKTOP_DIR/Foo.desktop" ]
  [ ! -L "$DESKTOP_DIR/Foo.desktop" ]
  [ "$(stat -c '%a' -- "$DESKTOP_DIR/Foo.desktop")" = "644" ]
  [ -z "$(find "$DESKTOP_DIR" -name '.appimage-launcher.*' -print -quit)" ]
  grep -F '.appimage-launcher.' "$log"
  grep -F -- "$DESKTOP_DIR/Foo.desktop" "$log"
}

@test "install: a launcher name that appears during publish leaves no temp file" {
  local dir
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  dir="$TESTROOT/ln-bin"
  mkdir -p "$dir"
  cat >"$dir/ln" <<'EOF'
#!/bin/bash
plant=0
for arg in "$@"; do
  case $arg in
  *.appimage-launcher.*) plant=1 ;;
  esac
done
if [[ $plant -eq 1 ]]; then
  dest="${@: -1}"
  printf 'foreign-appeared\n' >"$dest"
fi
exec /usr/bin/ln "$@"
EOF
  chmod +x "$dir/ln"
  run env PATH="$dir:$PATH" omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -ne 0 ]
  [[ $output == *"Could not publish the launcher $DESKTOP_DIR/Foo.desktop because that name appeared. Nothing was written there."* ]]
  [ "$(cat "$DESKTOP_DIR/Foo.desktop")" = "foreign-appeared" ]
  [ -z "$(find "$DESKTOP_DIR" -name '.appimage-launcher.*' -print -quit)" ]
}

@test "install: a fresh install does not overwrite an existing icon of that name" {
  local mode sum icon sha
  printf 'kept-icon\n' >"$ICONS_DIR/foo.png"
  chmod 644 "$ICONS_DIR/foo.png"
  mode=$(stat -c '%a' -- "$ICONS_DIR/foo.png")
  sum=$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ "$(cat "$ICONS_DIR/foo.png")" = "kept-icon" ]
  [ "$(stat -c '%a' -- "$ICONS_DIR/foo.png")" = "$mode" ]
  [ "$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')" = "$sum" ]
  # The plain name is taken by an icon we did not record, so the bundle icon
  # is published once, under the alternate name.
  icon="$ICONS_DIR/foo-appimage.png"
  [ -f "$icon" ]
  [ ! -L "$icon" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Icon)" = "foo-appimage" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)" = "$icon" ]
  sha=$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon-SHA256)
  [[ $sha =~ ^[0-9a-f]{64}$ ]]
  [ "$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')" = "$sha" ]
  [[ $output != *"using a generic one."* ]]
}

@test "install: a fresh install does not write through an icon symlink" {
  local target icon sha
  target="$TESTROOT/icon-target"
  printf 'sentinel-icon\n' >"$target"
  ln -s "$target" "$ICONS_DIR/foo.png"
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ -L "$ICONS_DIR/foo.png" ]
  [ "$(readlink "$ICONS_DIR/foo.png")" = "$target" ]
  [ "$(cat "$target")" = "sentinel-icon" ]
  icon="$ICONS_DIR/foo-appimage.png"
  [ -f "$icon" ]
  [ ! -L "$icon" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Icon)" = "foo-appimage" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)" = "$icon" ]
  sha=$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon-SHA256)
  [[ $sha =~ ^[0-9a-f]{64}$ ]]
  [ "$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')" = "$sha" ]
  [[ $output != *"using a generic one."* ]]
}

@test "install: replacing our launcher does not write through an icon symlink" {
  local target mode icon sha
  target="$TESTROOT/icon-target"
  printf 'sentinel-icon\n' >"$target"
  chmod 600 "$target"
  mode=$(stat -c '%a' -- "$target")
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage" >/dev/null
  rm -f "$ICONS_DIR/foo.png"
  ln -s "$target" "$ICONS_DIR/foo.png"
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "2.0"
  run omarchy-appimage-install --replace "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ "$(cat "$target")" = "sentinel-icon" ]
  [ "$(stat -c '%a' -- "$target")" = "$mode" ]
  # The recorded path is a symlink now, so replace neither writes through it
  # nor unlinks it. The new icon uses the alternate name.
  [ -L "$ICONS_DIR/foo.png" ]
  [ "$(readlink "$ICONS_DIR/foo.png")" = "$target" ]
  icon="$ICONS_DIR/foo-appimage.png"
  [ -f "$icon" ]
  [ ! -L "$icon" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Icon)" = "foo-appimage" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)" = "$icon" ]
  sha=$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon-SHA256)
  [[ $sha =~ ^[0-9a-f]{64}$ ]]
  [ "$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')" = "$sha" ]
  [[ $output == *"Left the icon in place: it is outside the icon directory"* ]]
  [[ $output != *"using a generic one."* ]]
}

@test "install: chmod of a symlink payload does not change the target mode" {
  local mode
  make_appimage "$TESTROOT/real.AppImage" --name "Foo"
  chmod a-x "$TESTROOT/real.AppImage"
  mode=$(stat -c '%a' -- "$TESTROOT/real.AppImage")
  ln -s "$TESTROOT/real.AppImage" "$APPS_DIR/Foo.AppImage"
  run omarchy-appimage-install "$APPS_DIR/Foo.AppImage"
  # A symlink at the payload path is an occupant. Install refuses it, and the
  # refusal must not chmod the file the link points at.
  [ "$status" -ne 0 ]
  [[ $output == *"already exists in Applications"* ]]
  [ -L "$APPS_DIR/Foo.AppImage" ]
  [ "$(readlink "$APPS_DIR/Foo.AppImage")" = "$TESTROOT/real.AppImage" ]
  [ "$(stat -c '%a' -- "$TESTROOT/real.AppImage")" = "$mode" ]
}

@test "install: a launcher planted while the lock is held is not overwritten" {
  local lock holder inst found before mode log release i
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  lock="$XDG_RUNTIME_DIR/omarchy-appimage-install.lock"
  log="$TESTROOT/race.out"
  release="$TESTROOT/release.fifo"
  (umask 077 && : >"$lock")
  mkfifo "$release"
  # A fifo release, not a signal: the installer treats TERM as cancel.
  flock -x "$lock" -c "read -r _ <'$release'" &
  holder=$!
  for i in $(seq 1 50); do
    if ! flock -n "$lock" true; then
      break
    fi
    sleep 0.05
  done
  if flock -n "$lock" true; then
    printf '\n' >"$release" || true
    wait "$holder" 2>/dev/null || true
    echo "install lock was not held" >&2
    return 1
  fi
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage" >"$log" 2>&1 &
  inst=$!
  found=0
  for i in $(seq 1 300); do
    if ps -o args= --ppid "$inst" | grep -q '[f]lock'; then
      found=1
      break
    fi
    if ! kill -0 "$inst" 2>/dev/null; then
      break
    fi
    sleep 0.1
  done
  if [[ $found -ne 1 ]]; then
    printf '\n' >"$release" || true
    wait "$holder" 2>/dev/null || true
    wait "$inst" 2>/dev/null || true
    echo "install did not reach flock" >&2
    cat "$log" >&2 || true
    return 1
  fi
  cat >"$DESKTOP_DIR/Foo.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Foo
Exec=$REPO_ROOT/bin/omarchy-launch-appimage %U
X-AppImage-Payload=$TESTROOT/not-the-new-payload
EOF
  before=$(sha256sum -- "$DESKTOP_DIR/Foo.desktop" | awk 'NR==1 { print $1 }')
  mode=$(stat -c '%a' -- "$DESKTOP_DIR/Foo.desktop")
  printf '\n' >"$release"
  wait "$holder" || true
  for i in $(seq 1 200); do
    if ! kill -0 "$inst" 2>/dev/null; then
      break
    fi
    sleep 0.1
  done
  status=0
  if kill -0 "$inst" 2>/dev/null; then
    status=1
    echo "install still running after the lock was released" >&2
    cat "$log" >&2 || true
    kill "$inst" 2>/dev/null || true
    wait "$inst" 2>/dev/null || true
  else
    wait "$inst" || status=$?
  fi
  [ "$status" -ne 0 ]
  [[ $(cat "$log") == *"already exists"* ]]
  [ -f "$DESKTOP_DIR/Foo.desktop" ]
  [ ! -L "$DESKTOP_DIR/Foo.desktop" ]
  [ "$(stat -c '%a' -- "$DESKTOP_DIR/Foo.desktop")" = "$mode" ]
  [ "$(sha256sum -- "$DESKTOP_DIR/Foo.desktop" | awk 'NR==1 { print $1 }')" = "$before" ]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ ! -e "$APPS_DIR/Foo.AppImage" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
}

restore_launcher_modes() {
  chmod u+rwx -- "$DESKTOP_DIR/locked.desktop" 2>/dev/null || true
  chmod u+rwx -- "$DESKTOP_DIR/locked-dir" 2>/dev/null || true
}

@test "install: --replace keeps the payload when another launcher is unreadable" {
  install_same_app
  printf '%s\n' '[Desktop Entry]' 'Type=Application' >"$DESKTOP_DIR/locked.desktop"
  chmod 000 "$DESKTOP_DIR/locked.desktop"
  make_appimage "$HOME/Downloads/App-2.0.AppImage" --name "Same App" --version "2.0"
  run timeout 5 omarchy-appimage-install --replace "$HOME/Downloads/App-2.0.AppImage"
  restore_launcher_modes
  assert_same_app_replaced
  [ -e "$APPS_DIR/App-1.0.AppImage" ]
  [[ $output == *"Kept the previous payload $APPS_DIR/App-1.0.AppImage: it may still be in use"* ]]
  [[ $output == *"You can now find"* ]]
}

@test "install: --replace keeps the payload when another launcher is oversized" {
  install_same_app
  dd if=/dev/zero of="$DESKTOP_DIR/big.desktop" bs=65537 count=1 status=none
  make_appimage "$HOME/Downloads/App-2.0.AppImage" --name "Same App" --version "2.0"
  run timeout 5 omarchy-appimage-install --replace "$HOME/Downloads/App-2.0.AppImage"
  assert_same_app_replaced
  [ -e "$APPS_DIR/App-1.0.AppImage" ]
  [[ $output == *"Kept the previous payload $APPS_DIR/App-1.0.AppImage: it may still be in use"* ]]
  [[ $output == *"You can now find"* ]]
}

@test "install: --replace keeps the payload when another launcher is a symlink" {
  install_same_app
  printf '%s\n' '[Desktop Entry]' 'Type=Application' >"$DESKTOP_DIR/real-other.desktop"
  ln -s "$DESKTOP_DIR/real-other.desktop" "$DESKTOP_DIR/link.desktop"
  make_appimage "$HOME/Downloads/App-2.0.AppImage" --name "Same App" --version "2.0"
  run timeout 5 omarchy-appimage-install --replace "$HOME/Downloads/App-2.0.AppImage"
  assert_same_app_replaced
  [ -e "$APPS_DIR/App-1.0.AppImage" ]
  [ -L "$DESKTOP_DIR/link.desktop" ]
  [[ $output == *"Kept the previous payload $APPS_DIR/App-1.0.AppImage: it may still be in use"* ]]
  [[ $output == *"You can now find"* ]]
}

@test "install: --replace keeps the payload when another launcher is a fifo" {
  install_same_app
  mkfifo "$DESKTOP_DIR/pipe.desktop"
  make_appimage "$HOME/Downloads/App-2.0.AppImage" --name "Same App" --version "2.0"
  run timeout 5 omarchy-appimage-install --replace "$HOME/Downloads/App-2.0.AppImage"
  assert_same_app_replaced
  [ -e "$APPS_DIR/App-1.0.AppImage" ]
  [ -p "$DESKTOP_DIR/pipe.desktop" ]
  [[ $output == *"Kept the previous payload $APPS_DIR/App-1.0.AppImage: it may still be in use"* ]]
  [[ $output == *"You can now find"* ]]
}

@test "install: --replace keeps the payload when the launcher directory cannot be listed" {
  install_same_app
  mkdir -p "$DESKTOP_DIR/locked-dir"
  chmod 000 "$DESKTOP_DIR/locked-dir"
  make_appimage "$HOME/Downloads/App-2.0.AppImage" --name "Same App" --version "2.0"
  run timeout 5 omarchy-appimage-install --replace "$HOME/Downloads/App-2.0.AppImage"
  restore_launcher_modes
  assert_same_app_replaced
  [ -e "$APPS_DIR/App-1.0.AppImage" ]
  [[ $output == *"Kept the previous payload $APPS_DIR/App-1.0.AppImage: it may still be in use"* ]]
  [[ $output == *"You can now find"* ]]
}

# Functions only. The helper's argument loop starts at ARGS=() and is left out,
# so sourcing does not run an install.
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

@test "install: --replace keeps the payload when a foreign Exec is a dangling symlink" {
  local link
  install_same_app
  link="$APPS_DIR/App-1.0.AppImage.link"
  ln -s "$APPS_DIR/missing/App-1.0.AppImage" "$link"
  foreign_exec "$link %U"
  replace_same_app
  assert_same_app_replaced
  [ -e "$APPS_DIR/App-1.0.AppImage" ]
  [ -L "$link" ]
  [ ! -e "$link" ]
  [ -e "$DESKTOP_DIR/foreign.desktop" ]
  [[ $output == *"Kept the previous payload $APPS_DIR/App-1.0.AppImage: it may still be in use"* ]]
  [[ $output != *"another launcher still uses it"* ]]
}

# A finished walk of this symlink names the payload. Status 2 is what a failed
# or timed-out /usr/bin/readlink returns. The shipped check calls that binary
# under /usr/bin/timeout, and this test cannot stall it, so the override exists
# only here and forces that status.
@test "install: --replace keeps the payload when a launcher reference cannot be resolved" {
  local link
  install_same_app
  mkdir -p "$HOME/.local/share/same-app"
  link="$HOME/.local/share/same-app/appimage"
  ln -s "$APPS_DIR/App-1.0.AppImage" "$link"
  foreign_exec "$link %U"
  source_check_functions "$REPO_ROOT/bin/omarchy-appimage-install"
  run payload_kept_reason "$APPS_DIR/App-1.0.AppImage" "$DESKTOP_DIR/Same App.desktop"
  [ "$status" -eq 0 ]
  [ "$output" = "another launcher still uses it" ]
  : >"$TESTROOT/resolve-calls"
  exec_resolve_regular() {
    printf '%s\n' "$1" >>"$TESTROOT/resolve-calls"
    return 2
  }
  run payload_kept_reason "$APPS_DIR/App-1.0.AppImage" "$DESKTOP_DIR/Same App.desktop"
  [ "$status" -eq 0 ]
  [ "$output" = "it may still be in use" ]
  grep -Fqx -- "$link" "$TESTROOT/resolve-calls"
  [ -e "$APPS_DIR/App-1.0.AppImage" ]
  [ -L "$link" ]
  [ "$(readlink "$link")" = "$APPS_DIR/App-1.0.AppImage" ]
}

@test "install: --replace keeps the payload when a launcher reference is not readable" {
  local blocked link
  install_same_app
  mkdir -p "$HOME/.local/share/same-app"
  blocked="$HOME/.local/share/same-blocked"
  mkdir -p "$blocked"
  printf 'secret\n' >"$blocked/target"
  link="$HOME/.local/share/same-app/appimage"
  ln -s "$blocked/target" "$link"
  chmod 000 "$blocked"
  foreign_exec "$link %U"
  make_appimage "$HOME/Downloads/App-2.0.AppImage" --name "Same App" --version "2.0"
  run timeout 20 omarchy-appimage-install --replace "$HOME/Downloads/App-2.0.AppImage"
  chmod u+rwx "$blocked"
  assert_same_app_replaced
  [ -e "$APPS_DIR/App-1.0.AppImage" ]
  [ -L "$link" ]
  [ "$(cat "$blocked/target")" = "secret" ]
  [[ $output == *"Kept the previous payload $APPS_DIR/App-1.0.AppImage: it may still be in use"* ]]
  [[ $output != *"another launcher still uses it"* ]]
}

@test "install: --replace keeps the payload when a foreign Exec cannot be classified" {
  install_same_app
  foreign_exec "/no/such/omarchy-appimage-ref"
  replace_same_app
  assert_same_app_replaced
  [ -e "$APPS_DIR/App-1.0.AppImage" ]
  [[ $output == *"Kept the previous payload $APPS_DIR/App-1.0.AppImage: it may still be in use"* ]]
}

@test "install: --replace deletes the payload when a foreign Exec is a different file" {
  install_same_app
  mkdir -p "$HOME/.local/share/same-app"
  printf 'other\n' >"$HOME/.local/share/same-app/other"
  foreign_exec "$HOME/.local/share/same-app/other %U"
  replace_same_app
  assert_same_app_replaced
  [ ! -e "$APPS_DIR/App-1.0.AppImage" ]
  [ "$(cat "$HOME/.local/share/same-app/other")" = "other" ]
  [[ $output == *"Removed the previous payload"* ]]
  [[ $output != *"may still be in use"* ]]
  [[ $output != *"another launcher still uses it"* ]]
}

@test "install: --replace deletes the payload when a foreign symlink names a different file" {
  local link
  install_same_app
  mkdir -p "$HOME/.local/share/same-app"
  printf 'other\n' >"$HOME/.local/share/same-app/other"
  link="$HOME/.local/share/same-app/appimage"
  ln -s "$HOME/.local/share/same-app/other" "$link"
  foreign_exec "$link %U"
  replace_same_app
  assert_same_app_replaced
  [ ! -e "$APPS_DIR/App-1.0.AppImage" ]
  [ -L "$link" ]
  [ "$(cat "$HOME/.local/share/same-app/other")" = "other" ]
  [[ $output == *"Removed the previous payload"* ]]
  [[ $output != *"may still be in use"* ]]
}

@test "install: --replace deletes the payload when the only other Exec is relative" {
  install_same_app
  foreign_exec "appimage %U"
  replace_same_app
  assert_same_app_replaced
  [ ! -e "$APPS_DIR/App-1.0.AppImage" ]
  [[ $output == *"Removed the previous payload"* ]]
  [[ $output != *"may still be in use"* ]]
}

@test "install: a pre-existing icon survives replace and remove" {
  local mode sum icon sha
  printf 'kept-icon\n' >"$ICONS_DIR/foo.png"
  chmod 640 "$ICONS_DIR/foo.png"
  mode=$(stat -c '%a' -- "$ICONS_DIR/foo.png")
  sum=$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.0"
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  icon="$ICONS_DIR/foo-appimage.png"
  [ -f "$icon" ]
  [ ! -L "$icon" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Icon)" = "foo-appimage" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)" = "$icon" ]
  sha=$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon-SHA256)
  [[ $sha =~ ^[0-9a-f]{64}$ ]]
  [ "$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')" = "$sha" ]
  [ "$(stat -c '%a' -- "$ICONS_DIR/foo.png")" = "$mode" ]
  [ "$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ "$(cat "$ICONS_DIR/foo.png")" = "kept-icon" ]

  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "2.0"
  run omarchy-appimage-install --replace "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Version)" = "2.0" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Icon)" = "foo-appimage" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)" = "$icon" ]
  sha=$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon-SHA256)
  [[ $sha =~ ^[0-9a-f]{64}$ ]]
  [ "$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')" = "$sha" ]
  [ "$(stat -c '%a' -- "$ICONS_DIR/foo.png")" = "$mode" ]
  [ "$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [[ $output != *"this launcher has no recorded icon."* ]]

  run omarchy-appimage-remove "Foo"
  [ "$status" -eq 0 ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ ! -e "$icon" ]
  [ "$(stat -c '%a' -- "$ICONS_DIR/foo.png")" = "$mode" ]
  [ "$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ "$(cat "$ICONS_DIR/foo.png")" = "kept-icon" ]
  [[ $output != *"this launcher has no recorded icon."* ]]
}

@test "install: unlist then relist keeps a real icon when the plain name is taken" {
  local mode sum icon sha
  printf 'kept-icon\n' >"$ICONS_DIR/foo.png"
  chmod 644 "$ICONS_DIR/foo.png"
  mode=$(stat -c '%a' -- "$ICONS_DIR/foo.png")
  sum=$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.0"
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  icon="$ICONS_DIR/foo-appimage.png"
  [ -f "$icon" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Icon)" = "foo-appimage" ]

  run omarchy-appimage-remove --keep-file Foo
  [ "$status" -eq 0 ]
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ ! -e "$icon" ]
  [ "$(stat -c '%a' -- "$ICONS_DIR/foo.png")" = "$mode" ]
  [ "$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')" = "$sum" ]

  run omarchy-appimage-install "$APPS_DIR/Foo.AppImage"
  [ "$status" -eq 0 ]
  [[ $output == *"Already in place"* ]]
  [ -f "$icon" ]
  [ ! -L "$icon" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Icon)" = "foo-appimage" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)" = "$icon" ]
  sha=$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon-SHA256)
  [[ $sha =~ ^[0-9a-f]{64}$ ]]
  [ "$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')" = "$sha" ]
  [ "$(cat "$ICONS_DIR/foo.png")" = "kept-icon" ]
  [ "$(stat -c '%a' -- "$ICONS_DIR/foo.png")" = "$mode" ]
  [ "$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')" = "$sum" ]
}

@test "install: unlist then relist restores the plain icon when the name is free" {
  local icon sha
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.0"
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  icon="$ICONS_DIR/foo.png"
  [ -f "$icon" ]
  [ ! -e "$ICONS_DIR/foo-appimage.png" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Icon)" = "foo" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)" = "$icon" ]

  run omarchy-appimage-remove --keep-file Foo
  [ "$status" -eq 0 ]
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ ! -e "$icon" ]
  [ ! -e "$ICONS_DIR/foo-appimage.png" ]

  run omarchy-appimage-install "$APPS_DIR/Foo.AppImage"
  [ "$status" -eq 0 ]
  [[ $output == *"Already in place"* ]]
  [ -f "$icon" ]
  [ ! -L "$icon" ]
  [ ! -e "$ICONS_DIR/foo-appimage.png" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Icon)" = "foo" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)" = "$icon" ]
  sha=$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon-SHA256)
  [[ $sha =~ ^[0-9a-f]{64}$ ]]
  [ "$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')" = "$sha" ]
}

@test "install: both the plain name and the appimage name taken uses a generic icon" {
  local plain_mode plain_sum alt_mode alt_sum
  printf 'kept-plain\n' >"$ICONS_DIR/foo.png"
  chmod 644 "$ICONS_DIR/foo.png"
  printf 'kept-fallback\n' >"$ICONS_DIR/foo-appimage.png"
  chmod 640 "$ICONS_DIR/foo-appimage.png"
  plain_mode=$(stat -c '%a' -- "$ICONS_DIR/foo.png")
  plain_sum=$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')
  alt_mode=$(stat -c '%a' -- "$ICONS_DIR/foo-appimage.png")
  alt_sum=$(sha256sum -- "$ICONS_DIR/foo-appimage.png" | awk 'NR==1 { print $1 }')
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo"
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [[ $output == *"Kept the existing icon named foo; using a generic one."* ]]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Icon)" = "application-x-executable" ]
  [ -z "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)" ]
  [ -z "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon-SHA256)" ]
  [ "$(cat "$ICONS_DIR/foo.png")" = "kept-plain" ]
  [ "$(stat -c '%a' -- "$ICONS_DIR/foo.png")" = "$plain_mode" ]
  [ "$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')" = "$plain_sum" ]
  [ "$(cat "$ICONS_DIR/foo-appimage.png")" = "kept-fallback" ]
  [ "$(stat -c '%a' -- "$ICONS_DIR/foo-appimage.png")" = "$alt_mode" ]
  [ "$(sha256sum -- "$ICONS_DIR/foo-appimage.png" | awk 'NR==1 { print $1 }')" = "$alt_sum" ]
  [ -z "$(find "$ICON_BASE" -type f ! -name 'foo.png' ! -name 'foo-appimage.png' -print -quit)" ]
}

@test "install: replace updates a recorded appimage icon in place and remove deletes only it" {
  local mode sum before after icon sha
  printf 'kept-icon\n' >"$ICONS_DIR/foo.png"
  chmod 640 "$ICONS_DIR/foo.png"
  mode=$(stat -c '%a' -- "$ICONS_DIR/foo.png")
  sum=$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage" >/dev/null
  icon="$ICONS_DIR/foo-appimage.png"
  [ -f "$icon" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Icon)" = "foo-appimage" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)" = "$icon" ]
  before=$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon-SHA256)" = "$before" ]

  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "2.0" --icon-1024
  run omarchy-appimage-install --replace "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Version)" = "2.0" ]
  [ -f "$icon" ]
  [ ! -L "$icon" ]
  after=$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')
  [ "$after" != "$before" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Icon)" = "foo-appimage" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)" = "$icon" ]
  sha=$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon-SHA256)
  [[ $sha =~ ^[0-9a-f]{64}$ ]]
  [ "$sha" = "$after" ]
  [ "$(cat "$ICONS_DIR/foo.png")" = "kept-icon" ]
  [ "$(stat -c '%a' -- "$ICONS_DIR/foo.png")" = "$mode" ]
  [ "$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')" = "$sum" ]

  run omarchy-appimage-remove "Foo"
  [ "$status" -eq 0 ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ ! -e "$icon" ]
  [ "$(cat "$ICONS_DIR/foo.png")" = "kept-icon" ]
  [ "$(stat -c '%a' -- "$ICONS_DIR/foo.png")" = "$mode" ]
  [ "$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')" = "$sum" ]
}

@test "install: --replace rewrites the recorded icon in place" {
  local before after
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage" >/dev/null
  before=$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)" = "$ICONS_DIR/foo.png" ]
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "2.0" --icon-1024
  run omarchy-appimage-install --replace "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ -f "$ICONS_DIR/foo.png" ]
  after=$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')
  [ "$after" != "$before" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)" = "$ICONS_DIR/foo.png" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Icon)" = "foo" ]
}

@test "install: a generic icon install records no icon and later deletes none" {
  local mode sum
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.0" --no-icon
  run omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Icon)" = "application-x-executable" ]
  [ -z "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)" ]
  [ -z "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon-SHA256)" ]
  printf 'decoy-icon\n' >"$ICONS_DIR/foo.png"
  chmod 640 "$ICONS_DIR/foo.png"
  mode=$(stat -c '%a' -- "$ICONS_DIR/foo.png")
  sum=$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')

  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "2.0" --no-icon
  run omarchy-appimage-install --replace "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ -z "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)" ]
  [ -z "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon-SHA256)" ]
  [ "$(stat -c '%a' -- "$ICONS_DIR/foo.png")" = "$mode" ]
  [ "$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')" = "$sum" ]

  run omarchy-appimage-remove "Foo"
  [ "$status" -eq 0 ]
  [ "$(stat -c '%a' -- "$ICONS_DIR/foo.png")" = "$mode" ]
  [ "$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [[ $output == *"Left the icon in place: this launcher has no recorded icon."* ]]
}

@test "install: --replace keeps a recorded icon another launcher names" {
  local old
  make_appimage "$HOME/Downloads/App-1.0.AppImage" --name "Same App" --version "1.0" --icon-128
  omarchy-appimage-install "$HOME/Downloads/App-1.0.AppImage" >/dev/null
  old="$ICON_BASE/128x128/apps/same-app.png"
  [ -f "$old" ]
  printf '%s\n' '[Desktop Entry]' 'Type=Application' "X-AppImage-Icon=$old" \
    >"$DESKTOP_DIR/other.desktop"
  make_appimage "$HOME/Downloads/App-2.0.AppImage" --name "Same App" --version "2.0"
  run omarchy-appimage-install --replace "$HOME/Downloads/App-2.0.AppImage"
  [ "$status" -eq 0 ]
  [ -f "$old" ]
  [ -f "$ICONS_DIR/same-app.png" ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Icon)" = "$ICONS_DIR/same-app.png" ]
  [[ $output == *"Left the icon in place: another launcher still uses it"* ]]
}

@test "install: --replace does not delete a recorded icon outside the icon directory" {
  local outside mode sum kept_mode kept_sum icon sha
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage" >/dev/null
  outside="$TESTROOT/outside.png"
  printf 'outside-bytes\n' >"$outside"
  chmod 600 "$outside"
  mode=$(stat -c '%a' -- "$outside")
  sum=$(sha256sum -- "$outside" | awk 'NR==1 { print $1 }')
  kept_mode=$(stat -c '%a' -- "$ICONS_DIR/foo.png")
  kept_sum=$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')
  sed -i "s|^X-AppImage-Icon=.*|X-AppImage-Icon=${outside}|" "$DESKTOP_DIR/Foo.desktop"
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "2.0"
  run omarchy-appimage-install --replace "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ "$(stat -c '%a' -- "$outside")" = "$mode" ]
  [ "$(sha256sum -- "$outside" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ "$(cat "$outside")" = "outside-bytes" ]
  [ "$(stat -c '%a' -- "$ICONS_DIR/foo.png")" = "$kept_mode" ]
  [ "$(sha256sum -- "$ICONS_DIR/foo.png" | awk 'NR==1 { print $1 }')" = "$kept_sum" ]
  # The recorded path is outside the icon directory, so the plain name is an
  # icon this launcher did not record. The new icon uses the alternate name.
  icon="$ICONS_DIR/foo-appimage.png"
  [ -f "$icon" ]
  [ ! -L "$icon" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Icon)" = "foo-appimage" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)" = "$icon" ]
  sha=$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon-SHA256)
  [[ $sha =~ ^[0-9a-f]{64}$ ]]
  [ "$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')" = "$sha" ]
  [[ $output == *"Left the icon in place: it is outside the icon directory"* ]]
}

@test "install: --replace leaves an icon whose bytes changed" {
  local icon mode sum
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage" >/dev/null
  icon="$ICONS_DIR/foo.png"
  printf 'user-replaced-icon\n' >"$icon"
  chmod 640 "$icon"
  mode=$(stat -c '%a' -- "$icon")
  sum=$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "2.0"
  run omarchy-appimage-install --replace "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ -f "$icon" ]
  [ ! -L "$icon" ]
  [ "$(stat -c '%a' -- "$icon")" = "$mode" ]
  [ "$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ "$(cat "$icon")" = "user-replaced-icon" ]
  [ ! -e "$ICONS_DIR/foo-appimage.png" ]
  [ "$(desktop_key "$DESKTOP_DIR/Foo.desktop" Icon)" = "application-x-executable" ]
  [[ $output == *"Left the icon in place: it changed since install."* ]]
}

@test "install: --replace leaves an icon that has no recorded checksum" {
  local icon mode sum
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage" >/dev/null
  icon="$ICONS_DIR/foo.png"
  sed -i '/^X-AppImage-Icon-SHA256=/d' "$DESKTOP_DIR/Foo.desktop"
  [ -n "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon)" ]
  [ -z "$(desktop_key "$DESKTOP_DIR/Foo.desktop" X-AppImage-Icon-SHA256)" ]
  mode=$(stat -c '%a' -- "$icon")
  sum=$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "2.0"
  run omarchy-appimage-install --replace "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ "$(stat -c '%a' -- "$icon")" = "$mode" ]
  [ "$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ ! -e "$ICONS_DIR/foo-appimage.png" ]
  [[ $output == *"Left the icon in place: this launcher has no recorded checksum."* ]]
}

@test "install: --replace leaves an icon whose recorded checksum is malformed" {
  local icon mode sum
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/Foo.AppImage" >/dev/null
  icon="$ICONS_DIR/foo.png"
  sed -i 's|^X-AppImage-Icon-SHA256=.*|X-AppImage-Icon-SHA256=abcd|' "$DESKTOP_DIR/Foo.desktop"
  mode=$(stat -c '%a' -- "$icon")
  sum=$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "2.0"
  run omarchy-appimage-install --replace "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 0 ]
  [ "$(stat -c '%a' -- "$icon")" = "$mode" ]
  [ "$(sha256sum -- "$icon" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ ! -e "$ICONS_DIR/foo-appimage.png" ]
  [[ $output == *"Left the icon in place: this launcher has no recorded checksum."* ]]
}

@test "install: --replace keeps a payload whose bytes changed" {
  local old mode sum
  make_appimage "$HOME/Downloads/App-1.0.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/App-1.0.AppImage" >/dev/null
  old="$APPS_DIR/App-1.0.AppImage"
  printf 'changed-payload\n' >>"$old"
  mode=$(stat -c '%a' -- "$old")
  sum=$(sha256sum -- "$old" | awk 'NR==1 { print $1 }')
  make_appimage "$HOME/Downloads/App-2.0.AppImage" --name "Same App" --version "2.0"
  run omarchy-appimage-install --replace "$HOME/Downloads/App-2.0.AppImage"
  [ "$status" -eq 0 ]
  [ -e "$APPS_DIR/App-2.0.AppImage" ]
  [ -f "$old" ]
  [ "$(stat -c '%a' -- "$old")" = "$mode" ]
  [ "$(sha256sum -- "$old" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [[ $output == *"Left the app file in place: it changed since install."* ]]
  [[ $output != *"Kept the previous payload $old: it changed since install"* ]]
}

@test "install: --replace does not overwrite a same-path payload whose bytes changed" {
  local mode sum launcher_sum source_sum
  make_appimage "$HOME/Downloads/App.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/App.AppImage" >/dev/null
  printf 'changed-payload\n' >>"$APPS_DIR/App.AppImage"
  mode=$(stat -c '%a' -- "$APPS_DIR/App.AppImage")
  sum=$(sha256sum -- "$APPS_DIR/App.AppImage" | awk 'NR==1 { print $1 }')
  launcher_sum=$(sha256sum -- "$DESKTOP_DIR/Same App.desktop" | awk 'NR==1 { print $1 }')
  make_appimage "$HOME/Downloads/App.AppImage" --name "Same App" --version "2.0"
  source_sum=$(sha256sum -- "$HOME/Downloads/App.AppImage" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-install --replace "$HOME/Downloads/App.AppImage"
  [ "$status" -eq 1 ]
  [ -e "$HOME/Downloads/App.AppImage" ]
  [ "$(sha256sum -- "$HOME/Downloads/App.AppImage" | awk 'NR==1 { print $1 }')" = "$source_sum" ]
  [ "$(stat -c '%a' -- "$APPS_DIR/App.AppImage")" = "$mode" ]
  [ "$(sha256sum -- "$APPS_DIR/App.AppImage" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ "$(sha256sum -- "$DESKTOP_DIR/Same App.desktop" | awk 'NR==1 { print $1 }')" = "$launcher_sum" ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Version)" = "1.0" ]
  [[ $output == *"Left the app file in place: it changed since install."* ]]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
}

@test "install: --replace with a new filename keeps a payload that has no recorded checksum" {
  local old mode sum
  make_appimage "$HOME/Downloads/App-1.0.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/App-1.0.AppImage" >/dev/null
  old="$APPS_DIR/App-1.0.AppImage"
  sed -i '/^X-AppImage-Payload-SHA256=/d' "$DESKTOP_DIR/Same App.desktop"
  mode=$(stat -c '%a' -- "$old")
  sum=$(sha256sum -- "$old" | awk 'NR==1 { print $1 }')
  make_appimage "$HOME/Downloads/App-2.0.AppImage" --name "Same App" --version "2.0"
  run omarchy-appimage-install --replace "$HOME/Downloads/App-2.0.AppImage"
  [ "$status" -eq 0 ]
  [ -e "$APPS_DIR/App-2.0.AppImage" ]
  [ -f "$old" ]
  [ "$(stat -c '%a' -- "$old")" = "$mode" ]
  [ "$(sha256sum -- "$old" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Version)" = "2.0" ]
  [[ $output == *"Left the app file in place: this launcher has no recorded checksum. Delete $old yourself if you no longer need it."* ]]
  recorded=$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Payload-SHA256)
  [[ $recorded =~ ^[0-9a-f]{64}$ ]]
  [ "$(sha256sum -- "$APPS_DIR/App-2.0.AppImage" | awk 'NR==1 { print $1 }')" = "$recorded" ]
}

@test "install: --replace with a new filename keeps a payload whose checksum is malformed" {
  local old mode sum
  make_appimage "$HOME/Downloads/App-1.0.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/App-1.0.AppImage" >/dev/null
  old="$APPS_DIR/App-1.0.AppImage"
  sed -i 's|^X-AppImage-Payload-SHA256=.*|X-AppImage-Payload-SHA256=ABCD|' "$DESKTOP_DIR/Same App.desktop"
  mode=$(stat -c '%a' -- "$old")
  sum=$(sha256sum -- "$old" | awk 'NR==1 { print $1 }')
  make_appimage "$HOME/Downloads/App-2.0.AppImage" --name "Same App" --version "2.0"
  run omarchy-appimage-install --replace "$HOME/Downloads/App-2.0.AppImage"
  [ "$status" -eq 0 ]
  [ -e "$APPS_DIR/App-2.0.AppImage" ]
  [ -f "$old" ]
  [ "$(stat -c '%a' -- "$old")" = "$mode" ]
  [ "$(sha256sum -- "$old" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [[ $output == *"Left the app file in place: this launcher has no recorded checksum. Delete $old yourself if you no longer need it."* ]]
}

@test "install: --replace same name refuses when the payload has no recorded checksum" {
  local mode sum launcher_sum source_sum icon_sum
  make_appimage "$HOME/Downloads/App.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/App.AppImage" >/dev/null
  sed -i '/^X-AppImage-Payload-SHA256=/d' "$DESKTOP_DIR/Same App.desktop"
  mode=$(stat -c '%a' -- "$APPS_DIR/App.AppImage")
  sum=$(sha256sum -- "$APPS_DIR/App.AppImage" | awk 'NR==1 { print $1 }')
  launcher_sum=$(sha256sum -- "$DESKTOP_DIR/Same App.desktop" | awk 'NR==1 { print $1 }')
  icon_sum=$(sha256sum -- "$ICONS_DIR/same-app.png" | awk 'NR==1 { print $1 }')
  make_appimage "$HOME/Downloads/App.AppImage" --name "Same App" --version "2.0"
  source_sum=$(sha256sum -- "$HOME/Downloads/App.AppImage" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-install --replace "$HOME/Downloads/App.AppImage"
  [ "$status" -eq 1 ]
  [ -e "$HOME/Downloads/App.AppImage" ]
  [ "$(sha256sum -- "$HOME/Downloads/App.AppImage" | awk 'NR==1 { print $1 }')" = "$source_sum" ]
  [ "$(stat -c '%a' -- "$APPS_DIR/App.AppImage")" = "$mode" ]
  [ "$(sha256sum -- "$APPS_DIR/App.AppImage" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ "$(sha256sum -- "$DESKTOP_DIR/Same App.desktop" | awk 'NR==1 { print $1 }')" = "$launcher_sum" ]
  [[ $output == *"Left the app file in place: this launcher has no recorded checksum. Delete $APPS_DIR/App.AppImage yourself if you no longer need it."* ]]
  [[ $output == *"Delete $APPS_DIR/App.AppImage yourself, then install again."* ]]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
  [ "$(sha256sum -- "$ICONS_DIR/same-app.png" | awk 'NR==1 { print $1 }')" = "$icon_sum" ]
  [ -z "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Payload-SHA256)" ]
}

@test "install: --replace same name refuses when the payload checksum is malformed" {
  local mode sum launcher_sum source_sum
  make_appimage "$HOME/Downloads/App.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/App.AppImage" >/dev/null
  sed -i 's|^X-AppImage-Payload-SHA256=.*|X-AppImage-Payload-SHA256=not-a-digest|' "$DESKTOP_DIR/Same App.desktop"
  mode=$(stat -c '%a' -- "$APPS_DIR/App.AppImage")
  sum=$(sha256sum -- "$APPS_DIR/App.AppImage" | awk 'NR==1 { print $1 }')
  launcher_sum=$(sha256sum -- "$DESKTOP_DIR/Same App.desktop" | awk 'NR==1 { print $1 }')
  make_appimage "$HOME/Downloads/App.AppImage" --name "Same App" --version "2.0"
  source_sum=$(sha256sum -- "$HOME/Downloads/App.AppImage" | awk 'NR==1 { print $1 }')
  run omarchy-appimage-install --replace "$HOME/Downloads/App.AppImage"
  [ "$status" -eq 1 ]
  [ -e "$HOME/Downloads/App.AppImage" ]
  [ "$(sha256sum -- "$HOME/Downloads/App.AppImage" | awk 'NR==1 { print $1 }')" = "$source_sum" ]
  [ "$(stat -c '%a' -- "$APPS_DIR/App.AppImage")" = "$mode" ]
  [ "$(sha256sum -- "$APPS_DIR/App.AppImage" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ "$(sha256sum -- "$DESKTOP_DIR/Same App.desktop" | awk 'NR==1 { print $1 }')" = "$launcher_sum" ]
  [[ $output == *"Left the app file in place: this launcher has no recorded checksum. Delete $APPS_DIR/App.AppImage yourself if you no longer need it."* ]]
  [[ $output == *"Delete $APPS_DIR/App.AppImage yourself, then install again."* ]]
}

# Runs the real ln, then drops read permission on a payload just linked from
# staging. The pre-publish hash still sees the staging file. The post-publish
# hash cannot open the published inode. This is a test stand-in, not a switch
# in the installer.
unreadable_after_publish_ln() {
  local dir="$TESTROOT/hashfail-bin"
  mkdir -p "$dir"
  cat >"$dir/ln" <<'EOF'
#!/bin/bash
status=0
/usr/bin/ln "$@" || status=$?
if [[ $status -eq 0 ]]; then
  staged=0
  for arg in "$@"; do
    case $arg in
    *.payload.staging.*) staged=1 ;;
    esac
  done
  if [[ $staged -eq 1 ]]; then
    chmod 0 -- "${@: -1}"
  fi
fi
exit "$status"
EOF
  chmod +x "$dir/ln"
  printf '%s' "$dir"
}

@test "install: a failed payload checksum writes no launcher and keeps the original" {
  local before dir
  make_appimage "$HOME/Downloads/Foo.AppImage" --name "Foo" --version "1.0"
  before=$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')
  dir=$(unreadable_after_publish_ln)
  run env PATH="$dir:$PATH" omarchy-appimage-install "$HOME/Downloads/Foo.AppImage"
  [ "$status" -eq 1 ]
  [[ $output == *"Could not record a checksum of the published AppImage. The original was left in place."* ]]
  [ -e "$HOME/Downloads/Foo.AppImage" ]
  [ "$(sha256sum -- "$HOME/Downloads/Foo.AppImage" | awk 'NR==1 { print $1 }')" = "$before" ]
  [ -e "$APPS_DIR/Foo.AppImage" ]
  [ ! -L "$APPS_DIR/Foo.AppImage" ]
  [ ! -e "$DESKTOP_DIR/Foo.desktop" ]
  [ -z "$(find "$DESKTOP_DIR" -name '*.desktop' -print -quit)" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
}

# PATH mv that fails only when the destination is a desktop file. The payload
# rename still uses /usr/bin/mv through this wrapper. Restore does not: it
# calls /usr/bin/mv directly.
fail_desktop_mv() {
  local dir="$TESTROOT/desktop-mv-bin"
  mkdir -p "$dir"
  cat >"$dir/mv" <<'EOF'
#!/bin/bash
dest="${@: -1}"
case $dest in
*.desktop) exit 1 ;;
esac
exec /usr/bin/mv "$@"
EOF
  chmod +x "$dir/mv"
  printf '%s' "$dir"
}

# The second chmod +x of a .payload.staging.* name drops read permission.
# The first one, which extract needs, is the real chmod.
unreadable_before_replace_chmod() {
  local dir="$TESTROOT/prerename-chmod-bin"
  mkdir -p "$dir"
  cat >"$dir/chmod" <<EOF
#!/bin/bash
plusx=0
staged=""
for arg in "\$@"; do
  case \$arg in
  +x) plusx=1 ;;
  *.payload.staging.*) staged=\$arg ;;
  esac
done
if [[ \$plusx -eq 1 && -n \$staged ]]; then
  n=0
  if [[ -f $TESTROOT/chmod-staging-count ]]; then
    n=\$(cat -- "$TESTROOT/chmod-staging-count")
  fi
  n=\$((n + 1))
  printf '%s' "\$n" >"$TESTROOT/chmod-staging-count"
  if [[ \$n -eq 2 ]]; then
    exec /usr/bin/chmod 0 -- "\$staged"
  fi
fi
exec /usr/bin/chmod "\$@"
EOF
  chmod +x "$dir/chmod"
  printf '%s' "$dir"
}

# After a same-name mv of staging onto the AppImage, drop read permission so
# the post-rename checksum cannot open the new inode. Restore uses /usr/bin/mv.
unreadable_after_replace_mv() {
  local dir="$TESTROOT/postrename-mv-bin"
  mkdir -p "$dir"
  cat >"$dir/mv" <<'EOF'
#!/bin/bash
src=""
dest="${@: -1}"
for arg in "$@"; do
  case $arg in
  *.payload.staging.*) src=$arg ;;
  esac
done
case $dest in
*.AppImage)
  if [[ -n $src ]]; then
    /usr/bin/mv "$@" || exit $?
    /usr/bin/chmod 0 -- "$dest"
    exit 0
  fi
  ;;
esac
exec /usr/bin/mv "$@"
EOF
  chmod +x "$dir/mv"
  printf '%s' "$dir"
}

assert_same_name_replace_rolled_back() {
  local mode="$1" sum="$2" launcher_sum="$3" launcher_mode="$4" source_sum="$5"
  [ -e "$HOME/Downloads/App.AppImage" ]
  [ "$(sha256sum -- "$HOME/Downloads/App.AppImage" | awk 'NR==1 { print $1 }')" = "$source_sum" ]
  [ -f "$APPS_DIR/App.AppImage" ]
  [ ! -L "$APPS_DIR/App.AppImage" ]
  [ "$(stat -c '%a' -- "$APPS_DIR/App.AppImage")" = "$mode" ]
  [ "$(sha256sum -- "$APPS_DIR/App.AppImage" | awk 'NR==1 { print $1 }')" = "$sum" ]
  [ -f "$DESKTOP_DIR/Same App.desktop" ]
  [ "$(stat -c '%a' -- "$DESKTOP_DIR/Same App.desktop")" = "$launcher_mode" ]
  [ "$(sha256sum -- "$DESKTOP_DIR/Same App.desktop" | awk 'NR==1 { print $1 }')" = "$launcher_sum" ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Version)" = "1.0" ]
  [ "$(desktop_key "$DESKTOP_DIR/Same App.desktop" X-AppImage-Payload-SHA256)" = "$sum" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.backup.*' -print -quit)" ]
  [ -z "$(find "$APPS_DIR" -name '.payload.staging.*' -print -quit)" ]
  [ -z "$(find "$DESKTOP_DIR" -name '.appimage-launcher.*' -print -quit)" ]
  [[ $output != *"Moved "* ]]
  [[ $output != *"You can now find"* ]]
}

@test "install: a same-name replace that cannot publish the launcher restores the payload" {
  local mode sum launcher_sum launcher_mode source_sum dir
  make_appimage "$HOME/Downloads/App.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/App.AppImage" >/dev/null
  mode=$(stat -c '%a' -- "$APPS_DIR/App.AppImage")
  sum=$(sha256sum -- "$APPS_DIR/App.AppImage" | awk 'NR==1 { print $1 }')
  launcher_mode=$(stat -c '%a' -- "$DESKTOP_DIR/Same App.desktop")
  launcher_sum=$(sha256sum -- "$DESKTOP_DIR/Same App.desktop" | awk 'NR==1 { print $1 }')
  make_appimage "$HOME/Downloads/App.AppImage" --name "Same App" --version "2.0"
  source_sum=$(sha256sum -- "$HOME/Downloads/App.AppImage" | awk 'NR==1 { print $1 }')
  dir=$(fail_desktop_mv)
  run env PATH="$dir:$PATH" omarchy-appimage-install --replace "$HOME/Downloads/App.AppImage"
  [ "$status" -ne 0 ]
  assert_same_name_replace_rolled_back "$mode" "$sum" "$launcher_sum" "$launcher_mode" "$source_sum"
}

@test "install: a same-name replace restores when the pre-rename checksum cannot be read" {
  local mode sum launcher_sum launcher_mode source_sum dir
  make_appimage "$HOME/Downloads/App.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/App.AppImage" >/dev/null
  mode=$(stat -c '%a' -- "$APPS_DIR/App.AppImage")
  sum=$(sha256sum -- "$APPS_DIR/App.AppImage" | awk 'NR==1 { print $1 }')
  launcher_mode=$(stat -c '%a' -- "$DESKTOP_DIR/Same App.desktop")
  launcher_sum=$(sha256sum -- "$DESKTOP_DIR/Same App.desktop" | awk 'NR==1 { print $1 }')
  make_appimage "$HOME/Downloads/App.AppImage" --name "Same App" --version "2.0"
  source_sum=$(sha256sum -- "$HOME/Downloads/App.AppImage" | awk 'NR==1 { print $1 }')
  dir=$(unreadable_before_replace_chmod)
  run env PATH="$dir:$PATH" omarchy-appimage-install --replace "$HOME/Downloads/App.AppImage"
  [ "$status" -eq 1 ]
  [[ $output == *"Could not record a checksum of the published AppImage. The original was left in place."* ]]
  assert_same_name_replace_rolled_back "$mode" "$sum" "$launcher_sum" "$launcher_mode" "$source_sum"
}

@test "install: a same-name replace restores when the post-rename checksum cannot be read" {
  local mode sum launcher_sum launcher_mode source_sum dir
  make_appimage "$HOME/Downloads/App.AppImage" --name "Same App" --version "1.0"
  omarchy-appimage-install "$HOME/Downloads/App.AppImage" >/dev/null
  mode=$(stat -c '%a' -- "$APPS_DIR/App.AppImage")
  sum=$(sha256sum -- "$APPS_DIR/App.AppImage" | awk 'NR==1 { print $1 }')
  launcher_mode=$(stat -c '%a' -- "$DESKTOP_DIR/Same App.desktop")
  launcher_sum=$(sha256sum -- "$DESKTOP_DIR/Same App.desktop" | awk 'NR==1 { print $1 }')
  make_appimage "$HOME/Downloads/App.AppImage" --name "Same App" --version "2.0"
  source_sum=$(sha256sum -- "$HOME/Downloads/App.AppImage" | awk 'NR==1 { print $1 }')
  dir=$(unreadable_after_replace_mv)
  run env PATH="$dir:$PATH" omarchy-appimage-install --replace "$HOME/Downloads/App.AppImage"
  [ "$status" -eq 1 ]
  [[ $output == *"Could not record a checksum of the published AppImage. The original was left in place."* ]]
  assert_same_name_replace_rolled_back "$mode" "$sum" "$launcher_sum" "$launcher_mode" "$source_sum"
}

@test "install: the payload checksum cap covers a URL download and a large local file" {
  local install_cap remove_cap
  install_cap=$(sed -n 's/^CONTENT_ID_PAYLOAD_MAX=//p' "$REPO_ROOT/bin/omarchy-appimage-install")
  remove_cap=$(sed -n 's/^CONTENT_ID_PAYLOAD_MAX=//p' "$REPO_ROOT/bin/omarchy-appimage-remove")
  [ "$install_cap" = "68719476736" ]
  [ "$remove_cap" = "$install_cap" ]
  [ "$install_cap" -gt 524288000 ]
  grep -q '^content_id_deadline()' "$REPO_ROOT/bin/omarchy-appimage-install"
  grep -q '^content_id_deadline()' "$REPO_ROOT/bin/omarchy-appimage-remove"
  grep -q '^content_id_deadline()' "$REPO_ROOT/bin/omarchy-appimage-open"
  grep -q '60 + bytes / 8388608' "$REPO_ROOT/bin/omarchy-appimage-install"
  grep -q '60 + bytes / 8388608' "$REPO_ROOT/bin/omarchy-appimage-remove"
  grep -q '60 + bytes / 8388608' "$REPO_ROOT/bin/omarchy-appimage-open"
  grep -q 'seconds > 8252' "$REPO_ROOT/bin/omarchy-appimage-install"
  ! grep -q 'timeout 60 ' "$REPO_ROOT/bin/omarchy-appimage-install"
  ! grep -q 'timeout 60 ' "$REPO_ROOT/bin/omarchy-appimage-remove"
  ! grep -q 'timeout 60 ' "$REPO_ROOT/bin/omarchy-appimage-open"
}
