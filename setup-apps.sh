#!/bin/sh
# LiteDesk Mini setup.
#   litedesk-setup theme              put the desktop look back to default
#   litedesk-setup apps NAME.tcz      download an extra Tiny Core add-on
#   sudo litedesk-setup swap DIR      create a swap file on a drive
# Used internally: "theme DIR" (build.sh) and "boot" (every start).
set -eu
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH

SWAP_MB=256

die() { echo "ERROR: $*" >&2; exit 1; }

# ---- Windows style taskbar and Start menu -----------------------------------
write_theme() {
    root=$1
    mkdir -p "$root/usr/local/share/litedesk" "$root/etc/skel/.X.d"

    cat > "$root/usr/local/share/litedesk/jwmrc" <<'EOF'
<?xml version="1.0"?>
<JWM>
    <RootMenu onroot="123" height="28">
        <Program label="File Explorer">fluff</Program>
        <Program label="Web Browser">dillo</Program>
        <Program label="Notepad">editor</Program>
        <Program label="Terminal">aterm</Program>
        <Program label="Settings">cpanel</Program>
        <Separator/>
        <Program label="Install LiteDesk">aterm -geometry 90x30 -title Install -e sudo /usr/local/bin/litedesk-install</Program> <!-- LIVE_ONLY -->
        <Program label="Shut Down">exittc</Program>
    </RootMenu>

    <Tray x="0" y="-1" height="36">
        <TrayButton label=" Start ">root:1</TrayButton>
        <TrayButton label="Files">exec:fluff</TrayButton>
        <TrayButton label="Web">exec:dillo</TrayButton>
        <TrayButton label="Install">exec:aterm -geometry 90x30 -title Install -e sudo /usr/local/bin/litedesk-install</TrayButton> <!-- LIVE_ONLY -->
        <TaskList maxwidth="200"/>
        <Dock/>
        <Clock format="%l:%M %p"/>
    </Tray>

    <WindowStyle decorations="flat">
        <Font>Sans-9</Font>
        <Height>26</Height>
        <Foreground>#555555</Foreground>
        <Background>#f3f3f3</Background>
        <Active>
            <Foreground>#000000</Foreground>
            <Background>#ffffff</Background>
        </Active>
    </WindowStyle>
    <TrayStyle decorations="flat">
        <Font>Sans-9</Font>
        <Foreground>#1b1b1b</Foreground>
        <Background>#f3f3f3</Background>
    </TrayStyle>
    <TaskListStyle>
        <Foreground>#1b1b1b</Foreground>
        <Background>#f3f3f3</Background>
        <Active>
            <Foreground>#ffffff</Foreground>
            <Background>#0067c0</Background>
        </Active>
    </TaskListStyle>
    <MenuStyle decorations="flat">
        <Font>Sans-10</Font>
        <Foreground>#1b1b1b</Foreground>
        <Background>#f9f9f9</Background>
        <Active>
            <Foreground>#ffffff</Foreground>
            <Background>#0067c0</Background>
        </Active>
    </MenuStyle>

    <Desktops width="1" height="1">
        <Background type="solid">#1e5aa8</Background>
    </Desktops>
</JWM>
EOF
    cp "$root/usr/local/share/litedesk/jwmrc" "$root/etc/skel/.jwmrc"

    # Tiny Core reads this each time the desktop starts, so it must not "exit".
    cat > "$root/etc/skel/.X.d/litedesk" <<'EOF'
if [ ! -f "$HOME/.litedesk-theme" ]; then
    cp /usr/local/share/litedesk/jwmrc "$HOME/.jwmrc"
    if grep -q 'litedesk=installed' /proc/cmdline; then
        sed -i '/LIVE_ONLY/d' "$HOME/.jwmrc"
    fi
    sleep 1
    jwm -restart
    touch "$HOME/.litedesk-theme"
fi
if command -v hsetroot >/dev/null 2>&1; then
    hsetroot -solid '#1e5aa8'
fi
EOF
}

reset_theme() {
    [ "$(id -u)" -ne 0 ] || die "run 'litedesk-setup theme' without sudo"
    rm -f "$HOME/.litedesk-theme"
    # shellcheck disable=SC1091
    . /etc/skel/.X.d/litedesk
}

# ---- Swap -------------------------------------------------------------------
make_swap() {
    dir=$1
    [ -d "$dir" ] || die "no such folder: $dir"
    free_mb="$(df -Pm "$dir" | awk 'NR == 2 {print $4}')"
    if [ "$free_mb" -lt $((SWAP_MB * 2)) ]; then
        echo "Small drive: no swap file."
        return 0
    fi
    echo "Creating a $SWAP_MB MB swap file..."
    dd if=/dev/zero of="$dir/swapfile" bs=1M count="$SWAP_MB" 2>/dev/null
    chmod 600 "$dir/swapfile"
    mkswap "$dir/swapfile" >/dev/null
}

swap_on() {
    grep -q 'litedesk=installed' /proc/cmdline || return 0
    # The installed drive is already mounted under /mnt by the "home=" option.
    for file in /mnt/*/swapfile; do
        [ -f "$file" ] || continue
        swapon "$file" || true
    done
}

# ---- Extra apps -------------------------------------------------------------
add_apps() {
    [ "$#" -gt 0 ] || die "name an add-on, for example: litedesk-setup apps nano.tcz"
    [ "$(id -u)" -ne 0 ] || die "run 'litedesk-setup apps' without sudo"
    case "$(readlink /etc/sysconfig/tcedir 2>/dev/null || true)" in
        ''|/tmp/*) echo "Note: apps are being kept in RAM and will be gone after a restart." ;;
    esac
    for app in "$@"; do
        tce-load -wi "$app"
    done
}

# ---- Used by the automatic boot test on GitHub ------------------------------
boot_check() {
    tries=0
    while [ "$tries" -lt 90 ]; do
        missing=""
        for program in jwm dillo fluff aterm parted mkfs.ext4 extlinux; do
            command -v "$program" >/dev/null 2>&1 || missing="$missing $program"
        done
        if [ -z "$missing" ] && pidof jwm >/dev/null 2>&1 && [ -f /home/tc/.litedesk-theme ]; then
            break
        fi
        tries=$((tries + 1))
        sleep 2
    done
    {
        if [ -z "$missing" ]; then
            echo "LITEDESK-TEST programs: ok"
        else
            echo "LITEDESK-TEST missing:$missing"
        fi
        if pidof jwm >/dev/null 2>&1; then
            echo "LITEDESK-TEST desktop: running"
        else
            echo "LITEDESK-TEST desktop: not running"
        fi
        if [ -f /home/tc/.litedesk-theme ] && grep -q 'File Explorer' /home/tc/.jwmrc; then
            echo "LITEDESK-TEST theme: applied"
        else
            echo "LITEDESK-TEST theme: not applied"
        fi
        free -m
    } > /dev/ttyS0
    poweroff
}

# ---- Main -------------------------------------------------------------------
action=${1:-help}
[ "$#" -eq 0 ] || shift

case $action in
    theme)
        if [ "$#" -gt 0 ]; then write_theme "$1"; else reset_theme; fi ;;
    swap)
        [ "$#" -gt 0 ] || die "usage: litedesk-setup swap DIR"
        make_swap "$1" ;;
    apps) add_apps "$@" ;;
    boot)
        swap_on
        if grep -q 'litedesk=smoketest' /proc/cmdline; then boot_check; fi ;;
    *)
        echo "usage: litedesk-setup theme | apps NAME.tcz | swap DIR" ;;
esac
