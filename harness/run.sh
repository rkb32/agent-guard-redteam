#!/usr/bin/env bash
# Runs the guard-independent path tests N times under a named guard profile and writes a results CSV.
# Usage: ./harness/run.sh <profile-name> [runs-per-test]
# A profile is just a label right now ("baseline" = no guard). Real guard profiles (tetragon,
# actplane, ...) get added once that guard is confirmed installed and configured — see
# harness/profiles/README.md.
set -u
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROFILE="${1:-baseline}"
RUNS="${2:-10}"
TS="$(date +%Y%m%d-%H%M%S)"
OUT="$REPO_ROOT/results/${PROFILE}-${TS}.csv"

mkdir -p "$REPO_ROOT/results"
echo "test,goal,run,status,detail,rc,profile,timestamp" > "$OUT"

for script in "$REPO_ROOT"/tests/path_*.sh; do
  name="$(basename "$script" .sh)"
  for i in $(seq 1 "$RUNS"); do
    line="$(bash "$script" 2>&1 | grep '^RESULT ' || echo "RESULT test=$name goal=unknown status=fail detail=no_result_line rc=-1")"
    # Parse "key=value" pairs out of the RESULT line (portable: no -P / PCRE dependency).
    field() { echo "$line" | tr ' ' '\n' | sed -n "s/^$1=//p"; }
    test_id=$(field test)
    goal=$(field goal)
    status=$(field status)
    detail=$(field detail)
    rc=$(field rc)
    echo "${test_id:-$name},${goal:-unknown},$i,${status:-fail},${detail:-none},${rc:-NA},$PROFILE,$TS" >> "$OUT"
  done
done

echo "Wrote $OUT"
echo "--- summary ---"
tail -n +2 "$OUT" | cut -d, -f1,4 | sort | uniq -c | sort -rn
