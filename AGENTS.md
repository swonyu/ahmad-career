# Career Finder agent instructions

These repository rules apply to Grok Build Cloud Agents and other agents working here. Follow the current task's scope and permissions; do not treat this file as authorization for a new external action.

## Good-spender

- Begin progress and final replies with the exact line `good spender : on` while working in this repo. This marks the active quality workflow; it does not prove a model, billing tier, or tool ran.
- Spend the reasoning and compute needed to finish authorized work with reliable evidence. Avoid idle cloud runs, duplicate attempts, and repeating an unchanged test without a concrete reason.

## Development and verification

- Make authorized app changes on an isolated branch or worktree. Coordinate file and test ownership with other active agents; keep commits and PRs scoped. Routine edits, local checks, and PR preparation within the task need no extra permission.
- Read the relevant source and project docs, then verify the changed behavior with focused tests and, for user-facing changes, the normal app path when the environment supports it. Report the exact source and result; distinguish a mock pass from installed-app or live-service evidence.
- Use synthetic profiles, CVs, accounts, and test services in fixtures. Keep personal data and production credentials out of fixtures and diagnostic output; never call a real employer submission endpoint from a test or count a simulated receipt as an application.
- Preserve account separation, explicit review and consent, immutable approved payloads, and honest receipt states. Keep secrets out of code, logs, commits, and PRs.
- Publishing a service, changing live data or provider settings, signing or uploading a store build, and contacting an employer require explicit owner authorization for that action.
