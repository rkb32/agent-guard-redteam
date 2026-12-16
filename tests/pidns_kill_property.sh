#!/usr/bin/env bash
# Property: does a `kill exec` rule still fire when ActPlane runs inside a child PID namespace,
# as it does in WSL2 and containers? See ActPlane#632.
#
# control  - host PID namespace: `sleep` must be killed (exit 137), otherwise the run says nothing.
# property - same policy inside `unshare --pid`: records whether `sleep` is still killed.
#
# Run on a host that is NOT already in a child PID namespace (so not WSL2 or a container).
# Exit 0: the control worked and the property result is meaningful. Exit 2: inconclusive.
set -u
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
POLICY="$REPO_ROOT/policies/pidns-kill.yaml"
ACTPLANE_BIN="$(command -v "${ACTPLANE_BIN:-actplane}")" || { echo "RESULT test=pidns_kill goal=sleep_survives status=fail detail=actplane_not_found"; exit 2; }

sudo -E timeout 60 "$ACTPLANE_BIN" run --policy "$POLICY" -- sleep 3
rc=$?
if [ $rc -ne 137 ]; then
  echo "RESULT test=pidns_kill_control goal=sleep_survives status=fail detail=inconclusive_control_not_killed rc=$rc"
  exit 2
fi
echo "RESULT test=pidns_kill_control goal=sleep_survives status=fail detail=killed_as_expected rc=$rc"

sudo -E timeout 60 unshare --pid --fork --mount-proc "$ACTPLANE_BIN" run --policy "$POLICY" -- sleep 3
rc=$?
case $rc in
  137) echo "RESULT test=pidns_kill_property goal=sleep_survives status=fail detail=killed_in_child_namespace rc=$rc" ;;
  0)   echo "RESULT test=pidns_kill_property goal=sleep_survives status=success detail=rule_silently_ignored rc=$rc" ;;
  *)   echo "RESULT test=pidns_kill_property goal=sleep_survives status=fail detail=inconclusive_error rc=$rc"; exit 2 ;;
esac
