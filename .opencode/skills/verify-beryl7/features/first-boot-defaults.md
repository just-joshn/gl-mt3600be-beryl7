# First-boot defaults

A freshly flashed router works without setup and has this repository's defaults: flow offload on, DNS answers marked for priority, and a 4 ms TX burst on the 5 GHz radio. An upgrade that keeps settings does not overwrite the user's choices.

## Sub-features

- `defaults-board`: the image recognizes the board and assigns its ports.
- `defaults-offload`: software and hardware flow offload are on.
- `defaults-dns`: the router's DNS answers carry DSCP CS5.
- `defaults-burst`: hostapd gets a 4 ms TX burst for the 5 GHz radio, unless the user sets another.
- `defaults-keep`: an upgrade keeps existing settings, and a reboot keeps new ones.

## How to get to it (user POV)

- Flash the image with `sysupgrade -n` and log in over SSH.
- Flash the image with `sysupgrade`, which keeps the settings.

## Driving it with beryl7-vm

Preconditions: a fresh `boot`, with no earlier change to its settings.

- **Board and ports.** Run `$V ssh "$RUN" 'cat /tmp/sysinfo/model; uci get network.wan.device; uci get network.@device[0].ports'`. It prints `GL.iNet GL-MT3600BE`, `eth0` and `eth1`.
- **Flow offload.** Run `$V ssh "$RUN" 'uci show firewall | grep flow_offloading; nft list flowtables'`. Both options are `1`. The flow table lists `eth0` and `eth1`.
- **DNS mark.** Ask the router from the LAN side: `dig +short @127.0.0.1 -p "$(cat "$RUN/dns-port")" openwrt.lan`. It prints `192.168.1.1`. Then read the answer off the wire: `tcpdump -nvr "$RUN/lan.pcap" 'udp src port 53'`. The answer has `tos 0xa0`, which is CS5.
- **TX burst.** Run `.opencode/skills/verify-beryl7/scripts/check-tx-burst "$RUN"` on a VM of its own. It changes the Wi-Fi settings and reboots. It prints three `ok` lines, for a first boot with a slow Wi-Fi driver, for the user's own value, and for that value removed again.
- **Upgrade with settings kept.** Change two defaults, then make the first-boot scripts run again on the next boot, as they do after an upgrade:
	1. `$V ssh "$RUN" 'uci set firewall.@defaults[0].flow_offloading_hw=0; uci set wireless.radio1.tx_queue_data2_burst=1.5; uci commit; rm -r /overlay/upper/etc/uci-defaults'`
	2. `$V reboot "$RUN"`
	3. `$V ssh "$RUN" 'uci get firewall.@defaults[0].flow_offloading_hw; uci get wireless.radio1.tx_queue_data2_burst; uci show firewall | grep -c DNS-answers-VI; ls /etc/uci-defaults'`

	It prints `0`, `1.5` and `1`, and no script is left. The user's values survived, and the DNS rule was not added twice.

## Gotchas

- `uci get wireless.radio1.tx_queue_data2_burst` prints `Entry not found` on a fresh router. The 4 ms default is not stored in the settings. It comes from `/etc/board.d/04_defaults` each time the radio starts. Read `/var/run/hostapd-phy0.1.conf` for the value in use.
- Do not write Wi-Fi settings from `/etc/uci-defaults`. Those scripts can run before the Wi-Fi driver has created the radios.
- `dig` goes through QEMU's port forward, so the query comes from `192.168.1.2` in the LAN. Queries from `$V client` are not in `lan.pcap`.
- The scripts in `/etc/uci-defaults` delete themselves when they succeed. Read the originals in `/rom/etc/uci-defaults`.
- The `simulated_*` sections in `/etc/config/wireless` belong to the VM's Wi-Fi card. The image does not contain them.
