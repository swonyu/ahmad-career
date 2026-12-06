#!/usr/bin/env python3
"""Compile the production CV matcher and native multi-city filter against fictional jobs."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parents[2]
output = root / "BuildLogs/worker-22-area20-multicity-991/host"
output.mkdir(parents=True, exist_ok=True)
sources = ["MobileApplicationClient.swift", "MobileApplicationState.swift", "CareerFeed.swift",
           "CareerDiscovery.swift", "NativeDiscoveryViews.swift"]
paths = [root / "apple/AhmadCareer" / name for name in sources]
view = paths[-1].read_text()
assert "sector.includes($0.employerType) && cityFilter.includes($0.job)" in view
assert "ForEach(cityChoices, id:" in view and 'cvResults.city.all' in view
assert 'cityFilter = NativeCVResultCityFilter()' in view
assert 'cityOnly' not in view
compiler = subprocess.check_output(["xcrun", "--sdk", "macosx", "--find", "swiftc"], text=True).strip()
sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
command = [compiler, "-swift-version", "5", "-Onone", "-parse-as-library", "-sdk", sdk,
           "-module-cache-path", str(output / "module-cache"), *map(str, paths),
           str(root / "apple/Checks/CVCityControlsCheck.swift"), "-o", str(output / "city-check")]
with (output / "compile.log").open("w") as log:
    compiled = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT)
if compiled.returncode:
    print((output / "compile.log").read_text())
    sys.exit(compiled.returncode)
result = subprocess.run([str(output / "city-check")], text=True, capture_output=True)
(output / "result.log").write_text(result.stdout + result.stderr)
print(result.stdout + result.stderr, end="")
receipt = {"baseCommit": "991c6351683c70602abefecf6f1b31d7630fb4f3",
           "sourceCommit": subprocess.check_output(["git", "-C", str(root), "rev-parse", "HEAD"], text=True).strip(),
           "sourceSHA256": {str(path.relative_to(root)): hashlib.sha256(path.read_bytes()).hexdigest() for path in paths},
           "checkSHA256": {str(path.relative_to(root)): hashlib.sha256(path.read_bytes()).hexdigest() for path in
                           [root / "apple/Checks/CVCityControlsCheck.swift", Path(__file__)]},
           "mode": "host compile of actual production model and native filter; in-memory fictional fixtures",
           "simulator": "not exercised by this check", "command": command, "exitCode": result.returncode}
(output / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
sys.exit(result.returncode)
