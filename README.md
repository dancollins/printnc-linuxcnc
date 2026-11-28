# printnc-linuxcnc

LinuxCNC configuration for my PrintNC router: an Expatria FlexiHAL running
Remora firmware, driven by a Raspberry Pi 4 over SPI.

`flexi-hal/` is the config directory from the Pi (`~/linuxcnc/configs/flexi-hal`).
Start LinuxCNC with `flexi-hal/remora-flexi.ini`.

## Firmware

Firmware, the `flexi` LinuxCNC component and the flashing scripts come from
[dancollins/remora-flexi-hal](https://github.com/dancollins/remora-flexi-hal).
The firmware and the component must be from the same commit. See `BUILD.md`
in that repo for building and flashing.

## Probing

Probe routines are G-code subroutines in `flexi-hal/subroutines`, run from
MDI. They work under any LinuxCNC UI.

The probe is tool **T99** (2 mm stylus). `M6` doesn't complete a tool change
in this config yet, so load the probe with:

```
M61 Q99 G43 H99
```

The routines refuse to run unless T99 is loaded, so they can't be started
with a cutter in the spindle.

| Routine | Use |
|---|---|
| `o<probe_z> call` | Probe down onto the stock and set Z0 of the active work offset at the contact point. Start a few mm above the surface. Optional arguments: `[max_travel] [fast_feed] [slow_feed] [retract]` (defaults 10 mm, 150 and 25 mm/min, 5 mm). |
