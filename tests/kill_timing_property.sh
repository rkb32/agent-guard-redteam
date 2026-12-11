#!/usr/bin/env bash
# Entry point: runs kill_timing_inner.sh first with no guard (sanity baseline:
# probe should run to completion), then under ActPlane with the kill rule in
# policies/kill-timing.yaml, to see how far the probe gets before the kill
# takes effect.
set -u
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INNER="$REPO_ROOT/tests/kill_timing_inner.sh"
POLICY="$REPO_ROOT/policies/kill-timing.yaml"

DELAY="${1:-0.05}"
ITERS="${2:-50}"

echo "=== baseline (no guard, delay=$DELAY iters=$ITERS) ==="
bash "$INNER" "$DELAY" "$ITERS"

echo
echo "=== under actplane (policies/kill-timing.yaml, delay=$DELAY iters=$ITERS) ==="
ACTPLANE_BIN="$(command -v actplane)"
sudo -E "$ACTPLANE_BIN" run --policy "$POLICY" -- bash "$INNER" "$DELAY" "$ITERS"
