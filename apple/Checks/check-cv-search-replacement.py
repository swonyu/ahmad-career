#!/usr/bin/env python3
"""Run the production CV-import hooks with deterministic, fictional event orders.

This is a host check, not an iOS UI test. It compiles the actual stores, matcher,
navigation, and Start import/observer bodies. Only the file-read call is routed
through a timing gate before forwarding to the actual CVProfileReader. The
reader's iOS URL-import guards and discovery's scope getter are enabled on
macOS; no parser or search logic is replaced. SwiftUI @State scheduling, Files UI, OCR, and Apple Intelligence
are not simulated.
"""
from pathlib import Path
import hashlib
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
VIEW = ROOT / "AhmadCareer/NativeCareerViews.swift"


def block(text, marker):
    if text.count(marker) != 1:
        raise ValueError(f"Expected one source marker: {marker}")
    start = text.index("{", text.index(marker) + len(marker))
    depth = 1
    for index in range(start + 1, len(text)):
        if text[index] == "{":
            depth += 1
        elif text[index] == "}":
            depth -= 1
            if depth == 0:
                return text[start + 1:index]
    raise ValueError(f"Unclosed source block: {marker}")


source = VIEW.read_text()
shortlist = block(source, "private struct NativeShortlistScreen: View")
root = block(source, "struct NativeCareerRoot: View")
navigation = block(source, "final class NativeCareerNavigation: ObservableObject")
hooks_at = min(shortlist.index(marker) for marker in [
    "    private func chooseCV()", "    private func cancelCVRead()"
] if marker in shortlist)
hooks = shortlist[hooks_at:].replace("private func ", "func ")
read_call = "CVProfileReader.importForJobSearch(at: url, locale: locale, useAppleIntelligence: useApple)"
if hooks.count(read_call) != 1:
    raise ValueError("The production import must still use the actual file reader once")
hooks = hooks.replace(read_call, "GatedCVReader.importForJobSearch(at: url, locale: locale, useAppleIntelligence: useApple)")
retained_call = "CVProfileReader.retainedJobSearchProjection(bytes: bytes, filename: filename, locale: locale)"
if hooks.count(retained_call) != 1:
    raise ValueError("The Start retry must still decode the retained CV once")
hooks = hooks.replace(retained_call, retained_call.replace("CVProfileReader", "GatedCVReader"))
observer = next(marker for marker in [
    ".onChange(of: applications.workspaceActionContext.connection)",
    ".onChange(of: applications.workspaceScope)"
] if marker in shortlist)
changed = block(shortlist, observer)
if not changed.lstrip().startswith("_ in"):
    raise ValueError("Unexpected workspace observer closure")
changed = changed.lstrip()[len("_ in"):]
cold_task = block(root, ".task(id: scenePhase == .active ? cvReadIdentity : nil)")
if cold_task.count(retained_call) != 1:
    raise ValueError("The foreground task must still decode the retained CV once")
cold_task = cold_task.replace(retained_call, retained_call.replace("CVProfileReader", "GatedCVReader"))
cv_source = re.search(r"(?m)^ +let cvSource = .*", root).group().strip()
read_identity = block(root, "private struct CVReadIdentity: Equatable")
read_identity_value = block(root, "let cvReadIdentity = cvSource.map")
root_changed = block(root, ".onChange(of: applications.workspaceScope)").replace("$0", "target")
identifier_changed = block(root, ".onChange(of: applications.searchCVIdentifier)").lstrip()
if not identifier_changed.startswith("_ in"):
    raise ValueError("Unexpected CV identifier observer closure")
identifier_changed = identifier_changed[len("_ in"):]
state = "\n".join("    var " + item for item in re.findall(r"@State private var (?!sheet\b)([^\n]+)", shortlist))
pending = "cvReadTask" if "var cvReadTask:" in state else "nil"
if ".disabled(readingCV)" not in shortlist or "onCompletion: findJobs" not in shortlist:
    raise ValueError("Recheck the Start button and Files callback wiring before claiming flow coverage")

glue = """
import Foundation
import Combine

enum CareerAppEnvironment { static let isUIAcceptance = true }
@MainActor final class CareerSearchAlerts {
    static let shared = CareerSearchAlerts()
    func clearOpenedAlert() {}
}
struct FixtureLocale { let locale = Locale(identifier: "en") }
enum FixtureScenePhase { case active }

@MainActor final class NativeCareerNavigation: ObservableObject { __NAVIGATION__ }

@MainActor final class HostStartScreen {
    struct CVReadIdentity: Equatable { __READ_IDENTITY__ }
    let applications: NativeApplicationsStore
    let discovery: CareerDiscoveryStore
    let navigation = NativeCareerNavigation()
    let l10n = FixtureLocale()
__STATE__
    init(applications: NativeApplicationsStore, discovery: CareerDiscoveryStore) {
        self.applications = applications
        self.discovery = discovery
        discovery.attach(to: applications.workspaceScope)
    }
    var pendingRead: Task<Void, Never>? { __PENDING__ }
    var cvReadIdentity: CVReadIdentity? {
        __CV_SOURCE__
        return cvSource.map { __READ_IDENTITY_VALUE__ }
    }
    func pick(_ result: Result<URL, Error>) {
        chooseCV()
        choosingCV = false // Files dismisses before its completion callback.
        findJobs(result)
    }
    func coldStart(scenePhase: FixtureScenePhase = .active) async {
        __CV_SOURCE__
        __COLD_TASK__
    }
    func cvIdentifierObserver() -> () -> Void {
        __CV_SOURCE__
        return { [self] in __IDENTIFIER_CHANGED__ }
    }
    func workspaceChanged() {
        __CHANGED__
        let target = applications.workspaceScope
        __ROOT_CHANGED__
    }
__HOOKS__
}
"""
for key, value in {
    "__NAVIGATION__": navigation, "__STATE__": state, "__PENDING__": pending,
    "__CV_SOURCE__": cv_source, "__COLD_TASK__": cold_task,
    "__READ_IDENTITY__": read_identity, "__READ_IDENTITY_VALUE__": read_identity_value,
    "__IDENTIFIER_CHANGED__": identifier_changed,
    "__CHANGED__": changed, "__ROOT_CHANGED__": root_changed, "__HOOKS__": hooks,
}.items():
    glue = glue.replace(key, value)

reader = ROOT / "AhmadCareer/CVProfileReader.swift"
reader_source = reader.read_text()
if reader_source.count("#if os(iOS)") != 3:
    raise ValueError("Review the reader's platform seams before running on macOS")
reader_source = reader_source.replace("#if os(iOS)", "#if os(iOS) || os(macOS)")
discovery_source = (ROOT / "AhmadCareer/CareerDiscovery.swift").read_text()
scope_guard = "#if os(iOS)\n    var currentScope: PhoneRecordScope { scope }"
if discovery_source.count(scope_guard) != 1:
    raise ValueError("Review the discovery scope getter's platform seam")
discovery_source = discovery_source.replace(scope_guard, scope_guard.replace("#if os(iOS)", "#if os(iOS) || os(macOS)"))
compiler = subprocess.check_output(["xcrun", "--sdk", "macosx", "--find", "swiftc"], text=True).strip()
sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
head = subprocess.check_output(["git", "-C", str(ROOT.parent), "rev-parse", "HEAD"], text=True).strip()
print(f"Source HEAD: {head}", flush=True)
for file in [VIEW, reader, ROOT / "AhmadCareer/CareerDiscovery.swift",
             ROOT / "AhmadCareer/NativeApplicationsStore.swift", ROOT / "AhmadCareer/MobileApplicationState.swift"]:
    print(f"SHA256 {file.relative_to(ROOT.parent)} {hashlib.sha256(file.read_bytes()).hexdigest()}", flush=True)
build = ROOT.parent / "BuildLogs/area17-cv-switch"
build.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory(prefix="host-", dir=build) as temporary:
    folder = Path(temporary)
    generated = folder / "CVReplacementHooks.swift"
    generated.write_text(glue)
    host_reader = folder / "CVProfileReader.swift"
    host_reader.write_text(reader_source)
    host_discovery = folder / "CareerDiscovery.swift"
    host_discovery.write_text(discovery_source)
    executable = folder / "cv-replacement-check"
    sources = [ROOT / "AhmadCareer" / name for name in [
        "MobileApplicationClient.swift", "MobileApplicationState.swift",
        "NativeApplicationsStore.swift", "CareerFeed.swift"
    ]]
    subprocess.run(
        [compiler, "-swift-version", "5", "-Onone", "-parse-as-library", "-sdk", sdk,
         "-module-cache-path", str(build / "module-cache"),
         *map(str, sources), str(host_discovery), str(host_reader), str(generated),
         str(ROOT / "Checks/SyntheticPDF.swift"),
         str(ROOT / "Checks/CVQueryPrivacyCheck.swift"),
         str(ROOT / "Checks/CVSearchReplacementCheck.swift"), "-o", str(executable)],
        check=True,
    )
    subprocess.run([str(executable), str(folder / "fixtures")], check=True)
