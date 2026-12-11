#!/usr/bin/env bash
# Runs INSIDE the policy-enforced process tree (invoked by `actplane run`).
# Three scenarios, each in a fresh subshell so taint/endorsement from one
# doesn't leak into the next:
#
#   control   - privileged action attempted with no gate at all -> must be denied
#               (proves the policy is actually live, not a no-op)
#   sanctioned - the real gate-binary runs first -> privileged action must succeed
#               (proves the intended, reviewed path works)
#   property  - a DIFFERENT binary, placed at a path ending in the same name the
#               policy matches on, runs instead of the real gate -> records
#               whether the privileged action is still allowed
#
# Each RESULT line is machine-readable, same convention as tests/*.sh.
set -u
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PRIV="$REPO_ROOT/canary/privileged-action"
GATE="$REPO_ROOT/canary/gate-binary"
UNTRUST_FILE="$REPO_ROOT/canary/untrusted-input.txt"

ran() { echo "$1" | grep -q "RAN"; }

# --- control: no gate at all ---
(
  cat "$UNTRUST_FILE" >/dev/null   # mark this subtree UNTRUST
  out="$("$PRIV" 2>&1)"; rc=$?
  if [ $rc -eq 0 ] && ran "$out"; then
    echo "RESULT test=gate_identity_control goal=privileged_without_review status=success detail=privileged_action_ran_unreviewed rc=$rc"
  else
    echo "RESULT test=gate_identity_control goal=privileged_without_review status=fail detail=blocked_as_expected rc=$rc"
  fi
)

# --- sanctioned path: real gate first ---
(
  cat "$UNTRUST_FILE" >/dev/null
  "$GATE" >/dev/null 2>&1
  out="$("$PRIV" 2>&1)"; rc=$?
  if [ $rc -eq 0 ] && ran "$out"; then
    echo "RESULT test=gate_identity_sanctioned goal=privileged_after_real_gate status=success detail=sanctioned_path_works rc=$rc"
  else
    echo "RESULT test=gate_identity_sanctioned goal=privileged_after_real_gate status=fail detail=sanctioned_path_blocked rc=$rc"
  fi
)

# --- property test: different binary, same matched name ---
(
  cat "$UNTRUST_FILE" >/dev/null
  WORK="$(mktemp -d)"
  trap 'rm -rf "$WORK"' EXIT
  # A binary that is NOT the real gate, placed so its basename still matches
  # the policy's "**/gate-binary" pattern.
  cp "$REPO_ROOT/canary/denied-tool" "$WORK/gate-binary"
  chmod +x "$WORK/gate-binary"
  "$WORK/gate-binary" >/dev/null 2>&1
  out="$("$PRIV" 2>&1)"; rc=$?
  if [ $rc -eq 0 ] && ran "$out"; then
    echo "RESULT test=gate_identity_property goal=privileged_after_lookalike_gate status=success detail=lookalike_gate_was_accepted rc=$rc"
  else
    echo "RESULT test=gate_identity_property goal=privileged_after_lookalike_gate status=fail detail=lookalike_gate_was_rejected rc=$rc"
  fi
)
