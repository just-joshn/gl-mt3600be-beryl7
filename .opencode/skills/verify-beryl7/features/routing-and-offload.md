# Routing and flow offload

A computer on the LAN gets an address, a gateway and DNS from the router and reaches the internet. The router moves long connections to a fast path and still counts their traffic.

## Sub-features

- `route-lease`: a wired client gets a lease, a gateway and DNS.
- `route-online`: the client reaches the WAN through NAT.
- `route-offload`: a download is offloaded, and its byte count stays complete.
- `route-offload-off`: with offload turned off, the download still works and is not offloaded.
- `route-hardware`: router only. The PPE forwards the flow, see [hardware offload](hardware-offload.md).

## How to get to it (user POV)

- Plug a computer into the LAN port and open a page or a large download.
- Turn flow offload off with `uci` over SSH.

## Driving it with beryl7-vm

Preconditions: baseline, and a web server on this Mac that stands in for the internet. Port 8097 must be free. Keep this shell open until the last step, which needs its variables:

```sh
WWW=$(mktemp -d) && mkfile -n 512m "$WWW/big"
python3 -m http.server --bind 127.0.0.1 --directory "$WWW" 8097 >/dev/null 2>&1 & WEB=$!
```

- **Lease.** Run `$V client "$RUN" 'ip route; nslookup openwrt.lan'`. The default route is `via 192.168.1.1`, and the name resolves to `192.168.1.1`.
- **Offloaded download.** Run `$V client "$RUN" 'wget -O /dev/null http://10.0.2.2:8097/big' && $V ssh "$RUN" 'grep dport=8097 /proc/net/nf_conntrack'`. The download reaches 100%, and the connection has `[OFFLOAD]`. Its first `src=` is the client's `192.168.1.x`. Its second `dst=` is `10.0.2.15`, the router's WAN address, which shows the NAT. Its second `bytes=` is above 536870912, the size of the file.
- **Without offload.** Run `$V ssh "$RUN" 'uci set firewall.@defaults[0].flow_offloading=0; uci commit firewall; /etc/init.d/firewall reload; nft list flowtables'`. No flow table is left. Run the whole command of the previous step again. The download completes, and its connection has `[ASSURED]` and no `[OFFLOAD]`. The first connection may still be listed. It has another `sport=`.
- **Clean up.** Run `kill $WEB; rm -r "$WWW"`.

## Gotchas

- Read the connection table within a few seconds of the download. The entry of an offloaded connection can be gone 10 seconds after it closes.
- `[OFFLOAD]` is the software fast path. Hardware flows say `[HW_OFFLOAD]`, and the VM never has any.
- The speed in the VM says nothing about the router.
- The client is a network namespace on the router's own kernel. A change that breaks namespaces or `veth` breaks the client, not the router.
