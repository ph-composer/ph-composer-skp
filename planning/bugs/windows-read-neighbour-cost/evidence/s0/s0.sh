#!/bin/zsh
# Stage 0 of #742 on one measurement file, in a fresh SketchUp process. Reads only; nothing is saved.
# Usage: s0.sh <path to .skp> <worktree> [runs]
set -e
SKP=$1; W=$2; RUNS=${3:-3}
D=${0:A:h}; OUT=$D/out; mkdir -p $OUT
STEM=${SKP:t:r}; LOG=$OUT/s0-$STEM.jsonl; : > $LOG
hb() { (cd $W && uv run -q tools/hostkit/host_bridge.py --timeout 900 "$@") }
note() { print -r -- "$1" >> $LOG; print -r -- "$1" }
F=$(osascript -e 'tell application "System Events" to get name of first process whose frontmost is true')
refront() { [ "$F" != "SketchUp" ] && osascript -e "tell application \"System Events\" to set frontmost of process \"$F\" to true" >/dev/null || true }
note "{\"step\":\"launch\",\"file\":\"$STEM\",\"runs\":$RUNS,\"at\":\"$(date -u +%FT%TZ)\",\"head\":\"$(cd $W && git rev-parse --short HEAD)\",\"probe_sha\":\"$(shasum -a 256 $D/s0_probe.rb | cut -c1-16)\"}"
hb launch $SKP >/dev/null; refront
SES=$(hb eval 'PhComposer::Sessions.current.id' | tr -d '"')
hb wait-for session_settled --param session=$SES --deadline 600 --json > $OUT/settle-$STEM.json
note "{\"step\":\"identity\",\"value\":$(hb eval "load '$D/s0_probe.rb'; S0Probe.identity")}"
for i in $(seq 1 $RUNS); do note "{\"step\":\"read_windows\",\"run\":$i,\"value\":$(hb eval 'S0Probe.read_windows')}"; done
for i in $(seq 1 $RUNS); do note "{\"step\":\"preflight\",\"run\":$i,\"value\":$(hb eval 'S0Probe.preflight')}"; done
for i in $(seq 1 $RUNS); do note "{\"step\":\"export_walk\",\"run\":$i,\"value\":$(hb eval 'S0Probe.export_walk')}"; done
note "{\"step\":\"read_windows_profiled\",\"value\":$(hb eval 'S0Probe.profiled(:read_windows)')}"
note "{\"step\":\"preflight_profiled\",\"value\":$(hb eval 'S0Probe.profiled(:preflight)')}"
note "{\"step\":\"done\",\"at\":\"$(date -u +%FT%TZ)\"}"
