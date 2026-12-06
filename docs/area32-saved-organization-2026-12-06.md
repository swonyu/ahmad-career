# Worker 27 · Area 32 · Saved jobs organization

## Current integration candidate

This worker change was reapplied on an isolated branch from integration commit `5c24141b` on 6 December. The canonical localization catalog kept both the current source-warning copy and all eight Saved organization keys, then regenerated the iPhone and Android string tables. The focused host check passed 121 fictional rows, eight sort/group/locale combinations and 21 saved-search cases with persisted store bytes unchanged. A complete unsigned iPhone simulator app build passed with Xcode 27.2 in separate DerivedData. Native Saved UI acceptance and a visual review remain pending; this is not yet merged or scored as a win.

## Delivery state

Isolated implementation and focused data regression are complete. Native simulator acceptance and screenshots are pending an allocated worker-owned slot. This report is not an integrated 55-area win or a release acceptance report.

- Worktree: `/Users/saleh/.codex/worktrees/career-chatgpt-27-area32-saved`
- Branch: `chatgpt/career-dec6-27-area32-saved`
- Compared integration base: `054b9fdb0aa799b474c775008f9b667db4053126`
- The implementation is the commit containing this report. The exact final hash is also recorded in the worker-27 coordination handoff.
- Lead checkout: `/Users/saleh/.codex/worktrees/career-competitor-integration-dec6`, read only throughout this task.
- Scope: area 32 only. Saudi-only, CV-first, bilingual, navy/lavender glass contract retained. No account or new search is required to organize existing Saved rows.

## Public competitor evidence

Reviewed official public documentation on 6 December 2026. These are documented capabilities, not authenticated competitor UI tests.

| Source | Relevant observation | Decision |
| --- | --- | --- |
| [Teal: Exploring the Dashboard](https://help.tealhq.com/en/articles/9524944-exploring-the-dashboard) | Documents column sorting, optional status grouping and a way to leave a stage filter. | Offer optional organization over existing records and a visible reset. |
| [Huntr: The Job Board](https://help.huntr.co/en/articles/13413245-the-job-board) | Organizes jobs into stages, recommends starting with one board and preserves archived history. | Keep setup optional and retain every existing saved record. |
| [Huntr: Activities](https://help.huntr.co/en/articles/10042702-activities) | Some stage moves assume an activity happened and log it. | Organization here is strictly a display operation; it creates no application event or status. |

Employer grouping is the small original design chosen for Career Finder. This is not a claim that these competitors document identical employer grouping. No proprietary source, text, ratings, review content or assets were copied.

## Reproduced gap

At the pinned base, `NativeSavedScreen.applicationRows` filtered by query and status, then always sorted by title, except for date precedence in Follow-ups. There was no selectable sort or group control. Existing English/Arabic text search was already implemented and is retained.

The before-source receipt and excerpt are in `BuildLogs/worker-27-area32/baseline-source.json` and `baseline-saved-screen.swift`. The receipt records source SHA-256 `aca573a01d72dcb075c5de2c70327f66d63888e6bed130efeba9672d9a23020d`. This is a source-level reproduction; no baseline simulator run is claimed.

## Small change

Saved now offers one optional organization menu with job-title and employer sorting, employer grouping, and reset. The current choices are visible on the menu row. Groups show localized counts and an explicit missing-employer label. Equal keys use the existing row ID for deterministic ordering. Grouping normalizes case, surrounding whitespace and comparison-only Arabic marks; it preserves each original row and all source text.

Application opportunities and earlier planning records remain separate. Follow-ups keeps its global date-first order and its original overdue-first explanation. The existing search, stage filters, detail links and comparison keys remain in place. Organization state is transient view state and resets when the workspace changes; no storage schema or record migration is introduced.

An independent source review found that the legacy explanation footer would repeat for every employer group. The correction displays it only after the final earlier-record group.

## Focused regression

Run from this worktree:

```sh
bash apple/Checks/check-saved-organization.sh
```

Observed output:

```text
Saved organization: 121 fictional rows, 8 sort/group/locale combinations passed
Arabic search, empty search, reset, deterministic ties and missing employers passed
Existing store bytes unchanged; record-only row, conflicting records, statuses, notes, dates and cold reopen preserved; no service or application attempts
Saved-search comparison contract: 21 cases passed
Nested typed display contract: app labels localized, source strings and payload preserved
Saved stage search: visible English and Arabic stage text matches without changing stored fields
Saved filters and empty recovery: Active, Closed, Applied and Follow-ups passed in English and Arabic
```

The check uses the actual `NativeApplicationsStore` with a disposable fictional workspace, 120 saved jobs and one retained record without a bookmark. It verifies the complete source dictionaries and unchanged persisted bytes after organization and cold reopen. No service client is permitted. Generated English/Arabic resources also pass the repository generator's consistency check.

The full log is `BuildLogs/worker-27-area32/focused-regression.log`. The first test-compilation attempt had two harness API mistakes (assigning a computed identity and reading a private storage flag); those were corrected in the check, with the initial diagnostics retained separately.

## Compile evidence and boundary

The Saved UI-test file typechecks for the installed iPhone simulator SDK. Whole-app standalone typechecking reports a compiler complexity error at `NativeDiscoveryViews.swift:1122` in the unchanged discovery screen. The exact same error is reproduced from the unmodified base commit. The whole-app check is therefore not reported as passed.

Changed application sources are checked separately using the actual compiler driver's primary-file commands, including its SwiftUI macro plugin paths and existing cached ad-framework dependencies. Final exits and source hashes are retained in the verification receipt. An earlier direct-frontend invocation omitted driver macro configuration and is retained as a failed verification attempt, not a product finding or pass.

## Simulator flow prepared, not executed

`CareerFinderSavedOrganizationUITests` is included in the existing acceptance test target. Its DEBUG-only, UUID-isolated fixture contains 120 fictional Saudi jobs and no HTTP implementation. Two cases cover English at standard text size and Arabic at Accessibility XXXL:

1. Open Saved through the normal tab and inspect the default order.
2. Select employer sorting and optional employer groups with counts.
3. Reset organization and check the date-first Follow-ups view.
4. Search for an older mixed-language saved job.
5. Relaunch and check the original manual application status.

Each test retains named screenshots and accessibility hierarchies when executed. They have not been run in this worker's session. No screenshots currently exist for this change.

The shared lease was observed under worker 06 and later worker 04. Worker 27 did not acquire, overwrite, remove or use another worker's lease. A slot request is recorded in `/Users/saleh/.codex/career-feature-audit-20261206/coordination/worker-27-area32.md` and was also raised asynchronously. The remaining input is a worker-owned simulator slot after existing owners.

## Integration notes and remaining limits

The integration head advanced during this work. Its intervening `NativeCareerViews.swift` changes were in the CV import area and its `CareerAppEnvironment.swift` changes were in another fixture. Preserve those changes when applying this bounded patch. The shared localization catalog and generated resource files may overlap other workers: merge the catalog entries deliberately and regenerate the tables.

The data check establishes preservation for the named fictional workspace. It does not establish rendered layout, native menu interaction, VoiceOver, a physical device, network-provider behavior or a release. Sorting is by existing title/employer values; no saved-date order is invented where a reliable date is absent. Grouping preferences are not persisted across relaunch.

No private CV, physical phone, Qwen, Good-spender, paid access, employer submission, merge, push or release was used. The integration lead owns combined-source review and the eventual simulator acceptance decision. No ongoing background monitoring is claimed.

## Later integration acceptance

The worker evidence above records the original handoff. The candidate was subsequently merged with the manual filters and card facts at app source commit `9d17a20ac9b187e362e585eadc1e43ec4129a03f`. The exact merged `CareerFinderAcceptance` build succeeded on an iPhone 18 Pro simulator with iOS 27.2. English Saved organization, Arabic Saved organization at Accessibility XXXL, standard bilingual filters, and largest-text bilingual filters passed **4/4**, with zero failures and zero skips. The result bundle is `/tmp/career-integration-saved-9d17.xcresult`; the independent receipt is `/Users/saleh/.codex/career-feature-audit-20261206/coordination/integration-9d17a20a-receipt.json`.

The Saved test exports include dark-mode screenshots and accessibility hierarchies. The Arabic default-control capture shows the compact organization row before the test scrolls to an older role. This is simulator acceptance, not physical-device or production evidence. Teal and Huntr still lead scorecard area 32 for documented organization breadth until a paired comparison supports a different result.
