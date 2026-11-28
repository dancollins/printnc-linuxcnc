#!/usr/bin/env bash
# Run the config's G-code through LinuxCNC's standalone interpreter (rs274)
# and check the result. Needs rs274 (linuxcnc-uspace); tests/Dockerfile
# provides it:
#
#   docker build -t printnc-sim tests
#   docker run --rm -v "$PWD":/work printnc-sim          # from the repo root
#
# Each tests/cases/NAME.ngc is run with the real ini, subroutines, tool table
# and parameter file. Only paths are changed: subroutines come from this
# checkout, and the tool table and parameter file are scratch copies, so a
# test can't modify the repo. tests/cases/NAME.expect lists what the output
# must contain:
#
#   MATCH <regex>     must appear, after the previous MATCH (order matters)
#   NOMATCH <regex>   must not appear anywhere
#   # ...             comment
#
# rs274 never trips a probe and doesn't track the loaded tool, so tests cover
# what happens up to the first probe contact and the checks that stop a
# routine; anything after a contact needs the machine.
set -uo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
CFG="$ROOT/flexi-hal"
CASES="$ROOT/tests/cases"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

fail=0
pass=0
red()   { printf '\033[31m%s\033[0m\n' "$*"; }
green() { printf '\033[32m%s\033[0m\n' "$*"; }

# ---------------------------------------------------------------- static checks

check() {  # check NAME COMMAND...
  local name=$1; shift
  if "$@" > "$WORK/check.out" 2>&1; then
    green "PASS  $name"; pass=$((pass + 1))
  else
    red "FAIL  $name"; sed 's/^/      /' "$WORK/check.out"; fail=$((fail + 1))
  fi
}

var_file_format() {
  # Two numeric columns, parameter numbers strictly ascending (LinuxCNC
  # refuses the file otherwise), and #3000 (toolsetter reference) listed.
  awk 'NF != 2 || $1 !~ /^[0-9]+$/ || $2 !~ /^-?[0-9.]+$/ { print "line " NR ": " $0; bad = 1 }
       $1 + 0 <= prev { print "line " NR ": " $1 " not above " prev; bad = 1 }
       { prev = $1 + 0 }
       $1 == 3000 { has3000 = 1 }
       END { if (!has3000) { print "#3000 (toolsetter reference) missing"; bad = 1 }; exit bad }' \
      "$CFG/linuxcnc.var"
}

subroutine_names() {
  # LinuxCNC finds o<name> call in name.ngc, so each file must define it.
  local f name bad=0
  for f in "$CFG"/subroutines/*.ngc; do
    name=$(basename "$f" .ngc)
    grep -qi "^o<$name> sub" "$f" || { echo "$f doesn't define o<$name> sub"; bad=1; }
  done
  return $bad
}

check "linuxcnc.var format" var_file_format
check "subroutine file names" subroutine_names

# ---------------------------------------------------------------- interpreter tests

# The ini with only the paths changed. Fail loudly if a path setting moved.
sed -e "s|^SUBROUTINE_PATH = .*|SUBROUTINE_PATH = $CFG/subroutines|" \
    -e "s|^PARAMETER_FILE = .*|PARAMETER_FILE = $WORK/linuxcnc.var|" \
    "$CFG/remora-flexi.ini" > "$WORK/sim.ini"
grep -q "^SUBROUTINE_PATH = $CFG/subroutines$" "$WORK/sim.ini" &&
grep -q "^PARAMETER_FILE = $WORK/linuxcnc.var$" "$WORK/sim.ini" ||
  { red "FAIL  could not set SUBROUTINE_PATH / PARAMETER_FILE in the ini"; exit 1; }

run_case() {  # run_case NAME
  local name=$1 out="$WORK/$1.out" line kind re pos=0 n ok=1 msgs=()
  cp "$CFG/tool.tbl" "$CFG/linuxcnc.var" "$WORK/"
  (cd "$WORK" && rs274 -i sim.ini -t tool.tbl -v linuxcnc.var -g "$CASES/$name.ngc") > "$out" 2>&1

  while IFS= read -r line || [ -n "$line" ]; do
    [[ -z "$line" || "$line" == \#* ]] && continue
    kind=${line%% *}; re=${line#* }
    case $kind in
      MATCH)
        n=$(tail -n +$((pos + 1)) "$out" | grep -n -E -m1 -- "$re" | cut -d: -f1)
        if [ -n "$n" ]; then pos=$((pos + n)); else ok=0; msgs+=("missing (in order): $re"); fi ;;
      NOMATCH)
        if grep -q -E -- "$re" "$out"; then ok=0; msgs+=("unexpected: $re ($(grep -m1 -E -- "$re" "$out" | sed 's/^ *//'))"); fi ;;
      *) ok=0; msgs+=("bad expect line: $line") ;;
    esac
  done < "$CASES/$name.expect"

  if [ $ok = 1 ]; then
    green "PASS  $name"; pass=$((pass + 1))
  else
    red "FAIL  $name"; printf '      %s\n' "${msgs[@]}"
    echo "      --- interpreter output ---"; sed 's/^/      /' "$out"
    fail=$((fail + 1))
  fi
}

for ngc in "$CASES"/*.ngc; do
  name=$(basename "$ngc" .ngc)
  [ -f "$CASES/$name.expect" ] || { red "FAIL  $name: no $name.expect"; fail=$((fail + 1)); continue; }
  run_case "$name"
done

echo
echo "$pass passed, $fail failed"
[ $fail = 0 ]
