---
name: verify-beryl7
description: Build this tree's OpenWrt image for the GL.iNet GL-MT3600BE (Beryl 7), boot it in a disposable VM on the Mac, and prove what a router user would see, over SSH, a LAN port, Wi-Fi and the WAN cable. Use after a change to packages, patches, first-boot defaults, Wi-Fi scripts, LEDs or image settings, before a release, or when asked whether the firmware works. Also covers the read-only check of the real router for hardware offload.
---

# Verify the Beryl 7 firmware

The product is a sysupgrade image. Its user reaches it over SSH, a LAN port, Wi-Fi, the WAN cable and the status LED.

The VM runs the root filesystem and kernel modules of the image that the build produced. Its kernel comes from the same patched source and config, plus drivers for QEMU's virtual devices. It cannot run the MediaTek drivers. Read [what the VM leaves out](#what-the-vm-leaves-out) before you call a driver patch verified.

> **Never use the address 192.168.1.1 to reach the VM.** On this Mac's network that address is the operator's real router. The helper uses a port on 127.0.0.1.

## Launch

Run everything from the repository root. `beryl7-vm` without arguments prints its commands.

```sh
V=.opencode/skills/verify-beryl7/scripts/beryl7-vm
RUN=$($V boot)
```

`boot` builds the working tree if needed, uncommitted and untracked files included. It then starts a fresh router and returns when the router has finished its first boot and has a WAN lease. `$RUN` is the directory of this instance. Pass it to every other command.

| Build | Time on a 12-core Mac |
| --- | --- |
| First build, from an empty volume | 25 minutes |
| Rebuild after a small change or a new commit | 3 minutes |
| Same tree again | none, the build is cached |

Run a build in the background and follow it with the `tail` command that it prints. A boot takes about 15 seconds.

The Mac needs Apple's `container` CLI, `qemu` and `dtc`. The build runs in the container `beryl7-verify`, on the volume of the same name. Leave the operator's other containers alone.

Any number of VMs can run side by side. Each has its own disk, ports and networks. Builds wait for each other.

## Doctor

```sh
$V doctor "$RUN"
```

It only reads. It exits 1 if a check fails. Run it before the first drive and whenever a result looks wrong. `FAIL  build … is the working tree` means that you changed the tree after the build. Boot again.

## Drive

Pick the feature in the [feature map](features/README.md) and follow its file.

| Command | What it does |
| --- | --- |
| `$V ssh "$RUN" 'CMD'` | Runs a command on the router. Passes stdin through. |
| `$V client "$RUN" 'CMD'` | Runs a command on a computer wired to the LAN, with a lease from the router. |
| `$V join "$RUN" SSID KEY` | Connects the Wi-Fi client. |
| `$V wifi-client "$RUN" 'CMD'` | Runs a command on the Wi-Fi client. |
| `$V wan "$RUN" off` | Unplugs the WAN cable. `on` plugs it in. |
| `$V reboot "$RUN"` | Reboots the router and waits for it. |

A client reaches this Mac's `127.0.0.1` at the address `10.0.2.2`, on the WAN side of the router. Serve test files from there instead of a site on the internet.

## Evidence

Everything is in `$RUN`:

- `transcript.log` has every `ssh`, `client`, `join`, `wifi-client`, `wan` and `reboot` command, with its output and exit code. Save other output there yourself, for example `$V doctor "$RUN" | tee -a "$RUN/transcript.log"`.
- `serial.log` is the console, with the kernel log of each boot.
- `lan.pcap` has the packets of the router's LAN port `eth1`, which are the DNS queries that you send from this Mac. The wired and the Wi-Fi client are on other ports, so their traffic is not in it.

Hold a proof to these standards:

- Go through the user's path: `uci` and `wifi reload`, a cable, a DNS query, a Wi-Fi password. A file in the image or a patch in the build directory proves nothing about behavior.
- Record the state before the action, the action, and the state after it.
- Confirm from a second side. Check a Wi-Fi setting on the router and from the client.
- Use a fresh `boot` for anything that happens on first boot.
- Report a journey that fails as failed, with the transcript.

## Cleanup

```sh
$V stop "$RUN"
```

It stops this VM only, deletes its disk, and keeps the evidence in `$RUN`. Run it after a failed drive too. The builds stay in `~/.cache/beryl7-verify/builds` and the volume keeps the toolchain. Delete either only when the operator asks. After a build, `container stop beryl7-verify` frees the container's memory. The next build starts it again.

## What the VM leaves out

The VM has none of the router's MediaTek hardware. It proves nothing about these parts:

- The Ethernet, PPE, WED and mt76 drivers, RSS, and the Wi-Fi and PHY firmware. These are most of the patches in `README.md`.
- Throughput, latency, DFS, roaming on air, temperature, and flash layout.

For those, a build that compiles is all that you can show without the router. Say so in the report. [Hardware offload](features/hardware-offload.md) has the read-only check of the real router.

**Never flash, reboot or configure the real router.** The operator does that.
