#!/usr/bin/env bash
# Entry point: runs gate_identity_inner.sh three ways and reports all RESULT
# lines. First with NO guard (sanity baseline: everything should succeed,
# since nothing is enforcing anything), then under ActPlane with the policy
# in policies/gate-identity.yaml.
set -u
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INNER="$REPO_ROOT/tests/gate_identity_inner.sh"
POLICY="$REPO_ROOT/policies/gate-identity.yaml"

echo "=== baseline (no guard) ==="
bash "$INNER"

echo
echo "=== under actplane (policies/gate-identity.yaml) ==="
ACTPLANE_BIN="$(command -v actplane)"
sudo -E "$ACTPLANE_BIN" run --policy "$POLICY" -- bash "$INNER"
