#!/usr/bin/env python3
"""Run area 4 against actual local Swift sources with fictional, offline inputs."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import time

ROOT = Path(__file__).resolve().parents[2]
SOURCE_FILES = [
    "apple/AhmadCareer/MobileApplicationClient.swift",
    "apple/AhmadCareer/MobileApplicationState.swift",
    "apple/AhmadCareer/CareerFeed.swift",
    "apple/AhmadCareer/CVProfileReader.swift",
    "apple/AhmadCareer/CareerDiscovery.swift",
    "apple/Checks/OfficialGovernmentVacanciesCheck.swift",
]
def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def git(*args):
    return subprocess.check_output(
        ["git", "--no-optional-locks", "-C", str(ROOT), *args],
        env={**os.environ, "GIT_OPTIONAL_LOCKS": "0"}, text=True
    ).strip()

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--run", required=True, help="New evidence folder name")
    args = parser.parse_args()
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,70}", args.run):
        raise SystemExit("Use a plain, unique run name")
    work = ROOT / "BuildLogs" / "area04-government"
    work.mkdir(parents=True, exist_ok=True)
    output = work / args.run
    output.mkdir()
    cache = work / "module-cache"
    cache.mkdir(exist_ok=True)
    temporary = output / "temporary"
    temporary.mkdir()
    env = {**os.environ, "TMPDIR": str(temporary) + "/"}
    head = git("rev-parse", "HEAD")
    before = {name: sha(ROOT / name) for name in SOURCE_FILES}
    compiler = subprocess.check_output(["xcrun", "--sdk", "macosx", "--find", "swiftc"], text=True).strip()
    sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
    binary = output / "official-government-check"
    command = [compiler, "-swift-version", "5", "-Onone", "-parse-as-library",
               "-sdk", sdk, "-module-cache-path", str(cache),
               *[str(ROOT / name) for name in SOURCE_FILES], "-o", str(binary)]
    receipt = {
        "area": 4, "sourceCommit": head, "startedAtUTC": datetime.now(timezone.utc).isoformat(),
        "compileCommand": command, "sourceHashesBefore": before,
        "workingTreeStatusBefore": git("status", "--short"),
        "testScope": "Local actual CV import/client/parser/result-model check; no live providers or simulator",
        "compileExitCode": None, "runExitCode": None,
    }
    started = time.monotonic()
    print("AREA_4_COMPILE_START " + head, flush=True)
    with (output / "compile.log").open("w") as log:
        process = subprocess.Popen(command, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT)
        receipt["compilerPID"] = process.pid
        try:
            receipt["compileExitCode"] = process.wait(timeout=240)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()
            receipt["compileExitCode"] = 124
    receipt["compileSeconds"] = time.monotonic() - started
    if receipt["compileExitCode"] == 0:
        run_command = [str(binary), str(output)]
        receipt["runCommand"] = run_command
        started = time.monotonic()
        with (output / "run.log").open("w") as log:
            process = subprocess.Popen(run_command, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT)
            receipt["checkPID"] = process.pid
            try:
                receipt["runExitCode"] = process.wait(timeout=90)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
                receipt["runExitCode"] = 124
        receipt["runSeconds"] = time.monotonic() - started
    after = {name: sha(ROOT / name) for name in SOURCE_FILES}
    receipt["sourceHashesAfter"] = after
    receipt["sourceHEADAfter"] = git("rev-parse", "HEAD")
    receipt["sourceStable"] = before == after and head == receipt["sourceHEADAfter"]
    result_file = output / "result.json"
    if result_file.is_file():
        results = json.loads(result_file.read_text())
        receipt["resultSHA256"] = sha(result_file)
        receipt["casesRun"] = results["casesRun"]
        receipt["passed"] = results["passed"]
        receipt["failed"] = results["failed"]
    receipt["finishedAtUTC"] = datetime.now(timezone.utc).isoformat()
    (output / "verification.json").write_text(json.dumps(receipt, indent=2) + "\n")
    print(json.dumps({
        "evidence": str(output), "sourceCommit": head, "sourceStable": receipt["sourceStable"],
        "compileExitCode": receipt["compileExitCode"], "runExitCode": receipt["runExitCode"],
        "casesRun": receipt.get("casesRun", 0), "passed": receipt.get("passed", 0),
        "failed": receipt.get("failed", 0),
        "compileSeconds": receipt["compileSeconds"], "runSeconds": receipt.get("runSeconds"),
    }, indent=2))
    log = output / ("compile.log" if receipt["compileExitCode"] else "run.log")
    print(log.read_text()[-7000:])
    exit_code = receipt["compileExitCode"] or receipt["runExitCode"] or (0 if receipt["sourceStable"] else 3)
    raise SystemExit(exit_code)

if __name__ == "__main__":
    main()
