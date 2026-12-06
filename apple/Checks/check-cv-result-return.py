#!/usr/bin/env python3
"""Replay result/detail task lifetimes against production CVJobSearch on macOS.

Compile the actual navigation coordinator with the production search model.
This checks task lifetime and data continuity without rendering SwiftUI.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess


def section(text, start, end):
    if text.count(start) != 1 or text.count(end) != 1:
        raise ValueError("Production view boundaries changed; review the lifecycle adapter")
    return text.split(start, 1)[1].split(end, 1)[0]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=False)
    views = root / "apple/AhmadCareer/NativeDiscoveryViews.swift"
    root_view = root / "apple/AhmadCareer/NativeCareerViews.swift"
    listing = section(views.read_text(), "struct NativeCVJobResults: View", "private struct NativeDiscoveryListingRow")
    root_source = root_view.read_text()
    navigation_start = "@MainActor\nfinal class NativeCareerNavigation: ObservableObject {"
    navigation = navigation_start + section(root_source, navigation_start, "\nprivate extension View {")
    if root_source.count("await search.start()") != 1 or "await search.start()" in listing:
        raise ValueError("Expected the navigation coordinator to own the only initial CV search task")
    row = section(views.read_text(), "private struct NativeDiscoveryListingRow", "struct NativeDiscoveryScreen: View")
    assert "NativeDiscoveryJobDetail(job: job, restored: restored, cvMatch: cvMatch, cvCity: cvCity)" in row
    assert "ForEach(results) { result in" in listing and "let job = result.job" in listing
    assert "NativeDiscoveryListingRow(job: job" in listing
    generated = output / "ProductionNavigation.swift"
    generated.write_text("import Foundation\nimport Combine\n" + navigation)
    names = ["MobileApplicationClient.swift", "MobileApplicationState.swift", "CareerFeed.swift", "CareerDiscovery.swift"]
    sources = [root / "apple/AhmadCareer" / name for name in names]
    check = root / "apple/Checks/CVResultReturnCheck.swift"
    inputs = [*sources, views, root_view, check, Path(__file__)]
    hashes = {str(path.relative_to(root)): hashlib.sha256(path.read_bytes()).hexdigest() for path in inputs}
    head = subprocess.check_output(["git", "-C", str(root), "rev-parse", "HEAD"], text=True).strip()
    compiler = subprocess.check_output(["xcrun", "--sdk", "macosx", "--find", "swiftc"], text=True).strip()
    sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
    binary = output / "cv-result-return-check"
    command = [compiler, "-swift-version", "5", "-Onone", "-parse-as-library", "-sdk", sdk,
               "-module-cache-path", str(output / "module-cache"), *map(str, sources), str(generated), str(check), "-o", str(binary)]
    built = subprocess.run(command, capture_output=True, text=True)
    (output / "compile.log").write_text(built.stdout + built.stderr)
    print("Source HEAD: " + head, flush=True)
    print("Task owner: NativeCareerNavigation", flush=True)
    if built.returncode:
        print(built.stdout + built.stderr)
        raise SystemExit(built.returncode)
    run = subprocess.run([str(binary)], capture_output=True, text=True, timeout=30)
    (output / "check.log").write_text(run.stdout + run.stderr)
    stable = all(hashlib.sha256(path.read_bytes()).hexdigest() == hashes[str(path.relative_to(root))] for path in inputs)
    receipt = {"sourceCommit": head, "sourceSHA256": hashes, "sourceStable": stable,
               "productionTaskOwner": "NativeCareerNavigation", "compileExit": built.returncode, "checkExit": run.returncode,
               "passedAssertions": len(re.findall(r"^PASS ", run.stdout, re.M)),
               "failedAssertions": len(re.findall(r"^FAIL ", run.stdout, re.M)),
               "check": "Offline macOS production navigation coordinator and CV search lifecycle",
               "simulatorRun": False, "scrollPositionVerified": False, "command": command}
    (output / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
    print(run.stdout + run.stderr)
    return run.returncode or int(not stable)


if __name__ == "__main__":
    raise SystemExit(main())
