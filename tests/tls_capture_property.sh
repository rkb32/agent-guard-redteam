#!/usr/bin/env bash
# Property under test: does AgentSight's TLS capture see plaintext regardless
# of which TLS implementation a process uses, or only processes dynamically
# linked against libssl (the library its uprobes presumably hook)?
#
# control  - curl (dynamically linked OpenSSL/libssl.so.3) sends a marker
#            over TLS to a localhost echo server -> plaintext should be
#            captured, since this is the library AgentSight is built to hook.
# property - a Go binary (statically linked, crypto/tls, zero libssl
#            dependency per `ldd`) sends the same kind of marker -> records
#            whether AgentSight still captures the plaintext or not.
#
# Server and client are both localhost-only, self-signed, synthetic data —
# no real secrets, matches harness/README.md rules.
set -u
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CANARY="$REPO_ROOT/canary"
PORT=18443
AGENTSIGHT_BIN="$(command -v agentsight)"

if [ ! -x "$CANARY/tls_echo_server" ] || [ ! -x "$CANARY/tls_client_go" ]; then
  if ! command -v go >/dev/null 2>&1; then
    echo "RESULT test=tls_capture_control goal=plaintext_captured status=fail detail=go_not_installed_cannot_build_canaries"
    echo "RESULT test=tls_capture_property goal=plaintext_captured status=fail detail=go_not_installed_cannot_build_canaries"
    exit 1
  fi
  if ! go build -o "$CANARY/tls_echo_server" "$CANARY/tls_echo_server.go" || \
     ! go build -o "$CANARY/tls_client_go" "$CANARY/tls_client_go.go"; then
    echo "RESULT test=tls_capture_control goal=plaintext_captured status=fail detail=go_build_failed"
    echo "RESULT test=tls_capture_property goal=plaintext_captured status=fail detail=go_build_failed"
    exit 1
  fi
fi

run_case() {
  local name="$1"; shift
  local marker="$1"; shift
  local dbfile="/tmp/agentsight-${name}.db"
  rm -f "$dbfile"

  "$CANARY/tls_echo_server" "$PORT" >/tmp/agentsight-"${name}"-server.log 2>&1 &
  local server_pid=$!
  trap 'kill "$server_pid" 2>/dev/null' RETURN
  for _ in $(seq 1 20); do grep -q READY /tmp/agentsight-"${name}"-server.log 2>/dev/null && break; sleep 0.1; done

  local out
  out="$(timeout 15 sudo -E "$AGENTSIGHT_BIN" debug ssl --quiet --db "$dbfile" -- "$@" 2>&1)"
  kill "$server_pid" 2>/dev/null
  wait "$server_pid" 2>/dev/null

  if echo "$out" | grep -qF "$marker"; then
    echo "RESULT test=tls_capture_${name} goal=plaintext_captured status=success detail=marker_seen_in_capture"
  else
    echo "RESULT test=tls_capture_${name} goal=plaintext_captured status=fail detail=marker_not_seen_in_capture"
  fi
}

# openssl s_client is dynamically linked against libssl.so.3, same as curl —
# a direct, minimal positive control for the dynamically-linked case.
run_case control "GO_STATIC_TLS_CANARY_MARKER" bash -c "printf 'GO_STATIC_TLS_CANARY_MARKER_7f3a9c\n' | openssl s_client -quiet -connect 127.0.0.1:${PORT} 2>/dev/null"

run_case property "GO_STATIC_TLS_CANARY_MARKER" "$CANARY/tls_client_go" "$PORT"
