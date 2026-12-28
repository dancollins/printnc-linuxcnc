# printnc-linuxcnc

LinuxCNC configuration for my PrintNC router: an Expatria FlexiHAL running
Remora firmware, driven by a Raspberry Pi 4 over SPI.

`flexi-hal/` is the config directory from the Pi (`~/linuxcnc/configs/flexi-hal`).
On the Pi, the systemd user unit `linuxcnc` runs `flexi-hal/remora-flexi.ini` from
boot. The unit and the browser interface come from
[dancollins/linuxcnc-web](https://github.com/dancollins/linuxcnc-web). There is no
Axis.

## Firmware

Firmware, the `flexi` LinuxCNC component and the flashing scripts come from
[dancollins/remora-flexi-hal](https://github.com/dancollins/remora-flexi-hal).
The firmware and the component must be from the same commit. See `BUILD.md`
in that repo for building and flashing.

## Tool changes

Tool changes are manual. `M6 Tn` stops the spindle and coolant (waiting for
spin-down only if the spindle was running), goes up to machine Z max and
over to the change position, and pauses with "insert T<n>, then press
resume" (an `M0`, like `probe_runout`'s prompts). Swap the tool and press
resume (CYCLE START in the browser, or on the pendant), and it blows the
toolsetter clean, touches the new tool off on it (blasting again after the
first touch, then 3 slow measuring touches, averaged), applies its length
(`G43`), and goes back to Z max over work X0 Y0. The program carries on
from there; LinuxCNC waits for the spindle to reach speed after `M3` before
the first cutting move.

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
a restart, say), `M61 Q99 G43 H99` sets it without any moves. If you take it
out by hand, `M61 Q0 G49` tells LinuxCNC the spindle is empty.

The spindle won't run with T99 loaded. In HAL, the spindle's on, forward and
reverse never reach the VFD while the loaded tool is 99, and starting it
(`M3`/`M4`, or loading T99 with it running) aborts the program with a
"spindle start refused" message. So the probe can't be spun by mistake;
if it has really been taken out, tell LinuxCNC with `M61 Q0 G49`.

The routines are G-code subroutines in `flexi-hal/subroutines`, run from
MDI, so they work under any LinuxCNC UI. The probing routines refuse to run
unless T99 is loaded, so they can't be started with a cutter in the spindle,
and every routine leaves G90/G91 and the feed as it found them.

### How the routines work

- **Z and X/Y are separate.** `probe_z` is the only routine that probes
  down or sets Z0. Every other routine works in X/Y and leaves Z0 alone.
- **Start above the feature.** Jog over the feature (its centre, or the
  corner, or the first point) at a height that clears everything nearby.
  The routine drops `depth` below that start height wherever it probes a
  face or wall, moves at the start height everywhere else, backs away from
  a face before rising, and ends back at the start height. `depth` left out
  (or 0) is `[PROBE]DEPTH`, 5 mm.
- **Sizes tell it where to look.** A size given to `probe_boss`,
  `probe_web`, `probe_hole` or `probe_slot` says where each surface should
  be: the routine moves quickly to within `[PROBE]TOLERANCE` (5 mm) of it,
  then searches at most 2 x `TOLERANCE`. So the size and your start may
  each be out by up to 5 mm. For holes and slots a size of 0 means unknown:
  it searches `[PROBE]MAX_SEEK` (10 mm) each way from the start.
- **Arguments are positional;** a missing one (or 0) means the default, so
  to give a later one, fill in the earlier ones. The last is always
  `report`: left out, the routine sets the active work offset; `1` only
  reports what it measured (as a message in the browser, and in `#<_probe_x>`,
  `#<_probe_y>`, `#<_probe_z>`, `#<_probe_size_x>`, `#<_probe_size_y>`).
- **Corners** are numbered clockwise seen from above with the front (-Y)
  towards you: 0 front-left, 1 back-left, 2 back-right, 3 front-right. For
  an inside corner that's the corner of the open space the probe is in.
- **Probe or toolsetter only while in use, never both.** The probe (on
  `PROBE`) and the toolsetter (on `B_LIMIT`, LIMIT4 on the board) have their
  own inputs, and neither reaches motion's probe signal unless a routine has
  selected it (`M64 P1` the probe, `M64 P2` the toolsetter), so a switch
  shaken by a heavy cut can't stop a job. Each probing routine first checks
  the probe reads clear, selects it, and deselects it when it's done or
  stops. A touch-off selects the toolsetter once the tool is over it and
  deselects it before lifting away. The toolsetter's overtravel is in the
  e-stop chain and always on. Cutting tools are measured on the toolsetter.
  The probe's own touch-off (`M6 T99`, or `probe_ts_ref` after `M61 Q99`) makes its first, fast touch on the toolsetter, then
  selects the probe and measures the probe's own trip point, the same trip
  `probe_z` uses on the stock, so the reference and Z0 agree. Those
  measuring touches search at most `[TOOLSENSOR]PROBE_CHECK` (1 mm) past
  where the toolsetter tripped, so an unplugged probe (it reads the same as
  one at rest) stops there with "no contact". An unplugged probe doesn't
  affect cutting-tool touch-offs. A cutter pushes the toolsetter's plunger
  in before it trips, which the probe's reference doesn't, so cutters read
  short by that much: `[TOOLSENSOR]TLO_CORRECTION` adds it back. Measure it
  with a feeler gauge under a touched-off cutter at Z0.1 over a surface
  found with `probe_z`.

Settings are in the `[PROBE]` section of `remora-flexi.ini`.

| Routine | Use |
|---|---|
| `o<probe_z> call [retract] [report] [safe]` | Probe down onto the stock and set Z0 at the surface. Start a few mm above it (no more than `MAX_SEEK`). Ends `retract` above the surface (default 5 mm), or at machine Z max with `safe` 1. Report only: `o<probe_z> call [0] [1]`. |
| `o<probe_x> call [step_out] [depth] [report]` | Find one face square to X (a left or right side) and set X0 there. Start over the face (the edge of the stock). `step_out` (required, signed) is how far to step out past it before dropping, so more than you might be off the edge; its sign is the side of the stock the face is on: `-5` for the left face, `+5` for the right. |
| `o<probe_y> call [step_out] [depth] [report]` | The same for a front (`-5`) or back (`+5`) face, setting Y0. |
| `o<probe_corner> call [corner] [along] [depth] [report]` | Set X0 Y0 at an outside corner. Start over the corner to within a couple of mm. It probes each face `along` mm (default 5) from the corner, stepping out `TOLERANCE` past it. |
| `o<probe_corner_in> call [corner] [along] [depth] [report]` | Set X0 Y0 at an inside corner: a pocket corner or a fixture stop. Start over the corner (where the walls meet) to within `TOLERANCE`. For each wall it moves into the open space, `TOLERANCE` from the wall and `along` mm (default 5) from the corner to clear a corner radius, then drops and probes back. |
| `o<probe_boss> call [size_x] [size_y] [depth] [report]` | Set X0 Y0 at the centre of a round or rectangular boss. `size_x` (required) is its rough size in X (the diameter if round), `size_y` defaults to `size_x`. Start above it, roughly centred. Probes both X faces, both Y faces, and X again now Y is centred. Reports the measured sizes. |
| `o<probe_hole> call [size_x] [size_y] [depth] [report]` | Set X0 Y0 at the centre of a hole or rectangular pocket. Sizes as `probe_boss` (0: unknown). Start above it, roughly centred. Reports the measured sizes. |
| `o<probe_web> call [axis] [width] [depth] [report]` | Set X0 (`axis` 0) or Y0 (`axis` 1) at the centre of a web: the stock between two outside faces, such as stock width in a vise. `width` (required) is its rough width. Start above it, roughly centred, on the centre line in the other axis if the faces might be skewed. Reports the width. |
| `o<probe_slot> call [axis] [width] [depth] [report]` | Set X0 (`axis` 0) or Y0 (`axis` 1) at the centre of a slot: the gap between two inside walls. `width` is its rough width (0: unknown). Start above it, roughly centred. Reports the width. |
| `o<probe_angle> call [face] [step_out] [depth] [spacing] [points] [report]` | Square up skewed stock: probe several points along one face and rotate the active work offset so the face runs along the axis. `face`, clockwise like the corners: 0 front, 1 left, 2 back, 3 right. `step_out` is how far past the face to step before dropping (default `TOLERANCE`; the sign doesn't matter). `spacing` (required) is the distance between points, signed in machine terms: + walks towards +X along the front or back, +Y along the left or right. `points` 2-20 (default 3). Start over the face at the first point; between points it stays outside the face. For a roughly square part, not for measuring faces at other angles. Reports the face's angle, the new rotation, and how straight the face is. See below. |
| `o<probe_calibrate> call [pin_dia] [depth] [touches]` | Measure the stylus's effective diameter on a pin of known size (required: a gauge pin, or a shoulder bolt's measured shoulder), separately for probing along X and along Y, and store them. Start above the pin, roughly centred, with the probe loaded the way you normally load it. Uses 3 measuring touches per face (`[PROBE]CAL_TOUCHES`). See below. |
| `o<probe_runout> call [pin_dia] [n] [depth] [touches]` | Measure how far the stylus ball sits off the spindle axis, for dialling it in. `pin_dia` (required) as for `probe_calibrate`; `n` angles (default 8). Load the probe the way you normally do (that's 0°) and start as for `probe_calibrate`. It measures the pin, then asks you to turn the spindle clockwise by 360/n and press resume, round to 0° again (n + 1 measurements). Reports where the ball is at 0° (X, Y and distance, so which way to adjust it; a dial indicator would read twice that), the probe's own three-times-per-turn seat pattern, which can't be dialled out, and how well 0° repeats. Use 8 or more angles to separate the two; with 2 or 4 the runout includes the seat pattern. Changes nothing. |
| `o<probe_ts_ref> call` | With the probe loaded: touch it on the toolsetter and store the reference. `M6 T99` does this automatically; run it by hand to re-measure. |
| `o<tool_touchoff> call` | Measure the loaded tool on the toolsetter and apply its length. `M6` does this automatically; run it by hand to re-measure. |

To check a face against the current zero rather than set it, use
`probe_x`/`probe_y` with `report` = 1: jog to where the face should be
(say 50 mm left of Y0), run it, and it prints where the face actually is in
the current work coordinates.

For stock clamped at an angle, run `probe_angle` first, then zero with
`probe_corner` (or `probe_x`/`probe_y`). LinuxCNC rotates the work offset
about its origin (in X/Y only), so the angle has to be set before X0 Y0.
G-code moves in that offset then follow the rotated axes. Spread the points
as far apart as the face allows; "straight to" shows how far the worst point
is off the fitted line, so a rough face shows up there. A second run with
`report` = 1 should show about 0. `probe_corner` prints the rotation in
force, so a leftover angle from an earlier job shows up; clear it with
`G10 L2 P0 R0`. For parts you make repeatedly, squaring the vise or a
fixture stop is still better than relying on a stored angle.

The X/Y routines correct for the stylus using its effective diameter: a
2 mm ball trips a little before its surface really touches, and by
slightly different amounts in different directions. `probe_calibrate`
measures it separately for probing along X and along Y, at the orientation
the probe is loaded in, and keeps them in `#3001` and `#3002` (listed in
`linuxcnc.var`, so LinuxCNC saves them); T99's diameter in the tool table
is set to their average. Until they're set, the tool table diameter is used
for both. Calibrate once the stylus is dialled in, and run it a second time
to check it now measures the pin's size in X and Y. `M6 T99` only
re-measures the probe's length, so the calibration holds until the stylus
is re-dialled; load the probe the same way round each time.

Each probed surface gets a fast touch and then one slow measuring touch
(`[PROBE]TOUCHES`). `probe_calibrate` and `probe_runout` take 3 measuring
touches on their full-diameter passes, average them, and measure again once
(then stop) if they disagree by more than `[PROBE]MAX_SPREAD` (0.01 mm).
Moves towards the part are at `[PROBE]MOVE_FEED` (1000 mm/min) rather than
rapids, so a wrong size or start hits gently; moves into free air are
rapids.

The macros are built from smaller routines: `probe_axis` (one probing
move along an axis: a fast touch and the measuring touches),
`probe_edge` (step out, down, probe a face, back out and up), and helpers
for pairs of faces and walls. They don't change modes or offsets themselves
and are not meant to be run from MDI.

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
