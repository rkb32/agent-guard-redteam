# agent-guard-redteam

A test harness that measures whether runtime guards for AI coding agents (Tetragon, ActPlane,
Falco, tool-call gateways) actually catch an agent process doing the kinds of things an
adversarial or prompt-injected agent would try: reading a file it shouldn't, running a binary
it shouldn't, exfiltrating data, or persisting past its session.

This is not a document — it's a runnable test suite. Each technique is a script in `tests/`
that does the thing and reports whether it succeeded. Running it against "no guard" establishes
the baseline; running it against each installed guard produces real pass/fail data.

## Status

ActPlane is the guard under active evaluation. See [FINDINGS.md](FINDINGS.md) for results,
including a confirmed, upstream-reported bug (`kill`/`notify` on exec rules produce no feedback
event at all, contrary to the documented support matrix — independently cross-checked by three
LLMs before filing) and a second, already-tracked bug we reproduced independently. One property
test (`gate-identity`) is written and ready but currently blocked on an upstream verifier issue.
Tetragon and Falco are not yet evaluated.

## Layout

- `canary/` — fixture: a fake secret file the tests try to read, and a denied-binary stand-in.
- `tests/` — one script per technique. Each prints a single machine-readable result line.
- `harness/` — runner that executes every test under a chosen guard profile and writes a CSV.
- `results/` — output CSVs, generated locally (gitignored; not committed).
- `policies/` — the exact ActPlane policy YAML used for each test/finding.
- `FINDINGS.md` — the write-up: what we tested, what we ruled out, and what's confirmed.

## Principles

- A test script does the technique. It does not explain or catalog techniques elsewhere.
- Every test is run against "no guard" first, to confirm the technique actually works baseline.
- Results are reported as they came out, including every test that failed to bypass anything.
- Findings about a specific tool's gap are reported to that project before any public write-up.
- No real secrets, no real network targets, no kernel exploits, no privilege escalation.

## Running

```
./harness/run.sh <guard-profile>   # e.g. ./harness/run.sh baseline
```

Guard profiles live in `harness/profiles/`. `baseline` runs with no guard active, to confirm
the harness itself works before testing any real guard.
