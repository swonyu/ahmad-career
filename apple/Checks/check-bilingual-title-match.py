#!/usr/bin/env python3
"""Compile full production files and run the offline area-21 regression.
Usage: python3 apple/Checks/check-bilingual-title-match.py EVIDENCE_DIRECTORY
Uses a unique new output directory; exit 1 means fixture mismatch, 2 means setup/build failure.
"""
from pathlib import Path
from datetime import datetime, timezone
import hashlib
import json
import os
import subprocess
import sys
import time

root = Path(__file__).resolve().parents[2]
if len(sys.argv) != 2:
    raise SystemExit("Provide an evidence output directory")
output = Path(sys.argv[1]).resolve()
output.mkdir(parents=True, exist_ok=False)
sources = [
    "apple/AhmadCareer/MobileApplicationClient.swift",
    "apple/AhmadCareer/MobileApplicationState.swift",
    "apple/AhmadCareer/CareerFeed.swift",
    "apple/AhmadCareer/CareerDiscovery.swift",
    "apple/Checks/BilingualTitleMatchCheck.swift",
]
def sha(raw): return hashlib.sha256(raw).hexdigest()
def cmd(args): return subprocess.check_output(args, cwd=root, text=True, stderr=subprocess.STDOUT).strip()
def git(*args): return cmd(["git", "-c", "core.fsmonitor=false", *args])
def save(): (output / "receipt.json").write_text(json.dumps(receipt, indent=2, sort_keys=True) + "\n")
start = time.perf_counter()
captured = {name: (root / name).read_bytes() for name in sources}
head = git("rev-parse", "HEAD")
for name, raw in captured.items():
    target = output / "source" / name
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(raw)
for folder in ["module-cache", "tmp"]:
    (output / folder).mkdir()
(output / "runner.py").write_bytes(Path(__file__).read_bytes())
receipt = {
    "sourceRoot": str(root), "sourceCommit": head, "statusAtCapture": git("status", "--short"),
    "capturedAt": datetime.now(timezone.utc).isoformat(),
    "sources": {name: {"sha256": sha(raw), "bytes": len(raw)} for name, raw in captured.items()},
    "runnerSHA256": sha(Path(__file__).read_bytes()),
    "scope": "Area 21 only: fictional in-memory services, no parser, no network client or phone.",
}
stable = all((root / n).read_bytes() == b for n,b in captured.items()) and git("rev-parse", "HEAD") == head
receipt["stableCapture"] = stable
save()
if not stable: raise SystemExit("Source changed during capture")
compiler = cmd(["xcrun", "--sdk", "macosx", "--find", "swiftc"])
sdk = cmd(["xcrun", "--sdk", "macosx", "--show-sdk-path"])
receipt["compilerVersion"] = cmd([compiler, "--version"])
binary = output / "bilingual-title-match"
compile_args = [compiler, "-swift-version", "5", "-Onone", "-parse-as-library", "-sdk", sdk,
    "-module-cache-path", str(output / "module-cache")]
compile_args += [str(output / "source" / f) for f in sources]
compile_args += ["-o", str(binary)]
receipt["compileCommand"] = compile_args
environment = os.environ.copy()
environment["TMPDIR"] = str(output / "tmp") + "/"
environment["CLANG_MODULE_CACHE_PATH"] = str(output / "module-cache")
environment["SWIFT_MODULECACHE_PATH"] = str(output / "module-cache")
environment["TZ"] = "Asia/Riyadh"
print("SOURCE_COMMIT " + head, flush=True)
print("OUTPUT " + str(output), flush=True)
print("DISCOVERY_SHA256 " + receipt["sources"][sources[3]]["sha256"], flush=True)
build_start = time.perf_counter()
with (output / "compile.log").open("w") as log:
    build = subprocess.run(compile_args, cwd=root, env=environment, stdout=log, stderr=subprocess.STDOUT, timeout=300)
receipt["compileSeconds"] = time.perf_counter() - build_start
receipt["compileExitCode"] = build.returncode
save()
if build.returncode:
    print((output / "compile.log").read_text()[-12000:])
    raise SystemExit(2)
run_args = [str(binary), str(output)]
receipt["runCommand"] = run_args
run_start = time.perf_counter()
with (output / "run.log").open("w") as log:
    run = subprocess.run(run_args, cwd=root, env=environment, stdout=log, stderr=subprocess.STDOUT, timeout=60)
receipt["runSeconds"] = time.perf_counter() - run_start
receipt["runExitCode"] = run.returncode
receipt["sourceCommitAtEnd"] = git("rev-parse", "HEAD")
receipt["sourceUnchangedAtEnd"] = all((root / n).read_bytes() == b for n,b in captured.items())
receipt["binarySHA256"] = sha(binary.read_bytes())
receipt["evidenceSHA256"] = {p.name: sha(p.read_bytes()) for p in output.iterdir()
    if p.is_file() and p.name not in ["receipt.json", "bilingual-title-match"]}
receipt["elapsedSeconds"] = time.perf_counter() - start
save()
print((output / "run.log").read_text())
print("RECEIPT " + str(output / "receipt.json"), flush=True)
raise SystemExit(run.returncode)
