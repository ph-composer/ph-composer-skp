#!/bin/zsh
# Stage 2 of #742 on one measurement file, in a fresh SketchUp process. Reads only; nothing is saved.
# Usage: s2.sh <before|after> <path to .skp> <worktree> [runs]
set -e
LABEL=$1
SKP=$2
W=$3
RUNS=${4:-3}
if [ -z "$LABEL" ] || [ -z "$SKP" ] || [ -z "$W" ]; then
  echo "usage: s2.sh <before|after> <path to .skp> <worktree> [runs]" >&2
  exit 2
fi
D=${0:A:h}
STEM=${SKP:t:r}
LOG=$D/s2-$LABEL-$STEM.jsonl
SETTLE=${TMPDIR:-/tmp}/phc-s2-settle-$LABEL-$STEM.json
: > "$LOG"
hb() { (cd "$W" && uv run -q tools/hostkit/host_bridge.py --timeout 900 "$@") }
note() { print -r -- "$1" >> "$LOG"; print -r -- "$1"; }
F=$(osascript -e 'tell application "System Events" to get name of first process whose frontmost is true')
refront() { [ "$F" != "SketchUp" ] && osascript -e "tell application \"System Events\" to set frontmost of process \"$F\" to true" >/dev/null || true }

note "{\"step\":\"launch\",\"label\":\"$LABEL\",\"file\":\"$STEM\",\"runs\":$RUNS,\"at\":\"$(date -u +%FT%TZ)\",\"head\":\"$(cd "$W" && git rev-parse --short HEAD)\",\"probe_sha\":\"$(shasum -a 256 "$D/s2_probe.rb" | cut -c1-16)\"}"
hb launch "$SKP" >/dev/null
refront
SES=$(hb eval 'PhComposer::Sessions.current.id' | tr -d '"')
hb wait-for session_settled --param session="$SES" --deadline 600 --json > "$SETTLE"
note "{\"step\":\"identity\",\"value\":$(hb eval "load '$D/s2_probe.rb'; S2Probe.identity")}"
for call in read_windows units_list glazed_area windows_preflight preflight export_walk; do
  for i in $(seq 1 "$RUNS"); do
    note "{\"step\":\"$call\",\"run\":$i,\"value\":$(hb eval "S2Probe.$call")}"
  done
done
for call in read_windows windows_preflight preflight; do
  note "{\"step\":\"${call}_profiled\",\"value\":$(hb eval "S2Probe.profiled(:$call)")}"
done
note "{\"step\":\"done\",\"at\":\"$(date -u +%FT%TZ)\"}"
hb quit >/dev/null
