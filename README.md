# LiteDesk Mini

A tiny 32-bit operating system for old and low-power computers, including
Celeron-based ones. It is a remix of Tiny Core Linux 17.1 with a Windows style
taskbar and Start menu. It runs from RAM, and the build refuses to produce an
ISO over 100 MB.

## The files

```
.github/workflows/build.yml   builds, uploads and boot-tests the ISO
build.sh                      assembles the system
packages.list                 add-ons included
install.sh                    installer
setup-apps.sh                 desktop look, swap file, extra apps
README.md                     this file
```

Same names as the earlier LiteDesk OS. If you already uploaded that one, open
each file on GitHub, replace everything in it and commit. Do `build.yml` last.

## Build

Push to `main`, or use **Actions > Build ISO > Run workflow**. When the run
ends, download `litedesk-mini-iso` under **Artifacts** and unzip it.

The last step starts the system on an emulated Pentium III with 256 MB of RAM
and prints memory use. It does not test the ISO's boot menu or the installer.
The ISO is uploaded before that test. A yellow warning there means the desktop
or taskbar did not come up, even if the run is green.

## Boot

- **USB stick:** write the ISO with Rufus (*DD image mode*) or balenaEtcher.
- **QEMU:**
  `qemu-system-i386 -m 256 -cdrom litedesk-mini-x86.iso -hda disk.img -boot d`
  (make the disk first with `qemu-img create disk.img 1G`)
- **Firmware:** this boots in **BIOS / Legacy mode only**. On a UEFI computer,
  turn on "Legacy boot" or "CSM". A computer with no such option cannot boot it.

## Install

Click **Install** on the taskbar, then:

1. Type the drive name, for example `sda`
2. Choose a username
3. Type `ERASE`

The **whole drive** is erased. 128 MB is the minimum; drives with room to spare
also get a 256 MB swap file. The system logs in automatically with no password.

## Before using it on a card machine or till

- A PC-style till or point-of-sale terminal with an x86 processor can usually
  run this, if it can boot from USB.
- A handheld card reader or PIN pad cannot. They only run their maker's signed
  software.
- Installing wipes the payment software, and this system cannot take card
  payments. **Copy the original drive first** if you may want it back.

## What is not included

Discord, Roblox, Chromium and the Windows 11 icon theme do not fit. The browser
is Dillo, which does not run JavaScript, so many modern sites will not work.
Networking is set up for a wired connection; Wi-Fi needs extra add-ons.

Add more software with `litedesk-setup apps NAME.tcz`. The command warns you if
the app will be gone after a restart.

## Problems

| Problem | What to do |
| --- | --- |
| Download or checksum error in the build | Run it again, or set `MIRROR` in `build.sh` to another Tiny Core mirror |
| ISO is over 100 MB | Remove lines from `packages.list` |
| Only the boot test failed | Open that step and look for lines starting `LITEDESK-TEST` |
| Black screen after boot | Note the processor and model of the machine and the last text shown |

Tiny Core Linux and its add-ons are covered by their own licences.
