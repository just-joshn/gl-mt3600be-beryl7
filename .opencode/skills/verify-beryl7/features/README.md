# Beryl 7 verification map

This directory is the maintained list of what the firmware does for its user and how to prove it. Read this index, then follow the file of the feature that your change touches.

## Baseline preconditions

- `V=.opencode/skills/verify-beryl7/scripts/beryl7-vm`, run from the repository root.
- `RUN=$($V boot)` started the router in this verification run, and `$V doctor "$RUN"` passes.
- The router is in its first-boot state: LAN `192.168.1.1/24`, WAN lease from QEMU, both Wi-Fi networks off, no root password.

## Driving conventions

- Start each file from a fresh `boot` unless its preconditions say otherwise.
- Treat every command as literal.
- Run router and client commands through `$V`, so that they are in the transcript.
- After a `uci commit`, apply the change the way a user would: `wifi reload`, `/etc/init.d/firewall reload`, or `$V reboot "$RUN"`.

## Proof and skip reporting

- Name the feature, the sub-feature ID and the build ID with every result.
- Report a step that you could not run, with the command and the reason. Do not count it as verified through another step.
- A result from the VM never covers a sub-feature that is marked "router only".

## Feature entry contract

Each file has an H1 title, one paragraph on what the user gets, and four H2 sections in this order: `Sub-features`, `How to get to it (user POV)`, `Driving it with <helper>`, and `Gotchas`.

## Features

- [First-boot defaults](first-boot-defaults.md): what a freshly flashed router is set to, and that an upgrade keeps the user's settings.
- [Status LED](status-led.md): white while online, blinking blue while offline.
- [Wi-Fi radios](wifi-radios.md): networks on both bands, client access, and settings per radio.
- [Routing and flow offload](routing-and-offload.md): a LAN client gets online, and its connections take the fast path.
- [Image install](image-install.md): the router accepts this image and refuses a damaged one.
- [Hardware offload](hardware-offload.md): router only. WED, PPE, RSS and firmware versions.
