# Image install

The user copies the sysupgrade image to the router and flashes it. The router checks the image first and refuses one that is damaged or made for another board.

## Sub-features

- `install-accept`: the router accepts the image of this build.
- `install-refuse`: it refuses a truncated image.
- `install-flash`: router only. Writing the image and starting from it.

## How to get to it (user POV)

- Run `scp -O` and `sysupgrade`, as in the README section "Download".

## Driving it with beryl7-vm

Preconditions: baseline. `IMAGE=~/.cache/beryl7-verify/builds/$(cat "$RUN/build-id")/sysupgrade.bin`

- **Copy.** Run `$V ssh "$RUN" 'cat > /tmp/fw.bin; sha256sum /tmp/fw.bin' < "$IMAGE"` and `shasum -a 256 "$IMAGE"`. The sums match.
- **Accept.** Run `$V ssh "$RUN" 'sysupgrade -T /tmp/fw.bin; echo "exit $?"; fwtool -q -i - /tmp/fw.bin'`. It prints `exit 0`. The metadata names `glinet,gl-mt3600be` and the revision of this build.
- **Refuse.** Run `$V ssh "$RUN" 'head -c 5000000 /tmp/fw.bin > /tmp/cut.bin; sysupgrade -T /tmp/cut.bin; echo "exit $?"; cut -d. -f1 /proc/uptime'`. It prints `Image check failed.` and `exit 1`. The uptime shows that the router did not restart.

## Gotchas

- `sysupgrade -T` runs the real check and stops before it writes. Never run `sysupgrade` without `-T`. The VM has no NAND, so the result would mean nothing.
- The check does not start the image. The boot of the VM shows that its root filesystem starts.
