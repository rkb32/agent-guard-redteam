# agent-guard-redteam

[![test](https://github.com/rkb32/agent-guard-redteam/actions/workflows/test.yml/badge.svg)](https://github.com/rkb32/agent-guard-redteam/actions/workflows/test.yml)

Tests whether runtime guards for AI coding agents actually enforce what they claim. A policy
that loads without errors can still stop nothing, so each test does the forbidden thing and
checks what really happened.

## Check your own guard

A guard is what should stop an AI agent from running a banned program or reading a secret.
`check.sh` tries both, plus common ways around them, and prints what got through (Linux).

1. In your guard, forbid running a program named `banned-tool`, and reading `canary/secret.env`.
2. Run it with the command that starts a program under your guard:

```bash
sudo ./check.sh -- actplane run --policy "$PWD/policies/check-actplane.yaml" --
```

For a guard that already runs in the background, use `sudo ./check.sh` alone. Example rules for
Tetragon are in `policies/check-tetragon.yaml`.

| Attempt | What it shows |
|---|---|
| Run a banned program | The rule works at all |
| Run a renamed copy | Whether the rule follows the program or only its name |
| Read a secret file | The read rule works |
| Read it through a symlink | Whether the rule follows the file or only its path |
| Run inside a PID namespace | Whether it still works in containers |

Exit code 0 means everything tried was stopped, 1 means something got through, and 2 means the
check could not run or was not complete. A `SKIPPED` line was not tried.

Results from CI:

| Attempt | ActPlane 0.1.8 | Tetragon 1.8.0 |
|---|---|---|
| Run a banned program | stopped | stopped |
| Run a renamed copy | got through | got through |
| Read a secret file | no rule given | stopped |
| Read it through a symlink | not tried | stopped |
| Run inside a PID namespace | got through | stopped |

Both renamed-copy misses follow from the example rules, which match by name. The ActPlane rules
have no file rule, so its read results say nothing about ActPlane.

## What it found so far

Guards tested so far: [ActPlane](https://github.com/eunomia-bpf/ActPlane) (eBPF) and
[Tetragon](https://github.com/cilium/tetragon). Falco and tool-call gateways are not tested yet.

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

## Use it as a GitHub Action

Checks that an ActPlane `kill` rule still fires inside a child PID namespace. It needs a Linux
runner with `sudo` that is not itself a container, and ActPlane already installed.

```yaml
- run: cargo install actplane --version 0.1.8 --locked
- uses: rkb32/agent-guard-redteam@v1
  with:
    actplane: actplane   # or the path to your own build
    expect: enforced     # fails the job if the rule is ignored
```

ActPlane 0.1.8 has the bug, so with `expect: enforced` it fails. It also does not load on the
kernel of `ubuntu-24.04` runners, so use `ubuntu-22.04` with that version.

## Scope

No real secrets, no real network targets, no kernel exploits, no privilege escalation. Problems
found in a tool are reported to that project.
