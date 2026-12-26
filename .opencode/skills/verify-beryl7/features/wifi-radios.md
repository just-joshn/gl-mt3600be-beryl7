# Wi-Fi radios

The router has a 2.4 GHz and a 5 GHz radio on one Wi-Fi chip. The user turns on a network on each, connects devices with WPA2 or WPA3, and sets power and thresholds for each radio on its own.

## Sub-features

- `wifi-detect`: first boot finds one 2.4 GHz and one 5 GHz radio, with the networks off.
- `wifi-up`: both networks start on their own band and channel.
- `wifi-client`: a device joins over WPA2 and WPA3, gets a lease and gets online. A wrong password is refused.
- `wifi-per-radio`: TX power and RTS threshold change on one radio only.
- `wifi-hardware`: router only. Antennas, distance, DFS, rates and TX burst.

## How to get to it (user POV)

- Edit `/etc/config/wireless` with `uci` over SSH and run `wifi reload`.
- Join the network on a phone or a computer.

## Driving it with beryl7-vm

Preconditions: baseline.

- **Detect.** Run `$V ssh "$RUN" 'uci show wireless | grep -E "radio[0-9]+\.(band|radio|htmode)|disabled"'`. `radio0` is `2g` and `radio1` is `5g`. Both `default_radio` networks have `disabled='1'`.
- **Turn on both networks.** Set them up, then start them:
	1. `$V ssh "$RUN" 'for r in 0 1; do uci set wireless.radio$r.country=US; uci set wireless.default_radio$r.disabled=0; uci set wireless.default_radio$r.key=verify-beryl7; done'`
	2. `$V ssh "$RUN" 'uci set wireless.default_radio0.ssid=beryl7-2g; uci set wireless.default_radio0.encryption=psk2'`
	3. `$V ssh "$RUN" 'uci set wireless.default_radio1.ssid=beryl7-5g; uci set wireless.default_radio1.encryption=sae; uci commit wireless'`
	4. `$V ssh "$RUN" 'wifi reload; sleep 6; iwinfo | grep -E "ESSID|Channel|Tx-Power|Encryption"'`

	`beryl7-2g` is on channel 1 with WPA-PSK at 30 dBm. `beryl7-5g` is on channel 36 with SAE at 23 dBm.
- **Join over WPA3.** Run `$V join "$RUN" beryl7-5g verify-beryl7`. It prints a lease from `192.168.1.1` and `Connected to …` with `freq: 5180.0`.
- **Get online.** Run `$V wifi-client "$RUN" 'ping -c 2 10.0.2.2'`. It reports `0% packet loss`. `$V ssh "$RUN" 'iwinfo phy0.1-ap0 assoclist'` lists the client `02:00:00:00:01:00`.
- **Join over WPA2.** Run `$V join "$RUN" beryl7-2g verify-beryl7`. It connects with `freq: 2412.0`. Run the `ping` again. It reports `0% packet loss`.
- **Wrong password.** Run `$V join "$RUN" beryl7-5g wrong-password`. It exits 1, and the log has `CTRL-EVENT-AUTH-REJECT`.
- **One radio only.** Change the 5 GHz radio, and read both radios before and after:
	1. `$V ssh "$RUN" 'iwinfo | grep -E "ESSID|Tx-Power"; iw phy phy0 info | grep -E "Idx|RTS"'`
	2. `$V ssh "$RUN" 'uci set wireless.radio1.txpower=10; uci set wireless.radio1.rts_threshold=500; uci commit wireless; wifi reload; sleep 6'`
	3. Run the first command again.

	`beryl7-5g` drops from 23 to 10 dBm, and the RTS threshold of `Idx 1` changes from -1 to 500. `beryl7-2g` stays at 30 dBm, and `Idx 0` stays at -1.

## Gotchas

- The TX power values depend on the country. Without one, both networks run at 20 dBm.
- The Wi-Fi card is simulated. mac80211, hostapd, `iw`, `iwinfo` and the Wi-Fi scripts are the ones of this build. The mt76 driver is not involved.
- `iw` lists four radios on `phy0`. Only `Idx 0` and `Idx 1` exist on the MT7990.
- The default RTS threshold is -1 here and 2347 on the router. The scripts choose 2347 only for the driver `mt7996e`.
- The bit rates and signal levels are made up by the simulation.
