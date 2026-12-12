#!/usr/bin/env python3
"""Run the actual UI bool wait and post-edit value observation with a fake clock."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile


def block(text, start):
    opening = text.index("{", start)
    depth = 1
    for index in range(opening + 1, len(text)):
        depth += (text[index] == "{") - (text[index] == "}")
        if depth == 0:
            return text[start:index + 1]
    raise ValueError("Unclosed source block")


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--source", type=Path, required=True)
parser.add_argument("--generated", type=Path)
args = parser.parse_args()
source = args.source.read_text()
method_mark = "private func waitForObservation(timeout: TimeInterval"
call_mark = "let editResult = waitForObservation(timeout: 5"
if source.count(method_mark) != 2 or source.count(call_mark) != 1:
    raise ValueError("Expected both wait overloads and one post-edit value call")
method = block(source, source.index(method_mark))
call = block(source, source.index(call_mark))
if "let observed = field.value" not in call or "value == text" not in call:
    raise ValueError("Post-edit exact-value predicate changed")

swift = r'''
import Foundation

enum XCTWaiter { enum Result: Equatable { case completed, timedOut } }
struct UIObservationTrace {
    init(stage: String, startedAt: Double, completedAt: Double, matched: Bool) {}
}
enum Clock { static var now = 0.0 }
struct FakeProcessInfo { var systemUptime: Double { Clock.now } }
enum ProcessInfo { static let processInfo = FakeProcessInfo() }
struct FakeRunLoop { func run(until: Date) { Clock.now += 0.05 } }
enum RunLoop { static let current = FakeRunLoop() }

final class FakeField {
    let stored: String?
    let latency: Double
    var reads = 0
    let exists = true
    let placeholderValue: String? = nil
    init(_ stored: String?, latency: Double) { self.stored = stored; self.latency = latency }
    var value: Any? { reads += 1; Clock.now += latency; return stored }
}

@MainActor final class Probe {
    var assertions = 0
    var failures = 0
    func reportObservationTrace(_ name: String, deadline: Double, timeout: Double,
                                traces: [UIObservationTrace]) {}
    __METHOD__
    func postEdit(_ field: FakeField, text: String) -> XCTWaiter.Result {
        let nilMeansBlank = false
        let placeholder = field.placeholderValue
        var lastEditedValue = "No value observation completed"
        __CALL__
        _ = lastEditedValue
        return editResult
    }
    func check(_ name: String, _ actual: XCTWaiter.Result, _ expected: XCTWaiter.Result) {
        assertions += 1
        if actual != expected { failures += 1; print("FAIL \(name): \(actual), expected \(expected)") }
    }
    func run() {
        Clock.now = 0
        check("quick default true", waitForObservation(timeout: 5) { Clock.now += 0.25; return true }, .completed)
        Clock.now = 0
        check("default late true", waitForObservation(timeout: 5) { Clock.now += 7.242489708; return true }, .timedOut)
        Clock.now = 0
        let exact = FakeField("requested", latency: 7.242489708)
        check("actual post-edit exact late", postEdit(exact, text: "requested"), .completed)
        Clock.now = 0
        let wrong = FakeField("different", latency: 7.242489708)
        check("actual post-edit mismatch late", postEdit(wrong, text: "requested"), .timedOut)
        assertions += 1
        if wrong.reads != 1 { failures += 1; print("FAIL no new read after deadline: \(wrong.reads)") }
        Clock.now = 0
        let over = FakeField("requested", latency: 16)
        check("actual post-edit exact over cap", postEdit(over, text: "requested"), .timedOut)
        print("UI value observation source probe: \(assertions) assertions, \(failures) failures")
    }
}
@main struct Main {
    @MainActor static func main() {
        let probe = Probe()
        probe.run()
        if probe.failures > 0 { exit(1) }
    }
}
'''.replace("__METHOD__", method).replace("__CALL__", call)
if args.generated:
    args.generated.parent.mkdir(parents=True, exist_ok=True)
    args.generated.write_text(swift)
print("UI source:", args.source.resolve(), flush=True)
print("UI source SHA-256:", hashlib.sha256(source.encode()).hexdigest(), flush=True)
print("Probe SHA-256:", hashlib.sha256(Path(__file__).read_bytes()).hexdigest(), flush=True)
with tempfile.TemporaryDirectory(prefix="career-ui-value-") as temporary:
    source_file = Path(temporary) / "Probe.swift"
    executable = Path(temporary) / "probe"
    source_file.write_text(swift)
    compiler = subprocess.check_output(["xcrun", "--sdk", "macosx", "--find", "swiftc"], text=True).strip()
    sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
    subprocess.run([compiler, "-swift-version", "5", "-Onone", "-parse-as-library", "-sdk", sdk,
                    "-module-cache-path", str(Path(temporary) / "module-cache"), str(source_file), "-o", str(executable)], check=True)
    raise SystemExit(subprocess.run([str(executable)], timeout=10).returncode)
