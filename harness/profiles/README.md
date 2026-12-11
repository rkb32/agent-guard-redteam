# Guard profiles

`baseline` (no setup needed): no guard is active. Every test should succeed — this confirms the
harness and canary fixtures work before any real guard is tested.

Real profiles (tetragon, actplane, falco, mcp-gateway) get added here once that guard is:
1. actually installed and running on this machine (feasibility confirmed), and
2. configured with a policy that is the documented equivalent of "deny canary/, deny
   denied-tool, allow only localhost:9000 egress" for that guard's policy language.

Each profile will be a short script that starts/attaches the guard with its policy file, so
`harness/run.sh <profile>` can run the same test suite under it. Nothing here yet — feasibility
check for ActPlane is in progress (see root README "Status").
