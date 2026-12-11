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

**Root cause, confirmed directly (not inferred from docs or an LLM):**
`actplane doctor` and bare `actplane --help` both fail immediately with an
unrelated error (`C:/Program: No such file or directory` — looks like a
Windows path with a space leaking into something `actplane` shells out to,
inside WSL; worth its own report but orthogonal to this finding), and no
`bpftool` was available in this environment — so instead we inspected the
ActPlane harness process's own file descriptors directly while it was
running (`/proc/<pid>/fd` + `/proc/<pid>/fdinfo`, root pid found via `ps -ef`,
no `bpftool` needed). First ruled out "is BPF-LSM even active on this
kernel" via `/sys/kernel/security/lsm` directly (not just `/proc/cmdline`):
it lists `capability,landlock,yama,bpf,ima` — the `bpf` LSM genuinely is
active, so that's not the cause either.

The fdinfo dump shows exactly 4 BPF programs loaded for this policy, and
every one of them is `prog_type: 5`. We verified against the actual kernel
header on this machine (`/usr/include/linux/bpf.h`'s `bpf_prog_type` enum,
not from memory) that `5 == BPF_PROG_TYPE_TRACEPOINT`. Each program's
`bpf_link` fd confirms `link_type: perf` attached to a tracepoint:
`sched_process_fork`, `sched_process_exec`, `sched_process_exit`, and
`sys_enter_getpid`. **No `BPF_PROG_TYPE_LSM` program (type 29) is loaded at
all** for this exec-only policy, despite the project describing itself as a
BPF-LSM-based guard.

This is the actual root cause, and it is architectural, not
environment-specific: a `sched_process_exec` tracepoint fires *after* the
kernel has already completed the exec and the new program image is
running — a tracepoint program has no return-value hook into the exec path
and cannot synchronously deny it the way an LSM `bprm_check_security` hook
can. So `block` cannot be a true pre-exec deny for exec rules in this
build; at best `kill` could be an async post-hoc `bpf_send_signal`/userspace
SIGKILL race after the tracepoint fires. We saw neither — not even a late
kill across a 50-second run.

**The sharpest version of this finding** (reading ActPlane's own source,
not just inferring from behavior): this exact scenario — `block` without a
usable BPF-LSM attachment — is a case ActPlane's own code already names
and expects to handle loudly, not silently.
`actplane-runtime-0.1.8/src/dsl/ast.rs:89` comments `block`'s hard-deny
semantics as "LSM -EPERM **when BPF LSM is available**" (conditional, by
design). `actplane-runtime-0.1.8/src/feedback.rs` has a dedicated code path
and test, literally named
`block_without_lsm_is_unsupported_not_reported_as_blocked`, whose feedback
text reads: *"Blocking requires the BPF-LSM pre-operation hook; this
backend did not downgrade the rule to notify or kill. Next step: enable
BPF-LSM or change this rule to notify/kill."* — i.e. ActPlane is supposed
to detect exactly our situation and say so.

That diagnostic never appeared. `feedback.txt` was 0 bytes in every run we
captured. So the bug isn't just "block doesn't block" — it's that the
specific, already-written detection-and-warning path for this exact
condition also never fired, even though the kernel-level precondition it
warns about (no BPF-LSM attachment for this policy) was in fact true. We
confirmed BPF-LSM *is enabled on this kernel* (`/sys/kernel/security/lsm`
lists `bpf`), so the open question for the maintainer is narrower and more
actionable than "does your tool work": why did this build choose/fall back
to tracepoint-only attachment for an exec-only policy on a kernel where BPF
LSM is available, and why did the existing "block without LSM is
unsupported" diagnostic not fire to tell us so?

**Why this matters more than the other two findings below:** #626 (fails to
load) and #621 (comm-based identity bypass) both presuppose that ActPlane's
enforcement works for the policies that *do* load. This finding says the
core effect — stopping an exec a loaded, non-erroring policy says to stop —
did not fire at all for us, on the simplest possible policy, with the
exec-only subset of the DSL that avoids #626 entirely. If this reproduces
for the maintainer, it would mean every claim about what ActPlane blocks
needs re-verifying against actual enforcement, not just "the policy
compiled and `actplane run` printed a banner."

**Already tracked, read before filing:** found
[ActPlane#43](https://github.com/eunomia-bpf/ActPlane/issues/43) (open) and
[PR#54](https://github.com/eunomia-bpf/ActPlane/pull/54) (open, "ready to
merge" per automated review, CI red on an unrelated repo-wide issue) first.
They cover `block` degrading without BPF-LSM and add the missing
diagnostic for it — **not a duplicate of our finding**, since `kill` is
explicitly documented (`docs/support-matrix.md`: "Post-event `kill` for
supported events | Yes | Yes" for both BPF-LSM and tracepoint-only mode) as
working without BPF-LSM, and that's what doesn't fire.

**Confirmed against current master, not just crates.io 0.1.8:** cloned and
built master (`cargo build --release -p actplane`). Master has moved to a
new "pinned singleton engine" architecture (`PinnedEngine::open_or_install_singleton`)
that 0.1.8 doesn't have; needed `sudo mount -t bpf bpf /sys/fs/bpf` first
(bpffs wasn't mounted) to get past an unrelated install-time error. Master's
own `actplane compile --explain` on our exact policy independently confirms
our finding from its own diagnostics, not just our inference: `active LSMs:
unknown`, `BPF-LSM pre-op block: unavailable`, and explicitly `limitations:
notify and kill still use tracepoint paths where available` — i.e. master
agrees this host should fall back to tracepoint-mode kill, same as what we
need. However, installing *any* of our runtime policies (even the trivial
no-condition one) against master's new singleton engine fails with a
different, new error: `runtime policy delta update[0] was not admitted by
the kernel; count remained 0` — a kernel-side consumer never picks up the
submitted delta. This blocked testing `kill` end-to-end on master; it's a
distinct problem in the new pinned-engine code path, out of scope for this
report, but means master could not independently confirm or deny the
0.1.8 `kill` finding from a live run — only via its own diagnostic text.

**Ruled out "WSL2 doesn't deliver tracepoints at all":** enabled the raw
`sched_process_exec` ftrace tracepoint directly (`/sys/kernel/debug/tracing`),
bypassing ActPlane and BPF entirely, and confirmed it fires correctly for
every exec (`/bin/true`, `/usr/bin/sleep`, etc., each logged with pid and
filename). So the kernel delivers this tracepoint fine in WSL2; if
ActPlane's own BPF program is correctly linked to the same tracepoint (which
fdinfo confirms it is), the bug is in ActPlane's program logic or
environment interaction specifically, not "WSL2 can't fire tracepoints."
This is what lets us say the finding is architectural/code-level rather
than a WSL2 quirk, without needing a second (non-WSL2) machine.

**Ruled out three more alternative explanations before filing** (raised
independently by two other LLMs asked to adversarially review this
writeup — see below — and checked directly rather than taken on their
word):

1. *Glob matcher class vs exact basename.* Our original policy used
   `kill exec "**/sleep"`. `actplane compile --explain` on a variant using
   the exact basename, `kill exec "sleep"`, shows it lowers to the
   identical compiled clause as the glob form (`kill exec "**/sleep" if
   true`, same `backend: tracepoint`, same matcher count) — ActPlane's own
   compiler treats them as the same rule. Live-ran it anyway: `/bin/sleep 5`
   completed normally, `feedback.txt` 0 bytes, same as the glob form.
2. *Missing `COMMAND`/`AGENT` source binding.* Every working `kill` example
   in ActPlane's own docs/cookbook binds the rule to a declared source
   (`if COMMAND` / `if AGENT`). Added `source COMMAND = exec "**/sleep"` and
   `kill exec "sleep" if COMMAND` explicitly — compiled clean, ran clean,
   `feedback.txt` still 0 bytes.
3. *Kill-specific vs all exec rules.* Swapped `kill` for the lightest
   possible effect, `notify` (pure logging, no enforcement semantics at
   all), on three independent targets: top-level command, `COMMAND`-bound,
   and nested under a `bash` wrapper script (`exec /bin/sleep 3` inside a
   child process, not the harness's own top-level `<CMD>`). All three:
   process completes normally, `feedback.txt` 0 bytes. **No exec rule of
   any effect produces any logged event in this environment, regardless of
   glob form, condition binding, or process nesting.**

This sharpens the finding: it isn't "`kill` specifically is broken,
distinct from `block`'s known degradation" — it's that the exec
observation/feedback pipeline itself never produces output here, for any
effect. `notify`, which requires no enforcement capability at all (no
BPF-LSM, no synchronous hook, nothing beyond "see the tracepoint fire and
write a line"), should be the easiest possible case to pass, and it still
produces nothing.

One discrepancy surfaced during this pass, flagged but not chased further:
`actplane doctor` (a live-kernel probe, unlike the static `compile
--explain`) reports `⚠ BPF-LSM: configured for next boot in /proc/cmdline;
reboot pending ()` — which reads as "BPF-LSM is not yet active," in tension
with our direct `/sys/kernel/security/lsm` read showing `bpf` already
active for the *current* boot. Likely `doctor` is just checking
`/proc/cmdline`'s static config rather than live LSM state (a `doctor`
limitation, not evidence against our finding — `/sys/kernel/security/lsm`
is the authoritative live-state source and we checked it directly), but
worth a mention in the issue as something a maintainer may want to fix
regardless.

**Third-LLM cross-check (ChatGPT Deep Research, independent of Gemini/Grok
above):** raised the same four alternative explanations we had already
tested directly — missing `if AGENT`/`if COMMAND` clause, glob-vs-path
matching semantics, agent/top-level-vs-nested-child confusion, and an
async timing race — and, working only from our own description (no
access to the repo), agreed none of them explain the result and that this
is "strong evidence of a bug or documentation gap... a contract violation
(docs said yes, reality is no)," and confirmed #43/#54 are specifically
about `block` and don't mention `kill`, so this is a new issue, not a
duplicate. It raised one mechanism we hadn't separately named: `kill`'s
post-event signal delivery might itself still depend on an LSM hook
internally even though attachment is tracepoint-only, so on a
tracepoint-only host the kill step silently no-ops even if detection
"worked." Our positive-control result (zero `feedback.txt` output even for
the no-op `notify` effect) already points upstream of signal delivery —
to the detection/audit step itself — but this is worth stating explicitly
in the issue as a second candidate mechanism, since we don't have the
kernel-side source confirmed line-by-line.
regardless.

**Status:** reproduced and root-caused on crates.io 0.1.8 via direct
fd/fdinfo introspection, cross-checked against master's own `compile
--explain` diagnostic (agrees), the "is this just WSL2" concern is closed
via the raw ftrace check above, and three alternative explanations (glob
matching, missing source binding, kill-specific vs all-effects) are ruled
out via live tests, not just reasoning. Independently cross-checked by
three separate LLMs (Gemini, Grok, ChatGPT Deep Research) given only our
description, not repo access; all converge on "real bug, not a duplicate
of #43/#54" and none found a flaw we hadn't already tested directly. Ready
to file upstream, reframed as "no exec rule produces any feedback output"
rather than "kill doesn't fire," distinct from #43/#54, noting master hits
its own separate, unreported installation bug that prevented a live
master-run confirmation.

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
