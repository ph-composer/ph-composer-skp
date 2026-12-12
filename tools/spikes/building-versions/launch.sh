#!/bin/zsh
# Development only. Launches SketchUp on _private/host/building-versions/<name>.skp, copied fresh from
# <source>.skp in the same folder unless the source is "-", hands focus back to the app that was in front,
# and loads the spike script and the BV-S1 prototypes (bv_s1.rb). Host spikes SP-1 to SP-4 and the BV-S1
# checks for planning/features/unscheduled/building-versions/ (SPIKES.md, HOST-CHECKS.md).
#
#   launch.sh sp1 baseline    |    launch.sh sp1 -   (reopen as saved)    |    launch.sh run1 bv-s0/medium-v1
#
# A failed launch stops the script with its status, after focus is handed back. The fixtures are in the main
# checkout's _private/, also when this script runs from a worktree under .claude/worktrees/.
set -eu
repo="${0:A:h:h:h:h}"
dir="${repo%%/.claude/worktrees/*}/_private/host/building-versions"
prev=$(osascript -e 'tell application "System Events" to get name of first process whose frontmost is true')
launch_status=0
if [[ "$2" == "-" ]]; then
  uv run -q "$repo/tools/hostkit/host_bridge.py" launch "$dir/$1.skp" || launch_status=$?
else
  uv run -q "$repo/tools/hostkit/host_bridge.py" launch "$dir/$1.skp" --fresh-from "$dir/$2.skp" || launch_status=$?
fi
osascript -e "tell application \"System Events\" to set frontmost of process \"$prev\" to true"
echo "focus returned to $prev"
if (( launch_status != 0 )); then
  echo "launch failed with status $launch_status" >&2
  exit $launch_status
fi
uv run -q "$repo/tools/hostkit/host_bridge.py" eval "load '$repo/tools/spikes/building-versions/spike.rb'; load '$repo/tools/spikes/building-versions/bv_s1.rb'"
