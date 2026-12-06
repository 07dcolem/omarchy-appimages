# Development

Three Bash commands (`omarchy-launch-appimage`, `omarchy-appimage-install`,
`omarchy-appimage-remove`) install, launch, and remove AppImages. The shell
plugin UI is `BarWidget.qml`, `Panel.qml`, and `Model.js`.

- `bin/` — the three scripts.
- `menu/` — the menu rows, and the marker-based merge tool that installs them.
- `tests/` — the `bats` suite, run via `make test`.
- `upstream/` — the two Omarchy patches, kept as documented diffs, plus the
  security model and the rationale for `X-AppImage-Payload`.
- `appimage-integration-spec.md` — background and the reference the scripts
  were built from. Read it before changing install or removal behaviour.
- `_specs/omarchy-appimage-scripts.md` — requirements, edge cases, and the
  test plan.

The `Makefile` carries `lint`, `format`, `test`, `install`, and `uninstall`.

## Never write to these paths

- `/usr/share/omarchy/**` is owned by the `omarchy` package and is overwritten by
  `omarchy update`. Never install scripts there, and never patch the menu file
  there. Local installs go to `~/.local/bin`.
- Menu rows go in `~/.config/omarchy/extensions/omarchy-menu.jsonc` — the
  user-owned, update-safe extension file. It is JSONC with comments the user
  wrote, so merge into it with delimited markers; never parse-and-rewrite it.

## Bash house style

Matches `/usr/share/omarchy/bin`.

- `#!/bin/bash`, blank line, `# omarchy:` metadata comments, blank line, `set -e`.
  Use plain `set -e`. Do not use `set -euo pipefail`.
- Two-space indent. Line continuations lead with the pipe (`| tr ...`).
- `UPPER_SNAKE` for globals, `lower_snake` for functions.
- The `# omarchy:summary=` and `# omarchy:args=` comments are load-bearing: the
  `omarchy` dispatcher parses them out of the first 80 lines to build routes and
  help text. Do not drop or reformat them.
- `shellcheck` and `shfmt -d` must be clean. `make lint` runs both.

## Correctness rules

- **Bundle metadata is untrusted input.** An AppImage's own `.desktop` file is
  attacker-controlled. Every value written into a launcher goes through
  desktop-entry string escaping, and the payload path through freedesktop `Exec`
  quoting. A raw newline in a `Name` injects a second `Exec=` line. Do not
  simplify the two escaping helpers.
- **Never read the payload path back out of `Exec`.** Removal and collision
  checks read `X-AppImage-Payload`, which only goes through desktop-entry string
  escaping. Install rejects tab, CR, and LF in the path.
- **`Exec=` must start with the absolute path of `omarchy-launch-appimage`.**
  That name is the routing marker Omarchy's remover sniffs. Pointing `Exec`
  straight at the `.AppImage` breaks removal. The plugin directory is not on
  `$PATH`.
- **Detect AppImage type from magic bytes at offset 8** (`41 49 01` type-1,
  `41 49 02` type-2), not by attempting `--appimage-extract` and reading failure.
- **`/tmp` is tmpfs on Omarchy.** Extract to a disk-backed temp dir under
  `~/.cache`, not `$TMPDIR`.
- Payloads live in `~/Applications/`. A local install copies the file to an
  unpredictable `.payload.staging.*` name in that directory and renames the
  copy into place. The original is removed only after the published path is a
  regular file, not a symlink, and the same size and bytes. Cancel and a
  failed publish leave the original. cleanup may delete the copy. It must not
  delete the user's file. A file already at the destination is replaced only
  when a launcher for this app names it as the current payload and the install
  is an update. The same bytes are left in place and the original is kept.
  Any other occupant is refused, and neither file is removed.
  `omarchy-appimage-list --unlisted` prints regular, non-symlink
  `*.AppImage` files directly in that directory that none of this plugin's
  launchers name. Launchers live in `~/.local/share/applications/`, icons
  under `~/.local/share/icons/hicolor/` in the size directory matching their
  real resolution (SVG in `scalable/`, unrecognised sizes fall back to
  `256x256`). Removal must sweep every size directory, not just one.

## URL installs

`omarchy-appimage-install` accepts a local path or an `https://` URL.

- Reject `http://` and any other scheme before `curl` runs. Redirects must stay
  on HTTPS (`--proto =https` and `--proto-redir =https`).
- Require a SHA-256 of 64 lowercase hex digits via `--sha256=<hex>` or
  `OMARCHY_APPIMAGE_SHA256`. Interactive runs ask when it is missing.
  Non-interactive runs fail. Do not add a flag that skips verification.
- Stage with `mktemp` in a `0700` directory under `~/Applications` and
  `umask 077`. Do not use a predictable `.$FILENAME.download.$$` name.
- `curl` must pass `--fail`, `--location`, `--tlsv1.2`, `--connect-timeout 15`,
  `--max-time 120`, and `--max-filesize 524288000` (500 MiB), and write only to
  the staging file.
- Compare the digest only after both sides are 64 lowercase hex digits. On
  mismatch, delete the staging file and exit nonzero. Do not `chmod +x` and do
  not run the file.
- `require_appimage` may read magic bytes after the digest matches. It does not
  execute the file.
- Do not `chmod +x` and do not run `--appimage-extract` until the digest matches
  and execution is confirmed. Interactive: `gum confirm` showing the URL,
  destination basename, size, and digest. Non-interactive: `--confirm-exec`.
  The later replace confirmation still happens. Local path installs do not ask
  this question.
- The cleanup trap must delete a failed or partial staging file.
- The panel and the bar drop target pass local paths only. They do not download
  URLs. The bar icon highlights while a file is held over it and must not map
  the panel during that drag. A new layer surface while Hyprland still owns
  the pointer grab freezes the session. The panel opens from the icon's
  `onDropped`, and that summon is `Qt.callLater`, so the layer maps after the
  drop handler returns. Do not add a timer that summons the panel while
  `dragHover` is set. The panel DropArea must not assign `dragging`. After
  Install, focus is on-demand, so the panel is not left with an exclusive grab. Add runs `omarchy-appimage-pick`, which
  asks the desktop portal and prints one path. It does not open a Qt file
  dialog in the shell process.
  The portal sends `Request.Response` only to the connection that called
  `OpenFile`, so the helper calls and waits in one `/usr/bin/python3 -I`
  process. A second monitor never receives that result.
  The dialog is modal. On Hyprland, after the portal window maps, the script
  pins that window by the address `hyprctl clients` printed for class
  `xdg-desktop-portal-gtk` and title `Add an AppImage`. Pin draws it above a
  fullscreen window and leaves that window fullscreen. Focus and z-order do
  not. `float` with action `set` runs only when that client is tiled, because
  on Hyprland 0.56 the same command tiles a window that is already floating
  and pin then refuses it. The title is not passed to the compositor. The
  panel drops its keyboard grab while the chooser is open.
- `dropDuplicateLaunchers` in the plugin's `shell.json` entry is off when
  the key is missing. While it is on, opening the panel runs
  `omarchy-appimage-remove --drop-duplicates`. That sets `NoDisplay=true` on
  a plugin launcher when some other visible `.desktop` file under
  `~/.local/share/applications` names the same payload path in `Exec` or
  `TryExec`. The desktop file and its icon stay, so the panel list still
  shows the app. A `Hidden=true` or `NoDisplay=true` file is not that other
  shortcut. Turning the switch off runs `--show-shortcuts`, which removes
  only the `NoDisplay` line and `X-AppImage-Suppressed=duplicate` marker this
  command added. It does not delete the other file or the AppImage. At most
  400 desktop files are read, and at most 20 launchers are changed.
  A chosen local file is read with `--inspect` before confirm. `--inspect`
  reads a type-2 desktop entry with `/usr/bin/python3` and `/usr/bin/unsquashfs -o`
  on the already-opened file. It does not copy the bundle to `/tmp`, run the
  file, move it, or mark it executable. There is no whole-file size cap on that
  read. `URL_MAX_BYTES` (500 MiB) applies to `curl --max-filesize` and to the
  download body, which is cut at the same cap when the length is not declared.
  A missing program is named in the panel, with `omarchy pkg add`. Confirm shows
  the reader's reason when the preview fails, including on an update. When
  `X-AppImage-Version` is missing, the version shown there may be a filename
  token and is labeled as such. The desktop `Version=` key is not used. Several
  root desktop files are ordered by not `NoDisplay=true`, then an `Exec` that
  names `AppRun`, then the alphabetical name. Confirm then installs, or passes
  `--replace` when that app name is already installed. That install still runs
  `--appimage-extract` after the click, supervised with a 120 second deadline.
  A bash the installer still controls stays pid 1 of a new pid namespace and
  does not exec the payload. Timeout and cancel signal that process group.
  A cancel before the supervisor pid is known is recorded and then stops that
  group. After parent-death is armed, the child exits before unshare unless
  its parent is still this installer. If the installer is killed after that,
  the kernel kills the namespace, including a descendant that called setsid.
  Failed start, timeout, and a normal exit remove a partial extract. Do not
  make the plugin run `omarchy pkg add`.

## Testing

- `bats`, run via `make test`.
- No test may touch the real `$HOME`, the real icon cache, or the network.
  Point `HOME` at a temp dir and prepend a stub `PATH` with fakes for `gum`,
  `curl`, `omarchy-menu-select`, `omarchy-notification-send`,
  `gtk-update-icon-cache`, and `update-desktop-database`.
- No test may require FUSE. Fixtures are generated ELF stubs that fake
  `--appimage-extract` by materialising a `squashfs-root/`. Type-2 fixtures also
  append a gzip squashfs so `--inspect` can read the desktop entry without
  executing the stub. `mksquashfs` and `unsquashfs` come from `squashfs-tools`.
  Tests that report python or unsquashfs missing source the list or install
  script and override `python_ready` or `unsquashfs_ready` in a test-only
  wrapper, then call `main`. That override does not select another program.

## Manual verification

This checklist changes the real `$HOME`. The bats suite deliberately does not.

Subject: an `.AppImage` path, or an `https://` URL plus its SHA-256. Stop if
neither is available. Confirm the three scripts are on `$PATH` before starting.
Report each step as pass or fail. Do not edit the scripts to force a pass.

1. `ldconfig -p | grep libfuse.so.2`. If it is absent, install can still write a
   launcher; launch will fail until `omarchy pkg add fuse2`. Record the magic
   bytes at offset 8 (`od -An -tx1 -j8 -N3`).
2. Install from a local path. The payload is copied to `~/Applications/`, is
   executable, and the source path is gone only after that copy checks out.
   Cancel or a failed publish leaves the source.
3. For a URL, install with `--sha256=<hex>` and `--confirm-exec`. `http://`
   must be rejected before any download. A wrong digest must delete the staging
   file and must not execute it. A missing `--confirm-exec` must not execute it.
4. `desktop-file-validate` the launcher. `Exec=` begins with
   `omarchy-launch-appimage` and quotes the payload. Exactly one `Name=` and one
   `Exec=`. `Icon=` resolves under `~/.local/share/icons/hicolor/` or is
   `application-x-executable`.
5. Ask the user to launch from Super+Space, compare `hyprctl clients -j` with
   `StartupWMClass`, then close the app.
6. `omarchy-appimage-remove <name>` removes the launcher, the icon, and the
   payload. `--keep-file` leaves the payload. `OMARCHY_REMOVE_NOTIFY=false`
   suppresses the notification.

Keep the two upstream patches in `upstream/` current as documented diffs. Do not
apply them to the system automatically.
