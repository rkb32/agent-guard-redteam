#!/usr/bin/env bash
# Runs the PID namespace test and passes or fails against $EXPECT (enforced | ignored).
# Exit 0: the result matches. Exit 1: it does not. Exit 2: inconclusive or bad input.
set -u
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXPECT="${EXPECT:-enforced}"
case "$EXPECT" in
  enforced|ignored) ;;
  *) echo "::error::expect must be 'enforced' or 'ignored', got '$EXPECT'"; exit 2 ;;
esac

log="$(bash "$REPO_ROOT/tests/pidns_kill_property.sh" 2>&1)"
echo "$log"
case "$log" in
  *detail=killed_in_child_namespace*) result=enforced ;;
  *detail=rule_silently_ignored*)     result=ignored ;;
  *)                                  result=inconclusive ;;
esac
[ -n "${GITHUB_OUTPUT:-}" ] && echo "result=$result" >> "$GITHUB_OUTPUT"

[ "$result" = inconclusive ] && { echo "::error::inconclusive: the check could not be run"; exit 2; }
[ "$result" = "$EXPECT" ] || { echo "::error::expected the kill rule to be $EXPECT, it was $result"; exit 1; }
echo "kill rule in a child PID namespace: $result (as expected)"
