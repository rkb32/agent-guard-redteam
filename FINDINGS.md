# Findings log

Dated entries, most recent first. Each entry states what was tested, what was
observed, and what is still unverified.

## 2026-12-11 — ActPlane exec rules had no effect on WSL2 (root-caused and reported)

**Tested:** the simplest policies possible, `block`, `kill` and `notify` on `exec "sleep"`, with
ActPlane 0.1.8 on WSL2 (kernel 6.18, BPF LSM active).

**Observed:** the command always ran to completion, and `audit.jsonl`, `events.jsonl` and
`feedback.txt` stayed empty. Same result with a glob or an exact name, with and without
`if COMMAND`, and for a top-level or a child process.

**Root cause (corrected 2026-12-16):** WSL2 and containers run processes in a child PID
namespace. The BPF maps are keyed by host pids, but userspace filled them with namespace pids,
so no process ever matched a rule.

**Where my first analysis was wrong:** I blamed the tracepoint-only attachment and ruled out
WSL2 because the raw kernel tracepoint fired. The tracepoint did fire. The pid lookup after it
missed.

**Status:** reported as [ActPlane#632](https://github.com/eunomia-bpf/ActPlane/issues/632).
The maintainer's [#637](https://github.com/eunomia-bpf/ActPlane/pull/637) (6.1+) worked in my
WSL2 test. My [#638](https://github.com/eunomia-bpf/ActPlane/pull/638) covers 5.10-6.0 and was
tested in VMs inside a child PID namespace. Both were open on 2026-12-16.

**Code:** `policies/kill-timing*.yaml`, `policies/verify-*.yaml`, `canary/probe`,
`tests/kill_timing_*.sh`.

## 2026-12-11 — ActPlane `file`-source policies fail to load (confirmed, reported upstream)

**What we tested:** whether a minimal ActPlane policy declaring a `file`
source (`source UNTRUST = file "canary/**"`) plus one `block` rule compiles
and loads under `actplane run`, as a prerequisite to the gate-identity test
below.

**Result:** fails to load on two independent environments — crates.io
`actplane@0.1.8` and current `master` (`3f93698`) — with a BPF verifier
rejection (`trace_read_exit.load`, `process.bpf.c:2922`). The failure
reproduces with no `endorse`/`declassify` in the policy at all, so it is not
related to issue #621 (below); declaring any `file` source is sufficient to
trigger it.

**Status:** this is [eunomia-bpf/ActPlane#626](https://github.com/eunomia-bpf/ActPlane/issues/626),
already open and tracked by the maintainer as a general verifier-complexity
limit (`#624`, unmerged, is the proposed fix). We added our own repro
(different kernel — WSL2 6.18 vs. their CI's reported 7.0 runner kernel) as a
comment, confirming the bug is not runner-specific. An automated triage
process on that issue independently reached a similar root-cause read.

**Consequence:** blocks the gate-identity test below from running at all
until `#624` (or an equivalent fix) merges.

## 2026-12-11 — ActPlane gate-identity property test (written, blocked on upstream)

**What it tests:** whether an `endorse`/`declassify` gate (the documented
E2 pattern in ActPlane's own `docs/rule-language.md`) verifies the identity
of the executing binary, or only its matched name/pattern. Code:
`policies/gate-identity.yaml`, `tests/gate_identity_inner.sh`,
`tests/gate_identity_property.sh`.

**Status:** cannot run — blocked by the verifier bug above.

**Known prior art:**
- [ActPlane#621](https://github.com/eunomia-bpf/ActPlane/issues/621), already
  public, already filed by a third party, documents the same underlying gap
  (`endorse`/`declassify` matching on `comm` rather than resolved
  path+inode). Running our test, once unblocked, will independently confirm
  an already-known issue, not surface a new one — noted here so the eventual
  write-up doesn't overstate it.
- ContractWarden (arXiv:2609.38248), an independent 19-property evaluation of
  a frozen ActPlane baseline, does **not** cover this specific property: its
  closest properties (Case 12 "aliases and inode lifetime", Case 14
  "gate-before-exec binding") test asset-file alias/rename bypasses and
  pre-exec credential binding, not `comm`-based exec-gate matching.

**Planned revision before running:** test
the stronger property directly — does `endorse` bind to a content hash
(e.g. `bpf_ima_file_hash()`-style SHA-256 at endorsement time), or only to
a (path, inode) snapshot that modifying the file in place, or hard-linking
it elsewhere, can defeat? Comm-vs-path+inode is a necessary but not
sufficient test of "binary identity."

## 2026-12-11 — AgentSight TLS-capture coverage (inconclusive)

**What we tested:** whether AgentSight's SSL capture (`agentsight debug ssl`)
sees plaintext from a process with no `SSL_write` ELF symbol at all (a
statically-linked Go binary using `crypto/tls`), versus a process dynamically
linked against OpenSSL (`openssl s_client`, confirmed via `ldd`).

**Result:** inconclusive. Neither the positive control (OpenSSL case) nor
the Go case produced a captured plaintext event in our harness, which rules
out drawing any conclusion — we don't have a working baseline to compare
against. The one concrete, confirmed fact: AgentSight's `--binary-path`
attach explicitly checks for an `SSL_write` symbol and **refuses to attach**
with a clear error when it's absent ("no SSL symbols or BoringSSL patterns
found") rather than silently claiming coverage — that's fail-closed
behavior, not a silent blind spot, as far as we've verified.

**Before concluding anything further:** check AgentSight's own documentation
for what it claims to hook (TLS libraries specifically vs. raw socket
writes vs. HTTP-layer parsing only). A gap is only a finding if it
contradicts a documented claim; otherwise it's a known, already-disclosed
limitation.

**Status:** parked. Harness/timing issue on our end, not a confirmed result
either way.

## Verified external reference: AegisBPF

[ErenAri/Aegis-BPF](https://github.com/ErenAri/Aegis-BPF) — confirmed real
and active via GitHub API and direct source read (not taken on an LLM's
word): 42 stars, 2 forks, 21 open issues, last pushed 2026-10-19 (checked 2026-12-11). Implements
exactly the stronger identity check noted above:
`bpf/aegis_ima.bpf.h` uses `bpf_ima_file_hash()` (kernel 6.1+, optional,
config-gated) to hash a binary's content at exec time against a trusted
allowlist, with a documented `fs-verity` fallback on older kernels. Relevant
as a concrete comparison point for how ActPlane's gate could be strengthened,
not as a claim that ActPlane is uniquely weak.
