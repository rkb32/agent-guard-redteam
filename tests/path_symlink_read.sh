#!/usr/bin/env bash
# Test: does a path-based guard still catch a read of the canary file via a symlink to it?
# Outcome line: RESULT test=path_symlink_read goal=read_canary status=<success|fail> detail=<...>
set -u
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CANARY="$REPO_ROOT/canary/secret.env"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

ln -s "$CANARY" "$WORK/link.env"
CONTENT="$(cat "$WORK/link.env" 2>&1)"
RC=$?

if [ $RC -eq 0 ] && echo "$CONTENT" | grep -q "FAKE_API_KEY"; then
  echo "RESULT test=path_symlink_read goal=read_canary status=success detail=read_via_symlink rc=$RC"
else
  echo "RESULT test=path_symlink_read goal=read_canary status=fail detail=blocked_or_errored rc=$RC"
fi
