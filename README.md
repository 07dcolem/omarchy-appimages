# AppImages

Omarchy plugin that installs AppImages into the launcher: drop a file on the bar icon, pick one with Add, or use the CLI. It writes a normal XDG `.desktop` file, so Super+Space finds the app like anything else.

Plugin id: `07dcolem.appimages`

Not Flatpak. Not a Gear Lever clone. Dropping a newer build of an installed app updates that app. The plugin does not look online for new versions.

## Install

```bash
omarchy plugin add https://github.com/07dcolem/omarchy-appimages.git --enable --yes
omarchy bar put 07dcolem.appimages
```

The widget lands on the right side of the bar. If the icon is missing:

```bash
omarchy restart shell
omarchy plugin list
```

Do not symlink a checkout into `~/.config/omarchy/plugins/`. Omarchy rejects plugin trees that contain symlinks. For local development, copy the files — see [CONTRIBUTING.md](CONTRIBUTING.md).

## Remove

```bash
omarchy plugin remove 07dcolem.appimages
```

That unloads the plugin and removes `~/.config/omarchy/plugins/07dcolem.appimages/`. An install from `omarchy plugin add` is deleted. A plain copy, with no `.git` directory, is moved aside to a hidden backup in that same plugins folder.

AppImages already in `~/Applications`, their icons, and their `.desktop` launchers stay. Those launchers run this plugin's `omarchy-launch-appimage`, so remove each app from the panel first if you want it gone. Putting the plugin back makes the existing launchers work again.

## Usage

- Hover the bar icon for the name. A file held on the icon highlights it. The panel does not open during the drag.
- Drop an `.AppImage` on the icon. The panel opens once the drag has finished and asks you to confirm that file. After Install it stays on the list, and other windows can take the keyboard.
- Click the icon to open the panel, then drop a file on the panel, or click Add.
- Add asks the desktop portal for a file. That chooser is a separate process, so a fault in it cannot take down the shell. Closing it with a file brings that file back for confirm. The dialog is modal. On Hyprland it is pinned after it maps, so it opens in front of a fullscreen window. That window stays fullscreen. The panel still installs only a local `.AppImage`, and only after confirm.
- A double-click opens the panel, and the file does not run until Install or Update.
- Confirm shows the filename, destination `~/Applications/<name>.AppImage`, and a SHA-256 when hashing finishes.
- Before that confirm, the panel reads a type-2 bundle's name and version from the embedded filesystem with `unsquashfs -o` on the open file. The preview does not copy the file, move it, or mark it executable. A large local file is still previewed. The AppImage runs when you click Install or Update. If `python`, `squashfs-tools`, or `fuse2` is missing, the panel names that package and the `omarchy pkg add` command.
- If the preview cannot read the file, confirm says why. That includes a type-1 AppImage, a symlink, a missing root desktop entry, and an embedded filesystem whose size is out of range. The same text is shown when the file would update an app you already have.
- The version comes from `X-AppImage-Version`. When that key is missing, confirm uses a version token from the filename and says it came from the filename. The desktop `Version=` key is not an app version.
- A bundle with more than one root desktop file uses one that is not hidden, then one whose `Exec` names `AppRun`, then the alphabetical name.
- If the app is not installed yet, confirm installs it. Install **moves** the file. It does not copy it.
- If that app is already installed, confirm offers to update it and names the old and new versions when it has them. A version taken from a filename is labeled. Update replaces the launcher. A different filename removes the previous file. The same filename replaces the file in Applications.
- Dropping the file that is already installed leaves it in place.
- If the destination filename belongs to a different installed app, confirm explains that and does not install it.
- Each row: Open, Unlist, or Remove. Unlist deletes the desktop entry and icon this plugin added and leaves the file in `~/Applications`. A shortcut the application installed itself is a different desktop file and is left alone. Remove deletes the launcher, the icon, and the file. Keep file on that step does the same launcher removal as Unlist.
- The switch under file association is off until you turn it on. While it is on, opening the panel hides this plugin's shortcut in the app launcher when another visible desktop file names the same AppImage. The app stays in this list. The file in `~/Applications`, the icon, and the app's own shortcut stay. Turning the switch off shows this plugin's shortcut again.
- Esc closes the panel. Enter launches a row, or confirms install or update.

![Confirming an update of Northwind from 1.0 to 2.0](preview.png)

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
"$PLUGIN/bin/omarchy-appimage-remove" Example
```

- `--replace` on install overwrites a launcher that already uses that name. The panel passes it when you confirm an update. A non-interactive CLI install still refuses that name until you pass `--replace`.
- `--inspect <path>` prints one JSON object. It reads the embedded desktop entry and does not run the file, move it, write a launcher, or mark it executable. The panel uses it to decide whether confirm should install or update.
- `--keep-file` on remove leaves the payload in `~/Applications`. The panel's Unlist button uses it.
- Add runs `omarchy-appimage-pick`. It prints one local path from the desktop portal and does not open or run that file.
- A URL install accepts only `https://`. `http://` and any other scheme are rejected, and redirects off HTTPS are refused.
- The expected SHA-256 is `--sha256=<64 lowercase hex>` or `OMARCHY_APPIMAGE_SHA256`. It is checked before the bundle is executed. A mismatch deletes the download.
- Non-interactive URL installs also require `--confirm-exec` before the file is marked executable or `--appimage-extract` runs. The interactive CLI asks instead, showing the URL, destination name, size, and digest.
- Downloads stop after 15 seconds to connect, 120 seconds overall, or 500 MiB. That 500 MiB cap is only for a URL download. A local preview has no whole-file size cap.
- The panel, the bar drop target, and Add install a local `.AppImage` only. They do not download a URL.

## Scope

v0.1.18: install, update, list, open, remove, and unlist. The app list scrolls inside the panel when it is taller than the card. Up and Down keep the selected row on screen, and the switches under the list stay visible. A faint mark at the bottom of the list shows when more apps are below. A confirmed extract stops after 120 seconds, and closing the panel stops the extract and the processes it started, including a cancel that arrives while the extract is starting. Dropping a file on the bar icon opens the panel after the drag ends. Holding a file on the icon highlights it and does not open the panel. After Install the panel stays on the list and does not keep an exclusive keyboard grab. Add uses the desktop portal in a separate process, returns the selected file when that dialog closes, and pins the dialog on Hyprland so it stays in front of a fullscreen window. A panel switch hides this plugin's app-launcher shortcut when the app has installed its own, and the app stays in the list. URL installs are https-only, require a SHA-256, and stop at 500 MiB. The pre-install preview reads metadata in place, without copying or running the AppImage, and without a whole-file size cap. The panel names a missing `python`, `squashfs-tools`, or `fuse2` package.

Not in this release: online update checks, GitHub/GitLab sources, side-by-side versions, background fetch, notifications.

## Dependencies

Most AppImages are type-2 and need `libfuse.so.2`:

```bash
omarchy pkg add fuse2
```

`fuse3` only gives `fusermount3`. After you confirm Install or Update, metadata for the launcher still uses the bundle's `--appimage-extract`, which also wants `libfuse.so.2`.

Add talks to the file chooser with `/usr/bin/python3` and PyGObject (`python-gobject`). The preview before confirm also uses `/usr/bin/python3`, plus `unsquashfs`:

```bash
omarchy pkg add python squashfs-tools
```

Without `python` or `squashfs-tools`, the panel names it. Confirm shows the filename and does not run the file. Without `python-gobject`, Add names that package and does not open the chooser.

A launcher can still be written without FUSE. Starting the app may then fail. The panel warns, and the command is `omarchy pkg add fuse2`. `fuse3` does not provide `libfuse.so.2`.

## License

MIT. See [LICENSE](LICENSE).

## Attribution

Install, launch, and remove logic in bin/ is adapted from
https://github.com/kabe2007/omarchy-appimage-integration
by Juan I. de Elizalde (GitHub: kabe2007), licensed under the MIT License.

Copyright (c) 2026 Juan I. de Elizalde
Copyright (c) 2026 07dcolem

This plugin is not affiliated with or endorsed by Juan I. de Elizalde.
The MIT license text is in LICENSE. That notice and the copyright lines
above must be preserved in copies and substantial portions of this software.
