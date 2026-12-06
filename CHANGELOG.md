# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## 0.1.33 - 2026-12-06

### Fixed

- Removed the `FAKE_NO_PYTHON` / `FAKE_NO_UNSQUASHFS` test switches.

### Changed

- README states the one-time manual setup up front.
- Plugin version is 0.1.33.

## 0.1.32 - 2026-12-06

### Fixed

- The file chooser always uses `/usr/bin/python3`. No test-only program-swap hook remains.

### Changed

- A confirmed extract timeout is clamped to 1–120 seconds (default 120). The association release wait is clamped to 0–10 seconds (default 0.4).
- Plugin version is 0.1.32.

## 0.1.31 - 2026-12-06

### Fixed

- The still-referenced check always uses `/usr/bin/readlink`. The test-only env override is gone.

### Changed

- Plugin version is 0.1.31.

## 0.1.30 - 2026-12-06

### Fixed

- Keep the payload when a relevant launcher reference cannot be resolved. A failed or timed-out resolve is not treated as unused.

### Changed

- Plugin version is 0.1.30.

## 0.1.29 - 2026-12-05

### Fixed

- Drop-duplicates treats a foreign Exec/TryExec that is a symlink to the same AppImage as the same payload. Ours is hidden, and the other file is left alone.

### Changed

- Plugin version is 0.1.29.

## 0.1.28 - 2026-12-05

### Fixed

- When another app already owns the icon name, the bundle icon is installed as `<name>-appimage` instead of falling back to a generic icon. The existing file is left alone.

### Changed

- Plugin version is 0.1.28.

## 0.1.27 - 2026-12-05

### Fixed

- A same-name update keeps the previous AppImage until the new file and its launcher are both in place. If either step fails, the previous file and the previous launcher stay as they were.
- Turning the AppImage association on replaces the handler only when its recorded checksum still matches. With no recorded checksum, or when the file has changed, the handler stays and the association is not changed.

### Changed

- Plugin version is 0.1.27.

## 0.1.26 - 2026-12-05

### Fixed

- Replacing or removing an AppImage keeps a payload that has no recorded checksum, or a checksum that is not 64 lowercase hex digits, and says to delete that file yourself. A payload is deleted only when the recorded checksum still matches.
- Install records a checksum of the payload it publishes. If that checksum cannot be recorded, install stops, writes no launcher and no icon keys, and leaves the original file in place.
- Turning the AppImage association off keeps the handler and the mime package when they have no recorded checksum. Turning it on records a checksum of the handler and the mime package it writes, and stops if that checksum cannot be recorded.

### Changed

- A same-name update of an install that has no recorded checksum is refused. The message says to delete the file yourself and install again. An update that uses a different filename still installs and leaves the old file in place.
- Plugin version is 0.1.26.

## 0.1.25 - 2026-12-05

### Fixed

- Replacing or removing an AppImage deletes a recorded icon only when the file still matches the checksum stored at install. A launcher with no checksum leaves that icon in place.
- Replacing or removing an AppImage deletes a previous payload that has a recorded checksum only when the file still matches. A launcher with no payload checksum keeps the previous removal rules.
- Turning the AppImage association off deletes the mime package and the handler only when their bytes still match the checksum recorded when they were written. A handler with no checksum is still removed when its marker lines match.

### Changed

- Plugin version is 0.1.25.

## 0.1.24 - 2026-12-05

### Fixed

- Replacing or removing an AppImage keeps the previous payload when another launcher cannot be read, is not a regular file, or the launcher directory cannot be listed.
- Replacing or removing an AppImage deletes an icon only when that launcher recorded the file. A pre-existing icon, a generic icon, and a launcher with no recorded icon are left in place.

### Changed

- Plugin version is 0.1.24.

## 0.1.23 - 2026-12-05

### Fixed

- Replacing or removing an AppImage keeps the previous payload unless that path is a regular file directly in Applications and no other launcher names it.
- Publishing a launcher writes a temp file and then links or renames it into place. A symlink or a desktop file this plugin did not write is left unchanged.
- Install reads the existing launcher only after it holds the install lock, so a launcher created while install was waiting is not overwritten without --replace.

### Changed

- Removal, and hiding or showing a duplicate shortcut, take the same install lock. A name that is not this plugin's launcher is left untouched, and icons and menu rows are not written through a symlink.
- Plugin version is 0.1.23.

## 0.1.22 - 2026-12-05

### Fixed

- The install lock is not chmod'd. It is taken only when the opened file is a regular file this user owns, with one link and mode 0600. An existing 0600 lock is left as it is.

### Changed

- Plugin version is 0.1.22.

## 0.1.21 - 2026-12-05

### Fixed

- A concurrent install cannot overwrite a payload that appeared after the destination check. A free destination is published with a no-clobber link, and the destination check and publish share an install lock.

### Changed

- The bar and the panel header use the cube glyph in theme colors, with no tile.
- Plugin version is 0.1.21.

## 0.1.20 - 2026-12-05

### Fixed

- Hidden was clipped because the card height ignored the new row.
- A same-basename install no longer overwrites an unlisted file in Applications. When that file differs, install refuses.

### Added

- Logo files. The marketplace preview.png is the logo card.

### Changed

- The README hero is assets/screenshot.png, and the title includes the logo.
- Plugin version is 0.1.20.

## 0.1.19 - 2026-12-05

### Fixed

- A local install copies the AppImage into Applications and removes the original only after the published file is verified. Cancel and a failed publish leave the original in place. A file that is already the published payload is not deleted when install fails.

### Added

- Hidden, on the panel, lists AppImages in ~/Applications that this plugin has no launcher for. Relist opens the normal confirm view and writes the launcher and icon through install. `omarchy-appimage-list --unlisted` prints those files.

### Changed

- Copyright lines name Dylan Coleman. The README layout matches the current house style. Plugin version is 0.1.19.

## 0.1.18 - 2026-12-05

### Fixed

- A cancel that arrives while `--appimage-extract` is starting is recorded, then the supervisor is stopped once its pid is known. After parent-death is armed, the supervisor exits before it creates the extract namespace unless this installer is still its parent. A descendant that called setsid does not keep running when the installer is cancelled or killed in that window.
- A URL download stops at 500 MiB even when the server sends no Content-Length. The digest is computed with `/usr/bin/sha256sum`.
- An icon symlink that points outside the extracted bundle is not copied into the icon theme.
- A local payload is staged under an unpredictable name in Applications before it is renamed into place.

### Changed

- Plugin version is 0.1.18.

## 0.1.17 - 2026-12-05

### Fixed

- A confirmed `--appimage-extract` has a 120 second deadline. The extract runs under a supervisor that stays pid 1 of its own pid namespace. Timeout and cancel terminate that process group. A killed installer kills the namespace too, including a descendant that called setsid. Failed start, timeout, and a normal exit remove a partial extract.

### Changed

- Plugin version is 0.1.17.

## 0.1.16 - 2026-11-28

### Added

- A faint fade and caret at the bottom of the app list when more apps are below.

### Changed

- Plugin version is 0.1.16.

## 0.1.15 - 2026-11-28

### Fixed

- The app list scrolls inside the panel when it is taller than the card. Up and Down move the selection, the selected row stays on screen, and the switches under the list stay visible.

### Changed

- Plugin version is 0.1.15.

## 0.1.14 - 2026-11-06

### Fixed

- The panel no longer stays stuck above other windows after Install. The bar opens it after the drop handler returns, and the drop target does not change the keyboard grab while the file is held. After Install the panel stays on the list and lets other windows take the keyboard.

### Changed

- Plugin version is 0.1.14.

## 0.1.13 - 2026-11-05

### Fixed

- Holding an AppImage on the bar icon no longer opens the panel while the drag is in progress. That new layer froze the Hyprland session. The icon still highlights. Dropping the file on the icon opens the panel after the drag ends.
- The bar icon tints with Qt Quick Effects, which Omarchy ships. The widget no longer needs Qt5Compat.GraphicalEffects, so it loads on a default install.
- The panel reads the shell palette through Commons.Color. An unqualified Color did not resolve to that palette, so the card stayed white.

### Changed

- Plugin version is 0.1.13.

## 0.1.12 - 2026-11-01

### Fixed

- Add continues when the file chooser closes. The desktop portal sends the chosen file only to the program that opened the dialog, and the picker now waits on that same connection. The panel then shows that file for confirm.

### Changed

- Plugin version is 0.1.12.

## 0.1.11 - 2026-10-17

### Fixed

- "Drop our shortcut if the app added one" hides this plugin's app-launcher shortcut when another visible desktop file names the same AppImage. The installed app stays in the panel list, and its icon stays. The AppImage file and the app's own shortcut stay. Turning the switch off shows this plugin's shortcut again.

### Changed

- Plugin version is 0.1.11.

## 0.1.10 - 2026-10-15

### Fixed

- Add's file chooser stays in front of a window that is already fullscreen. On Hyprland the dialog is pinned after it maps. The other window stays fullscreen. A dialog that is already floating is not sent the float command, because that command tiles it and then it cannot be pinned.

### Changed

- Plugin version is 0.1.10.

## 0.1.9 - 2026-10-15

### Fixed

- Add's file chooser opens above the window that already has focus. The dialog is modal, the panel lets go of the keyboard while it is open, and on Hyprland the chooser window is focused once it maps.

### Added

- A switch under Set AppImage File Association, off until you turn it on. When it is on, opening the panel removes the launcher and icon this plugin added if that AppImage has also installed its own shortcut. The AppImage file and the app's shortcut stay.

### Changed

- Plugin version is 0.1.9.

## 0.1.8 - 2026-10-15

### Fixed

- Add opens the system file chooser in its own process and takes the chosen file when the dialog closes. The panel no longer opens a Qt file dialog inside the shell. That dialog aborted Quickshell on the GTK platform theme, so the bar and panels went down with it and the chooser never stayed open.
- The chooser starts in Downloads when that folder exists.

### Added

- Each installed AppImage has an Unlist button. It deletes the desktop entry and icon this plugin added and leaves the AppImage file in Applications. A shortcut the application installed itself is left alone.

### Changed

- Plugin version is 0.1.8.

## 0.1.7 - 2026-10-04

### Changed

- The panel switch says "Set AppImage File Association". A double-click still opens the panel, and the file does not run until Install or Update.
- Plugin version is 0.1.7.

## 0.1.6 - 2026-10-04

### Added

- The panel has a switch for opening `application/vnd.appimage` files. It is off when the setting is missing, including a fresh install and an upgrade. A double-click opens the panel, and the file does not run until Install or Update.
- Turning the switch off restores the previous handler only if this plugin is still the default. A handler another tool took is left alone. Disabling or removing the plugin does that same restore, and only deletes the opener this plugin added.

### Changed

- Plugin version is 0.1.6.

## 0.1.5 - 2026-10-04

### Changed

- The preview reads a type-2 filesystem in place with `unsquashfs -o`. It does not copy the bundle, and a large local file is not rejected before its header is read.
- A URL download stays capped at 500 MiB. That limit applies only to the download.
- Confirm names the reason a preview could not be read, including on an update. A type-1 AppImage, a symlink, a missing root desktop entry, and an embedded filesystem whose size is out of range each say so.
- When `X-AppImage-Version` is missing, confirm shows a version from the filename and says so. The desktop `Version=` key is not used.
- When a bundle has more than one root desktop file, the preview prefers one that is not `NoDisplay=true`, then one whose `Exec` names `AppRun`, then the alphabetical name.
- Plugin version is 0.1.5.

## 0.1.4 - 2026-10-04

### Changed

- The panel names a missing `python`, `squashfs-tools`, or `fuse2` package and shows the `omarchy pkg add` command, including on an update confirm. `fuse3` does not provide `libfuse.so.2`.
- The preview also needs `/usr/bin/python3` (`omarchy pkg add python`). Without `python` or `squashfs-tools`, confirm uses the filename and still does not run the file.
- Plugin version is 0.1.4.

## 0.1.3 - 2026-10-04

### Security

- The install preview reads a type-2 AppImage's name and version from the embedded filesystem. Dropping or picking a file no longer runs it. The file runs when you confirm Install or Update.
- `--inspect` does not mark the file executable and does not run `--appimage-extract`.

### Changed

- That preview uses `unsquashfs` (`omarchy pkg add squashfs-tools`). Without it, confirm uses the filename and still does not run the file.
- Plugin version is 0.1.3.

## 0.1.2 - 2026-09-26

### Added

- Dropping or adding a newer AppImage of an installed app asks to update it. Confirming replaces the launcher and retires the previous payload when the new file has a different name.
- `omarchy-appimage-install --inspect` reports that match without moving the file or marking it executable.

### Changed

- Enter on the confirm step follows the button: Update when the app is already installed, Install otherwise.

## 0.1.1 - 2026-09-23

### Security

- URL installs accept only `https://`. `http://` and every other scheme are rejected, and redirects cannot leave HTTPS.
- A URL install requires a SHA-256 digest (`--sha256=<64 lowercase hex>` or `OMARCHY_APPIMAGE_SHA256`) before any execution of the downloaded AppImage. A mismatch deletes the staging file and does not mark it executable.
- `curl` uses TLS 1.2 or newer, a 15 second connect timeout, a 120 second total timeout, and a 500 MiB size cap. The download is written only to a private `mktemp` file under a `0700` directory created with `umask 077`.
- The bundle is not marked executable and `--appimage-extract` does not run until the digest matches and execution is confirmed. Interactive installs ask with the URL, destination name, size, and digest. Non-interactive installs require `--confirm-exec`.

### Changed

- Non-interactive URL installs take `--sha256=<hex>` and `--confirm-exec`. Interactive installs ask for a missing digest. Local path installs are unchanged.
- Plugin version is 0.1.1.

### Removed

- Removed root `CLAUDE.md` and the `.claude/` directory from the published tree. Developer notes now live in `CONTRIBUTING.md` and `docs/development.md`.

## 0.1.0 - 2026-09-22

### Added

- Initial marketplace listing: install, list, open, and remove AppImages from the bar and the CLI.
