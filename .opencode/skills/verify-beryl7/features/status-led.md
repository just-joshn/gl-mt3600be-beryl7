# Status LED

The LED on the router shows whether it is online. It is steady white while the router has a default route, and it blinks blue while it has none.

## Sub-features

- `led-online`: white is on and blue is off while the WAN is up.
- `led-offline`: white is off and blue blinks while the WAN is down.
- `led-recover`: the LED turns white again when the WAN returns.

## How to get to it (user POV)

- Look at the router after it has started.
- Unplug the WAN cable, and plug it in again.

## Driving it with beryl7-vm

Preconditions: baseline.

Read both LEDs with this command after each step:

```sh
$V ssh "$RUN" 'for l in white blue; do cd /sys/class/leds/$l:status; echo "$l brightness=$(cat brightness) blink=$(cat delay_on 2>/dev/null || echo no)"; done'
```

- **Online.** Read the LEDs. White has `brightness=1 blink=no`. Blue has `brightness=0 blink=no`.
- **Unplug.** Run `$V wan "$RUN" off`, wait 3 seconds, and read the LEDs. White has `brightness=0`. Blue has `blink=500`.
- **Plug in.** Run `$V wan "$RUN" on`, wait 10 seconds, and read the LEDs. They match the first reading.

## Gotchas

- Ignore the brightness of blue while it blinks. It alternates, and the reading depends on the moment.
- The VM's LEDs are GPIO lines. Their names, colors and boot roles come from the board's device tree in this build, so a change to those shows here. The GPIO numbers of the real board are not tested.
