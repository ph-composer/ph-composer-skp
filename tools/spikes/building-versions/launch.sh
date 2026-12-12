#!/bin/zsh
# Development only. Launches SketchUp on _private/host/building-versions/<name>.skp, copied fresh from
# <source>.skp in the same folder unless the source is "-", hands focus back to the app that was in front,
# and loads the spike script. Host spikes SP-1 to SP-4 for planning/features/unscheduled/building-versions/SPIKES.md.
#
#   launch.sh sp1 baseline    |    launch.sh sp1 -   (reopen as saved)
set -eu
repo="${0:A:h:h:h:h}"
dir="$repo/_private/host/building-versions"
prev=$(osascript -e 'tell application "System Events" to get name of first process whose frontmost is true')
if [[ "$2" == "-" ]]; then
  uv run -q "$repo/tools/hostkit/host_bridge.py" launch "$dir/$1.skp" || true
else
  uv run -q "$repo/tools/hostkit/host_bridge.py" launch "$dir/$1.skp" --fresh-from "$dir/$2.skp" || true
fi
osascript -e "tell application \"System Events\" to set frontmost of process \"$prev\" to true"
echo "focus returned to $prev"
uv run -q "$repo/tools/hostkit/host_bridge.py" eval "load '$repo/tools/spikes/building-versions/spike.rb'"
