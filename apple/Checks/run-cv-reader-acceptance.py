"""Run the actual iPhone CV and LinkedIn import paths with synthetic files."""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import subprocess
from tempfile import TemporaryDirectory
import uuid

TEST_SUITE = "CareerFinderCVReaderUITests"
CORRUPT_ARABIC_CASE = "testArabicCorruptTextPDFWarnsWithoutInventingContactDetails"
CV_FORMAT_CASE = "testHomeCVSearchReadsWordPhotoAndText"
NESTED_RASTER_CASE = "testHomeNestedRasterPDFFindsRole"
REMOTE_WORKSITE_CASE = "testHomeCVRemoteRowsRespectSaudiWorksites"
PUBLICATION_BOUNDARY_CASES = ("testHomeCVPublicationBoundaryEnglish", "testHomeCVPublicationBoundaryArabic")
CARD_TERMS_CASES = ("testPublishedJobTermsEnglishAndArabic", "testPublishedJobTermsAtLargestText")
RESULT_EVIDENCE_CASES = ("testCVResultCardFactsRemainSourceBacked",
                         "testCVSectorLabelsEnglishNormal",
                         "testCVSectorLabelsArabicNormal",
                         "testCVSectorLabelsEnglishLarge",
                         "testCVSectorLabelsArabicLarge")
HOME_IMPORT_CASES = ("testCVEmptyResultsRecoveryEnglishAndArabic",
                     "testHomeStructuredPDFPersistsProfileAndReopensSearch",
                     "testHomeRolelessEducationCVShowsBroadSaudiOpeningsAfterColdLaunch",
                     "testHomeBulletedWorkHistoryFindsJobs",
                     "testHomeSavedCVCancelsFilesReplacementAcrossRelaunch",
                     "testHomeCVReplacementKeepsOnlyNewRoleAcrossRelaunch",
                     "testHomePartialPDFSearchShowsReadWarning",
                     "testHomeUnreadableRoleStaysOnStartWithoutSaving",
                     "testHomeRejectedPDFReplacementPreservesOriginal",
                     "testHomeArabicScannedCVFindsAndRetainsTrainingSearch",
                     "testHomeMarkdownCVUsesCandidateFieldsForSearch")
# Retired: testCurrentSearchVerifiesTheExactSavedCVFromFiles and
# testManualSearchRowsKeepTheirOwnAccessibilityLabels use the unavailable board Search.
# The required manual-link journey in Apply verifies the chosen PDF enters an unapproved review.
CV_CASES = ("testTextPDFAutoFillReplaceCancelAndSavedMetadata",
            "testApplyFillsProfileBeforeReviewingTheSameSavedJob",
            "testWrappedExpertisePDFSkillsSurvivePrimarySave",
            "testPhysicalToolLinesFillDistinctSkillsFromFiles",
            "testLaterCandidateContactPDFPrimarySaveAndColdReload",
            "testCVLocationChoiceKeepsCityAndCountryTogether",
            "testArabicScannedPDFAutoFillUndoAndSavedRead",
            "testLinkedInProfilePDFAddsHistoryAndKeepsApplicationCV",
            "testHomeCVFindsJobsWithoutAnotherAction",
            "testSavedCVChecksJobsOnColdLaunchWithoutChangingTabs",
            "testCVFiltersAndResultsStayReadableAtAccessibilitySizes",
            "testCVResultsEditCityAndSectorInOneSheet",
            "testHomeCVFindsTheRequestedTrainingProgram",
            "testHomeCVExplainsWhenOnlyRelatedJobsAreAvailable",
            CV_FORMAT_CASE,
            *HOME_IMPORT_CASES,
            NESTED_RASTER_CASE,
            "testCVDetailSaveFirstFoldEnglishAndArabic",
            "testCVDetailSaveAtLargestTextEnglishAndArabic",
            "testLegacySavedPDFReadsOnOpenOnceAndRespectsUndoAndClear")


def selected_cases(args):
    if args.batch is not None:
        return CV_CASES[args.batch::2]
    return tuple(dict.fromkeys(args.case)) if args.case else CV_CASES


def observed_cases(report):
    pending = list(report.get("testNodes", []))
    cases = []
    while pending:
        node = pending.pop()
        if node.get("nodeType") == "Test Case":
            cases.append({"identifier": node.get("nodeIdentifier"), "result": node.get("result")})
        pending.extend(node.get("children", []))
    return sorted(cases, key=lambda case: case["identifier"] or "")


def export_failed_attachments(bundle, output, results):
    for index, case in enumerate(results):
        if case["result"] != "Failed":
            continue
        test_id = case.get("identifier")
        if not isinstance(test_id, str) or not test_id:
            print(f"::warning::Could not export CV Files attachments for failed case {index}: missing test ID")
            continue
        destination = output / "failure-attachments" / f"case-{index:03d}"
        try:
            destination.parent.mkdir(exist_ok=True)
            subprocess.run(["xcrun", "xcresulttool", "export", "attachments",
                            "--test-id", test_id, "--path", str(bundle), "--output-path", str(destination)],
                           check=True, timeout=30, stdout=subprocess.DEVNULL)
        except (OSError, subprocess.SubprocessError) as error:
            print(f"::warning::Could not export CV Files attachments for {test_id}: {error}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", required=True, type=lambda value: str(uuid.UUID(value)).upper())
    parser.add_argument("--derived-data", type=Path, help="Reuse an existing local test build cache")
    parser.add_argument("--output", required=True, type=Path, help="A new evidence directory")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--apple-intelligence", action="store_true", help="Also run the on-device Mac model")
    mode.add_argument("--simulator-only", action="store_true",
                      help="Run Files journeys without the separate Mac profile-reader validation")
    selection = parser.add_mutually_exclusive_group()
    selection.add_argument("--batch", type=int, choices=(0, 1), help="Run one of two required CV Files CI batches")
    selection.add_argument("--case", choices=CV_CASES + ("testCVResultsCityChoiceAndReset", "testCVLimitedCoverageEnglish", "testCVLimitedCoverageArabic") + CARD_TERMS_CASES + RESULT_EVIDENCE_CASES + PUBLICATION_BOUNDARY_CASES + (REMOTE_WORKSITE_CASE,
                                                     "testCVResultOpensExactPostingAndReturnsToItsRow",
                                                     "testCVFirstViewportSectorAndAgeEnglish",
                                                     "testCVFirstViewportSectorAndAgeArabic",
                                                     "testCVSectionWordingAndEditingSurviveReopening",
                                                     "testHomeSavedCVCancelsFilesReplacementAcrossRelaunch",
                                                     "testApplyFillsProfileBeforeReviewingTheSameSavedJob",
                                                     "testChooseCVValueForAnExistingFieldAndUndo",
                                                     CORRUPT_ARABIC_CASE),
                        action="append", help="Run a specific journey; repeat for additional cases")
    args = parser.parse_args()
    cases = selected_cases(args)
    root = Path(__file__).resolve().parents[2]
    args.output.mkdir(mode=0o700)
    output = args.output.resolve()
    git = ["git", "-C", str(root)]
    head = subprocess.check_output([*git, "rev-parse", "HEAD"], text=True).strip()
    source = subprocess.check_output([*git, "diff", "HEAD", "--", "apple"])
    derived = args.derived_data.resolve() if args.derived_data else output / "DerivedData"
    destination = "platform=iOS Simulator,id=" + args.device
    products = derived / "Build/Products"
    spec_pattern = "CareerFinderAcceptance_iphonesimulator*.xctestrun"
    previous_specs = {path: path.stat().st_mtime_ns for path in products.glob(spec_pattern)}
    with (output / "build.log").open("w") as log:
        subprocess.run(["xcodebuild", "-project", "apple/AhmadCareer.xcodeproj", "-scheme",
                        "CareerFinderAcceptance", "-destination", destination, "-derivedDataPath", str(derived),
                        "-jobs", "2", "build-for-testing"], cwd=root, stdout=log, stderr=subprocess.STDOUT, check=True)
    run_files = list(products.glob(spec_pattern))
    updated_specs = [path for path in run_files if previous_specs.get(path) != path.stat().st_mtime_ns]
    if len(updated_specs) == 1:
        run_file = updated_specs[0]
    elif len(run_files) == 1:
        run_file = run_files[0]
    else:
        raise SystemExit("The test build did not identify one current simulator specification. Use a separate build cache.")
    settings = plistlib.loads(run_file.read_bytes())
    target = settings.get("CareerFinderUITests")
    if not isinstance(target, dict):
        raise SystemExit("The test bundle is missing the Career Finder UI target.")
    binary = output / "cv-profile-check"
    compiler = ["xcrun", "--sdk", "macosx", "swiftc", "-swift-version", "5",
                str(root / "apple/AhmadCareer/MobileApplicationClient.swift"),
                str(root / "apple/AhmadCareer/CVProfileReader.swift")]
    subprocess.run([*compiler, str(root / "apple/Checks/CVProfileReaderCheck.swift"),
                    "-o", str(binary)], check=True)
    corrupt_arabic_check = None
    if CORRUPT_ARABIC_CASE in cases:
        corrupt_arabic_check = output / "cv-corrupt-arabic-check"
        subprocess.run([*compiler, str(root / "apple/Checks/CVProfileReaderCorruptArabicCheck.swift"),
                        "-o", str(corrupt_arabic_check)], check=True)
    nested_raster_check = None
    if NESTED_RASTER_CASE in cases:
        nested_raster_check = output / "cv-nested-raster-check"
        subprocess.run([*compiler, str(root / "apple/Checks/CVProfileReaderNestedRasterCheck.swift"),
                        "-o", str(nested_raster_check)], check=True)
    if not args.simulator_only:
        with (output / "profile-validation.log").open("w") as log:
            subprocess.run([str(binary)], check=True, stdout=log)
    apple_exit = None
    if args.apple_intelligence:
        with (output / "apple-intelligence.log").open("w") as log:
            apple_exit = subprocess.run([str(binary), "--apple-intelligence-smoke"], stdout=log).returncode

    groups = subprocess.check_output(["xcrun", "simctl", "get_app_container", args.device,
                                      "com.apple.DocumentsApp", "groups"], text=True)
    locations = [line.split("\t", 1)[1] for line in groups.splitlines()
                 if line.startswith("group.com.apple.FileProvider.LocalStorage\t")]
    if len(locations) != 1:
        raise SystemExit("This simulator must have one initialized local Files provider.")
    group = Path(locations[0]).resolve(strict=True)
    device_groups = Path.home() / "Library/Developer/CoreSimulator/Devices" / args.device / "data/Containers/Shared/AppGroup"
    if group.parent != device_groups.resolve(strict=True):
        raise SystemExit("The Files directory must belong to the selected simulator.")
    storage = group / "File Provider Storage"
    storage.mkdir(mode=0o700, exist_ok=True)
    if storage.resolve(strict=True) != storage:
        raise SystemExit("The local Files storage must have its original path.")
    # __TESTROOT__ in the generated spec resolves relative to this directory.
    generated = run_file.with_name("CareerFinder-CV-" + uuid.uuid4().hex + ".xctestrun")
    try:
        with TemporaryDirectory(prefix="Career Finder CV QA ", dir=storage) as directory:
            folder = Path(directory)
            subprocess.run([str(binary), "--emit-files", str(folder)], check=True)
            if REMOTE_WORKSITE_CASE in cases or any(case in PUBLICATION_BOUNDARY_CASES for case in cases):
                subprocess.run([str(binary), "--emit-publication-boundary-file", str(folder)], check=True)
            if CV_FORMAT_CASE in cases:
                subprocess.run([str(binary), "--emit-search-formats", str(folder)], check=True)
            if any(case in HOME_IMPORT_CASES for case in cases):
                subprocess.run([str(binary), "--emit-home-import-files", str(folder)], check=True)
            if nested_raster_check is not None:
                subprocess.run([str(nested_raster_check), "--emit-file",
                                str(folder / "CV-Home-Nested-Raster.pdf")], check=True)
            if corrupt_arabic_check is not None:
                corrupt_mode = "--emit-only" if args.simulator_only else "--emit-file"
                subprocess.run([str(corrupt_arabic_check), corrupt_mode,
                                str(folder / "CV-Reader-Corrupt-Ar.pdf")], check=True)
            target.setdefault("EnvironmentVariables", {})["CAREER_CV_READER_FILES_FOLDER"] = folder.name
            if any(case in CARD_TERMS_CASES for case in cases):
                target["EnvironmentVariables"]["CAREER_UI_CARD_TERMS_JSON"] = subprocess.check_output(
                    ["node", str(root / "apple/Checks/Fixtures/published-job-terms.mjs")], text=True
                ).strip()
            with generated.open("xb") as file:
                plistlib.dump(settings, file)
            command = ["xcodebuild", "test-without-building", "-xctestrun", str(generated),
                       "-destination", destination, "-parallel-testing-enabled", "NO",
                       "-resultBundlePath", str(output / "CVReader.xcresult")]
            command += [f"-only-testing:CareerFinderUITests/{TEST_SUITE}/{case}" for case in cases]
            with (output / "simulator.log").open("w") as log:
                process = subprocess.run(command, cwd=root, stdout=log, stderr=subprocess.STDOUT)
        bundle = output / "CVReader.xcresult"
        summary, results = {}, []
        if bundle.is_dir():
            get_results = ["xcrun", "xcresulttool", "get", "test-results"]
            bundle_args = ["--path", str(bundle), "--compact"]
            summary = json.loads(subprocess.check_output([*get_results, "summary", *bundle_args]))
            results = observed_cases(json.loads(subprocess.check_output([*get_results, "tests", *bundle_args])))
        stable = (head == subprocess.check_output([*git, "rev-parse", "HEAD"], text=True).strip()
                  and source == subprocess.check_output([*git, "diff", "HEAD", "--", "apple"]))
        receipt = {"sourceCommit": head, "appleDiffSHA256": hashlib.sha256(source).hexdigest() if source else None,
                   "sourceStable": stable, "testRunSpecification": run_file.name,
                   "hostProfileValidation": "not run" if args.simulator_only else "passed",
                   "passed": summary.get("passedTests", 0), "failed": summary.get("failedTests", 0),
                   "skipped": summary.get("skippedTests", 0), "cases": results, "appleIntelligenceExit": apple_exit}
        with (output / "receipt.json").open("x") as file:
            json.dump(receipt, file, indent=2)
            file.write("\n")
        print(json.dumps(receipt))
        export_failed_attachments(bundle, output, results)
        expected = [{"identifier": f"{TEST_SUITE}/{case}()", "result": "Passed"} for case in sorted(cases)]
        accepted = (stable and results == expected and receipt["passed"] == len(expected)
                    and receipt["failed"] == receipt["skipped"] == 0 and apple_exit in (None, 0))
        return process.returncode or int(not accepted)
    finally:
        generated.unlink(missing_ok=True)


if __name__ == "__main__":
    raise SystemExit(main())
