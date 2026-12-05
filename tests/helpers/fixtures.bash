#!/bin/bash
#
# Generates fake AppImages for the test suite.
#
# A fixture has to be a real ELF, not a shell script: the AppImage type magic
# lives at offset 8, which inside a "#!" script falls in the middle of the
# interpreter path. A freshly linked ELF has 00 00 00 there (EI_ABIVERSION plus
# padding), which is exactly where real AppImages stamp their magic, so patching
# it is faithful rather than a trick.
#
# The stub execs an adjacent behaviour script by absolute path, so the fixture
# keeps working after the install command moves it into ~/Applications.
#
# Usage: make_appimage <path> [--name N] [--categories C] [--wmclass W]
#                             [--icon-key K] [--type 1|2] [--no-icon]
#                             [--no-desktop] [--extra-desktop] [--icon-128]
#                             [--icon-1024]
#                             [--mime M] [--comment C] [--refuse-extract]
#                             [--version V] [--spec-version V] [--decoy-set]
#                             [--bare-squashfs] [--diricon-plain]

# A 1x1 PNG (no recognised hicolor size, so it lands in the 256x256 fallback) and
# a real 128x128 one, for asserting size-aware icon filing.
FIXTURE_ICON_1PX='iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='
FIXTURE_ICON_128PX='iVBORw0KGgoAAAANSUhEUgAAAIAAAACACAIAAABMXPacAAAAyElEQVR42u3RQQ0AAAjEsJOIMIQhCxnwaDIFa6pHh8UCAAAEAIAAABAAAAIAQAAACAAAAQAgAAAEAIAAABAAAAIAQAAACAAAAQAgAAAEAIAAABAAAAIAQAAACAAAAQAgAAAEAIAAABAAAAIAQAAACAAAAQAAwAUAAAQAgAAAEAAAAgBAAAAIAAABACAAAAQAgAAAEAAAAgBAAAAIAAABACAAAAQAgAAAEAAAAgBAAAAIAAABACAAAAQAgAAAEAAAAgBAAAAIwIcWCz0GKK/Rr3UAAAAASUVORK5CYII='
# 1024x1024: larger than any size hicolor's index.theme declares, so it must
# fall back rather than land in an undiscoverable 1024x1024 directory.
FIXTURE_ICON_1024PX='iVBORw0KGgoAAAANSUhEUgAABAAAAAQACAAAAABadnRfAAAJF0lEQVR42u3UMQEAAAzCMKThXxUidi6R0KMp8FYkAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwADAACcAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAMQAIwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMAA5AADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwAMADAAwAAAAwADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAwAMADAAAADAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAMAAAAMADAAwAOBmLZw8ATiokIMAAAAASUVORK5CYII='

make_appimage() {
  local path="$1"
  shift
  local name="Fixture App" categories="Utility;" wmclass="fixture-app"
  local icon_key="fixture-icon" type=2 want_icon=1 want_desktop=1 extra_desktop=0
  local icon_b64="$FIXTURE_ICON_1PX" mime="" comment="" refuse_extract=0 version=""
  local spec_version="" decoy=0 bare_squashfs=0
  local diricon_plain=0

  while (($#)); do
    case "$1" in
    --name)
      name="$2"
      shift 2
      ;;
    --categories)
      categories="$2"
      shift 2
      ;;
    --wmclass)
      wmclass="$2"
      shift 2
      ;;
    --icon-key)
      icon_key="$2"
      shift 2
      ;;
    --type)
      type="$2"
      shift 2
      ;;
    --no-icon)
      want_icon=0
      shift
      ;;
    --no-desktop)
      want_desktop=0
      shift
      ;;
    --extra-desktop)
      extra_desktop=1
      shift
      ;;
    --icon-128)
      icon_b64="$FIXTURE_ICON_128PX"
      shift
      ;;
    --icon-1024)
      icon_b64="$FIXTURE_ICON_1024PX"
      shift
      ;;
    --mime)
      mime="$2"
      shift 2
      ;;
    --comment)
      comment="$2"
      shift 2
      ;;
    --refuse-extract)
      refuse_extract=1
      shift
      ;;
    --version)
      version="$2"
      shift 2
      ;;
    # Desktop-file Version=, which is the file-spec version and not the app version.
    --spec-version)
      spec_version="$2"
      shift 2
      ;;
    # Two extra root desktop files that sort ahead of the real entry.
    --decoy-set)
      decoy=1
      shift
      ;;
    # A type-2 squashfs with no desktop file.
    --bare-squashfs)
      bare_squashfs=1
      want_desktop=0
      shift
      ;;
    # .DirIcon as a plain regular file and no Icon= key, which is how a real
    # bundle drives the fallback branch. It carries no extension at all.
    --diricon-plain)
      diricon_plain=1
      shift
      ;;
    *)
      echo "make_appimage: unknown option $1" >&2
      return 1
      ;;
    esac
  done

  mkdir -p "$(dirname "$path")"
  local behaviour="$path.behaviour"
  local desktop_text=""
  if ((want_desktop)); then
    desktop_text="[Desktop Entry]"$'\n'
    desktop_text+="Name=${name}"$'\n'
    desktop_text+="Exec=AppRun"$'\n'
    [[ -n $categories ]] && desktop_text+="Categories=${categories}"$'\n'
    [[ -n $mime ]] && desktop_text+="MimeType=${mime}"$'\n'
    [[ -n $comment ]] && desktop_text+="Comment=${comment}"$'\n'
    [[ -n $spec_version ]] && desktop_text+="Version=${spec_version}"$'\n'
    [[ -n $version ]] && desktop_text+="X-AppImage-Version=${version}"$'\n'
    [[ -n $wmclass ]] && desktop_text+="StartupWMClass=${wmclass}"$'\n'
    ((diricon_plain)) || desktop_text+="Icon=${icon_key}"$'\n'
    desktop_text+="Type=Application"$'\n'
  fi

  {
    echo '#!/bin/bash'
    echo 'printf "%s\n" "$*" >>"${APPIMAGE_EXEC_LOG:-/dev/null}"'
    echo 'if [[ ${1-} == "--appimage-extract" ]]; then'
    echo '  if [[ -n ${APPIMAGE_EXTRACT_HANG-} ]]; then'
    # Replace this process, which the supervisor is waiting on, with a sleeper
    # in a new session. argv0 is the token tests look for. The absolute setsid
    # skips the stub, which would exec without leaving the process group.
    echo '    exec /usr/bin/setsid /bin/bash -c "exec -a omarchy-appimage-extract-descendant /bin/sleep 120"'
    echo '  fi'
    echo '  if [[ -n ${APPIMAGE_EXTRACT_MISSING-} ]]; then'
    echo '    exec /nonexistent-omarchy-appimage-extract'
    echo '  fi'
    echo '  if [[ -n ${APPIMAGE_EXTRACT_ESCAPE_ICON-} ]]; then'
    echo '    mkdir -p squashfs-root'
    echo '    ln -sfn -- "$APPIMAGE_EXTRACT_ESCAPE_ICON" squashfs-root/.DirIcon'
    echo '    exit 0'
    echo '  fi'
    if ((type == 1)) || ((refuse_extract)); then
      # Type-1 bundles have no --appimage-extract at all; --refuse-extract fakes
      # a type-2 bundle that cannot be extracted, as happens without FUSE.
      echo '  echo "unknown option" >&2; exit 1'
    else
      echo '  mkdir -p squashfs-root/usr/share/icons/hicolor/256x256/apps'
      if ((want_desktop)); then
        printf '  cat >squashfs-root/%s.desktop <<'"'"'DESK'"'"'\n' "$icon_key"
        printf '%s' "$desktop_text"
        echo 'DESK'
      fi
      if ((extra_desktop)); then
        # A second top-level entry, to prove selection is deterministic.
        printf '  printf "[Desktop Entry]\\nName=Zzz Decoy\\n" >squashfs-root/zzz-decoy.desktop\n'
      fi
      if ((decoy)); then
        printf '  cat >squashfs-root/aaa-hidden.desktop <<'"'"'DESK'"'"'\n'
        printf '%s' $'[Desktop Entry]\nName=Hidden Handler\nNoDisplay=true\nExec=AppRun\nType=Application\n'
        echo 'DESK'
        printf '  cat >squashfs-root/bbb-handler.desktop <<'"'"'DESK'"'"'\n'
        printf '%s' $'[Desktop Entry]\nName=Url Handler\nExec=xdg-open %u\nType=Application\n'
        echo 'DESK'
      fi
      if ((want_icon)); then
        if ((diricon_plain)); then
          # A regular file at squashfs-root/.DirIcon, with no extension.
          printf '  printf %s | base64 -d >squashfs-root/.DirIcon\n' "'$icon_b64'"
        else
          printf '  printf %s | base64 -d >squashfs-root/usr/share/icons/hicolor/256x256/apps/%s.png\n' \
            "'$icon_b64'" "$icon_key"
          # .DirIcon as a symlink, the way real bundles ship it.
          printf '  ln -sf usr/share/icons/hicolor/256x256/apps/%s.png squashfs-root/.DirIcon\n' "$icon_key"
        fi
      fi
    fi
    echo '  exit 0'
    echo 'fi'
    echo 'printf "%s\n" "$*" >>"${LAUNCH_LOG:-/dev/null}"'
  } >"$behaviour"
  chmod +x "$behaviour"

  # The behaviour path lands inside a C string literal, so escape backslash and
  # double quote for C. A fixture path containing " or ` is exactly what the
  # escaping round-trip tests need, so the generator has to survive them too.
  local c_path=${behaviour//\\/\\\\}
  c_path=${c_path//\"/\\\"}

  cc -O0 -w -o "$path" -DBEHAVIOUR="\"$c_path\"" -x c - <<'CSRC'
#include <unistd.h>
int main(int argc, char **argv) {
  char *args[64];
  int i;
  args[0] = "bash";
  args[1] = BEHAVIOUR;
  for (i = 1; i < argc && i < 60; i++) args[i + 1] = argv[i];
  args[i + 1] = 0;
  execv("/bin/bash", args);
  return 127;
}
CSRC

  # Stamp the AppImage magic into the ELF e_ident padding at offset 8.
  if ((type == 1)); then
    printf '\x41\x49\x01' | dd of="$path" bs=1 seek=8 conv=notrunc status=none
  else
    printf '\x41\x49\x02' | dd of="$path" bs=1 seek=8 conv=notrunc status=none
  fi
  chmod +x "$path"

  # --inspect reads this squashfs and must not execute the ELF above it.
  if ((type == 2 && refuse_extract == 0 && (want_desktop || bare_squashfs))); then
    local stage img offset size
    stage=$(mktemp -d)
    img=$(mktemp)
    rm -f "$img"
    if ((want_desktop)); then
      printf '%s' "$desktop_text" >"$stage/${icon_key}.desktop"
    else
      printf 'readme\n' >"$stage/README"
    fi
    if ((decoy)); then
      printf '%s' $'[Desktop Entry]\nName=Hidden Handler\nNoDisplay=true\nExec=AppRun\nType=Application\n' >"$stage/aaa-hidden.desktop"
      printf '%s' $'[Desktop Entry]\nName=Url Handler\nExec=xdg-open %u\nType=Application\n' >"$stage/bbb-handler.desktop"
    fi
    mksquashfs "$stage" "$img" -comp gzip -noappend -all-root -no-progress -quiet >/dev/null
    offset=$(/usr/bin/python3 -I -S -c '
import struct, sys
data = open(sys.argv[1], "rb").read(64)
e_shoff = struct.unpack_from("<Q", data, 40)[0]
e_shentsize = struct.unpack_from("<H", data, 58)[0]
e_shnum = struct.unpack_from("<H", data, 60)[0]
print(e_shoff + e_shentsize * e_shnum)
' "$path")
    size=$(stat -c %s "$path")
    if ((offset > size)); then
      dd if=/dev/zero bs=1 count=$((offset - size)) status=none >>"$path"
    elif ((offset != size)); then
      echo "fixture ELF section table does not end at the file size" >&2
      rm -rf "$stage"
      rm -f "$img"
      return 1
    fi
    cat "$img" >>"$path"
    rm -rf "$stage"
    rm -f "$img"
  fi
}

# A file that is not an AppImage at all: correct ELF header, no magic.
make_not_an_appimage() {
  local path="$1"
  mkdir -p "$(dirname "$path")"
  cc -O0 -w -o "$path" -x c - <<'CSRC'
int main(void) { return 0; }
CSRC
  chmod +x "$path"
}
