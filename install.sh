#!/bin/sh
# LiteDesk Mini installer. Erases one drive and installs the system on it.
# For BIOS / "Legacy boot" computers.
set -eu
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH

SYS_BLOCK=/sys/block
MEDIA=/tmp/litedesk-media
TARGET=/mnt/litedesk-target
MBR=/usr/local/share/syslinux/mbr.bin
MIN_MB=128
MEDIA_DEV=""
DONE=0

[ "$(id -u)" -eq 0 ] || exec sudo "$0" "$@"

die() { echo; echo "ERROR: $*"; exit 1; }

finish() {
    status=$?
    sync
    umount "$TARGET" 2>/dev/null || true
    umount "$MEDIA" 2>/dev/null || true
    echo
    if [ "$DONE" -eq 1 ]; then
        printf 'Installed. Remove the USB stick or CD, then press Enter to restart. '
        if read -r _; then reboot; fi
    else
        [ "$status" -eq 0 ] || echo "Setup did not finish."
        printf 'Press Enter to close this window. '
        read -r _ || true
    fi
}
trap finish EXIT

# Find the USB stick or CD that holds the system.
find_media() {
    mkdir -p "$MEDIA"
    for dev in /dev/sr* /dev/sd* /dev/mmcblk* /dev/nvme*n*; do
        [ -e "$dev" ] || continue
        mount -o ro "$dev" "$MEDIA" 2>/dev/null || continue
        if [ -f "$MEDIA/boot/litedesk.id" ]; then
            MEDIA_DEV="$dev"
            return 0
        fi
        umount "$MEDIA"
    done
    return 1
}

# /dev/sdb1 -> sdb, /dev/mmcblk0p1 -> mmcblk0
disk_of() {
    name=${1#/dev/}
    case $name in
        mmcblk*p*|nvme*p*) echo "${name%p*}" ;;
        sd*|hd*|vd*) echo "$name" | sed 's/[0-9]*$//' ;;
        *) echo "$name" ;;
    esac
}

# One line per usable drive: name, size in MB, model
list_disks() {
    boot_disk="$(disk_of "$MEDIA_DEV")"
    for sys in "$SYS_BLOCK"/*; do
        name=${sys##*/}
        case $name in
            loop*|ram*|zram*|sr*|fd*|mtd*|mmcblk*boot*|mmcblk*rpmb) continue ;;
        esac
        [ "$name" != "$boot_disk" ] || continue
        mb=$(( $(cat "$sys/size") / 2048 ))
        [ "$mb" -ge "$MIN_MB" ] || continue
        model="$(cat "$sys/device/model" 2>/dev/null || cat "$sys/device/name" 2>/dev/null || echo drive)"
        echo "$name $mb $model"
    done
}

echo "=============================="
echo "  LiteDesk Mini Setup"
echo "=============================="
for tool in parted mkfs.ext4 extlinux; do
    command -v "$tool" >/dev/null 2>&1 || die "missing program: $tool"
done
[ -f "$MBR" ] || die "missing boot code: $MBR"
find_media || die "The LiteDesk USB stick or CD was not found. Leave it plugged in."

disks="$(list_disks)"
[ -n "$disks" ] || die "No drive of at least $MIN_MB MB was found."

echo
echo "Drives in this computer:"
echo "$disks" | while read -r name mb model; do
    echo "   $name    $mb MB    $model"
done
echo
printf 'Type the name of the drive to install on (for example sda): '
read -r DISK
size_mb="$(echo "$disks" | awk -v d="$DISK" '$1 == d {print $2}')"
[ -n "$size_mb" ] || die "That is not one of the listed drives."

while :; do
    printf 'Choose a username [tc]: '
    read -r NAME
    NAME=${NAME:-tc}
    case $NAME in
        [!a-z]*|*[!a-z0-9_-]*)
            echo "Use lowercase letters, digits, - or _, starting with a letter."
            continue ;;
    esac
    if [ "${#NAME}" -gt 16 ]; then
        echo "That name is too long."
    elif [ "$NAME" != tc ] && grep -q -- "$NAME" /etc/passwd; then
        # Tiny Core will not create a name that appears anywhere in this file
        echo "That name is taken. Try another."
    else
        break
    fi
done

echo
echo "WARNING: everything on /dev/$DISK ($size_mb MB) will be erased."
printf 'Type ERASE (capital letters) to continue: '
read -r answer
if [ "$answer" != ERASE ]; then
    echo "Cancelled. Nothing was changed."
    exit 0
fi

case $DISK in
    mmcblk*|nvme*) PART="/dev/${DISK}p1" ;;
    *) PART="/dev/${DISK}1" ;;
esac

echo "Partitioning..."
for dev in /dev/"$DISK"*; do
    swapoff "$dev" 2>/dev/null || true
    umount "$dev" 2>/dev/null || true
done
dd if=/dev/zero of="/dev/$DISK" bs=1M count=1 conv=notrunc 2>/dev/null
parted -s "/dev/$DISK" mklabel msdos mkpart primary ext4 1MiB 100% set 1 boot on
tries=0
while [ ! -e "$PART" ] && [ "$tries" -lt 10 ]; do
    sleep 1
    tries=$((tries + 1))
done

echo "Formatting..."
# Newer ext4 features are switched off because the boot loader cannot read them.
mkfs.ext4 -F -q -L LITEDESK -O '^64bit,^metadata_csum,^metadata_csum_seed,^orphan_file' "$PART"

echo "Copying the system..."
mkdir -p "$TARGET"
mount -t ext4 "$PART" "$TARGET"
mkdir -p "$TARGET/boot/extlinux" "$TARGET/home" "$TARGET/tce/optional"
cp "$MEDIA/boot/vmlinuz" "$MEDIA/boot/core.gz" "$TARGET/boot/"

echo "Installing the boot loader..."
cat > "$TARGET/boot/extlinux/extlinux.conf" <<EOF
DEFAULT litedesk
PROMPT 0
TIMEOUT 10
LABEL litedesk
    KERNEL /boot/vmlinuz
    INITRD /boot/core.gz
    APPEND quiet loglevel=3 waitusb=5 home=LABEL=LITEDESK user=$NAME desktop=jwm noicons litedesk=installed
EOF
extlinux --install "$TARGET/boot/extlinux"
dd if="$MBR" of="/dev/$DISK" bs=440 count=1 conv=notrunc 2>/dev/null

/usr/local/bin/litedesk-setup swap "$TARGET"

DONE=1
