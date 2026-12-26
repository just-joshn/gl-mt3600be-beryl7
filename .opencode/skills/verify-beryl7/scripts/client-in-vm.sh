set -e
bb=/usr/lib/beryl7-verify/busybox

pid_of() { cat "/tmp/client-$1/pid"; }
alive() { [ -d "/proc/$(pid_of "$1" 2>/dev/null || echo none)" ]; }

inside() {
	local client=$1 command=$2
	$bb nsenter -t "$(pid_of "$client")" -n -m sh -c "$command"
}

create() {
	local dir=/tmp/client-$1
	mkdir -p "$dir"
	touch "$dir/resolv.conf"
	$bb unshare -n -m $bb sleep 2147483647 </dev/null >/dev/null 2>&1 &
	echo $! > "$dir/pid"
	sleep 1
	inside "$1" "mount -t sysfs sysfs /sys
		mount --bind $dir/resolv.conf /tmp/resolv.conf
		ip link set lo up"
}

lease() {
	local client=$1 interface=$2 dir=/tmp/client-$1 port
	# QEMU's own DHCP server is behind eth1. Ports that are isolated reach the router but not each other.
	for port in /sys/class/net/br-lan/brif/*; do echo 1 > "$port/isolated"; done
	cat > "$dir/dhcp" <<-EOF
		#!/bin/sh
		[ "\$1" = bound ] || exit 0
		ip addr flush dev "\$interface"
		ip addr add "\$ip/\$mask" dev "\$interface"
		ip route add default via "\$router"
		echo "nameserver \$dns" > $dir/resolv.conf
	EOF
	chmod +x "$dir/dhcp"
	inside "$client" "ip link set $interface up; $bb udhcpc -i $interface -n -q -t 10 -s $dir/dhcp" >&2
}

case $1 in
run)
	client=$2 command=$3
	if ! alive "$client"; then
		[ "$client" = wired ] || { echo "join a Wi-Fi network first" >&2; exit 1; }
		create wired
		ip link add lanclient type veth
		peer=$(ip link show lanclient | sed -n 's/.*lanclient@\([^:]*\):.*/\1/p')
		$bb ip link set "$peer" netns "$(pid_of wired)"
		ubus call network.interface.lan add_device '{"name":"lanclient"}'
		ip link set lanclient up
		sleep 1
		fw4 -q reload # adds the new port to the flow table
		lease wired "$peer"
	fi
	inside "$client" "$command"
	;;
join)
	ssid=$2 key=$3
	if ! alive wifi; then
		create wifi
		iw phy phy1 set netns "$(pid_of wifi)"
		inside wifi 'iw phy phy1 interface add sta0 type managed; ip link set sta0 up'
	fi
	security="key_mgmt=NONE"
	[ -z "$key" ] || security="key_mgmt=SAE WPA-PSK WPA-PSK-SHA256
		ieee80211w=1
		psk=\"$key\""
	printf 'network={\n\tssid="%s"\n\t%s\n}\n' "$ssid" "$security" > /tmp/client-wifi/wpa.conf
	kill "$(cat /tmp/client-wifi/wpa.pid 2>/dev/null)" 2>/dev/null && sleep 1
	inside wifi 'wpa_supplicant -B -s -D nl80211 -i sta0 -c /tmp/client-wifi/wpa.conf -P /tmp/client-wifi/wpa.pid' >/dev/null
	for _ in $(seq 20); do
		if inside wifi 'iw dev sta0 link' | grep -q '^Connected'; then
			lease wifi sta0
			inside wifi 'iw dev sta0 link'
			exit
		fi
		sleep 1
	done
	echo "the client could not join $ssid" >&2
	logread -e 'sta0' | tail -n 10 >&2
	exit 1
	;;
esac
