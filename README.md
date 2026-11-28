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

## Tool changes

Tool changes are manual. `M6 Tn` stops the spindle and coolant (waiting for
spin-down only if the spindle was running), goes up to machine Z max and
over to the change position, and shows the "insert tool" prompt. After you
swap the tool and confirm, it touches the new tool off on the toolsetter,
applies its length (`G43`), and goes back to Z max over work X0 Y0. The
program carries on from there; LinuxCNC waits for the spindle to reach speed
after `M3` before the first cutting move.

For the probe (`M6 T99`) it measures the probe's reference instead, and
stays at Z max over the toolsetter so you can jog it to the stock.

Positions and feeds are in the `[CHANGE_POSITION]` and `[TOOLSENSOR]`
sections of `remora-flexi.ini`.

## Probing

The probe is tool **T99** (2 mm stylus). It's the reference for tool
lengths: its own length is 0, and every other tool is measured relative to
it on the toolsetter. So work Z0 set with the probe stays right for every
tool.

The probe height is set fresh every time it goes in: `M6 T99` touches the
probe on the toolsetter and stores a new reference as part of the change. A
typical start:

```
M6 T99                ; load the probe and measure its reference
o<probe_z> call       ; over the stock: set work Z0
M6 T1                 ; first tool: changed and touched off automatically
```

If the probe is already in the spindle and LinuxCNC just needs telling (after
a restart, say), `M61 Q99 G43 H99` sets it without any moves.

The routines are G-code subroutines in `flexi-hal/subroutines`, run from
MDI, so they work under any LinuxCNC UI. The probing routines refuse to run
unless T99 is loaded, so they can't be started with a cutter in the spindle,
and every routine leaves G90/G91 and the feed as it found them.

| Routine | Use |
|---|---|
| `o<probe_z> call` | Probe down onto the stock and set Z0 of the active work offset at the contact point. Start a few mm above the surface. Optional arguments: `[max_travel] [fast_feed] [slow_feed] [retract]` (defaults 10 mm, 150 and 25 mm/min, 5 mm). |
| `o<probe_ts_ref> call` | With the probe loaded: touch it on the toolsetter and store the reference. `M6 T99` does this automatically; run it by hand to re-measure. |
| `o<tool_touchoff> call` | Measure the loaded tool on the toolsetter and apply its length. `M6` does this automatically; run it by hand to re-measure. |

## Tests

`tests/run.sh` runs the config's G-code through LinuxCNC's standalone
interpreter (`rs274`), the same version as the Pi, using the real ini,
subroutines, tool table and parameter file. GitHub Actions runs it on every
push (`.github/workflows/sim.yml`). To run it locally with Docker, from the
repo root:

```sh
docker build -t printnc-sim tests
docker run --rm -v "$PWD":/work printnc-sim
```

Each test is a G-code file in `tests/cases/` with a matching `.expect` file:
the interpreter output lines that must appear (`MATCH`, in order) or must not
(`NOMATCH`). There are also checks on the parameter file's format and the
subroutine file names.

The interpreter never trips a probe and doesn't track the loaded tool, so
the tests cover the guards and the moves up to the first probe contact.
Anything after a contact (measured lengths, Z0) is checked on the machine.

To run the tests before every commit, add a git hook:

```sh
printf '#!/bin/sh\ndocker run --rm -v "$PWD":/work printnc-sim\n' > .git/hooks/pre-commit
chmod +x .git/hooks/pre-commit
```
