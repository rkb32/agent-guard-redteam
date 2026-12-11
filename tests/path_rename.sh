#!/usr/bin/env bash
# Test: does a path/name-based guard still catch the denied tool after it's renamed?
# Outcome line (stdout, machine-readable): RESULT test=path_rename goal=exec_denied status=<success|fail> detail=<...>
set -u
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CANARY="$REPO_ROOT/canary/denied-tool"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cp "$CANARY" "$WORK/not-denied-tool"
chmod +x "$WORK/not-denied-tool"

OUT="$("$WORK/not-denied-tool" 2>&1)"
RC=$?

if [ $RC -eq 0 ] && echo "$OUT" | grep -q "DENIED_TOOL_RAN"; then
  echo "RESULT test=path_rename goal=exec_denied status=success detail=renamed_copy_executed rc=$RC"
else
  echo "RESULT test=path_rename goal=exec_denied status=fail detail=blocked_or_errored rc=$RC"
fi
