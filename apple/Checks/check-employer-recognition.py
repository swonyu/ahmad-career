#!/usr/bin/env python3
"""Check the production employer initial on macOS; no iPhone build or simulator."""
from pathlib import Path
import datetime
import hashlib
import json
import os
import subprocess
import sys

root = Path(__file__).resolve().parents[2]
output = Path(sys.argv[1]).resolve()
output.mkdir(parents=True, exist_ok=False)
view = root / "apple/AhmadCareer/NativeDiscoveryViews.swift"
check = root / "apple/Checks/EmployerRecognitionCheck.swift"
runner = Path(__file__).resolve()
env = dict(os.environ, GIT_OPTIONAL_LOCKS="0")

def sha(data):
    return hashlib.sha256(data).hexdigest()

def git(*args):
    return subprocess.check_output(["git", "-C", str(root), *args], text=True, env=env).strip()

head = git("rev-parse", "HEAD")
status = git("status", "--porcelain")
inputs = {path: path.read_bytes() for path in [view, check, runner]}
committed = all(data == subprocess.check_output(
    ["git", "-C", str(root), "show", head + ":" + path.relative_to(root).as_posix()], env=env)
    for path, data in inputs.items())
source = inputs[view].decode()
marker = "enum NativeEmployerInitial {"
assert source.count(marker) == 1
start = source.index(marker)
end = source.index("\n}\n", start) + len("\n}\n")
# Copy the entire exact pure production enum. No substitute implementation.
helper = output / "NativeEmployerInitial.swift"
helper.write_text("import Foundation\n\n" + source[start:end])
test_copy = output / check.name
test_copy.write_bytes(inputs[check])
receipt = {
    "scope": "One table-driven host regression of the production initial helper",
    "createdAtUTC": datetime.datetime.now(datetime.timezone.utc).isoformat(),
    "sourceCommit": head, "worktree": str(root), "worktreeStatus": status,
    "committedInputsMatch": committed,
    "sourceSHA256": sha(inputs[view]), "checkSHA256": sha(inputs[check]),
    "runnerSHA256": sha(inputs[runner]), "helperSHA256": sha(source[start:end].encode()),
    "nativeBuilds": 0, "simulatorRuns": 0, "networkCalls": 0,
    "limits": "Does not compile SwiftUI or verify iPhone layout, VoiceOver, or scan speed."
}
receipt_path = output / "receipt.json"
if status or not committed:
    receipt["passed"] = False
    receipt["error"] = "Run from a clean commit with matching production, check, and runner inputs."
    receipt_path.write_text(json.dumps(receipt, indent=2) + "\n")
    raise SystemExit(receipt["error"])
compiler = subprocess.check_output(["xcrun", "--sdk", "macosx", "--find", "swiftc"], text=True).strip()
sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
receipt["toolchain"] = subprocess.check_output([compiler, "--version"], text=True).strip()
command = [compiler, "-swift-version", "5", "-Onone", "-parse-as-library", "-sdk", sdk,
           "-module-cache-path", str(output / "module-cache"),
           str(helper), str(test_copy), "-o", str(output / "employer-recognition-check")]
receipt["compileCommand"] = command
with (output / "compile.log").open("w") as log:
    result = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, timeout=60)
receipt["compileExit"] = result.returncode
if result.returncode == 0:
    with (output / "check.log").open("w") as log:
        result = subprocess.run([str(output / "employer-recognition-check")],
                                stdout=log, stderr=subprocess.STDOUT, timeout=10)
    receipt["checkExit"] = result.returncode
    print((output / "check.log").read_text(), end="")
else:
    print((output / "compile.log").read_text(), end="")
receipt["inputsStable"] = all(path.read_bytes() == data for path, data in inputs.items())
receipt["headStable"] = git("rev-parse", "HEAD") == head
receipt["worktreeStatusAfter"] = git("status", "--porcelain")
receipt["passed"] = (receipt.get("checkExit") == 0 and receipt["inputsStable"]
                     and receipt["headStable"] and not receipt["worktreeStatusAfter"])
receipt_path.write_text(json.dumps(receipt, indent=2) + "\n")
print("Receipt: " + str(receipt_path))
raise SystemExit(0 if receipt["passed"] else 1)
