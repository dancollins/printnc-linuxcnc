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

Arguments are positional and optional unless marked required; a missing
argument (or 0) means the default. The last argument is always `report`:
left out, the routine sets the active work offset; `1` only reports what it
measured (in the Axis message area, and in `#<_probe_x>`, `#<_probe_y>`,
`#<_probe_z>`, `#<_probe_size_x>`, `#<_probe_size_y>`). Every probing move
searches up to `[PROBE]MAX_SEEK` (10 mm), so start that close. Feeds are in
the `[PROBE]` section of `remora-flexi.ini`.

| Routine | Use |
|---|---|
| `o<probe_z> call [retract] [report]` | Probe down onto the stock and set Z0 at the surface. Start a few mm above it. Ends `retract` above the surface (default 5 mm). |
| `o<probe_x> call [step_out] [step_down] [report]` | Find one face perpendicular to X and set X0 there. Start above the stock, inside the face. It steps out by `step_out` (required, signed: `+5` for a face on the +X side of the stock, `-5` for the -X side), down by `step_down`, probes back in, and returns to the start. |
| `o<probe_y> call [step_out] [step_down] [report]` | The same for Y. |
| `o<probe_corner> call [corner] [depth] [report]` | Set X0 Y0 Z0 at an outside corner. `corner`, clockwise seen from above with the front (-Y) towards you: 0 front-left (default), 1 back-left, 2 back-right, 3 front-right. Jog the probe over the corner to within a couple of mm, a few mm above the top. It probes the top 5 mm in, then each face 5 mm along from the corner, `depth` below the top (default 3 mm). After the top it moves at `[PROBE]CLEARANCE` (1 mm) above it, so the start height doesn't matter, and it ends there over the start: Z1 once Z0 is set. |
| `o<probe_angle> call [axis] [step_out] [step_down] [spacing] [points] [report]` | Square up skewed stock: probe several points along one face and rotate the active work offset so the face runs along the axis. `axis` 0 for a face square to X (points along Y), 1 for a face square to Y (points along X). `step_out` and `step_down` as `probe_x`/`probe_y`; `spacing` (required, signed) between points; `points` 2-20 (default 3). Start at the first point as for `probe_x`/`probe_y`. Reports the face's angle, the new rotation, and how straight the face is. See below. |
| `o<probe_boss> call [size_x] [size_y] [depth] [report]` | Set X0 Y0 at the centre of a round or rectangular boss. `size_x` (required) is its rough size, `size_y` defaults to `size_x`. Start above it, roughly centred. Probes the top, then (at `CLEARANCE` above it) both X faces, both Y faces, and X again now Y is centred. Reports the measured sizes. |
| `o<probe_hole> call [seek] [report]` | Set X0 Y0 at the centre of a hole. Start inside it at the depth to probe, roughly centred. `seek` is how far to search each way (default `MAX_SEEK`), so a bit over half the diameter. Reports the measured sizes. |
| `o<probe_calibrate> call [pin_dia] [depth]` | Measure the stylus's effective diameter on a pin of known size (required: a gauge pin, or a shoulder bolt's measured shoulder) and store it as T99's diameter in the tool table. Start above the pin, roughly centred. See below. |
| `o<probe_runout> call [pin_dia] [n] [depth]` | Measure how far the stylus ball sits off the spindle axis, for dialling it in. `pin_dia` (required) as for `probe_calibrate`; `n` angles (default 4; 2 for a quick 0/180 check). Load the probe the way you normally do (that's 0°) and start as for `probe_calibrate`. It measures the pin, then asks you to turn the spindle clockwise by 360/n and press resume, round to 0° again (n + 1 measurements). Reports where the ball is at 0° (X, Y and distance, so which way to adjust it; a dial indicator would read twice that), how far each angle is off the fitted circle, and how well 0° repeats. Changes nothing. |
| `o<probe_ts_ref> call` | With the probe loaded: touch it on the toolsetter and store the reference. `M6 T99` does this automatically; run it by hand to re-measure. |
| `o<tool_touchoff> call` | Measure the loaded tool on the toolsetter and apply its length. `M6` does this automatically; run it by hand to re-measure. |

For stock clamped at an angle, run `probe_angle` first, then zero with
`probe_corner` (or `probe_x`/`probe_y`). LinuxCNC rotates the work offset
about its origin, so the angle has to be set before X0 Y0. G-code moves in
that offset then follow the rotated axes. Spread the points
as far apart as the face allows. A second run with `report` = 1 should show
about 0. `probe_corner` prints the rotation in force, so a leftover angle
from an earlier job shows up; clear it with `G10 L2 P0 R0`. For parts you
make repeatedly, squaring the vise or a fixture stop is still better than
relying on a stored angle.

The X/Y routines correct for the stylus using T99's diameter in the tool
table. A 2 mm ball trips a little before its surface really touches, so
calibrate it with `probe_calibrate` once the stylus is dialled in; run it a
second time to check it now measures the pin's size. The diameter is saved
in `tool.tbl` and `M6 T99` only re-measures the probe's length, so it holds
until the stylus is re-dialled. Commit the Pi's `tool.tbl` after calibrating.

The macros are built from smaller routines: `probe_axis` (one probing
move), `probe_edge` (step out, down, probe a face, return), and helpers for
pairs of faces. They don't change modes or offsets themselves and are not
meant to be run from MDI.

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
the interpreter output lines that must appear (`MATCH`, in order), must not
(`NOMATCH`), or must appear a set number of times (`COUNT`), plus limits on
every feed rate (`MAXFEED`) and probing move length (`MAXPROBE`). The full
format is at the top of `tests/run.sh`. There are also checks on the
parameter file's format and the subroutine file names.

The interpreter never trips a probe and doesn't track the loaded tool, so
two stand-ins in `tests/fake/` can be put ahead of the real subroutines:

- `FAKE guard` replaces `probe_guard`, so the probing routines run without
  T99 loaded. The real probing moves then always miss, which tests search
  distances, feeds, and that modes are restored after a miss.
- `FAKE probe` also replaces `probe_axis` with one that touches a virtual
  part the test sets up (a block, a hole or a pin, and a stylus whose real
  size can differ from the tool table's). The rest of each macro runs for
  real: moves, edge and centre maths, offsets, calibration.

Tool touch-off lengths, and the real `probe_axis` after a contact, are
checked on the machine.

To run the tests before every commit, add a git hook:

```sh
printf '#!/bin/sh\ndocker run --rm -v "$PWD":/work printnc-sim\n' > .git/hooks/pre-commit
chmod +x .git/hooks/pre-commit
```
