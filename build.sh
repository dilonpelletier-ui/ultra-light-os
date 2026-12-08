#!/usr/bin/env bash
# Build LiteDesk Mini: a 32-bit Tiny Core Linux remix that stays under 100 MB.
# Run as root on Ubuntu or Debian (needs: curl xorriso isolinux cpio).
set -Eeuo pipefail
umask 022

TC_VERSION=17.1
MIRROR="${MIRROR:-https://distro.ibiblio.org/tinycorelinux}"
BASE_URL="$MIRROR/17.x/x86"
MAX_BYTES=100000000

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$REPO_DIR/work"
OUT_DIR="$REPO_DIR/output"
DL_DIR="$WORK_DIR/download"
ISO_DIR="$WORK_DIR/iso"         # contents of the new CD/USB image
ORIG="$WORK_DIR/original"       # unpacked Tiny Core, used for reference only
OVERLAY="$WORK_DIR/overlay"     # everything we add to the system
OPT="$OVERLAY/tmp/builtin/optional"
ISO_NAME=litedesk-mini-x86.iso

die() { echo "ERROR: $*" >&2; exit 1; }

(( EUID == 0 )) || die "run as root: sudo ./build.sh"
for tool in curl xorriso cpio gzip md5sum sha256sum; do
    command -v "$tool" >/dev/null || die "missing tool: $tool"
done
for file in packages.list install.sh setup-apps.sh; do
    [[ -f "$REPO_DIR/$file" ]] || die "missing $file next to build.sh"
done
ISOHDPFX="${ISOHDPFX:-/usr/lib/ISOLINUX/isohdpfx.bin}"
[[ -f $ISOHDPFX ]] || die "isohdpfx.bin not found: apt-get install isolinux"

rm -rf "$WORK_DIR"
mkdir -p "$DL_DIR" "$ISO_DIR" "$ORIG" "$OPT" "$OUT_DIR"

# Download a file and check it against its published checksum.
fetch() {   # fetch <url-folder> <file-name> <destination-folder>
    curl -fsSL --retry 3 -o "$3/$2" "$1/$2" || die "download failed: $2"
    curl -fsSL --retry 3 -o "$3/$2.md5.txt" "$1/$2.md5.txt" || die "no checksum for $2"
    (cd "$3" && md5sum -c --quiet "$2.md5.txt") || die "checksum mismatch: $2"
}

echo "== Downloading Tiny Core $TC_VERSION"
fetch "$BASE_URL/release" "TinyCore-$TC_VERSION.iso" "$DL_DIR"
xorriso -osirrox on -indev "$DL_DIR/TinyCore-$TC_VERSION.iso" -extract / "$ISO_DIR"
chmod -R u+w,a+rX "$ISO_DIR"
[[ -f $ISO_DIR/boot/core.gz && -f $ISO_DIR/cde/onboot.lst ]] || die "unexpected Tiny Core ISO layout"

(cd "$ORIG" && zcat "$ISO_DIR/boot/core.gz" | cpio -i -d -H newc --quiet)
[[ -d $ORIG/tmp && -d $ORIG/etc/skel && -d $ORIG/opt ]] || die "unexpected core.gz layout"
KERNEL_VERSION="$(ls "$ORIG/lib/modules" 2>/dev/null | head -n 1 || true)"

# ---- Add-ons are stored inside the boot file, so no CD drive is needed ------
echo "== Collecting add-ons"
cp -a "$ISO_DIR/cde/optional/." "$OPT/"

queue=()
while read -r name _; do
    [[ -z $name || $name == \#* ]] || queue+=("$name")
done < "$REPO_DIR/packages.list"
(( ${#queue[@]} > 0 )) || die "packages.list is empty"
requested=("${queue[@]}")

# Download every listed add-on and, in turn, everything it depends on.
declare -A seen=()
while (( ${#queue[@]} > 0 )); do
    ext="${queue[0]}"
    queue=("${queue[@]:1}")
    ext="${ext//KERNEL/$KERNEL_VERSION}"
    [[ -z ${seen[$ext]:-} ]] || continue
    seen[$ext]=1

    if [[ ! -f $OPT/$ext ]]; then
        echo "   $ext"
        fetch "$BASE_URL/tcz" "$ext" "$OPT"
        status="$(curl -sSL --retry 3 -o "$OPT/$ext.dep" -w '%{http_code}' "$BASE_URL/tcz/$ext.dep")" \
            || die "could not read dependencies of $ext"
        case $status in
            200) ;;
            404) rm -f "$OPT/$ext.dep" ;;       # no dependencies
            *) die "HTTP $status for $ext.dep" ;;
        esac
    fi
    if [[ -f $OPT/$ext.dep ]]; then
        for dep in $(tr -d '\r' < "$OPT/$ext.dep"); do queue+=("$dep"); done
    fi
done

# Tiny Core's own list, minus its window manager and dock, plus ours.
{
    tr -d '\r' < "$ISO_DIR/cde/onboot.lst" | grep -vE '^(flwm|flwm_topside|wbar)\.tcz$' || true
    printf '%s\n' "${requested[@]}"
} | awk 'NF && !seen[$0]++' > "$OVERLAY/tmp/builtin/onboot.lst"
rm -rf "$ISO_DIR/cde"

# ---- Our scripts and desktop look -------------------------------------------
echo "== Adding LiteDesk files"
mkdir -p "$OVERLAY/usr/local/bin" "$OVERLAY/opt"
install -m 0755 "$REPO_DIR/install.sh" "$OVERLAY/usr/local/bin/litedesk-install"
install -m 0755 "$REPO_DIR/setup-apps.sh" "$OVERLAY/usr/local/bin/litedesk-setup"
sh "$REPO_DIR/setup-apps.sh" theme "$OVERLAY"

if [[ -f $ORIG/opt/bootlocal.sh ]]; then
    cp -a "$ORIG/opt/bootlocal.sh" "$OVERLAY/opt/bootlocal.sh"
else
    install -m 0755 /dev/null "$OVERLAY/opt/bootlocal.sh"
    echo '#!/bin/sh' > "$OVERLAY/opt/bootlocal.sh"
fi
printf '\n/usr/local/bin/litedesk-setup boot\n' >> "$OVERLAY/opt/bootlocal.sh"

# Pack our additions and append them to Tiny Core's boot file. Folders that
# already exist are left out so that their permissions are not changed.
(
    cd "$OVERLAY"
    find . -mindepth 1 | while IFS= read -r path; do
        if [[ -d $path && -d $ORIG/$path ]]; then continue; fi
        printf '%s\n' "$path"
    done | cpio -o -H newc --quiet | gzip -9
) > "$WORK_DIR/litedesk.gz"
cat "$WORK_DIR/litedesk.gz" >> "$ISO_DIR/boot/core.gz"

# ---- Boot menu and image ----------------------------------------------------
echo "LiteDesk Mini" > "$ISO_DIR/boot/litedesk.id"
cat > "$ISO_DIR/boot/isolinux/isolinux.cfg" <<'EOF'
DEFAULT litedesk
PROMPT 0
TIMEOUT 10
LABEL litedesk
    KERNEL /boot/vmlinuz
    INITRD /boot/core.gz
    APPEND quiet loglevel=3 norestore desktop=jwm noicons
EOF

echo "== Writing the ISO"
xorriso -as mkisofs -l -J -R -V LDMINI \
    -b boot/isolinux/isolinux.bin -c boot/isolinux/boot.cat \
    -no-emul-boot -boot-load-size 4 -boot-info-table \
    -isohybrid-mbr "$ISOHDPFX" \
    -o "$OUT_DIR/$ISO_NAME" "$ISO_DIR"

size="$(stat -c %s "$OUT_DIR/$ISO_NAME")"
(( size <= MAX_BYTES )) || die "the ISO is $size bytes, over the 100 MB limit"
(cd "$OUT_DIR" && sha256sum "$ISO_NAME" > "$ISO_NAME.sha256")
echo "Done: $OUT_DIR/$ISO_NAME ($((size / 1000000)) MB)"
