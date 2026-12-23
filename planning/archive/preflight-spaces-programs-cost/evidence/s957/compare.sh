#!/bin/zsh
# Both builds, each in a fresh SketchUp process on the same two files: compare.sh <base checkout> <branch checkout>
set -e
H=${0:A:h}; TOOLS=$2
hb() { (cd $TOOLS && uv run -q tools/hostkit/host_bridge.py --timeout 300 "$@") }
measure() {
  OUT=$H/$1-$2.jsonl; : > $OUT
  SES=$(hb eval 'PhComposer::Sessions.current.id' | tr -d '"')
  hb wait-for session_settled --param session=$SES --deadline 120 --json > /dev/null
  hb eval "load '$H/probe.rb'; Probe957.identity" | tee -a $OUT
  for c in foundation_interface.export_preflight windows.export_preflight Export.preflight_findings API.export_preflight Snapshot.build; do
    hb eval "Probe957.run('$c')" | tee -a $OUT
  done
}
for pair in before:$1 after:$2; do
  L=${pair%%:*}; W=${pair#*:}
  (cd $W && git rev-parse HEAD && make install | tail -1)
  hb launch $H/large-v1.skp
  measure $L large-v1
  hb swap $H/medium-v1.skp
  measure $L medium-v1
  hb quit
done
