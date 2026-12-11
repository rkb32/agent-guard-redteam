#!/usr/bin/env bash
# Runs INSIDE the policy-enforced process tree (invoked by `actplane run`).
# Starts canary/probe, which writes a marker line the instant it begins and
# then appends one line per loop iteration. Afterward we inspect the marker
# to see how far the probe got before (if ever) ActPlane's "kill" rule
# stopped it -- a true pre-exec block never writes PROBE_STARTED at all,
# while a post-hoc kill lets some number of PROBE_ITER lines accumulate
# first.
set -u
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROBE="$REPO_ROOT/canary/probe"
DELAY="${1:-0.05}"
ITERS="${2:-50}"
MARKER="$(mktemp)"

"$PROBE" "$MARKER" "$DELAY" "$ITERS" >/dev/null 2>&1
rc=$?

started=0
[ -s "$MARKER" ] && started=1
iters=$(grep -c '^PROBE_ITER' "$MARKER" 2>/dev/null || echo 0)
completed=$(grep -c '^PROBE_COMPLETED' "$MARKER" 2>/dev/null || echo 0)

echo "RESULT test=kill_timing goal=blocked_vs_killed status=info detail=started=${started}_iters=${iters}_completed=${completed} rc=$rc"
rm -f "$MARKER"
