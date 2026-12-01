# Xbox 360 controller (wired USB): load hal_input for it and connect it to
# the xb-* signals in xbox.hal. If no controller is plugged in, LinuxCNC
# starts without it (and says so in the terminal); plug it in and restart
# LinuxCNC to use it.
#
# If it's unplugged while LinuxCNC runs, hal_input stops and the signals keep
# their last values. Let go of LB before unplugging; if it ever drops out
# mid-jog, stop with Escape or the e-stop.

if {[catch {loadusr -W hal_input -KA X-Box} err]} {
    puts "xbox.tcl: no Xbox controller found, starting without it ($err)"
} else {
    # Up is negative on the sticks: flip Y and Z so up jogs +Y and +Z.
    setp input.0.abs-y-scale -32767.5
    setp input.0.abs-ry-scale -32767.5

    net xb-enable input.0.btn-tl
    net xb-fast input.0.btn-tr
    # LT is analog, -1 at rest to +1 pressed: past halfway counts
    net xb-lt input.0.abs-z-is-pos
    net xb-stick-x input.0.abs-x-position
    net xb-stick-y input.0.abs-y-position
    net xb-stick-z input.0.abs-ry-position
    net xb-dpad-right input.0.abs-hat0x-is-pos
    net xb-dpad-left input.0.abs-hat0x-is-neg
    # the d-pad's up is negative too
    net xb-dpad-up input.0.abs-hat0y-is-neg
    net xb-dpad-down input.0.abs-hat0y-is-pos
    net xb-z-up input.0.btn-y
    net xb-z-down input.0.btn-a
    net xb-start input.0.btn-start
    net xb-pause input.0.btn-select
    net xb-abort input.0.btn-b
}
