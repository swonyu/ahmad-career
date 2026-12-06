#!/usr/bin/env python3
"""Area 23: production Swift CV search with fictional responses; no simulator or network."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import time

ROOT = Path(__file__).resolve().parents[2]
SOURCES = [
    "apple/AhmadCareer/MobileApplicationClient.swift",
    "apple/AhmadCareer/MobileApplicationState.swift",
    "apple/AhmadCareer/CareerFeed.swift",
    "apple/AhmadCareer/CareerDiscovery.swift",
    "apple/Checks/RemoteSaudiWorksiteCheck.swift",
]
EVIDENCE = ["apple/AhmadCareer/NativeDiscoveryViews.swift", "apple/AhmadCareer/NativeLocalization.swift",
            "apple/AhmadCareer/en.lproj/Localizable.strings", "apple/AhmadCareer/ar.lproj/Localizable.strings"]
def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", help="New receipt directory")
    args = parser.parse_args()
    output = Path(args.output).resolve()
    output.mkdir(parents=True, exist_ok=False)
    snapshot = output / "source"
    hashes = {}
    for name in SOURCES + EVIDENCE:
        destination = snapshot / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / name, destination)
        hashes[name] = sha(destination)
    shutil.copy2(__file__, output / Path(__file__).name)
    receipt = {
        "area": 23, "createdAtUTC": datetime.now(timezone.utc).isoformat(),
        "sourceCommit": subprocess.check_output(["git", "-C", str(ROOT), "rev-parse", "HEAD"], text=True).strip(),
        "sourceStatus": subprocess.check_output(["git", "-C", str(ROOT), "status", "--short"], text=True).strip(),
        "sourceHashes": hashes, "runnerSHA256": sha(Path(__file__)),
        "simulatorBuilds": 0, "network": "Injected fictional service and direct-board responses only",
        "scope": "Actual production CVJobSearch, geography, matching and preserved posting fields; no native UI execution",
    }
    sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
    compiler = subprocess.check_output(["xcrun", "--sdk", "macosx", "--find", "swiftc"], text=True).strip()
    receipt["toolchain"] = subprocess.check_output([compiler, "--version"], text=True).strip()
    command = [compiler, "-swift-version", "5", "-Onone", "-sdk", sdk,
               "-module-cache-path", str(output / "module-cache"),
               *[str(snapshot / name) for name in SOURCES], "-o", str(output / "remote-saudi-check")]
    receipt["compileCommand"] = command
    receipt["testCommand"] = [str(output / "remote-saudi-check"), str(output / "result.json")]
    for step, command, timeout in [("compile", command, 180), ("test", receipt["testCommand"], 40)]:
        started = time.monotonic()
        with (output / (step + ".log")).open("w") as log:
            try:
                receipt[step + "Exit"] = subprocess.run(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT,
                                                        timeout=timeout).returncode
            except subprocess.TimeoutExpired:
                receipt[step + "Exit"] = "timeout"
        receipt[step + "Seconds"] = round(time.monotonic() - started, 3)
        if receipt[step + "Exit"] != 0:
            break
    receipt["sourceStable"] = all(sha(ROOT / name) == value for name, value in hashes.items())
    if (output / "result.json").exists():
        result = json.loads((output / "result.json").read_text())
        receipt["caseCount"] = result["caseCount"]
        receipt["failed"] = result["failed"]
        receipt["resultSHA256"] = sha(output / "result.json")
    (output / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
    print((output / ("test.log" if "testExit" in receipt else "compile.log")).read_text())
    print(json.dumps({key: receipt.get(key) for key in ["sourceCommit", "compileExit", "testExit", "caseCount", "failed", "sourceStable"]}))
    return 0 if receipt.get("testExit") == 0 and receipt["sourceStable"] else 1

if __name__ == "__main__":
    raise SystemExit(main())
