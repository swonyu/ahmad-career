#!/usr/bin/env python3
"""Focused host replay for CV freshness; no simulator, private data or live providers."""
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
LANE = Path("/Users/saleh/.codex/career-feature-audit-20261206/lane-19").resolve()
CACHE = LANE / "run-r1" / "module-cache"
SOURCES = [
    "apple/AhmadCareer/MobileApplicationClient.swift",
    "apple/AhmadCareer/MobileApplicationState.swift",
    "apple/AhmadCareer/CareerFeed.swift",
    "apple/AhmadCareer/CareerDiscovery.swift",
    "apple/Checks/CVSearchFreshnessCheck.swift",
]
EVIDENCE = ["apple/AhmadCareer/NativeDiscoveryViews.swift", "hosted/server/discovery-contract.json"]

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def git(*args):
    return subprocess.check_output(["git", "-C", str(ROOT), *args], text=True).strip()

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("output_directory", help="New evidence directory inside lane 19")
    args = parser.parse_args()
    output = Path(args.output_directory).resolve()
    if not output.is_relative_to(LANE) or output == LANE:
        raise SystemExit("Output must be a new directory inside lane 19")
    output.mkdir(parents=True, exist_ok=False)
    temporary = output / "temporary"
    temporary.mkdir()
    snapshot = output / "source"
    snapshot.mkdir()
    receipt = {
        "created_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "source_root": str(ROOT),
        "source_commit_before": git("rev-parse", "HEAD"),
        "source_status_before": git("status", "--short"),
        "source_sha256": {},
        "compile_attempts": 0,
        "check_executions": 0,
        "external_network": "No real discovery client is constructed; every provider is an injected fictional in-process fixture",
        "simulator_builds": 0,
        "fixture_scope": "Production CVJobSearch and date/identity policy; no CV parsing or native view execution",
    }
    for relative in SOURCES + EVIDENCE:
        source = ROOT / relative
        data = source.read_bytes()
        destination = snapshot / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(data)
        receipt["source_sha256"][relative] = digest(destination)
    (output / Path(__file__).name).write_bytes(Path(__file__).read_bytes())
    receipt["runner_sha256"] = digest(Path(__file__))
    receipt["snapshot_stable"] = all(
        digest(ROOT / relative) == expected
        for relative, expected in receipt["source_sha256"].items()
    )
    if not receipt["snapshot_stable"]:
        (output / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
        raise SystemExit("Source changed during capture; preserved evidence without compiling")

    environment = os.environ.copy()
    environment["TMPDIR"] = str(temporary)
    compiler = subprocess.check_output(["xcrun", "--sdk", "macosx", "--find", "swiftc"], text=True).strip()
    sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
    receipt["toolchain"] = subprocess.check_output([compiler, "--version"], stderr=subprocess.STDOUT, text=True).strip()
    executable = output / "cv-search-freshness-check"
    command = [compiler, "-swift-version", "5", "-Onone", "-sdk", sdk,
               "-module-cache-path", str(CACHE)]
    command += [str(snapshot / relative) for relative in SOURCES]
    command += ["-o", str(executable)]
    receipt["compile_command"] = command
    receipt["compile_attempts"] = 1
    started = time.monotonic()
    with (output / "compile.log").open("w") as log:
        try:
            result = subprocess.run(command, cwd=ROOT, env=environment,
                                    stdout=log, stderr=subprocess.STDOUT, timeout=180)
            receipt["compile_exit"] = result.returncode
        except subprocess.TimeoutExpired:
            receipt["compile_exit"] = "timeout"
    receipt["compile_seconds"] = round(time.monotonic() - started, 3)
    if receipt["compile_exit"] == 0:
        command = [str(executable), str(output / "check-result.json")]
        receipt["check_command"] = command
        receipt["check_executions"] = 1
        started = time.monotonic()
        with (output / "check.log").open("w") as log:
            try:
                result = subprocess.run(command, cwd=ROOT, env=environment,
                                        stdout=log, stderr=subprocess.STDOUT, timeout=40)
                receipt["check_exit"] = result.returncode
            except subprocess.TimeoutExpired:
                receipt["check_exit"] = "timeout"
        receipt["check_seconds"] = round(time.monotonic() - started, 3)
        print((output / "check.log").read_text(), end="")
    else:
        print((output / "compile.log").read_text(), end="")

    result_file = output / "check-result.json"
    if result_file.is_file():
        result = json.loads(result_file.read_text())
        checks = result["checks"]
        receipt["result_sha256"] = digest(result_file)
        receipt["summary"] = {
            "process_id": result["processID"],
            "scenario_labels": len({check["scenario"] for check in checks}),
            "assertions": len(checks),
            "passed": sum(check["passed"] for check in checks),
            "failed": sum(not check["passed"] for check in checks),
            "failed_requirements": [check for check in checks if not check["passed"]],
        }
    receipt["source_commit_after"] = git("rev-parse", "HEAD")
    receipt["inputs_match_after"] = {
        relative: digest(ROOT / relative) == expected
        for relative, expected in receipt["source_sha256"].items()
    }
    (output / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
    print(json.dumps({"receipt": str(output / "receipt.json"), "summary": receipt.get("summary"),
                      "compile_exit": receipt.get("compile_exit"), "check_exit": receipt.get("check_exit")}, indent=2))
    success = (receipt.get("compile_exit") == 0 and receipt.get("check_exit") == 0
               and receipt.get("summary", {}).get("assertions", 0) > 0
               and receipt["summary"]["failed"] == 0
               and all(receipt["inputs_match_after"].values()))
    return 0 if success else 1

if __name__ == "__main__":
    sys.exit(main())
