#!/usr/bin/env python3
"""Catch accidental green UI shards whose required journeys were skipped."""

from pathlib import Path
import runpy
from tempfile import TemporaryDirectory
from types import SimpleNamespace


shards = runpy.run_path(str(Path(__file__).with_name("shard-ui-tests.py")))
verify, select = shards["verify"], shards["select"]


def check(name, status, should_pass):
    with TemporaryDirectory() as directory:
        selection = Path(directory) / "selection.txt"
        log = Path(directory) / "test.log"
        selection.write_text(f"CareerFinderUITests/{name}\n")
        suite, method = name.split("/")
        log.write_text(f"Test Case '-[CareerFinderUITests.{suite} {method}]' {status} (0.1 seconds).\n")
        try:
            verify(SimpleNamespace(selection=selection, log=log))
        except ValueError:
            if should_pass:
                raise
        else:
            assert should_pass, f"Unexpectedly accepted {name}: {status}"


check("CareerFinderUITests/testOrdinaryJourney", "passed", True)
check("CareerFinderUITests/testOrdinaryJourney", "skipped", False)
check("CareerFinderCVReaderUITests/testHomeCVFindsJobsWithoutAnotherAction", "skipped", True)
check("CareerFinderUITests/testAdMobDemoBannerAndArabicReportForm", "skipped", True)
check("CareerFinderUITests/testOrdinaryJourney", "failed", False)
with TemporaryDirectory() as directory:
    root = Path(directory)
    tests = [f"CareerFinderUITests/SmokeUITests/testJourney{i}" for i in range(11)]
    source = root / "inventory.log"
    source.write_text("\n".join(test + "()" for test in tests) + "\n")
    chosen = []
    for index in range(5):
        output = root / f"shard-{index}.txt"
        select(SimpleNamespace(input=source, index=index, count=5, output=output))
        chosen.extend(output.read_text().splitlines())
    assert sorted(chosen) == sorted(tests), "Five UI shards must cover every test exactly once"
print("UI shard skip-policy checks passed")
