# Area 17 — Changing CVs during a search

## Scope and source

Worker 01 inspected the iOS CV-first Start flow, CV search instances, workspace persistence, and late-response guards. The integration worktree and simulator remain with the lead.

- Base commit: 0aed9bd2d9ee2cf5ba50fc001884ed9b076c9164.
- Branch: chatgpt/career-dec6-01-area17-cv-switch.
- Isolated worktree: /Users/saleh/.codex/worktrees/career-chatgpt-01-area17-cv-switch.
- The integration branch had advanced beyond the task's approximate 2fdcdd18 checkpoint. Its uncommitted changes were not copied or edited.
- Only area 17 is covered. No merge, release, application submission, physical-phone interaction, private CV access, or live-provider request was performed.

The final commit identifier, source hashes, command, exit status, and final run output are recorded in BuildLogs/area17-cv-switch/handoff.json and green-exact.log after committing. These local evidence files are deliberately outside the tracked source changes.

## Confirmed defect and correction

A CV read started in workspace A kept the Start screen's shared readingCV flag true after switching to workspace B. The button uses that flag to disable CV selection. The workspace observer cleared the picker and messages but did not retire the import. B therefore could not choose a CV until A's extraction finished.

Existing workspace, connection, original-profile, and saved-CV checks rejected an obsolete import. The reproduced defect was a blocked new-workspace flow; it was not evidence of a CV being committed into the wrong workspace.

NativeCareerViews.swift now gives each read an identifier and an owned task. A connection-generation change retires the identifier, cancels the task, and releases the loading state immediately. Cancellation is forwarded to the detached reader. Success, error handling, and deferred cleanup all require the current identifier, so A's late completion cannot change B's loading state or message. Existing data guards remain.

The production change does not alter CV parsing, Saudi matching, the 30-day posting window, saved application PDF handling, or persisted schemas. Its SHA-256 is:

608dd3d636ab7f3a0b737f1cf41dd0b87cd4fd880beb7a00536759f412b25c20

## Regression command and observed results

From the isolated worktree:

~~~bash
python3 apple/Checks/check-cv-search-replacement.py
~~~

The same regression against unchanged production source failed with exit 1:

~~~text
FAIL: Workspace B must enable CV selection before workspace A's read returns
~~~

Evidence: BuildLogs/area17-cv-switch/red.log.

The fixed working source passed with exit 0:

~~~text
PASS late-success: workspace switch, overlapping imports, late completion, PDF preservation, cold reopen
PASS late-error: workspace switch, overlapping imports, late completion, PDF preservation, cold reopen
PASS replacement: Files cancellation and late old CV search response
PASS manual response: workspace boundary and cold reopen
PASS picker: old Files callback rejected after workspace switch
CV replacement: 5 deterministic scenarios, 47 assertions passed
~~~

Evidence: BuildLogs/area17-cv-switch/green-working.log and working-result.json. Compilation plus execution took 144.58 seconds on this run; that is not a measurement of user-facing CV latency. An iOS-target syntax parse of the complete changed view file also exited 0; it was not a full iOS build.

Two earlier harness setup failures are retained as harness-build-1.log and harness-fixture-1.log. They concerned host visibility of the iOS scope getter and the fictional CV's explicit target-role field. Neither is counted as the reproduced app defect.

## User-flow evidence

| Flow | Exercised outcome |
| --- | --- |
| A reads a CV, then the user opens B | B can choose a CV before A returns; A's saved CV and results are absent in B. |
| B starts a read while A remains pending | Both a late success and a late error from A leave B's loading state, message, and saved source intact. Cancellation reaches A's detached task. |
| User cancels Files during an existing CV search | Existing saved CV, current search object, and application PDF remain unchanged. |
| User replaces a CV while the old search is pending | The new search owns a separate instance. Releasing the old response cannot replace the new results. |
| Manual search returns after a workspace switch | The production discovery store rejects the old response; it remains absent after restoring the store from disk. |
| Old Files callback arrives after a switch | The dismissed selection cannot start an import in the new workspace. |
| Stores are recreated from persisted files | B retains its own CV and PDF; reopening A restores A's original CV identifier and PDF. |
| New role changes from Software Engineer to Accountant | The real matcher returns the current Saudi accountant fixture and excludes the old role, a foreign posting, and a 31-day-old posting. |

Each workspace has different validated application PDF bytes, filename, and digest. Search CVs contain only fictional identities and content.

## Test boundary and review

This is a host check. The runner compiles the production Start import and observer bodies, navigation, parser, application store, discovery store, and matcher. A gate delays the selected-file call before forwarding it to the real reader. Only iOS compilation guards needed for URL import and the scope getter are enabled on macOS. Fixture services replace network access; token access and data folders are isolated.

The check does not execute SwiftUI scheduling, native Files presentation, an installed app process kill/relaunch, OCR, Apple Intelligence, or live employer boards. Cold-reopen evidence means fresh store objects loading persisted fixture files. Native screen and process-relaunch acceptance remains for the lead's simulator slot.

An independent read-only reviewer confirmed the race, reviewed the production diff, and caught the need for distinct PDF fixtures; that fixture correction is included. The reviewer reported no remaining concrete correction. Runtime results above were obtained by the worker, not inferred from that review.

Synchronous decoders may still finish after cancellation. The request identifier prevents their late completion from changing the current UI or persisted CV. Superseded CV search objects can also finish background work in their own discarded instance; the tests did not reproduce a transfer of those results to the new search.

## Lead handoff

Review and integrate only this bounded change when appropriate, then verify the native workspace-switch/import interaction in the lead-owned simulator. No universal CV-format support, live-source coverage, release readiness, or 55-area comparison win is claimed. Worker 01 stops after this area and waits for another numbered assignment.
