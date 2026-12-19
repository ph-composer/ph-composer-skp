#!/bin/zsh
# Stage 0 of #748 on one measurement file, in a fresh SketchUp process. Copies the fixture into
# _private/host/preflight-spaces-programs-cost/s0/ and quits without saving.
# Usage: s0.sh <path to .skp> <worktree> [runs] [out-stem]
set -e
SRC_SKP=$1; W=$2; RUNS=${3:-3}; OUT_STEM=${4:-${SRC_SKP:t:r}}
D=${0:A:h}; OUT=$D; mkdir -p $OUT
SCR=$W/_private/host/preflight-spaces-programs-cost/s0; mkdir -p $SCR
SKP=$SCR/${SRC_SKP:t}
cp -f "$SRC_SKP" "$SKP"
LOG=$OUT/s0-$OUT_STEM.jsonl; : > $LOG
hb() { (cd $W && uv run -q tools/hostkit/host_bridge.py --timeout 900 "$@") }
note() { print -r -- "$1" >> $LOG; print -r -- "$1" }
F=$(osascript -e 'tell application "System Events" to get name of first process whose frontmost is true')
refront() { [ "$F" != "SketchUp" ] && osascript -e "tell application \"System Events\" to set frontmost of process \"$F\" to true" >/dev/null || true }
note "{\"step\":\"launch\",\"file\":\"${SRC_SKP:t:r}\",\"runs\":$RUNS,\"at\":\"$(date -u +%FT%TZ)\",\"head\":\"$(cd $W && git rev-parse --short HEAD)\",\"probe_sha\":\"$(shasum -a 256 $D/s0_probe.rb | cut -c1-16)\"}"
hb launch "$SKP" >/dev/null; refront
SES=$(hb eval 'PhComposer::Sessions.current.id' | tr -d '"')
hb wait-for session_settled --param session=$SES --deadline 600 --json > "$SCR/settle-$OUT_STEM.json"
note "{\"step\":\"identity\",\"value\":$(hb eval "load '$D/s0_probe.rb'; S0Probe748.identity")}"

# Unwrapped baseline calls (reads only).
for i in $(seq 1 $RUNS); do note "{\"step\":\"read_spaces_preflight\",\"run\":$i,\"value\":$(hb eval 'S0Probe748.read_spaces_preflight')}"; done
for i in $(seq 1 $RUNS); do note "{\"step\":\"read_programs_preflight\",\"run\":$i,\"value\":$(hb eval 'S0Probe748.read_programs_preflight')}"; done
for i in $(seq 1 $RUNS); do note "{\"step\":\"read_spaces\",\"run\":$i,\"value\":$(hb eval 'S0Probe748.read_spaces')}"; done
for i in $(seq 1 $RUNS); do note "{\"step\":\"export_preflight\",\"run\":$i,\"value\":$(hb eval 'S0Probe748.export_preflight')}"; done
for i in $(seq 1 $RUNS); do note "{\"step\":\"api_export_preflight\",\"run\":$i,\"value\":$(hb eval 'S0Probe748.api_export_preflight')}"; done

# Unwrapped panel refresh split by section and query handler.
PANEL_WAIT=${PANEL_WAIT:-12}
hb eval "require \"$W/tools/hostkit/interaction_probe.rb\"; S0Probe748.panel_open" >/dev/null
hb wait-for session_settled --param session=$SES --deadline 900 --json >/dev/null
sleep $PANEL_WAIT
hb eval 'S0Probe748.panel_start' >/dev/null
hb wait-for session_settled --param session=$SES --deadline 900 --json >/dev/null
sleep $PANEL_WAIT
note "{\"step\":\"panel\",\"run\":1,\"value\":$(hb eval 'S0Probe748.panel_stop')}"

# Profiled phase breakdowns (S0Probe748 wrappers turned on for each call).
note "{\"step\":\"spaces_preflight_profiled\",\"value\":$(hb eval 'S0Probe748.profiled(:read_spaces_preflight)')}"
note "{\"step\":\"programs_preflight_profiled\",\"value\":$(hb eval 'S0Probe748.profiled(:read_programs_preflight)')}"
note "{\"step\":\"spaces_all_profiled\",\"value\":$(hb eval 'S0Probe748.profiled(:read_spaces)')}"
note "{\"step\":\"export_preflight_profiled\",\"value\":$(hb eval 'S0Probe748.profiled(:export_preflight)')}"

hb quit >/dev/null 2>&1 || true
note "{\"step\":\"done\",\"at\":\"$(date -u +%FT%TZ)\"}"
