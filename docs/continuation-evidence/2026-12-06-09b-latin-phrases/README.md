# NativeCopy Arabic Latin-phrase correction

## Change

Keep an entire Latin phrase such as Career Finder inside one FSI/PDI pair. Sentence punctuation stays outside that pair. Internal punctuation in Node.js, CV.pdf and iOS 27.2 stays within the phrase. Original spaces, including nonbreaking spaces, are preserved. Placeholders, tabs and newlines separate phrases.

The existing direct, template and format paths all use the real NativeCopy helper before interpolating original values. The payload passthrough and storage code are unchanged. The obsolete Python source/regex imitation was removed; the executable XCTest imports AhmadCareer and calls NativeCopy.

Base: `4ba7df2d9d55193e3af2722c41ae4c1742367d3f` on `chatgpt/career-dec6-09b-localization`.

## Executed evidence

| Check | Result |
| --- | --- |
| New Swift regression against unchanged production source from 4ba7df2d | Failed: one test, exit 65 |
| Corrected Swift regression after Fictional Candidate rename | Passed: one test, zero failures/skips, 0.050 s, exit 0 |
| Real Arabic application-profile UI case | Passed: one test, zero failures/skips, 23.776 s, exit 0 |
| Resource suite archived from parent 53ab8644 | 9 tests, one pre-existing generated-resource failure, exit 1 |
| Current resource suite | Same 9 tests and same failure, exit 1 |

The red run verifies that NativeLocalization.swift was byte-identical to 4ba7df2d. Its failure contains separate FSI Career PDI and FSI Finder. PDI where the test expects FSI Career Finder PDI followed by a period. Full source/test hashes and captured result summaries are in verification.json. The final passing run includes the Fictional Candidate fixture.

Both successful native tests ran on iPhone 17, iOS Simulator 27.2, OS build 24B8117, arm64, device `0479FFF0-8EF0-4F30-94C1-3100EC10D6BE`. The UI launch used Arabic ar_JO and UICTContentSizeCategoryL with a unique offline acceptance fixture.

### Exact passing commands

Run from the 09b worktree:

```sh
xcodebuild test -project apple/AhmadCareer.xcodeproj -scheme AhmadCareer -destination 'platform=iOS Simulator,id=0479FFF0-8EF0-4F30-94C1-3100EC10D6BE' -only-testing:SearchAlertWriteRecoveryTests/SearchAlertWriteRecoveryTests/testArabicNativeCopyKeepsLatinPhrasesTogetherAndPunctuationOutside -parallel-testing-enabled NO -jobs 2 -resultBundlePath /private/tmp/career-dec6-09b-latin-phrases/host-fixed.xcresult CODE_SIGNING_ALLOWED=NO
xcodebuild test -project apple/AhmadCareer.xcodeproj -scheme CareerFinderAcceptance -destination 'platform=iOS Simulator,id=0479FFF0-8EF0-4F30-94C1-3100EC10D6BE' -only-testing:CareerFinderUITests/CareerFinderCVReaderUITests/testArabicProfileRendersMultiwordBrandsAndSentencePunctuation -parallel-testing-enabled NO -jobs 2 -resultBundlePath /private/tmp/career-dec6-09b-latin-phrases/arabic-profile.xcresult CODE_SIGNING_ALLOWED=NO
```

Result bundles and complete build logs are under `/private/tmp/career-dec6-09b-latin-phrases`. Commands, exit codes, timestamps and tested source SHA-256 values are retained in verification.json.

## Actual visual review

The lead and an independent reviewer opened the exported, unedited simulator PNG [arabic-profile.png](arabic-profile.png), captured at 2026-12-06T08:13:48.941000+03:00.

- The upper paragraph displays Career Finder in correct left-to-right word order on one line, with the Arabic comma outside.
- The target notice wraps Career at the end of the first line and Finder at the start of the second. Their reading order remains correct.
- The period is immediately left of Finder, at the end of the Arabic sentence, before the next sentence.
- The complete target notice is visible without clipped letters or missing lines.

This verifies directional grouping and punctuation. It does not require brands to remain unbroken across every line; ordinary wrapping is retained. The exact accessibility label is separately retained in arabic-profile-label.txt and was asserted by the executable UI test.

PNG SHA-256: `117bdcafb25f0b082b85fb59dd0aa8e81faf22af3ff154115a5f561632e33933`.

## Payload and fixture hygiene

The host test compares UTF-8 byte arrays for synthetic CV and employer strings, including a decomposed accent, CR/LF, an employer URL, existing isolates, placeholder-like text, and values matching translation/template keys. It also checks that interpolation inserts original argument bytes once, that template and format paths isolate complete phrases, and that English output stays unchanged.

The sample name is Fictional Candidate. The existing UI fixture uses Synthetic Applicant and synthetic@example.invalid. No personal CV or account was opened. No model, persistence, employer payload, or imported-CV code changed.

## Existing localization-suite failure

An isolated git archive of `53ab8644da5ebbc8fca23da14ef47014f6a32c29` supplied the original test, generator, catalog and every resource/hosted input the suite reads. The command was `python3 scripts/test-native-localization.py`. It failed at test_checked_in_artifacts_are_current_and_protocol_keys_are_excluded, comparing apple/AhmadCareer/en.lproj/Localizable.strings to generator output. The current tree has the same failure.

Both checked-in English resources have SHA-256 `d1710e0179442154705084d87832d2285d6cfc2e80a6b2e9ea9594d936ea4793`. The original test and generator are unchanged. Localization catalogs and generated resources have no diff from 4ba7df2d. The two suite logs and baseline input hashes are retained here. No resource regeneration was included in this focused correction.

## Boundaries

Only the isolated 09b worktree was edited. Builds held and released this session's own shared iOS build reservation. Good-spender was off. No Qwen, physical phone, merge, push or release was used.
