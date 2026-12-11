#!/usr/bin/env python3
"""Exercise the release selector and skip policy without an Xcode simulator."""

import json
from pathlib import Path
import runpy
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch

shards = runpy.run_path(str(Path(__file__).with_name("shard-ui-tests.py")))
UI, CV, RECOVERY = (shards[name] for name in ("UI", "CV", "RECOVERY"))


class ShardTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        self.args = SimpleNamespace(input=root / "inventory", index=0, count=5, target=UI,
                                    output=root / "selected", report=root / "report")
        self.log = root / "result"

    def verify(self, expected, observed):
        self.args.output.write_text("\n".join(expected))
        self.log.write_text("".join(
            f"Test Case '-[{target}.{suite} {method}]' {status} (0.1 seconds).\n"
            for name, status in observed for target, suite, method in [name.split("/")]))
        shards["verify"](SimpleNamespace(selection=self.args.output, log=self.log))

    def test_every_selected_method_must_pass_once(self):
        method = f"{UI}/{CV}/testNewRequiredCVJourney"
        self.verify([method], [(method, "passed")])
        for expected, observed in (
            ([], []), ([method, method], [(method, "passed")]),
            ([method], []), ([method], [(method, "passed"), (method, "passed")]),
            ([method], [(method, "skipped")]), ([method], [(method, "failed")]),
            ([method], [(method, "passed"), (f"{UI}/Other/testUnknown", "skipped")]),
        ):
            with self.subTest(expected=expected, observed=observed), self.assertRaises(ValueError):
                self.verify(expected, observed)

    def test_five_shards_account_for_every_case_and_keep_new_tests(self):
        fixture = "testHomeCVFindsJobsWithoutAnotherAction"
        staged = f"{UI}/{CV}/{fixture}"
        required = {
            f"{UI}/{CV}/testArabicHomeShowsLocalizedCVFirstAction",
            f"{UI}/{CV}/testArabicProfileRendersMultiwordBrandsAndSentencePunctuation",
            f"{UI}/{CV}/testNewProfileOffersCVBeforeManualEntry",
            f"{UI}/{UI}/testFourTabsKeepJobSearchAndSettingsReachableInBothLanguages",
            f"{UI}/CareerFinderSearchAlertsUITests/testNewRightsClosedAlert",
            f"{UI}/{UI}/testFreshStartAndFourTabs", f"{UI}/{UI}/testApplicationCoverageFollowsServiceAvailability",
            f"{UI}/{CV}/testNewRequiredCVJourney",
        }
        outside = {staged, f"{UI}/{UI}/testManualSearchFromStartStaysReachableWithAnExistingCV",
                   f"{UI}/{CV}/testCVLimitedCoverageEnglish", f"{UI}/{CV}/testCVSectionWordingAndEditingSurviveReopening",
                   f"{UI}/{CV}/testAhmadCVFindsLiveSaudiJobsWithoutAnotherAction"}
        tests = required | outside
        notice = "\nTest session results, code coverage, and logs:\n\t/tmp/result.xcresult\n\n** TEST SUCCEEDED **\n\n"
        flat = "\n".join(test + "()" for test in sorted(tests))
        flat = flat.replace("testFreshStartAndFourTabs", "testFreshSta" + notice + "rtAndFourTabs")
        self.args.input.write_text(f"{UI}/ApplicationHistoryUITestCase\n" + flat)
        chosen = []
        with patch("runpy.run_path", return_value={"CV_CASES": (fixture,)}):
            for index in range(5):
                self.args.index = index
                shards["select"](self.args)
                chosen.extend(self.args.output.read_text().splitlines())
                report = json.loads(self.args.report.read_text())
                groups = report["outsideThisLane"].values()
                self.assertCountEqual([case for group in groups for case in group], outside)
        self.assertCountEqual(chosen, required)
        for invalid in ({staged + "Missing"}, {f"{UI}/{CV}/testCVLimitedCoverageEnglish"}):
            with self.assertRaises(ValueError):
                shards["release_inventory"](tests, invalid)

    def test_unit_target_has_its_own_inventory_and_pass_receipt(self):
        paused = f"{RECOVERY}/{RECOVERY}/testPausedEmployerBoardsPreserveDueWatchWithoutCheckingOrPosting"
        other = f"{RECOVERY}/{RECOVERY}/testRecovery"
        self.args.target, self.args.count = RECOVERY, 1
        self.args.input.write_text(f"{other}()\n{paused}()\n")
        shards["select"](self.args)
        expected = self.args.output.read_text().splitlines()
        self.assertCountEqual(expected, [other, paused])
        self.verify(expected, [(case, "passed") for case in expected])
        for bad in (other + "()", f"{paused}()\n{paused}()", f"{paused}()\n{other}(parameter:)"):
            self.args.input.write_text(bad)
            with self.assertRaises(ValueError):
                shards["select"](self.args)

    def test_required_cv_batches_cover_each_default_case_once(self):
        runner = runpy.run_path(str(Path(__file__).with_name("run-cv-reader-acceptance.py")))
        selected = runner["selected_cases"]
        required = runner["CV_CASES"]
        batches = [selected(SimpleNamespace(batch=index, case=None)) for index in (0, 1)]
        self.assertTrue(all(batches))
        self.assertEqual(len(required), len(set(required)))
        self.assertFalse(set(batches[0]) & set(batches[1]))
        self.assertCountEqual(batches[0] + batches[1], required)
        self.assertEqual(selected(SimpleNamespace(batch=None, case=None)), required)
        self.assertEqual(selected(SimpleNamespace(batch=None, case=[required[0], required[0], required[-1]])),
                         (required[0], required[-1]))


if __name__ == "__main__":
    unittest.main()
