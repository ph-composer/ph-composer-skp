#!/bin/zsh
# Stage 3 of #742 on one measurement file, in a fresh SketchUp process. Run it on a copy: setup commits a
# Window Type and commit_type_change commits and undoes a Type change. Quits without saving.
# Usage: s3.sh <path to a copy of the .skp> <worktree> <label: before|after> [runs]
set -e
SKP=$1; W=$2; LABEL=$3; RUNS=${4:-1}
D=${0:A:h}; OUT=$D/out; mkdir -p $OUT
STEM=${SKP:t:r}; LOG=$OUT/s3-$STEM-$LABEL.jsonl; : > $LOG
hb() { (cd $W && uv run -q tools/hostkit/host_bridge.py --timeout 1800 "$@") }
note() { print -r -- "$1" >> $LOG; print -r -- "$1" }
F=$(osascript -e 'tell application "System Events" to get name of first process whose frontmost is true')
refront() { [ "$F" != "SketchUp" ] && osascript -e "tell application \"System Events\" to set frontmost of process \"$F\" to true" >/dev/null || true }
note "{\"step\":\"launch\",\"file\":\"$STEM\",\"runs\":$RUNS,\"at\":\"$(date -u +%FT%TZ)\",\"label\":\"$LABEL\",\"head\":\"$(cd $W && git rev-parse --short HEAD)\",\"probe_sha\":\"$(shasum -a 256 $D/s3_probe.rb | cut -c1-16)\"}"
hb launch $SKP >/dev/null; refront
SES=$(hb eval 'PhComposer::Sessions.current.id' | tr -d '"')
hb wait-for session_settled --param session=$SES --deadline 600 --json > $OUT/settle-$STEM-$LABEL.json
note "{\"step\":\"identity\",\"value\":$(hb eval "load '$D/s3_probe.rb'; S3Probe.identity")}"
note "{\"step\":\"setup\",\"value\":$(hb eval 'S3Probe.setup')}"
note "{\"step\":\"read_windows\",\"value\":$(hb eval 'S3Probe.read_windows')}"
for i in $(seq 1 $RUNS); do note "{\"step\":\"type_change_fits\",\"run\":$i,\"value\":$(hb eval 'S3Probe.preview_type_change(1.1)')}"; done
for i in $(seq 1 $RUNS); do note "{\"step\":\"type_change_overlaps\",\"run\":$i,\"value\":$(hb eval 'S3Probe.preview_type_change(2.1)')}"; done
for i in $(seq 1 $RUNS); do note "{\"step\":\"swap_every_tenth\",\"run\":$i,\"value\":$(hb eval 'S3Probe.preview_swap')}"; done
note "{\"step\":\"commit_type_change\",\"value\":$(hb eval 'S3Probe.commit_type_change(1.1)')}"
note "{\"step\":\"done\",\"at\":\"$(date -u +%FT%TZ)\"}"
hb quit >/dev/null; refront
