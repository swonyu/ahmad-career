#!/usr/bin/env python3
"""Run the real employer classifier against fictional, offline regression cases."""
from pathlib import Path
import argparse
import datetime
import hashlib
import json
import os
import signal
import subprocess
import sys
import time

parser = argparse.ArgumentParser()
parser.add_argument("--output", required=True)
parser.add_argument("--module-cache", help="Optional existing, caller-owned Swift module cache")
args = parser.parse_args()
root = Path(__file__).resolve().parents[2]
out = Path(args.output).resolve()
out.mkdir(parents=True, exist_ok=False)
cache = Path(args.module_cache).resolve() if args.module_cache else out / "module-cache"
files = [
    "apple/AhmadCareer/MobileApplicationClient.swift",
    "apple/AhmadCareer/MobileApplicationState.swift",
    "apple/AhmadCareer/CareerFeed.swift",
    "apple/AhmadCareer/CareerDiscovery.swift",
    "apple/Checks/EmployerSectorCheck.swift",
]
head = subprocess.check_output(["git", "-C", str(root), "rev-parse", "HEAD"], text=True).strip()
compiler = subprocess.check_output(["xcrun", "--sdk", "macosx", "--find", "swiftc"], text=True).strip()
sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
command = [compiler, "-swift-version", "5", "-Onone", "-j", "1", "-sdk", sdk, "-module-cache-path", str(cache)]
command += [str(root / f) for f in files] + ["-o", str(out / "employer-sector-check")]
env = os.environ.copy()
env["TMPDIR"] = str(out) + "/"
receipt = {
    "head": head,
    "createdAt": datetime.datetime.now(datetime.timezone.utc).isoformat(),
    "fixtureOnly": True,
    "files": {f: hashlib.sha256((root / f).read_bytes()).hexdigest() for f in files},
    "runnerSha256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
}

def save():
    (out / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")

def execute(name, argv, timeout):
    started = time.monotonic()
    receipt[name + "Command"] = argv
    with (out / (name + ".log")).open("w") as log:
        process = subprocess.Popen(argv, cwd=root, env=env, stdout=log, stderr=subprocess.STDOUT,
                                   start_new_session=True)
        receipt[name + "Pid"] = process.pid
        save()
        try:
            code = process.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            # Only this runner's still-live child and newly created process group are owned.
            receipt[name + "TimeoutSeconds"] = timeout
            receipt[name + "ProcessAtTimeout"] = subprocess.run(
                ["ps", "-p", str(process.pid), "-o", "pid,ppid,pgid,lstart,command"],
                capture_output=True, text=True).stdout
            if process.poll() is None and os.getpgid(process.pid) == process.pid:
                os.killpg(process.pid, signal.SIGTERM)
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    os.killpg(process.pid, signal.SIGKILL)
                    process.wait()
            code = 124
    receipt[name + "Exit"] = code
    receipt[name + "Seconds"] = round(time.monotonic() - started, 3)
    save()
    return code

code = execute("compile", command, 180)
if code:
    print((out / "compile.log").read_text())
    print("Compiler exit", code, "— no assertions were executed.")
    sys.exit(code)
code = execute("run", [str(out / "employer-sector-check"), str(out / "results.json")], 20)
print((out / "run.log").read_text())
sys.exit(code)
