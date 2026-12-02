"""Run one isolated document-picker journey on a fresh GitHub Actions simulator."""
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import socket
import ssl
import stat
import subprocess
import time
import urllib.request
import uuid


CAPTURES = """blank-profile search-input-keyboard opening-details saved-deduplicated picker-cancelled
files-local-source-CV-A.pdf os-picker-CV-A.pdf selected-CV-A.pdf unapproved-review-a prepared-a
files-local-source-CV-B.pdf os-picker-CV-B.pdf selected-CV-B.pdf history-a-current-b followup-editor
followup-saved connection-status closed-posting board-outage-retained network-loss-message
network-loss-saved-history network-loss-prepared-a restart-current-b restart-saved-history
restart-prepared-a restart-followup""".split()
CHECKPOINTS = """blank contactSaved jobSaved pickerCancelled profileA preparedA profileB followUpSaved
closeSecondary closedResult outage outageResult networkDisconnected networkFailure restarted finished""".split()
PDF_SHA256 = "fccbd3962e482d8b24bea10c69ec047e0879cc55cf3c3b3222909bd89108b86a"
PDF_BYTES = 609


def stage_documents_in_files(device, test_id, documents, ca, simctl):
    """Fetch issued PDFs and stage them only in this simulator's real local Files provider."""
    groups = subprocess.check_output([*simctl, "get_app_container", device,
                                      "com.apple.DocumentsApp", "groups"], text=True)
    matches = [line.split("\t", 1)[1] for line in groups.splitlines()
               if line.startswith("group.com.apple.FileProvider.LocalStorage\t")]
    assert len(matches) == 1, "The selected simulator has one local Files provider"
    group = Path(matches[0])
    assert not group.is_symlink()
    group = group.resolve(strict=True)
    device_groups = Path.home() / "Library/Developer/CoreSimulator/Devices" / device \
        / "data/Containers/Shared/AppGroup"
    assert group.is_relative_to(device_groups.resolve(strict=True))
    assert re.fullmatch(r"[A-Fa-f0-9]{8}(?:-[A-Fa-f0-9]{4}){3}-[A-Fa-f0-9]{12}", group.name)
    context = ssl.create_default_context(cafile=str(ca))
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}),
                                         urllib.request.HTTPSHandler(context=context))
    assert sorted(documents) == ["CV-A.pdf", "CV-B.pdf"]
    verified = {}
    for name in ("CV-A.pdf", "CV-B.pdf"):
        with opener.open(documents[name], timeout=15) as response:
            assert response.status == 200
            assert response.headers.get_content_type() == "application/pdf"
            assert response.headers.get("Content-Disposition") == f'attachment; filename="{name}"'
            assert response.headers.get("Content-Length") == str(PDF_BYTES)
            data = response.read(PDF_BYTES + 1)
        assert len(data) == PDF_BYTES and hashlib.sha256(data).hexdigest() == PDF_SHA256
        verified[name] = data
    storage = group / "File Provider Storage"
    storage.mkdir(mode=0o700, exist_ok=True)
    assert storage.is_dir() and not storage.is_symlink() and storage.resolve(strict=True) == storage
    assert storage.stat().st_uid == os.getuid()
    folder_name = "Career Finder QA " + test_id.split("-", 1)[0]
    folder = storage / folder_name
    folder.mkdir(mode=0o700, exist_ok=False)
    for name, data in verified.items():
        destination = folder / name
        descriptor = os.open(destination, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        with os.fdopen(descriptor, "wb") as output:
            output.write(data)
            output.flush()
            os.fsync(output.fileno())
        assert destination.stat().st_size == PDF_BYTES and hashlib.sha256(destination.read_bytes()).hexdigest() == PDF_SHA256
    return folder_name


def read_json(path):
    return json.loads(path.read_bytes())


def publish_private(path, value):
    payload = value if isinstance(value, bytes) else (json.dumps(value, sort_keys=True) + "\n").encode()
    temporary = path.with_name(".pending-" + path.name + "-" + uuid.uuid4().hex)
    descriptor = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    try:
        with os.fdopen(descriptor, "wb") as output:
            output.write(payload)
            output.flush()
            os.fsync(output.fileno())
        os.link(temporary, path, follow_symlinks=False)
    finally:
        temporary.unlink(missing_ok=True)


def read_private(path):
    descriptor = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
    try:
        before = os.fstat(descriptor)
        assert stat.S_ISREG(before.st_mode) and before.st_uid == os.getuid() and before.st_nlink == 1
        assert stat.S_IMODE(before.st_mode) == 0o600 and 0 < before.st_size <= 65536
        data = os.read(descriptor, before.st_size + 1)
        after = os.fstat(descriptor)
        assert len(data) == before.st_size and (before.st_dev, before.st_ino, before.st_mtime_ns) == (
            after.st_dev, after.st_ino, after.st_mtime_ns)
        return data
    finally:
        os.close(descriptor)


def migrate_bootstrap(original_app, runtime_app, test_id, bootstrap):
    assert runtime_app.parent == original_app.parent and re.fullmatch(
        r"[A-Fa-f0-9]{8}(?:-[A-Fa-f0-9]{4}){3}-[A-Fa-f0-9]{12}", runtime_app.name)
    for directory in (runtime_app, runtime_app / "Library", runtime_app / "Library" / "Application Support",
                      runtime_app / "Library" / "Application Support" / "CareerFinderUIAcceptance",
                      runtime_app / "Library" / "Application Support" / "CareerFinderUIAcceptance" / test_id):
        if directory != runtime_app:
            directory.mkdir(mode=0o700, exist_ok=True)
        info = directory.lstat()
        assert stat.S_ISDIR(info.st_mode) and not directory.is_symlink() and info.st_uid == os.getuid()
        assert stat.S_IMODE(info.st_mode) & 0o022 == 0 and directory.resolve(strict=True) == directory
    destination = directory / "native-journey-bootstrap.private.json"
    copied = not destination.exists()
    if copied:
        publish_private(destination, bootstrap)
    assert hashlib.sha256(read_private(destination)).digest() == hashlib.sha256(bootstrap).digest()
    return copied


def runtime_runner_container(parent, test_id):
    matches = []
    for candidate in parent.iterdir():
        if not re.fullmatch(r"[A-Fa-f0-9]{8}(?:-[A-Fa-f0-9]{4}){3}-[A-Fa-f0-9]{12}", candidate.name):
            continue
        control = candidate / "Documents" / "NativeJourneyControl" / test_id
        try:
            info = control.lstat()
        except FileNotFoundError:
            continue
        if stat.S_ISDIR(info.st_mode) and not control.is_symlink() and candidate.resolve(strict=True) == candidate:
            matches.append(candidate)
    assert len(matches) <= 1, "More than one runtime Runner owns this exact test ID"
    return matches[0] if matches else None


def attachment_tag(name, prefix):
    """Recover the exact attachment tag across Xcode's PDF-name suffix placement."""
    assert name.startswith(prefix)
    match = re.fullmatch(
        r"(.+)_\d+_([A-Fa-f0-9]{8}(?:-[A-Fa-f0-9]{4}){3}-[A-Fa-f0-9]{12})(\.[A-Za-z0-9-]+)?",
        name[len(prefix):])
    assert match is not None, "Unexpected XCTest attachment name"
    suffix = match.group(3) or ""
    assert suffix in (".png", ".json", ".txt", ".pdf", ".pdf-geometry", ".pdf-original-AX")
    return match.group(1) + (suffix if suffix.startswith(".pdf") else "")


def verify_attachments(output, control, device, language, test_id, method):
    groups = read_json(output / "manifest.json")
    expected = f"CareerFinderNativeJourneyUITests/{method}()"
    assert [group["testIdentifier"] for group in groups] == [expected], "Unexpected XCTest selection"
    prefix = f"native-journey-{language}-"
    items = {}
    for attachment in groups[0]["attachments"]:
        name = attachment["suggestedHumanReadableName"]
        if name.startswith(prefix):
            tag = attachment_tag(name, prefix)
            filename = attachment["exportedFileName"]
            assert filename == Path(filename).name and tag not in items
            assert attachment["deviceId"].upper() == device
            items[tag] = output / filename
    images = [items.pop(tag) for tag in CAPTURES]
    png_check = """import fs from 'node:fs';
        import {inspectPNG} from './android/checks/screenshot-evidence.mjs';
        for (const file of process.argv.slice(1)) inspectPNG(fs.readFileSync(file));"""
    subprocess.run(["node", "--input-type=module", "--eval", png_check, *images], check=True)
    for tag in CAPTURES:
        assert items.pop(tag + "-original-AX").stat().st_size > 0, tag
        geometry = read_json(items.pop(tag + "-geometry"))
        assert (geometry["testID"], geometry["language"]) == (test_id, language), tag
        assert 0 <= geometry["checkpointSequence"] <= len(CHECKPOINTS), tag
    for sequence, checkpoint in enumerate(CHECKPOINTS, 1):
        number = f"{sequence:03}"
        observed = read_json(items.pop(f"checkpoint-{number}-{checkpoint}"))
        response = (control / (number + "-response.json")).read_bytes()
        verified = read_json(control / (number + "-verification.json"))
        assert observed == json.loads(response) and observed["ok"] is True
        assert (observed["testID"], observed["sequence"], observed["checkpoint"]) == (test_id, sequence, checkpoint)
        assert observed["facts"]["zeroDispatch"] is True and observed["facts"]["sourceAndOwnerBound"] is True
        assert verified["completedWithinHostDeadline"] is True
        assert verified["responseSHA256"] == hashlib.sha256(response).hexdigest()
    assert not items, "Unexpected native journey attachment"


def run(language):
    temp = Path(os.environ["RUNNER_TEMP"]).resolve()
    selection = read_json(temp / "career-iphone-selection.json")
    device = os.environ["CAREER_UI_DEVICE"].upper()
    assert os.environ["GITHUB_ACTIONS"] == "true" and selection["runID"] == os.environ["GITHUB_RUN_ID"]
    assert selection["checkoutSHA"] == os.environ["GITHUB_SHA"]
    assert selection["createdDevice"]["udid"].upper() == device != selection["sourceDevice"]["udid"].upper()
    tomorrow = datetime.date.today() + datetime.timedelta(days=1)
    derived = temp / "career-ui-derived"
    build = ["xcodebuild", "-project", "apple/AhmadCareer.xcodeproj", "-scheme", "CareerFinderAcceptance",
             "-configuration", "Debug", "-destination", f"platform=iOS Simulator,id={device},arch={selection['architecture']}",
             "-derivedDataPath", str(derived), "-parallel-testing-enabled", "NO", "-maximum-concurrent-test-simulator-destinations", "1",
             "ONLY_ACTIVE_ARCH=YES", "CODE_SIGNING_ALLOWED=NO", "CODE_SIGNING_REQUIRED=NO",
             "SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) DEBUG CAREER_NATIVE_JOURNEY"]
    log_path = temp / "career-iphone-ui.log"
    simctl = ["xcrun", "simctl"]
    with log_path.open("wb") as log:
        subprocess.run([*build, "build-for-testing"], stdout=log, stderr=subprocess.STDOUT, check=True, timeout=600)
        containers, bundle_ids = [], []
        for bundle in ["Career Finder.app", "CareerFinderUITests-Runner.app"]:
            product = derived / "Build/Products/Debug-iphonesimulator" / bundle
            bundle_id = plistlib.loads((product / "Info.plist").read_bytes())["CFBundleIdentifier"]
            bundle_ids.append(bundle_id)
            subprocess.run([*simctl, "install", device, product], check=True)
            container = subprocess.check_output([*simctl, "get_app_container", device, bundle_id, "data"], text=True)
            containers.append(str(Path(container.strip()).resolve(strict=True)))
        private = temp / "career-document-private"
        private.mkdir(mode=0o700)
        test_id = str(uuid.uuid4()).upper()
        runtime_runner_id = runtime_app_id = bootstrap_copied_at = seed_seen_at = None
        with socket.socket() as sock:
            sock.bind(("127.0.0.1", 0))
            port = str(sock.getsockname()[1])
        args = ["node", "hosted/tests/fixtures/native-journey/serve-iphone.mjs", "--work-dir", str(private),
                "--app-container", containers[0], "--runner-container", containers[1], "--test-id", test_id,
                "--follow-up-day", tomorrow.isoformat(), "--port", port, "--runtime-runner-handoff", "enabled"]
        fixture = subprocess.Popen(args)
        try:
            deadline = time.monotonic() + 90
            while not (private / "ready.json").is_file():
                if fixture.poll() is not None or time.monotonic() >= deadline:
                    raise RuntimeError("The local document fixture failed to start")
                time.sleep(0.1)
            ready = read_json(private / "ready.json")
            ca = Path(ready["caPath"]).resolve(strict=True)
            assert ca.is_relative_to(private)
            subprocess.run([*simctl, "keychain", device, "add-root-cert", ca], check=True)
            env = {**os.environ, "TEST_RUNNER_CAREER_NATIVE_JOURNEY_FOLLOWUP_DAY": tomorrow.isoformat(),
                   "TEST_RUNNER_CAREER_NATIVE_JOURNEY_ID_" + language.upper(): test_id}
            documents = {}
            for letter in ("A", "B"):
                url = ready["documents"][f"CV-{letter}.pdf"]
                assert re.fullmatch(rf"https://127\.0\.0\.1:{port}/__native-journey-documents/[a-f0-9]{{48}}/CV-{letter}\.pdf", url)
                documents[f"CV-{letter}.pdf"] = url
            folder_name = stage_documents_in_files(device, test_id, documents, ca, simctl)
            env["TEST_RUNNER_CAREER_NATIVE_JOURNEY_FILES_FOLDER_" + language.upper()] = folder_name
            original_app = Path(containers[0])
            bootstrap = read_private(original_app / "Library" / "Application Support" / "CareerFinderUIAcceptance"
                                     / test_id / "native-journey-bootstrap.private.json")
            bootstrap_hash = hashlib.sha256(bootstrap).hexdigest()
            method = "testBlankProfileJourney" + {"en": "English", "ar": "Arabic"}[language]
            result = temp / "CareerFinderUI.xcresult"
            test_command = [*build, "-resultBundlePath", result,
                            "-only-testing:CareerFinderUITests/CareerFinderNativeJourneyUITests/" + method,
                            "test-without-building"]
            test = subprocess.Popen(test_command, env=env, stdout=log, stderr=subprocess.STDOUT)
            controller_ready = False
            try:
                deadline = time.monotonic() + 1800
                runner_parent = Path(containers[1]).parent
                runtime_runner = None
                handoff_sent = False
                while test.poll() is None:
                    if runtime_runner is None:
                        runtime_runner = runtime_runner_container(runner_parent, test_id)
                        if runtime_runner is not None:
                            runtime_runner_id = runtime_runner.name
                    if runtime_runner is not None and not handoff_sent:
                        try:
                            runtime_app = Path(subprocess.check_output(
                                [*simctl, "get_app_container", device, bundle_ids[0], "data"],
                                text=True, stderr=subprocess.DEVNULL).strip()).resolve(strict=True)
                            runtime_app_id = runtime_app.name
                            if migrate_bootstrap(original_app, runtime_app, test_id, bootstrap):
                                bootstrap_copied_at = datetime.datetime.now(datetime.timezone.utc).isoformat(
                                    timespec="milliseconds")
                            seed = runtime_app / "Library" / "Application Support" / "CareerFinderUIAcceptance" \
                                / test_id / "native-journey-seed-receipt.json"
                            if seed.is_file() and stat.S_IMODE(seed.lstat().st_mode) == 0o600:
                                receipt = json.loads(read_private(seed))
                                assert receipt["testID"] == test_id and receipt["bootstrapSHA256"] == bootstrap_hash
                                seed_seen_at = datetime.datetime.now(datetime.timezone.utc).isoformat(
                                    timespec="milliseconds")
                                publish_private(private / "runner-container-handoff.json", {
                                    "schemaVersion": 1, "testID": test_id,
                                    "appContainer": str(runtime_app), "runnerContainer": str(runtime_runner),
                                })
                                handoff_sent = True
                        except (FileNotFoundError, subprocess.CalledProcessError):
                            pass  # Xcode may replace the app container while installing the target.
                    if handoff_sent and not controller_ready:
                        marker = private / "controller-ready.json"
                        if marker.is_file():
                            bound = read_json(marker)
                            assert bound == {"schemaVersion": 1, "testID": test_id,
                                             "runnerContainerID": runtime_runner_id}
                            controller_ready = True
                    if fixture.poll() not in (None, 0):
                        raise RuntimeError("The owned fixture rejected the runtime Runner handoff")
                    if time.monotonic() >= deadline:
                        raise subprocess.TimeoutExpired(test_command, 1800)
                    time.sleep(0.2)
                if test.returncode != 0:
                    raise subprocess.CalledProcessError(test.returncode, test_command)
                assert handoff_sent and controller_ready
            finally:
                if test.poll() is None:
                    test.terminate()
                    try:
                        test.wait(timeout=10)
                    except subprocess.TimeoutExpired:
                        test.kill()
                        test.wait()
            assert fixture.wait(timeout=30) == 0
            proof = read_json(private / "result.json")
            assert proof["ok"] is True and proof["testID"] == test_id and proof["zeroDispatch"] is True
            assert proof["checkpoints"] == len(CHECKPOINTS)
            observed = re.findall(r"Test Case '-\[CareerFinderUITests\.(\w+) (test\w+)\]' (passed|failed) \(", log_path.read_text(errors="replace"))
            assert observed == [("CareerFinderNativeJourneyUITests", method, "passed")], observed
            exported = temp / "career-ui-screenshots"
            subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", result, "--output-path", exported], check=True)
            verify_attachments(exported, private / ("control-" + test_id), device, language, test_id, method)
            receipt = {"commit": selection["checkoutSHA"], "testID": test_id, "method": method, "language": language,
                       "device": device, "checkpoints": len(CHECKPOINTS), "screenshots": len(CAPTURES), "zeroDispatch": True,
                       "filesFolder": folder_name, "pdfNames": sorted(documents), "pdfBytes": PDF_BYTES,
                       "pdfSHA256": PDF_SHA256,
                       "runtimeRunnerContainerID": runtime_runner_id, "runtimeAppContainerID": runtime_app_id,
                       "bootstrapCopiedAtUTC": bootstrap_copied_at, "seedReceiptObservedAtUTC": seed_seen_at}
            (temp / "career-document-journey.json").write_text(json.dumps(receipt, indent=2) + "\n")
            print(f"{method} passed with {len(CHECKPOINTS)} verified checkpoints and {len(CAPTURES)} screenshots.")
        finally:
            if fixture.poll() is None:
                fixture.terminate()
                try:
                    fixture.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    fixture.kill()
                    fixture.wait()
            receipt = temp / "career-document-journey.json"
            if not receipt.exists():
                try:
                    host = read_json(private / "result.json")
                except (OSError, ValueError):
                    host = {}
                if not isinstance(host, dict):
                    host = {}
                failure = host.get("failure") if isinstance(host.get("failure"), dict) else {}
                diagnostic = host.get("diagnostic") if isinstance(host.get("diagnostic"), dict) else {}
                search = diagnostic.get("search") if isinstance(diagnostic.get("search"), dict) else {}
                profile_writes = diagnostic.get("profileWrites") if isinstance(diagnostic.get("profileWrites"), dict) else {}
                workspace_read = diagnostic.get("postProfileWorkspaceRead")
                workspace_read = workspace_read if isinstance(workspace_read, dict) else {}
                document_requests = diagnostic.get("documentRequests") if isinstance(diagnostic.get("documentRequests"), dict) else {}
                operation_journal = diagnostic.get("operationJournal") if isinstance(diagnostic.get("operationJournal"), dict) else {}
                def safe_code(value):
                    return value if isinstance(value, str) and re.fullmatch(r"[a-z][a-z0-9_]{0,79}", value) else None
                def safe_count(value, maximum=512):
                    return value if type(value) is int and 0 <= value <= maximum else None
                def safe_utc(value):
                    if not isinstance(value, str) or not re.fullmatch(r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z", value):
                        return None
                    try:
                        datetime.datetime.strptime(value, "%Y-%m-%dT%H:%M:%S.%fZ")
                    except ValueError:
                        return None
                    return value
                receipt.write_text(json.dumps({
                    "ok": False, "commit": selection["checkoutSHA"], "language": language,
                    "testID": test_id, "expectedRunnerContainerID": Path(containers[1]).name,
                    "initialAppContainerID": Path(containers[0]).name,
                    "runtimeRunnerContainerID": runtime_runner_id, "runtimeAppContainerID": runtime_app_id,
                    "bootstrapCopiedAtUTC": bootstrap_copied_at, "seedReceiptObservedAtUTC": seed_seen_at,
                    "host": {
                        "failureStage": safe_code(failure.get("stage")),
                        "failureCode": safe_code(failure.get("code")),
                        "checkpoints": host.get("checkpoints") if type(host.get("checkpoints")) is int else None,
                        "controlDirectorySeen": diagnostic.get("controlDirectorySeen") is True,
                        "requestsObserved": diagnostic.get("requestsObserved") if type(diagnostic.get("requestsObserved")) is int else None,
                        "controllerFailureCode": safe_code(diagnostic.get("controllerFailureCode")),
                        "failureRetention": safe_code(diagnostic.get("failureRetention")),
                        "failurePhase": safe_code(diagnostic.get("failurePhase")),
                        "failureElapsedMs": safe_count(diagnostic.get("failureElapsedMs"), 300000),
                        "loopbackApiRequests": safe_count(diagnostic.get("loopbackApiRequests")),
                        "documentRequests": {
                            "CV-A.pdf": safe_count(document_requests.get("CV-A.pdf"), 64),
                            "CV-B.pdf": safe_count(document_requests.get("CV-B.pdf"), 64),
                        },
                        "tlsErrors": safe_count(diagnostic.get("tlsErrors"), 10000),
                        "lastTlsErrorAtUTC": safe_utc(diagnostic.get("lastTlsErrorAtUTC")),
                        "lastTlsErrorAgeMs": safe_count(diagnostic.get("lastTlsErrorAgeMs"), 1800000),
                        "profileWrites": {
                            "admitted": safe_count(profile_writes.get("admitted")),
                            "completed": safe_count(profile_writes.get("completed")),
                            "inFlight": safe_count(profile_writes.get("inFlight")),
                            "lastAdmittedAtUTC": safe_utc(profile_writes.get("lastAdmittedAtUTC")),
                            "lastCompletedAtUTC": safe_utc(profile_writes.get("lastCompletedAtUTC")),
                            "lastDurationMs": safe_count(profile_writes.get("lastDurationMs"), 1800000),
                            "lastStatusClass": profile_writes.get("lastStatusClass") if type(profile_writes.get("lastStatusClass")) is int
                            and 2 <= profile_writes["lastStatusClass"] <= 5 else None,
                        },
                        "postProfileWorkspaceRead": {
                            "delayFromProfileAckMs": safe_count(workspace_read.get("delayFromProfileAckMs"), 1800000),
                            "durationMs": safe_count(workspace_read.get("durationMs"), 1800000),
                            "statusClass": workspace_read.get("statusClass") if type(workspace_read.get("statusClass")) is int
                            and 2 <= workspace_read["statusClass"] <= 5 else None,
                        } if workspace_read else None,
                        "operationJournal": {
                            "state": operation_journal.get("state") if operation_journal.get("state") in (
                                "absent", "profile_intent_present", "present_without_profile_intent", "rejected", "unavailable") else None,
                            "intentCount": safe_count(operation_journal.get("intentCount"), 1000),
                            "profileIntentCount": safe_count(operation_journal.get("profileIntentCount"), 1000),
                            "acknowledgementCount": safe_count(operation_journal.get("acknowledgementCount"), 1000),
                        },
                        "search": {
                            "started": safe_count(search.get("started")),
                            "completed": safe_count(search.get("completed")),
                            "inFlight": safe_count(search.get("inFlight")),
                            "lastDurationMs": safe_count(search.get("lastDurationMs"), 300000),
                            "lastStatusClass": search.get("lastStatusClass") if type(search.get("lastStatusClass")) is int
                            and 2 <= search["lastStatusClass"] <= 5 else None,
                            "oldestInFlightMs": safe_count(search.get("oldestInFlightMs"), 300000),
                        },
                    },
                }, indent=2) + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("language", choices=("en", "ar"))
    run(parser.parse_args().language)
