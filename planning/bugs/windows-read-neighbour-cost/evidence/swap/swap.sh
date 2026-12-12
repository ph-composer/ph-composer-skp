#!/bin/zsh
# The #742 swap residual on one measurement file, in a fresh SketchUp process. Run it on a copy: setup
# commits the swap-target Window Type (S3Probe.setup). Every other call is a preview. Quits without saving.
# Usage: swap.sh <path to a copy of the .skp> <worktree> [runs] [label for the output names]
set -e
SKP=$1; W=$2; RUNS=${3:-3}; LABEL=${4:+-$4}
D=${0:A:h}; OUT=$D/out; mkdir -p $OUT
STEM=${SKP:t:r}; LOG=$OUT/swap-$STEM$LABEL.jsonl; : > $LOG
hb() { (cd $W && uv run -q tools/hostkit/host_bridge.py --timeout 1800 "$@") }
note() { print -r -- "$1" >> $LOG; print -r -- "$1" }
F=$(osascript -e 'tell application "System Events" to get name of first process whose frontmost is true')
refront() { [ "$F" != "SketchUp" ] && osascript -e "tell application \"System Events\" to set frontmost of process \"$F\" to true" >/dev/null || true }
note "{\"step\":\"launch\",\"file\":\"$STEM\",\"runs\":$RUNS,\"at\":\"$(date -u +%FT%TZ)\",\"head\":\"$(cd $W && git rev-parse --short HEAD)\",\"probe_sha\":\"$(shasum -a 256 $D/swap_probe.rb | cut -c1-16)\"}"
# Quit on any exit, a failed step included, so no process is left holding the committed Type and the probe.
trap 'hb quit >/dev/null 2>&1 || true; refront' EXIT
hb launch $SKP >/dev/null; refront
SES=$(hb eval 'PhComposer::Sessions.current.id' | tr -d '"')
hb wait-for session_settled --param session=$SES --deadline 600 --json > $OUT/settle-$STEM$LABEL.json
note "{\"step\":\"identity\",\"value\":$(hb eval "load '$D/swap_probe.rb'; SwapProbe.identity")}"
note "{\"step\":\"setup\",\"value\":$(hb eval 'SwapProbe.setup')}"
for i in $(seq 1 $RUNS); do note "{\"step\":\"swap\",\"run\":$i,\"value\":$(hb eval 'SwapProbe.plain')}"; done
note "{\"step\":\"swap_profiled\",\"value\":$(hb eval 'SwapProbe.profiled')}"
for i in $(seq 1 $RUNS); do note "{\"step\":\"swap_one_walk\",\"run\":$i,\"value\":$(hb eval 'SwapProbe.plain(:patched => true)')}"; done
note "{\"step\":\"swap_one_walk_profiled\",\"value\":$(hb eval 'SwapProbe.profiled(:patched => true)')}"
note "{\"step\":\"done\",\"at\":\"$(date -u +%FT%TZ)\"}"
