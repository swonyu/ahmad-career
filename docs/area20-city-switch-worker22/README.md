# Area 20: switching cities and narrowing a search

## Result

**A concrete candidate is ready for the integration lead.** It removes the CV-city-only restriction from the existing results menu and passes one focused host regression on the exact implementation commit below.

The default still shows every accepted Saudi result. A user can optionally choose a recognized city from the loaded results, switch to another city without editing the CV, and return to **All Saudi cities / كل مدن السعودية**. The selected city remains visible in the existing removable chip. Clearing only the city preserves the sector; Clear All clears both.

This is a source-and-host-tested candidate. It is not installed-app acceptance, competitor parity, a release, or a verified scorecard win. The numbered comparison was read and left unchanged.

## Exact source and ownership

| Item | Value |
|---|---|
| Requested integration baseline | `7bd0199b63d5487411640fc15d6a74cb72f9b941` |
| Tested implementation commit | `6ae8373b0085e2fece59686c7aa17968f1b7f920` |
| Branch | `chatgpt/career-dec6-22-area20-city-switch` |
| Isolated worktree | `/Users/saleh/.codex/worktrees/career-area20-city-switch-7bd0199-worker22-dec6` |
| Read-only lead checkout | `/Users/saleh/.codex/worktrees/career-competitor-integration-dec6` |
| Prior area 20 implementation, preserved | `8500fb0481f2e215072a8eb9f6a5d51b1935a6bc` |
| Prior area 20 evidence tip, preserved | `b44f0f9b9836f7c634769c7dba713274d13a800c` |
| Prior area 2 no-change audit, preserved | `7517685147b0f8e7f1e2deb78724508d5d48c04a` |

The earlier area 20 and area 2 worktrees were retained. This work started from the newly requested baseline and adapted the earlier candidate deliberately; it did not copy the old source tree over newer integration work.

Before editing, Remote Desktop Commander reported Saleh's Mac online and successfully read the requested skills, comparison, and git state. The active session identifies as **GPT 6 Astra Pro**; the application's model-picker UI was not independently captured and no model switch was attempted.

Saleh app workflow, its app gates, workstyle, voice, and repository instructions were read. The latest user direction keeps Good-spender off and prohibits Qwen. Root was the only writer of this worktree; helpers performed read-only official-source research and source review.

## Reproduced baseline gap

At `7bd0199b`, `NativeCVJobResults` stores `cityOnly: Bool`. Its only city action is conditional on `search.cvCity`, and the predicate narrows through `result.inCVCity`.

That gives a Riyadh CV two states: all accepted results or the CV's Riyadh results. It cannot express “only Jeddah,” even if Jeddah postings have already been accepted. A cityless CV has no city choice at all. The original menu/reset source and source hash are preserved in [baseline-source.json](baseline-source.json).

The host regression uses the unchanged production CV model to establish that Jeddah and Dammam are accepted for the fictional Riyadh CV. The gap therefore concerns the results control, not an absence of those fixture results. Baseline reproduction is source-level evidence; no baseline simulator interaction is claimed.

## Official public competitor evidence

Reviewed on 6 December 2026. All required official pages were accessible; no provider-access blocker was encountered.

| Source | Supported fact | Evidence limit |
|---|---|---|
| [كارير السعودية public jobs page](https://careers-ksa.com/jobs) | City filtering, distinct Saudi-city browsing links, and a clear-all action are exposed in public page content. | Public website content, not an executed native filter journey. |
| [كارير السعودية official App Store listing](https://apps.apple.com/sa/app/id6762947373) | City filtering is advertised, and the release history documents choosing multiple cities together. | Developer-published feature documentation. It does not establish the current default or runtime correctness. |
| [HRDF official Jadarat guidance](https://www.hrdf.org.sa/products-and-services/programs/individuals/other/jadarat/apply/) | City is a documented filtering criterion, available on the unsigned public job pages as well. Filtering is described near the top of job browsing. | Official guidance, not a current native screenshot or a multi-city claim. |

The useful adaptation is an explicit optional city restriction independent of the CV city, with a clear reset. This candidate selects **one city at a time**; it does not claim the competitor's full multi-select breadth. No proprietary code, text, branding, or assets were copied.

## What changed

Only three production files changed: `NativeDiscoveryViews.swift` and the English/Arabic `Localizable.strings` files.

The new `NativeCVResultCityFilter` reuses the current `SaudiJobLocation.saudiWorksites(location, country:)` and city matcher. Both choice generation and selected-city inclusion use eligible Saudi worksite segments. For example, an accepted posting with the fictional location `Jeddah, UAE / Riyadh, Saudi Arabia` can supply Riyadh; its foreign alternative cannot supply Jeddah.

The CV's city remains ranking evidence in the existing production model. That model, provider queries, eligibility rules, matching reasons, publication checks, and result ordering were not modified. The filter operates on already accepted loaded results and does not add a manual search or account step.

Known English/Arabic city aliases share canonical menu entries. Existing raw CV-city actions such as Arar remain supported. Country-only and region-only postings remain available under the Saudi-wide default rather than being guessed into a new city.

The existing native Menu, active-filter chip, 44-point control treatment, accessibility-size layout, navy/lavender styling, and glass tabs were retained. New city copy is localized. Existing UI assertions were updated for localized city values, and the earlier dedicated city-switching journey was adapted for future execution.

### Independent review disposition

The reviewer identified one additional edge: a CV field such as `Jeddah, UAE` could supply a canonical city option before that CV field was checked as a Saudi worksite. The candidate now gates its CV matcher on the existing worksite parser. The reviewer re-read the correction, and the host regression passes both the Dubai and Jeddah/UAE cases.

## Focused host regression

Executed once from the clean implementation commit:

```sh
python3 /Users/saleh/.codex/worktrees/career-area20-city-switch-7bd0199-worker22-dec6/apple/Checks/check-cv-city-controls.py
```

Exact output summary:

```text
RESULT area20 assertions=26 passed=26 failed=0 accepted=11 jeddah=4 riyadh=3
```

The regression compiles the actual production CV model and filter with the macOS Swift compiler. It uses in-memory fictional profiles, employers, and postings; no live job provider or application endpoint is called.

| Scenario | Observed host result |
|---|---|
| Fictional Riyadh CV, no city restriction | All 11 accepted Saudi fixture results remain, including Jeddah and Dammam. |
| Select Jeddah | Four accepted results remain, including bilingual/alias and multi-city evidence. |
| Switch to Riyadh | Three accepted results remain. |
| Reset city | Original ordered result identities and direct/related classifications return. |
| Cityless CV | Same broad results and recognized loaded-city choices are available. |
| Mixed foreign and Saudi locations | Only eligible Saudi segments supply city choices and matches. |
| Exclusions, country vetoes, region-only labels, and partial-word lookalikes | They do not become incorrect selected-city matches. |
| Foreign CV city fields | They do not add city choices to an empty loaded set. |

The full output is [host-result.log](host-result.log). The [host receipt](host-receipt.json) records the compile command, source commit, and hashes. All five compiled production-file hashes and both check-file hashes were verified against `6ae8373b`. The host compiler log is empty.

English and Arabic property-list lint, Python syntax checks, and git whitespace checks passed. A Swift frontend parse of the changed iOS-conditional source also passed, with a macOS-sysroot/iOS-target warning. That was syntax parsing only; it is not a native build or typecheck. Details are in [verification.json](verification.json).

## Native verification waiting for allocation

No full native build, simulator, simulator lock, or physical phone was used. No new screenshots were produced. The saved area 2 captures describe the old interface and are not presented as evidence of this candidate.

The prepared case is `testCVResultsCityChoiceAndReset`. It covers an isolated guest's fictional CV upload, the Saudi-wide default, Jeddah selection, switching to Riyadh, the all-city reset, chip removal, and city/sector reset independence in English and Arabic.

Only after the lead allocates the worker a slot, its targeted command is:

```sh
python3 /Users/saleh/.codex/worktrees/career-area20-city-switch-7bd0199-worker22-dec6/apple/Checks/run-cv-reader-acceptance.py --device ALLOCATED_SIMULATOR_UUID --output /Users/saleh/.codex/worktrees/career-area20-city-switch-7bd0199-worker22-dec6/BuildLogs/worker-22-area20-7bd/simulator --simulator-only --case testCVResultsCityChoiceAndReset
```

This command is prepared, not executed.

## Remaining limits

- The other-city suggestions use 21 app-owned canonical city labels plus the pre-existing unmatched CV-city fallback. An accepted Arar posting with a non-Arar CV still does not independently add an Arar option. It remains available in Saudi-wide results.
- This narrows already loaded results. It does not establish exhaustive Saudi vacancy coverage or fetch a new city-specific provider search.
- Selection is single-city. Multi-selection is outside this minimal candidate.
- Current iPhone build/typecheck, bilingual menu fit and interaction, long labels, VoiceOver, and Dynamic Type acceptance remain unverified until the allocated native run.
- The runtime identity was available, but the model-picker UI was not independently inspected.
- No merges, pushes, releases, applications, accounts, private CVs, paid services, Qwen, or Good-spender were used.

The integration lead should treat this as a **reviewable area 20 candidate with a passing host regression and native acceptance pending**. The existing scorecard classification remains unchanged.
