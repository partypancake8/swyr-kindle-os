# swyr for the Kindle Paperwhite 1

swyr is a replacement operating system for the Kindle Paperwhite 1 from 2012. It has its own small Linux system, its own start scripts and services, and KOReader as the only thing on the screen. The goal is a Kindle that runs none of Amazon's software after the bootloader.

This is one person's project for one device. It is not connected with Amazon. **The install steps can leave a Kindle unable to start.** The scripts are written for the author's own Kindle and computer and are not a general installer.

![swyr's screens: start, library, book page, sleep, powered off, updating](brand/preview.png)

The library and the book page in this picture are mock-ups, made with the Linux build of KOReader.

## Hardware

- Kindle Paperwhite 1 (2012), Wi-Fi model
- Amazon firmware 5.6.1.1
- i.MX508 processor
- 256 MB of RAM

## What works today

On the device, with Amazon's kernel underneath:

- swyr starts at every power on.
- KOReader is the reader. It has swyr's theme, icons and fonts, shows book categories as folders, and has four dictionaries.
- The swyr logo is on the sleep screen and the start screen.
- EPUB and PDF files can be sent to it from a browser over the network. The upload page has no password yet, so anyone on the same network can add a file.
- Root login works by key, over the USB cable and over Wi-Fi.
- Amazon's reader app, store, ads and sleep pictures are not shown. Amazon's own files are gone from the books partition.

## Status, 2026-12-26

The work goes in four stages. A: swyr's system on Amazon's kernel. B: swyr's kernel, with Amazon's kept as the fallback. C: Amazon's kernel and root file system gone. D: Amazon's diagnostics system gone. The bootloader stays Amazon's.

### Done

- Stage A. Image "pass 11" runs on the Kindle.
- Stage B, on the desk: the kernel "rescue 7" is built and reviewed. It is Linux for the i.MX508 with a rescue system inside that gives a login and counts failed starts. The gate, a small chooser that starts one of two kernels, is built and reviewed too. Neither is installed.
- An earlier build of the same kernel was proven on the device over the cable, started from Amazon's kernel without flashing: rescue with login, recovery by the watchdog after a hang and after a crash, and the full swyr system on top.
- Image "pass 13", which belongs to rescue 7, is built, checked and reviewed. It is not installed.

### In progress

- Stage B: fixes to the install scripts from the last review.
- Stage C: the writer for the kernel slot is written and under review. One fix that must be made is open.

### Left

- Stage B: the proof of rescue 7 on the device. Rescue 7 counts failed starts in a new way, so its proof starts again. Then install pass 13, prove the full system on rescue 7, do one round with Wi-Fi, and switch.
- Stage C: the install side for two copies of swyr's kernel.
- Stage D: only first scripts exist.
- Not yet proven under swyr's kernel: Wi-Fi, sleep and wake by hand, the front light, real touches. Waking by the clock alarm is unproven.

Still Amazon's on the device today: the kernel, the root file system on partition 1, the diagnostics system on partition 2, and the bootloader.

## How it is put together

**The image.** One small root file system: busybox, a C library, an SSH server, a Wi-Fi client, swyr's start scripts and services, and KOReader. In stage A it is a file on the books partition. The small core is copied into memory and runs from there. The login starts first and does not depend on the reader. Until the image has proven itself, a start without a login ends with the Kindle going back to Amazon's system by itself.

**The reader layer.** KOReader does the reading. swyr adds a theme, icons, fonts, user patches and a plugin. A service called `kosd` answers the calls KOReader would make to Amazon's system, such as power, buttons and front light.

**The kernel.** Linux 2.6.31, built from the source Amazon publishes for this firmware, with a few patches. A small rescue system is built into it. A loader can also start it from Amazon's running system without writing it anywhere.

**The gate.** A program of less than 448 bytes at the front of the kernel slot. It keeps both kernels in the slot, checks the chosen one, and starts swyr's on trial under the chip's watchdog. If a trial start does not prove good, Amazon's kernel comes back.

**The install scripts.** They run on a computer and work over the cable or Wi-Fi. There is one install script for each stage. What each one checks, saves and writes is not the same:

- `install-a.sh` checks the board, firmware 5.6.1.1 and that Amazon's kernel is in the slot. It saves one file, the start script it replaces. It writes to the settings partition and the books partition only, no system partition and no kernel. It makes no backup of Amazon's system.
- `install-b.sh` checks the same and how the storage is divided. It saves the kernel slot and the diagnostics system, then writes the gate and swyr's kernel into the kernel slot and adds one folder of drivers to partition 1.
- `install-c.sh` checks the board number, the size of partition 1 and which kernel is in the slot. It does not check the firmware version. It copies all of partition 1 and compares the copy, then writes swyr over it. This is the only script that makes a copy of Amazon's main system. It refuses to run while the gate is in the slot, so stage C cannot be installed yet.
- `install-d.sh` checks the board number and the size of partition 2, not the firmware version. It saves and compares the diagnostics system and its kernel, then overwrites both.

None of the four makes a backup of books or settings. All of them need a root login that is there already. The first root login on Amazon's system, by a jailbreak, is not part of this repo.

**The proof and the checks.** `install/prove-kernel.sh` tries a kernel on the device without flashing it. The check scripts test the image, the kernel, the gate and the installers on the computer, with an emulated processor and a pretend Kindle.

## Layout

| Folder | What is in it |
| --- | --- |
| `brand/` | the swyr look: logo screens, fonts, KOReader settings and patches |
| `dict/` | the scripts that build the dictionaries, and their sources |
| `docker/` | the container with the file system and emulation tools |
| `install/` | install, uninstall, proof and recovery, with the partition layout |
| `LICENSES/` | licence texts of the parts made by others |
| `kernel/` | kernel patches and settings, the rescue system, the gate, the loader, tests |
| `rootfs/` | the root file system: start scripts, login, and how the image is assembled |
| `services/` | swyr's replacements for Amazon's services, the KOReader plugin, time zones |
| `tests/` | the tests that `check.sh` runs on the finished image |
| `ui/` | the library and menu look for KOReader, its icons and tests |

`NOTES.txt` has the design and its reasons. `PATHS.txt` has the paths and the agreements between the parts.

## Building and checking

```
./build.sh            build the image
./check.sh            check the finished image
./kernel/check.sh     check the kernel, the rescue system, the loader and the gate
./install/check.sh    check the install scripts, without a Kindle
```

The compiling and most of the checks run in Docker containers. The scripts expect a Mac with bash and Python 3, and a Docker engine that can run privileged containers.

They also need files that are not in this repo: Amazon's 5.6.1.1 firmware and its published kernel source, a copy of KOReader, the source packages of the programs, and the cross compiler container. Many paths are fixed to the author's computer. `PATHS.txt` lists what is expected and where. The repo does not build as it is on another computer.

Put your own public key into `rootfs/overlay/etc/kos/authorized_keys` before building. The public copy holds none, and the login takes keys only.

The public copy leaves out a few files that held the owner's own data or were logs of runs on the device. Some checks and comments still name them, so those checks do not pass here. In the other files the owner's paths, network addresses, time zone, host names, shelf names and a few test values are replaced by neutral ones.

## Licences and third-party parts

The project's own code is under the MIT licence, see `LICENSE`. The name "swyr" and the swyr logo are not covered by it. Parts that derive from other work keep that work's licence. The texts of the GPL, the AGPL and the musl notice are in `LICENSES/`:

- **Linux kernel**, GPL-2.0: the kernel patches and the modules built against Linux in `kernel/` (the `.ko` files and their C sources), and the test drivers in `tests/` (`koswifi.c` and the ones in `build-test-kernel.sh`). `kernel/rescue/screen-text.c` is built with the kernel's own font, so the program it makes is GPL-2.0 too. The kernel source itself is not in this repo.
- **musl 1.2.5**, MIT, https://musl.libc.org: the C library inside the compiled programs `kernel/gate/kos-iram`, `kernel/gate/kos-sector` and `kernel/kexec/kos-kexec`. Its notice is `LICENSES/musl-COPYRIGHT.txt`.
- **KOReader**, AGPL-3.0, https://github.com/koreader/koreader: swyr's patches, overlays and plugin for it, in `brand/koreader/`, `services/koreader/`, `services/overlay/usr/share/kos/` and `ui/`. The reader itself is not in this repo.
- **Fonts**, SIL Open Font License 1.1: Inter and Literata in `brand/koreader/overlay/fonts/swyr/`. The licence texts are beside the fonts.
- **Icons**, MIT, Copyright (c) 2023 Phosphor Icons: Phosphor Icons 2.1.1 in `ui/icons/`, https://github.com/phosphor-icons/core. Only the colour word in the files was changed. The licence text is in `ui/PHOSPHOR-LICENSE.txt`. The swyr logo among them is the author's own.
- **wpa_supplicant**, BSD licence: `rootfs/wpa_supplicant-ar6003.patch` is a change to it.
- **Time zone files** in `services/overlay/usr/share/zoneinfo/`: compiled files in the standard zoneinfo format. Where they were taken from is not recorded in the repo.
- **Dictionaries**: the data is not in this repo. Its sources and licences are in `dict/SOURCES.txt`.
