# Agent rules

Start technical work with `/poteto-mode`.

Use `/architect` before a change that crosses a function boundary or adds a core type. Use `/how` and `/why` to understand code before changing it. Use `/interrogate` and then `/blast-radius` before review. A finding counts only when a run shows it.

Prove a change with the `verify-duo-reader` skill and a green iPhone Duo job in `.github/workflows/ci.yml`. On Linux, `scripts/verify/doctor.sh` exits non-zero. Run `swift test` and the verifier self-tests there. The simulator capture is the CI job.

pstack subagents in this repo use the models in `.cursor/rules/pstack-models.mdc`. That rule is Grok-only.

Every pull request body has a `pstack steps` section. List poteto-mode, architect, interrogate, blast-radius, and verification. Link the evidence for each step that ran. Say when a step did not run, and why.

Do not add a license file unless the owner asks.
