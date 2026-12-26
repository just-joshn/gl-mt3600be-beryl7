# Hardware offload

On the router, the MediaTek hardware forwards most traffic without the CPU: the PPE for wired flows, WED for Wi-Fi, and RSS to spread the rest over four cores. This is what most of this repository's patches are for, and only the real router can show it.

## Sub-features

- `hw-ppe`: the PPE has bound flows.
- `hw-wed`: flows to Wi-Fi clients are bound to WED.
- `hw-rss`: each RX ring interrupts its own CPU.
- `hw-firmware`: the router runs the firmware versions that this tree pins.
- `hw-stable`: no kernel warnings and no Wi-Fi firmware crashes.

All of them are router only.

## How to get to it (user POV)

- Use the router. Downloads are fast and the CPU stays idle.

## Driving it with router-readout

Preconditions: the operator has flashed the build and uses the router.

- **Read.** Run `.opencode/skills/verify-beryl7/scripts/router-readout`. It saves its output under `~/.cache/beryl7-verify` and prints the path.
- **Same build.** `revision` ends in the commit that you verify. If not, the read-out describes another build. Report that, and ask the operator to flash.
- **PPE and WED.** `WED enabled` is `Y`. `PPE bound flows` and `conntrack flows in hardware` are above 0. `PPE bound flows to Wi-Fi clients` is above 0 while a Wi-Fi device downloads.
- **RSS.** Each of the four `ethernet-rx` rows counts on a different CPU, and none of the four counts is 0.
- **Firmware.** The PHY firmware is `7.30` of `2026/2/25`. The Wi-Fi firmware build times start with `20261209`.
- **Stable.** `kernel warnings and oopses` and `Wi-Fi firmware crash recoveries` are 0. Compare the uptime. A router that started a minute ago proves little.

## Gotchas

- Counts of 0 on an idle router are normal. Ask for traffic before you report a failure.
- Do not dump `/sys/kernel/debug/ppe0/bind`, `/proc/net/nf_conntrack`, `iwinfo` or `logread` from the real router into evidence. They show the household's devices and traffic.
- An injected firmware error, as in a recovery test, also counts as a crash recovery. Ask the operator before you call it a fault.
- Throughput, DFS and roaming need devices on air and a person. Give the operator the steps and record their result as theirs.
