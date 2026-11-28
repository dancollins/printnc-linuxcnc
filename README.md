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
