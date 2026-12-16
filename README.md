# agent-guard-redteam

[![test](https://github.com/rkb32/agent-guard-redteam/actions/workflows/test.yml/badge.svg)](https://github.com/rkb32/agent-guard-redteam/actions/workflows/test.yml)

Tests whether runtime guards for AI coding agents actually enforce what they claim. A policy
that loads without errors can still stop nothing, so each test does the forbidden thing and
checks what really happened.

Guards tested so far: [ActPlane](https://github.com/eunomia-bpf/ActPlane) (eBPF). Tetragon,
Falco and tool-call gateways are not tested yet.

## Results

**`kill` rules silently did nothing inside a PID namespace (WSL2, containers).** A rule such as
`kill exec "sleep"` loaded cleanly, the command ran to the end, and nothing was logged. Cause:
the BPF maps were keyed by host pids while userspace filled them with namespace pids.

- Reported: [ActPlane#632](https://github.com/eunomia-bpf/ActPlane/issues/632)
- Fix for kernel 6.1+, by the maintainer: [ActPlane#637](https://github.com/eunomia-bpf/ActPlane/pull/637)
- Fix for kernel 5.10-6.0, mine: [ActPlane#638](https://github.com/eunomia-bpf/ActPlane/pull/638)

Both pull requests were open, not merged, on 2026-12-16.

Also filed from this work: [#639](https://github.com/eunomia-bpf/ActPlane/issues/639) (docs and
engine disagree on `write file` rules) and [#640](https://github.com/eunomia-bpf/ActPlane/issues/640)
(full hook profile fails to load on 5.10-6.0).

[FINDINGS.md](FINDINGS.md) has the full log, including what was inconclusive.

## Layout

| Path | Contents |
| --- | --- |
| `tests/` | One script per technique, each printing a `RESULT` line |
| `policies/` | The ActPlane policy behind each test |
| `canary/` | Harmless stand-ins: a fake secret, a "denied" tool, a TLS client and server |
| `harness/run.sh` | Repeats the path tests and writes a CSV |

## Running

Baseline with no guard. Both tests should report `status=success`:

```bash
./harness/run.sh baseline
```

Tests that need ActPlane (Linux, root, `actplane` on `PATH`). The first one reproduces the PID
namespace bug on ActPlane 0.1.8 and needs a host that is not WSL2 or a container. CI runs it.

```bash
./tests/pidns_kill_property.sh
./tests/kill_timing_property.sh
./tests/gate_identity_property.sh   # blocked upstream, see ActPlane#626
```

`./tests/tls_capture_property.sh` also needs Go, `openssl` and `agentsight`. Its result so far is
inconclusive.

## Scope

No real secrets, no real network targets, no kernel exploits, no privilege escalation. Problems
found in a tool are reported to that project.
