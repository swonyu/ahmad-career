#!/usr/bin/env python3
"""Reproduce source-label bidi geometry with production Swift and actual copy resources.
Runs a macOS host executable only. Never boots, builds for, or tests a simulator.
"""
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
PRODUCTION = [
    "apple/AhmadCareer/MobileApplicationClient.swift",
    "apple/AhmadCareer/MobileApplicationState.swift",
    "apple/AhmadCareer/CareerFeed.swift",
    "apple/AhmadCareer/CareerDiscovery.swift",
    "apple/AhmadCareer/NativeCareerStore.swift",
    "apple/AhmadCareer/NativeLocalization.swift",
]
RESOURCES = [
    "apple/AhmadCareer/ar.lproj/Localizable.strings",
    "apple/AhmadCareer/en.lproj/Localizable.strings",
    "apple/AhmadCareer/NativeCopyTemplates.json",
]
CHECK = "apple/Checks/SourceLabelBidiCheck.swift"
EVIDENCE = ["apple/AhmadCareer/NativeDiscoveryViews.swift"]

def git(*args):
    return subprocess.check_output(["git", "-C", str(ROOT), *args], text=True).strip()

def sha(data):
    return hashlib.sha256(data).hexdigest()

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output_directory", help="New directory for exact source, geometry and render receipts")
    parser.add_argument("--source-commit", help="Optional git commit for production source; checker stays current")
    args = parser.parse_args()
    output = Path(args.output_directory).resolve()
    output.mkdir(parents=True, exist_ok=False)
    snapshot = output / "source"
    snapshot.mkdir()
    pin = git("rev-parse", args.source_commit + "^{commit}") if args.source_commit else None
    receipt = {
        "created_at": datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=3))).isoformat(),
        "source_root": str(ROOT), "source_commit": pin or git("rev-parse", "HEAD"),
        "source_mode": "committed snapshot" if pin else "worktree snapshot",
        "worktree_status": git("status", "--short"),
        "scope": "Exact production source-label formatters and NativeCopy; host CoreText glyph geometry",
        "limits": "Not an iPhone/SwiftUI layout, VoiceOver, live-provider or simulator acceptance test",
        "simulator_builds_or_tests": 0, "network_calls": 0,
        "source_sha256": {}, "runner_sha256": sha(Path(__file__).read_bytes()),
    }
    for relative in PRODUCTION + RESOURCES + EVIDENCE:
        data = subprocess.check_output(["git", "-C", str(ROOT), "show", pin + ":" + relative]) if pin else (ROOT / relative).read_bytes()
        target = snapshot / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
        receipt["source_sha256"][relative] = sha(data)
    test_data = (ROOT / CHECK).read_bytes()
    test = snapshot / CHECK
    test.parent.mkdir(parents=True, exist_ok=True)
    test.write_bytes(test_data)
    receipt["checker_sha256"] = sha(test_data)
    receipt["checker_path"] = CHECK

    # Only remove the iOS conditional wrapper: copy this exact Foundation-only
    # struct without translating or rewriting its implementation.
    localization = (snapshot / PRODUCTION[-1]).read_text()
    start = localization.index("struct NativeCopy {")
    end = localization.index("\n}\n", start) + len("\n}\n")
    exact_copy = localization[start:end]
    assert "func publishedPay" in exact_copy
    view = (snapshot / EVIDENCE[0]).read_text()
    credit_start = view.index("enum NativeJobSourceCredit {")
    credit_end = view.index("\n}\n", credit_start) + len("\n}\n")
    exact_credit = view[credit_start:credit_end]
    extracted = output / "NativeCopyHost.swift"
    extracted.write_text("import Foundation\n\n" + exact_copy + "\n" + exact_credit)
    receipt["native_copy_extracted_sha256"] = sha(exact_copy.encode())
    receipt["source_credit_extracted_sha256"] = sha(exact_credit.encode())
    for relative in RESOURCES:
        suffix = Path(relative).relative_to("apple/AhmadCareer")
        target = output / suffix
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes((snapshot / relative).read_bytes())

    compiler = subprocess.check_output(["xcrun", "--sdk", "macosx", "--find", "swiftc"], text=True).strip()
    sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
    receipt["toolchain"] = subprocess.check_output([compiler, "--version"], text=True).strip()
    executable = output / "source-label-bidi-check"
    command = [compiler, "-swift-version", "5", "-Onone", "-parse-as-library", "-sdk", sdk,
               "-module-cache-path", str(output / "module-cache")]
    command += [str(snapshot / relative) for relative in PRODUCTION] + [str(extracted), str(test), "-o", str(executable)]
    receipt["compile_command"] = command
    started = time.monotonic()
    with (output / "compile.log").open("w") as log:
        compiled = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, timeout=180)
    receipt["compile_seconds"] = round(time.monotonic() - started, 3)
    receipt["compile_exit"] = compiled.returncode
    if compiled.returncode == 0:
        command = [str(executable), str(output)]
        receipt["check_command"] = command
        started = time.monotonic()
        with (output / "check.log").open("w") as log:
            checked = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, timeout=30)
        receipt["check_seconds"] = round(time.monotonic() - started, 3)
        receipt["check_exit"] = checked.returncode
        if (output / "cases.json").is_file():
            cases = json.loads((output / "cases.json").read_text())
            receipt["results"] = {
                "cases": len(cases), "passed": sum(item["passed"] for item in cases),
                "failed": sum(not item["passed"] for item in cases),
            }
        print((output / "check.log").read_text(), end="")
    else:
        print((output / "compile.log").read_text()[-7000:], end="")
    receipt["snapshot_stable"] = pin is not None or all(
        sha((ROOT / relative).read_bytes()) == expected
        for relative, expected in receipt["source_sha256"].items()
    )
    receipt["checker_stable"] = sha((ROOT / CHECK).read_bytes()) == receipt["checker_sha256"]
    (output / "receipt.json").write_text(json.dumps(receipt, indent=2, ensure_ascii=False) + "\n")
    print("Receipt: " + str(output / "receipt.json"))
    return receipt.get("check_exit", receipt["compile_exit"]) or (0 if receipt["snapshot_stable"] and receipt["checker_stable"] else 2)

if __name__ == "__main__":
    sys.exit(main())
