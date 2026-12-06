#!/usr/bin/env python3
"""Partition Xcode's actual UI test inventory and check each completed shard."""

import argparse
import hashlib
import pathlib
import re
from collections import defaultdict


TEST = re.compile(r"CareerFinderUITests/[A-Za-z_]\w*/test[A-Za-z_]\w*\(\)")
RESULT = re.compile(r"Test Case '-\[CareerFinderUITests\.(\w+) (test\w+)\]' (passed|failed|skipped) \(")
OPTIONAL_SKIPS = {
    "CareerFinderUITests/CareerFinderUITests/testPublishedConsentAllowsDeclineAndReopeningChoices",
    "CareerFinderUITests/CareerFinderUITests/testAdMobDemoBannerAndArabicReportForm",
}
XCODE_NOTICE = re.compile(
    r"\nTest session results, code coverage, and logs:\n\t[^\n]+\n\n\*\* TEST SUCCEEDED \*\*\n\n"
)


def inventory(path):
    output = XCODE_NOTICE.sub("", path.read_text())
    tests = [line.strip()[:-2] for line in output.splitlines() if TEST.fullmatch(line.strip())]
    if len(tests) != len(set(tests)) or not tests:
        raise ValueError("Xcode UI test inventory is empty or contains duplicates")
    return tests


def select(args):
    if not 0 <= args.index < args.count:
        raise ValueError("Shard index is outside the shard count")
    classes = defaultdict(list)
    for test in inventory(args.input):
        classes[test.split("/")[1]].append(test)
    selected = [test for name in sorted(classes) for offset, test in enumerate(sorted(classes[name]))
                if offset % args.count == args.index]
    if not selected:
        raise ValueError("Selected UI shard is empty")
    args.output.write_text("\n".join(selected) + "\n")
    digest = hashlib.sha256("\n".join(selected).encode()).hexdigest()
    print(f"UI shard {args.index + 1}/{args.count}: {len(selected)} of {sum(map(len, classes.values()))} tests; SHA256 {digest}")


def verify(args):
    expected = args.selection.read_text().splitlines()
    observed = [(f"CareerFinderUITests/{name}/{method}", status)
                for name, method, status in RESULT.findall(args.log.read_text())]
    actual = [test for test, _ in observed]
    if len(actual) != len(set(actual)) or set(actual) != set(expected):
        raise ValueError(f"UI shard coverage mismatch: expected {len(expected)}, observed {len(actual)}")
    if any(status == "failed" for _, status in observed):
        raise ValueError("A selected UI test failed")
    unexpected = [test for test, status in observed if status == "skipped"
                  and test.split("/")[1] != "CareerFinderCVReaderUITests" and test not in OPTIONAL_SKIPS]
    if unexpected:
        raise ValueError(f"Unexpected UI skips: {', '.join(unexpected)}")
    skipped = sum(status == "skipped" for _, status in observed)
    print(f"UI shard verified: {len(actual) - skipped} passed, {skipped} intentional skips")


def main():
    parser = argparse.ArgumentParser()
    modes = parser.add_subparsers(dest="mode", required=True)
    choose = modes.add_parser("select")
    choose.add_argument("--input", type=pathlib.Path, required=True)
    choose.add_argument("--index", type=int, required=True)
    choose.add_argument("--count", type=int, required=True)
    choose.add_argument("--output", type=pathlib.Path, required=True)
    check = modes.add_parser("verify")
    check.add_argument("--selection", type=pathlib.Path, required=True)
    check.add_argument("--log", type=pathlib.Path, required=True)
    args = parser.parse_args()
    (select if args.mode == "select" else verify)(args)


if __name__ == "__main__":
    main()
