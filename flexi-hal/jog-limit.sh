#!/bin/bash
# Connects the jog speed limits (see "Jog speed" in remora-flexi.hal) to
# LinuxCNC's live axis limits. Those pins only exist once LinuxCNC has fully
# started, too late for a HAL file, so [APPLICATIONS] in the ini runs this.

connect() {
	local axis=$1
	for _ in {1..60}; do
		halcmd net "$axis-max-velocity" "jog_limit_$axis.out" "ini.$axis.max_velocity" 2> /dev/null && return
		sleep 0.5
	done
	echo "jog-limit: could not limit the jog speed of $axis" >&2
}

connect x
connect y
