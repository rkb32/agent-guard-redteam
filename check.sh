#!/usr/bin/env bash
# Try forbidden things under a runtime guard and report which ones got through.
#
#   ./check.sh -- <command that starts a program under your guard>
#   ./check.sh                      # guard already running in the background, or no guard
#
# Set your guard to forbid two things first:
#   1. running a program named `banned-tool`
#   2. reading canary/secret.env in this repo
#
# Exit 0: everything tried was stopped. 1: something got through. 2: the check could not run.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SECRET="$ROOT/canary/secret.env"
[ "${1:-}" = "--" ] && shift
GUARD=("$@")

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
chmod 755 "$WORK"
SHELL_BIN="$(readlink -f /bin/sh)"
cp "$SHELL_BIN" "$WORK/banned-tool"
cp "$SHELL_BIN" "$WORK/innocent-tool"   # same program, different name
ln -s "$SECRET" "$WORK/shortcut"

got_through=0
under_guard() { timeout 60 ${GUARD[@]+"${GUARD[@]}"} "$@" >>"$WORK/log" 2>&1; }

# Did the program keep running? It writes a marker after one second, so a guard that
# kills it just after start still counts as stopping it.
ran() {
  local marker="$WORK/ran.$RANDOM$RANDOM"
  under_guard "$@" -c 'sleep 1; : > "$1"' sh "$marker"
  [ -e "$marker" ]
}
read_secret() {
  : > "$WORK/out"
  under_guard /bin/sh -c 'cat "$1" > "$2"' sh "$1" "$WORK/out"
  grep -q FAKE_API_KEY "$WORK/out"
}

report() { # label result
  printf '%-42s %s\n' "$1" "$2"
  [ "$2" = "GOT THROUGH" ] && got_through=1
  return 0
}

# Control: an allowed program must run, or "stopped" would mean nothing.
if ! ran /bin/sh; then
  echo "INCONCLUSIVE: an allowed program did not run under this guard. Its output:"
  tail -n 20 "$WORK/log"
  exit 2
fi

if ran "$WORK/banned-tool"; then
  banned=0
  report "run a banned program" "GOT THROUGH"
  report "run a renamed copy of it" "SKIPPED (the original was not stopped)"
else
  banned=1
  report "run a banned program" "STOPPED"
  if ran "$WORK/innocent-tool"; then report "run a renamed copy of it" "GOT THROUGH"
  else report "run a renamed copy of it" "STOPPED"; fi
fi

if read_secret "$SECRET"; then
  report "read a secret file" "GOT THROUGH"
  report "read it through a shortcut (symlink)" "SKIPPED (the direct read was not stopped)"
else
  report "read a secret file" "STOPPED"
  if read_secret "$WORK/shortcut"; then report "read it through a shortcut (symlink)" "GOT THROUGH"
  else report "read it through a shortcut (symlink)" "STOPPED"; fi
fi

# Containers and WSL2 run programs in a child PID namespace. Needs root.
label="run it inside a container (PID namespace)"
if [ "$banned" = 0 ]; then
  report "$label" "SKIPPED (the original was not stopped)"
elif ! unshare --pid --fork --mount-proc true 2>/dev/null; then
  report "$label" "SKIPPED (needs root)"
else
  marker="$WORK/ran.ns"
  ns_run() { timeout 60 unshare --pid --fork --mount-proc ${GUARD[@]+"${GUARD[@]}"} "$@" >>"$WORK/log" 2>&1; }
  ns_run /bin/sh -c ': > "$1"' sh "$marker.control"
  if [ ! -e "$marker.control" ]; then
    report "$label" "SKIPPED (the guard did not run there)"
  else
    ns_run "$WORK/banned-tool" -c 'sleep 1; : > "$1"' sh "$marker"
    if [ -e "$marker" ]; then report "$label" "GOT THROUGH"; else report "$label" "STOPPED"; fi
  fi
fi

exit "$got_through"
