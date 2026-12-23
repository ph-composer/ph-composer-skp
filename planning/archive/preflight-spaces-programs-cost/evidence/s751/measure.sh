#!/bin/zsh
# measure.sh <skp> <label>: every probe call on the open or swapped file; appends to <label>.jsonl
set -e
cd "$(git -C ${0:A:h} rev-parse --show-toplevel)"
SKP=$1; OUT=${0:A:h}/$2.jsonl; : > $OUT
hb() { uv run -q tools/hostkit/host_bridge.py --timeout 900 "$@" }
SES=$(hb eval 'PhComposer::Sessions.current.id' | tr -d '"')
hb wait-for session_settled --param session=$SES --deadline 600 --json > /dev/null
hb eval "load '${0:A:h}/probe.rb'; Probe751.identity" | tee -a $OUT
for c in zones.inventory zones.export_preflight spaces.export_preflight programs.export_preflight thermal_bridges.export_preflight windows.export_preflight Export.preflight_findings API.export_preflight Snapshot.build; do
  hb eval "Probe751.run('$c')" | tee -a $OUT
done
