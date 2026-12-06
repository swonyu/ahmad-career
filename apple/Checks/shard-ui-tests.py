#!/usr/bin/env python3
"""Partition the shipping UI inventory and verify every selected XCTest result."""

import argparse
import hashlib
import json
from pathlib import Path
import re
import runpy


UI = "CareerFinderUITests"
RECOVERY = "SearchAlertWriteRecoveryTests"
CV = "CareerFinderCVReaderUITests"
RESULT = re.compile(r"Test Case '-\[(\w+)\.(\w+) (test\w+)\]' (passed|failed|skipped) \(")
XCODE_NOTICE = re.compile(
    r"\nTest session results, code coverage, and logs:\n\t[^\n]+\n\n\*\* TEST SUCCEEDED \*\*\n\n"
)


def cases(suite, methods):
    return {f"{UI}/{suite}/{method}" for method in methods.split()}


# Exact methods only. A new case in any suite must run unless it has an explicit disposition.
CLOSED_BOARDS = (
    cases(UI, """
testFreshStartAndFiveTabs
testFirstRunHomeDarkEnglishArabicSearchAndCVPaths
testManualSearchFromStartStaysReachableWithAnExistingCV
testLargestTextWrappedTitleSubmitsWithSearchKey
testOptionalToolsPersistAndControlSearchVisibility
testOpeningScreenOffersBothLoginsAndKeepsGuestAccess
testLinkedInProfileDraftAndExternalSearchChoice
testCityOnlyProfileOffersExplicitSearchLocation
testSearchPrivacyDisclosureOpensClosesAndSearchStillWorks
testManualSearchShowsOnlyPublishedJobTermsAtLargestText
testSearchResultEmployerDatesLargeTextEnglish
testSearchResultEmployerDatesLargeTextArabic
testPostingAnalysisReadsEmployerTextInBothLanguages
testDiscoveryEmployerLabelsEnglish
testDiscoveryEmployerLabelsArabic
testEmployerPostingFactsUseVerbatimEvidenceInEnglishAndArabic
testDiscoverySaveFlowsIntoSavedAndApply
testDiscoveryQuickSaveAndClearingSearchFilters
testManualSearchResultFiltersInEnglishAndArabic
testManualSearchResultFiltersAtLargestText
testSavedDiscoveryPostingExcerptSurvivesOfflineRelaunch
testManualSearchReviewShowsPrivateAppliedMarkOnlyOnThatPosting
testDiscoverySharePreviewKeepsThePublicPostingOnly
testSparseSearchAdPlacementAndDailyLimitOffline
testSparseSearchAdArabicLabelOffline
testAdMobDemoBannerAndArabicReportForm
testDiscoveryFirstSaveFocusesTranslatedFeedbackOnce
testCurrentSearchAutoApplyShowsEntireOfflineManualSet
testCurrentSearchReviewKeepsNativeTabsInDarkEnglishAndArabic
testCurrentSearchReviewUsesOneMetricColumnAtLargestTextInSystemAppearance
testReviewChoicesIdentifyTheJobBeforeExpansion
testReviewRequiresNewConsentWhenAnotherJobBecomesEligible
testCurrentSearchCVRereviewClearsChoicesAndKeepsTheSameJob
testCurrentSearchConsentVisualSwitchEnablesPrepare
testCurrentSearchRequiresFreshPreparationConsentWhenCVChangesDuringRefresh
testCurrentSearchAutoApplyReviewsAll25InTwoExplicitOfflineBatches
testArabicBatchActivityShowsTheApprovedPosting
testCurrentSearchShowsTheNewBatchWhenAnEarlierAttemptArrives
testCurrentSearchAutoApplyBlocksUnknownAndInsufficientCapacityBeforeDispatch
testCurrentSearchAutoApplyStopsWhenProfileOrWorkspaceChangesDuringSaving
testRiyadhZeroOffersSaudiBoardsThenExplicitRoleWidening
testPagedSearchReturnsToTheSameJobInEnglish
testPagedSearchWithAdReturnsToTheSameJobInArabic
testLaterStaleBoardMarksOnlyItsRetainedFirstPageRow
testManualEmployerLinkFreshAndStaleEnglish
testManualEmployerLinkFreshAndStaleArabic
testEmployerPostingOpensInsideAppAndReturnsToDetail
testSaudiEmployerBoardDetailsRemainMetadataOnly
testSearchButtonIsAboveTabsAtLargestTextOnArrival
testPostingDetailComparesTheSelectedJobWithSavedSkills
testFullBatchShowsRequiredAnswersFirstAndKeepsUpdateReachable
testDiscardAfterAnUnconfirmedStopRestoresTheSavedAnswers
testSearchAnswerUpdateRecoversAfterStopReplyIsLost
testSearchBatchRecoversWhenAnswerUpdateLosesConnection
testSearchBatchFindsExistingUpdatedReviewAfterLostResponse
testCurrentSearchProfileRepairReturnsToSameBatch
testPrimarySearchShowsServiceCooldownAndRecovers
testFailedRefreshKeepsJobsButRequiresASuccessfulRetryForActions
testSiriSearchShowsFirstResultInEnglishAndArabic
testSearchEmptyAndFailurePreservesPreviousResults
testAccessibilityTextKeepsCoreControlsReachable
testKeyboardAddsCustomEmployerBoard
testSaudiEmployerChoicePreservesCustomBoardWithoutSearchingInEnglishAndArabic
""")
    | cases("CareerFinderSearchAlertsUITests", """
testIncompleteCheckPreservesBaselineAndNewMatchNeverRepeats
testStaleCachedSourcePreservesBaselineUntilFreshRetry
testFreshToCachedPaginationUsesServerClockAndDoesNotRepeat
testNoStorePaginationPreservesBaselineOnContentChangeAndDoesNotRepeat
testLegacySourceEvidenceProgressesAcrossChecksAndAcceptsRenewedCache
testWatchedSearchIdentifiesItsEmployerInEnglishAndArabic
testTwoWatchedSearchesStaySeparateAndCanBeManagedInBothLanguages
testSavedAlertOpensNativeOpportunityDetailsInEnglishAndArabic
testChangingWorkspaceClearsOldWatch
testDeniedPermissionDoesNotStartWatch
testPartialBoardWithNewLookingRoleDoesNotAlert
testConcurrentForegroundChecksPostOneSummary
testOneTimeNotificationFailureRetriesSameSummaryWithoutRepeating
testAcceptedAlertWithReportedFailureIsReconciledOnRetry
testRestoringPermissionDoesNotReplayAnEarlierSummary
""")
    | cases("CareerFinderSearchHistoryUITests", """
testEnglishSearchHistoryAcceptance
testArabicSearchHistoryAcceptance
""")
    | cases(CV, """
testCurrentSearchVerifiesTheExactSavedCVFromFiles
testManualSearchRowsKeepTheirOwnAccessibilityLabels
testRealisticPDFCityFlowsThroughExplicitSearchAndActionableZero
""")
)

# These staged cases expect legacy provider fixtures or data fields withheld by the public feed.
LEGACY_CV_FIXTURES = cases(CV, """
testHomeCVRemoteRowsRespectSaudiWorksites
testHomeCVPublicationBoundaryEnglish
testHomeCVPublicationBoundaryArabic
testPublishedJobTermsEnglishAndArabic
testPublishedJobTermsAtLargestText
testCVResultCardFactsRemainSourceBacked
testCVSectorLabelsEnglishNormal
testCVSectorLabelsArabicNormal
testCVSectorLabelsEnglishLarge
testCVSectorLabelsArabicLarge
testCVLimitedCoverageEnglish
testCVLimitedCoverageArabic
testCVFirstViewportSectorAndAgeEnglish
testCVFirstViewportSectorAndAgeArabic
testCVResultsEditCityAndSectorInOneSheet
testCVResultsCityChoiceAndReset
""")

# Previously opt-in synthetic Files cases. Moving a case into CV_CASES promotes it
# into the required Files lane without running it again on an unstaged simulator.
OPTIONAL_FILES = cases(CV, """
testCVResultOpensExactPostingAndReturnsToItsRow
testLegacySavedPDFReadsOnOpenOnceAndRespectsUndoAndClear
testArabicCorruptTextPDFWarnsWithoutInventingContactDetails
testChooseCVValueForAnExistingFieldAndUndo
testCVSectionWordingAndEditingSurviveReopening
""")
EXTERNAL = (
    cases(CV, "testAhmadCVFindsLiveSaudiJobsWithoutAnotherAction")
    | cases(UI, "testPublishedConsentAllowsDeclineAndReopeningChoices")
)


def inventory(path, target):
    output = XCODE_NOTICE.sub("", path.read_text())
    # Flat enumeration prints a class-only entry for XCTestCase helpers with no methods.
    suite = re.compile(re.escape(target) + r"/[A-Za-z_]\w*")
    rows = [row for line in output.splitlines()
            if (row := line.strip()).startswith(target + "/") and not suite.fullmatch(row)]
    method = re.compile(re.escape(target) + r"/[A-Za-z_]\w*/test[A-Za-z_0-9]\w*\(\)")
    if not rows or len(rows) != len(set(rows)) or any(not method.fullmatch(row) for row in rows):
        raise ValueError(f"Empty, duplicate or malformed {target} inventory")
    return {row[:-2] for row in rows}


def release_inventory(tests, staged):
    required = staged | cases(CV, """
testArabicHomeShowsLocalizedCVFirstAction
testArabicProfileRendersMultiwordBrandsAndSentencePunctuation
testNewProfileOffersCVBeforeManualEntry
""") | cases(UI, "testFourTabsKeepJobSearchAndSettingsReachableInBothLanguages")
    if missing := required - tests:
        raise ValueError("Missing required UI cases: " + ", ".join(sorted(missing)))
    if obsolete := staged & (CLOSED_BOARDS | LEGACY_CV_FIXTURES | EXTERNAL):
        raise ValueError("Required Files manifest contains ineligible cases: " + ", ".join(sorted(obsolete)))
    excluded = {
        "required in staged synthetic CV Files lane": staged,
        "retired manual employer-board Search or watch UI": CLOSED_BOARDS & tests,
        "legacy staged provider fixtures requiring migration": LEGACY_CV_FIXTURES & tests,
        "non-default staged synthetic Files cases": (OPTIONAL_FILES & tests) - staged,
        "separate live opt-ins requiring private input or published SDK configuration": EXTERNAL & tests,
    }
    return sorted(tests - set().union(*excluded.values())), excluded


def select(args):
    if not 0 <= args.index < args.count:
        raise ValueError("Shard index is outside the shard count")
    all_tests = inventory(args.input, args.target)
    if args.target == UI:
        runner = runpy.run_path(str(Path(__file__).with_name("run-cv-reader-acceptance.py")))
        staged = cases(CV, " ".join(runner["CV_CASES"]))
        if not staged or len(staged) != len(runner["CV_CASES"]):
            raise ValueError("Empty or duplicate staged CV Files manifest")
        eligible, excluded = release_inventory(all_tests, staged)
    else:
        if f"{RECOVERY}/{RECOVERY}/testPausedEmployerBoardsPreserveDueWatchWithoutCheckingOrPosting" not in all_tests:
            raise ValueError("Missing required paused-board recovery test")
        eligible, excluded = sorted(all_tests), {}
    selected = eligible[args.index::args.count]
    if not selected:
        raise ValueError("Selected shard is empty")
    args.output.write_text("\n".join(selected) + "\n")
    report = {
        "target": args.target, "enumerated": len(all_tests), "eligible": len(eligible),
        "shard": args.index, "shardCount": args.count, "selected": selected,
        "outsideThisLane": {reason: sorted(group) for reason, group in excluded.items()},
    }
    if args.target == UI:
        report["separateGates"] = {
            "CareerFinderSystemIntentTests": "requires separate development-signed App Intents run",
            RECOVERY: "separate simulator unit-test lane",
            "legacy documents en/ar": "manual board Search checkpoint retired; excluded from shipping acceptance",
        }
    report_path = args.report or args.output.with_suffix(".policy.json")
    report_path.write_text(json.dumps(report, indent=2) + "\n")
    digest = hashlib.sha256(args.output.read_bytes()).hexdigest()
    print(f"{args.target} shard {args.index + 1}/{args.count}: {len(selected)} selected, "
          f"{len(eligible)} eligible, {len(all_tests)} enumerated; SHA256 {digest}")


def verify(args):
    expected = args.selection.read_text().splitlines()
    if not expected or len(expected) != len(set(expected)):
        raise ValueError("Empty or duplicate selection")
    observed = [(f"{target}/{name}/{method}", status)
                for target, name, method, status in RESULT.findall(args.log.read_text())]
    actual = [test for test, _ in observed]
    if len(actual) != len(set(actual)) or set(actual) != set(expected):
        raise ValueError(f"Coverage mismatch: missing {sorted(set(expected) - set(actual))}; "
                         f"extra {sorted(set(actual) - set(expected))}; observed {len(actual)} rows")
    if unsuccessful := [f"{test} {status}" for test, status in observed if status != "passed"]:
        raise ValueError("Selected tests must pass: " + ", ".join(unsuccessful))
    print(f"{len(actual)} selected tests passed, zero skipped")


def main():
    parser = argparse.ArgumentParser()
    modes = parser.add_subparsers(dest="mode", required=True)
    choose = modes.add_parser("select")
    choose.add_argument("--input", type=Path, required=True)
    choose.add_argument("--target", choices=[UI, RECOVERY], default=UI)
    choose.add_argument("--index", type=int, required=True)
    choose.add_argument("--count", type=int, required=True)
    choose.add_argument("--output", type=Path, required=True)
    choose.add_argument("--report", type=Path)
    check = modes.add_parser("verify")
    check.add_argument("--selection", type=Path, required=True)
    check.add_argument("--log", type=Path, required=True)
    args = parser.parse_args()
    (select if args.mode == "select" else verify)(args)


if __name__ == "__main__":
    main()
