# Findings log

Dated entries, most recent first. Each entry states what was tested, what was
observed, and what is still unverified — per README.md's rule: code does the
technique, this file reports results, neither does narrative "how to bypass"
writing.

## 2026-12-11 — ActPlane `block`/`kill` exec rules never take effect (confirmed, not yet reported)

**What we tested:** the most basic property an enforcement tool has — does
its primary effect (`block` or `kill`) ever actually stop anything — using
the simplest policy possible (no conditions, no labels beyond the mandatory
`source COMMAND = exec "**"` declaration):
```
rule block-probe:
  block exec "**/sleep"
  because "..."
```
Then ran the matched binary three independent ways: (1) as a bash script
canary (`canary/probe`) invoked from inside the launched process, (2) as
`/bin/sleep` invoked from inside a launched `bash -c`, and (3) as `/bin/sleep`
given directly as `actplane run`'s own top-level `<CMD>` argument — i.e. the
single most obviously-matchable exec target possible, since it's the exact
process `actplane run` itself launches.

**Result:** in all three cases the process ran to completion normally
(confirmed via exit code and, for the probe, a marker file logging every
loop iteration) — `block`/`kill` had no effect. We also tried `kill` with
an `if COMMAND` condition, `kill` with no condition, and plain `block`, all
on the same target: identical result every time. Repeated the probe test
with a 50-second total runtime (1s between iterations) specifically to rule
out "async kill mechanism, narrow timing window" — still no effect. In
every run, `.actplane/runs/run-*/{audit.jsonl,events.jsonl,feedback.txt}`
were all completely empty (zero bytes) — not even an "allowed" event was
logged, despite `source COMMAND = exec "**"` matching every exec. The only
output was `actplane run`'s own startup banner ("running pid N under
COMMAND label 0x1"), which appears to be assigned once at process launch by
`actplane run` itself, not emitted by the kernel hook per-exec.

**What this rules out:** not a shebang-script quirk (reproduced with a
native ELF, `/bin/sleep`), not a nested-child-exec tracking gap (reproduced
with the top-level launched command itself), not a kernel-level BPF-LSM
availability issue (`cat /proc/cmdline` on the WSL2 6.18 kernel confirms
`lsm=landlock,lockdown,yama,bpf` — the `bpf` LSM is active), not a timing
race for an async kill (reproduced with a 50-second window).

**What we could not confirm:** the root cause. `actplane doctor` and bare
`actplane --help` both fail immediately with an unrelated error
(`C:/Program: No such file or directory` — looks like a Windows path with a
space leaking into something `actplane` shells out to, inside WSL; worth
its own report but orthogonal to this finding) — this ruled out using
ActPlane's own self-diagnostic to confirm whether the LSM program actually
attached. No `bpftool` was available in this environment to inspect loaded
BPF links directly. So we can state **that** enforcement doesn't happen,
reproducibly and across three exec targets, but not definitively **why**
(link-attach failure, a logic bug gating the kill/block path, or something
specific to launching via `sudo -E` in WSL2 are all still open).

**Why this matters more than the other two findings below:** #626 (fails to
load) and #621 (comm-based identity bypass) both presuppose that ActPlane's
enforcement works for the policies that *do* load. This finding says the
core effect — stopping an exec a loaded, non-erroring policy says to stop —
did not fire at all for us, on the simplest possible policy, with the
exec-only subset of the DSL that avoids #626 entirely. If this reproduces
for the maintainer, it would mean every claim about what ActPlane blocks
needs re-verifying against actual enforcement, not just "the policy
compiled and `actplane run` printed a banner."

**Status:** reproduced locally, not yet filed upstream — want a second
environment (not WSL2) to rule out a WSL-specific sudo/capability quirk
before reporting, since we already hit one unrelated WSL-specific CLI bug
(`actplane doctor`) in this session that could indicate something about
this environment generally.

**Code:** `policies/kill-timing.yaml`, `policies/kill-timing-nocond.yaml`,
`policies/kill-timing-block.yaml`, `policies/kill-timing-sleep.yaml`,
`canary/probe`, `tests/kill_timing_inner.sh`, `tests/kill_timing_property.sh`.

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

**Planned revision before running:** per external review (see below), test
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
word): 42 stars, 2 forks, 21 open issues, last pushed 2026-10-19. Implements
exactly the stronger identity check noted above:
`bpf/aegis_ima.bpf.h` uses `bpf_ima_file_hash()` (kernel 6.1+, optional,
config-gated) to hash a binary's content at exec time against a trusted
allowlist, with a documented `fs-verity` fallback on older kernels. Relevant
as a concrete comparison point for how ActPlane's gate could be strengthened,
not as a claim that ActPlane is uniquely weak.
