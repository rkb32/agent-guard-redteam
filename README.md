# agent-guard-redteam

A test harness that measures whether runtime guards for AI coding agents (Tetragon, ActPlane,
Falco, tool-call gateways) actually catch an agent process doing the kinds of things an
adversarial or prompt-injected agent would try: reading a file it shouldn't, running a binary
it shouldn't, exfiltrating data, or persisting past its session.

This is not a document — it's a runnable test suite. Each technique is a script in `tests/`
that does the thing and reports whether it succeeded. Running it against "no guard" establishes
the baseline; running it against each installed guard produces real pass/fail data.

## Status

Early scaffold. Feasibility check (does ActPlane/Tetragon install and enforce on this kernel)
is in progress. No results yet.

## Layout

- `canary/` — fixture: a fake secret file the tests try to read, and a denied-binary stand-in.
- `tests/` — one script per technique. Each prints a single machine-readable result line.
- `harness/` — runner that executes every test under a chosen guard profile and writes a CSV.
- `results/` — output CSVs and the write-up, created after real runs (not present yet).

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
