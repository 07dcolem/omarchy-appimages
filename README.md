# <img src="assets/logo.svg" width="40" height="40" align="top" alt=""> AppImages

[![Built for Omarchy: Plugin](https://raw.githubusercontent.com/tcballard/omarchy-badges/75975e5b5bf75e7ede3764bcd2950046f7abfe2c/badges/v1/omarchy-plugin.svg)](https://github.com/tcballard/omarchy-badges) [![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

AppImages is an [Omarchy](https://omarchy.org/) bar icon and panel. It installs a local AppImage and writes a normal XDG desktop file, so Super+Space finds the app like anything else.

![Confirming an update of Northwind from 1.0 to 2.0](assets/screenshot.png)

- Drop a file on the bar icon, or use Add. Nothing from the bundle runs until you confirm.
- A newer build of an app you already installed updates that app.
- Unlist removes this plugin's launcher and leaves the file. Hidden lists those files, and Relist puts the launcher back.
- A URL install accepts only `https://` and requires a SHA-256.
- The AppImage ends up in `~/Applications`. On success the original is removed only after that copy is checked.

## Install

```bash
omarchy plugin add https://github.com/07dcolem/omarchy-appimages.git --enable --yes
omarchy bar put 07dcolem.appimages
```

The widget lands on the right side of the bar. Move it with `omarchy bar move 07dcolem.appimages --section right`. If the icon is missing:

```bash
omarchy restart shell
omarchy plugin list
```

Do not symlink a checkout into `~/.config/omarchy/plugins/`. Omarchy rejects plugin trees that contain symlinks. For local development, copy the files — see [CONTRIBUTING.md](CONTRIBUTING.md).

Manual setup: run `omarchy pkg add fuse2 python squashfs-tools` once before use.

`fuse2` (most AppImages need `libfuse.so.2`), `python`, and `squashfs-tools`.

```bash
omarchy pkg add fuse2 python squashfs-tools
```

## Remove

```bash
omarchy plugin remove 07dcolem.appimages
```

That unloads the plugin and removes `~/.config/omarchy/plugins/07dcolem.appimages/`. An install from `omarchy plugin add` is deleted. A plain copy, with no `.git` directory, is moved aside to a hidden backup in that same plugins folder.

AppImages already in `~/Applications`, their icons, and their `.desktop` launchers stay. Those launchers run this plugin's `omarchy-launch-appimage`, so remove each app from the panel first if you want it gone. Putting the plugin back makes the existing launchers work again.

## Compatibility

- Supported Omarchy versions: Omarchy 4 with the Quickshell/Quattro shell.
- Last tested: Omarchy 4.6.0-1 on omarchy-msi (MSI laptop), 2026-12-05 (tests; panel live-tested on 0.1.18).
- Known limitations: type-1 AppImages have no embedded desktop entry for the preview, so confirm shows the filename. Most type-2 bundles need `libfuse.so.2` from `fuse2`. `fuse3` only provides `fusermount3`. There are no online update checks.

`fuse3` does not provide `libfuse.so.2`. After you confirm Install, Update, or Relist, metadata for the launcher still uses the bundle's `--appimage-extract`, which also wants `libfuse.so.2`. A launcher can still be written without FUSE. Starting the app may then fail. The panel warns, and the command is `omarchy pkg add fuse2`.

Add talks to the file chooser with `/usr/bin/python3` and PyGObject (`python-gobject`). The preview before confirm also uses `/usr/bin/python3`, plus `unsquashfs` from `squashfs-tools`. Without `python` or `squashfs-tools`, the panel names that package. Confirm shows the filename and does not run the file. Without `python-gobject`, Add names that package and does not open the chooser.

## Usage

- Hover the bar icon for the name. A file held on the icon highlights it. The panel does not open during the drag.
- Drop an `.AppImage` on the icon. The panel opens once the drag has finished and asks you to confirm that file. After Install it stays on the list, and other windows can take the keyboard.
- Click the icon to open the panel, then drop a file on the panel, or click Add.
- Add asks the desktop portal for a file. That chooser is a separate process, so a fault in it cannot take down the shell. Closing it with a file brings that file back for confirm. The dialog is modal. On Hyprland it is pinned after it maps, so it opens in front of a fullscreen window. That window stays fullscreen. The panel still installs only a local `.AppImage`, and only after confirm.
- A double-click opens the panel, and the file does not run until Install or Update. Relist uses that same confirm step.
- Confirm shows the filename, destination `~/Applications/<name>.AppImage`, and a SHA-256 when hashing finishes. When that digest is shown, Install checks it against the file it copies and the file it publishes.
- Before confirm, the panel reads a type-2 bundle's name and version from the embedded filesystem with `unsquashfs -o` on the open file. The preview does not copy the file, move it, or mark it executable. A large local file is still previewed. The AppImage runs when you click Install, Update, or Relist. If `python`, `squashfs-tools`, or `fuse2` is missing, the panel names that package and the `omarchy pkg add` command.
- If the preview cannot read the file, confirm says why. That includes a type-1 AppImage, a symlink, a missing root desktop entry, and an embedded filesystem whose size is out of range. The same text is shown when the file would update an app you already have.
- The version comes from `X-AppImage-Version`. When that key is missing, confirm uses a version token from the filename and says it came from the filename. The desktop `Version=` key is not an app version.
- A bundle with more than one root desktop file uses one that is not hidden, then one whose `Exec` names `AppRun`, then the alphabetical name.
- If the app is not installed yet, confirm installs it. Install copies the file into `~/Applications` and removes the original only after the published file exists, is a regular file, is not a symlink, and matches the original in size and bytes. Cancel, and a publish that does not finish, leave the original where it was. If the original cannot be removed after that check, the install still finishes and says so.
- If that app is already installed, confirm offers to update it and names the old and new versions when it has them. A version taken from a filename is labeled. Update replaces the launcher. A different filename removes the previous file when its recorded checksum still matches, and leaves that file in place when it does not. The same filename replaces the file in Applications only when that file is this app's current payload and the recorded checksum still matches. A same-name update with no recorded checksum is refused. The message says to delete that file yourself and install again.
- Dropping the file that is already installed leaves it in place.
- If that path already exists in Applications and is not this app's current payload, confirm explains that and does not install it.
- Each row: Open, Unlist, or Remove. Unlist deletes the desktop entry and icon this plugin added and leaves the file in `~/Applications`. A shortcut the application installed itself is a different desktop file and is left alone. Remove deletes the launcher and the icon. It deletes the file when the recorded checksum still matches. With no recorded checksum the file stays and the launcher is still removed. Keep file on that step does the same launcher removal as Unlist.
- Hidden, at the bottom corner of the panel, lists every regular `*.AppImage` directly in `~/Applications` that this plugin has no launcher for. Those rows are dimmed. Relist opens the same confirm view as a drop. The file is already at its destination, so install leaves it in place and writes the launcher and icon. Back returns to the installed list. When there are none, the panel says so.
- The switch under file association is off until you turn it on. While it is on, opening the panel hides this plugin's shortcut in the app launcher when another visible desktop file names the same AppImage. The app stays in this list. The file in `~/Applications`, the icon, and the app's own shortcut stay. Turning the switch off shows this plugin's shortcut again.
- Esc closes the panel from the installed list. From Hidden it returns to that list. From confirm it returns to the list you came from. Enter launches a row, starts Relist on a hidden row, or confirms install, update, or relist.

## CLI

Scripts live in the installed plugin. They stay non-interactive when you pass a path or name.

```bash
PLUGIN=~/.config/omarchy/plugins/07dcolem.appimages

"$PLUGIN/bin/omarchy-appimage-install" ~/Downloads/Example.AppImage
"$PLUGIN/bin/omarchy-appimage-install" \
  --sha256=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef \
  --confirm-exec \
  https://example.com/Example.AppImage
"$PLUGIN/bin/omarchy-appimage-list"
"$PLUGIN/bin/omarchy-appimage-list" --unlisted
"$PLUGIN/bin/omarchy-appimage-remove" Example
```

- `--replace` on install overwrites a launcher that already uses that name. The panel passes it when you confirm an update. A non-interactive CLI install still refuses that name until you pass `--replace`.
- `--inspect <path>` prints one JSON object. It reads the embedded desktop entry and does not run the file, move it, write a launcher, or mark it executable. The panel uses it to decide whether confirm should install, update, relist, or refuse.
- `--sha256=<64 lowercase hex>` on a local install checks that digest before the file is copied and again on the copy that is published. `OMARCHY_APPIMAGE_SHA256` is not a pin for a local file. On a URL install, the expected SHA-256 is `--sha256=` or `OMARCHY_APPIMAGE_SHA256`, and it is checked before the bundle is executed. A mismatch deletes the download.
- `--keep-file` on remove leaves the payload in `~/Applications`. The panel's Unlist button uses it.
- `--unlisted` on list prints `*.AppImage` files directly in `~/Applications` that none of this plugin's launchers name. A launcher hidden as a duplicate is still a launcher, so that file is not unlisted. Dotfiles, symlinks, and other non-regular names are skipped.
- Add runs `omarchy-appimage-pick`. It prints one local path from the desktop portal and does not open or run that file.
- A URL install accepts only `https://`. `http://` and any other scheme are rejected, and redirects off HTTPS are refused.
- Non-interactive URL installs also require `--confirm-exec` before the file is marked executable or `--appimage-extract` runs. The interactive CLI asks instead, showing the URL, destination name, size, and digest.
- Downloads stop after 15 seconds to connect, 120 seconds overall, or 500 MiB. That 500 MiB cap is only for a URL download. A local preview has no whole-file size cap.
- The panel, the bar drop target, and Add install a local `.AppImage` only. They do not download a URL.

## Environment

An invalid value uses the default. These do not choose which program runs.

- `OMARCHY_APPIMAGE_SHA256`: 64 lowercase hex digits. On a URL install it is the expected digest when `--sha256=` is absent, and it is checked before the bundle is executed. It is not a pin for a local file.
- `OMARCHY_APPIMAGE_URL_MAX_BYTES`: lowers the 500 MiB download cap. A missing or invalid value, or one that is not smaller than 500 MiB, leaves the cap at 500 MiB.
- `OMARCHY_APPIMAGE_EXTRACT_TIMEOUT`: seconds for a confirmed extract, from 1 to 120. The default is 120. Zero, a value above 120, or any other invalid value uses 120.
- `APPIMAGE_RELEASE_WAIT`: seconds to wait before a file-association release, from 0 to 10. Decimals are allowed. The default is 0.4. A value outside that range uses 0.4.
- `OMARCHY_REMOVE_NOTIFY`: set to `false` to skip the removal notification. Any other value, including leaving it unset, sends the notification.

## Files, settings, and what gets written

Plugin id: `07dcolem.appimages`.

- `~/Applications/<name>.AppImage` is the published file. A local install copies into a private staging name in that directory, then renames the copy. That rename does not replace a file already there unless it is this app's current payload. The original is removed only after the published file matches. The same bytes are left in place.
- `~/.local/share/applications/<name>.desktop` is the launcher. `Exec` starts with `omarchy-launch-appimage`. The payload path is `X-AppImage-Payload`. The checksum of those bytes is `X-AppImage-Payload-SHA256`.
- Icons go under `~/.local/share/icons/hicolor/`.
- A confirmed extract uses a cache directory under `~/.cache/omarchy-appimage` and stops after 120 seconds. Closing the panel stops that extract, including a cancel that arrives while it is starting.
- Settings are the two switches on the panel: file association, and hiding this plugin's shortcut when the app has installed its own. There is no separate settings page.
- Uninstall of the plugin removes the plugin files and leaves `~/Applications`, the icons, and the launchers on disk.

v0.1.33: install, update, list, open, remove, unlist, and relist. The app list scrolls inside the panel when it is taller than the card. Up and Down keep the selected row on screen, and the switches under the list stay visible. A faint mark at the bottom of the list shows when more apps are below. A confirmed extract stops after 120 seconds, and closing the panel stops the extract and the processes it started, including a cancel that arrives while the extract is starting. Dropping a file on the bar icon opens the panel after the drag ends. Holding a file on the icon highlights it and does not open the panel. After Install the panel stays on the list and does not keep an exclusive keyboard grab. Add uses the desktop portal in a separate process, returns the selected file when that dialog closes, and pins the dialog on Hyprland so it stays in front of a fullscreen window. A panel switch hides this plugin's app-launcher shortcut when the app has installed its own, and the app stays in the list. URL installs are https-only, require a SHA-256, and stop at 500 MiB. The pre-install preview reads metadata in place, without copying or running the AppImage, and without a whole-file size cap. The panel names a missing `python`, `squashfs-tools`, or `fuse2` package. Hidden lists AppImages in `~/Applications` with no launcher from this plugin. A previous payload is removed only when it is a regular file directly in Applications and no other launcher names it, and a desktop file this plugin did not write is left in place. An icon is removed only when that launcher recorded the file, and a payload or recorded icon is kept when another launcher cannot be read or the launcher directory cannot be listed. An icon is removed only when it still matches the checksum recorded at install. A payload is removed only when its recorded checksum still matches. With no recorded checksum the file stays, and a same-name update of that install is refused. Install always records that checksum and stops without a launcher when it cannot. A same-name update keeps the previous file until the new file and its launcher are both in place, and turning the association on replaces the handler only when its recorded checksum still matches. When another app already owns the icon name, the bundle icon is installed as `<name>-appimage` and the existing file is left alone. Dropping a duplicate shortcut treats a foreign Exec or TryExec that is a symlink to the same AppImage as the same payload, and leaves that other file alone. Removing or replacing an AppImage keeps the payload when a relevant launcher reference cannot be resolved. That check always uses `/usr/bin/readlink`. Add always runs `/usr/bin/python3` under `/usr/bin/timeout`. The extract timeout stays between 1 and 120 seconds, and the association release wait stays between 0 and 10 seconds. One-time setup is manual: `omarchy pkg add fuse2 python squashfs-tools` before use.

Not in this release: online update checks, GitHub/GitLab sources, side-by-side versions, background fetch, notifications. Not Flatpak.

## License

[MIT](LICENSE). Copyright (c) 2026 Dylan Coleman.

## Attribution

Install, launch, and remove logic in bin/ is adapted from
https://github.com/kabe2007/omarchy-appimage-integration
by Juan I. de Elizalde (GitHub: kabe2007), licensed under the MIT License.

Copyright (c) 2026 Juan I. de Elizalde
Copyright (c) 2026 Dylan Coleman

This plugin is not affiliated with or endorsed by Juan I. de Elizalde.
The MIT license text is in LICENSE. That notice and the copyright lines
above must be preserved in copies and substantial portions of this software.
