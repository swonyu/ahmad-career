#!/usr/bin/env python3
"""Exercise the profile editor's actual background and PDF completion hooks on macOS.

The synthetic PDF is read into the real profile type. This does not simulate an
iOS process kill; it makes the otherwise timing-sensitive event order repeatable.
"""
from pathlib import Path
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "AhmadCareer/NativeApplicationsViews.swift"
source = SOURCE.read_text()


def body_after(text: str, marker: str) -> str:
    if text.count(marker) != 1:
        raise ValueError(f"Expected exactly one source marker: {marker}")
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


cv_patch = body_after(source, "private struct CVImportPatch")
editor = source.split("struct NativeApplicationProfileEditor: View {", 1)[1].split(
    "private func serverProfile(", 1
)[0]
importer = body_after(editor, ".fileImporter(isPresented: $pickingPDF")
read_at = importer.index("MobileApplicationPolicy.readResume(at: url)")
select_marker = "try replacement.selectResume(bytes, filename: url.lastPathComponent)"
commit_marker = "draft = replacement; issue = nil"
select_at = importer.index(select_marker)
commit_at = importer.index(commit_marker)
if select_at < read_at or commit_at < select_at or importer.count(select_marker) != 1:
    raise SystemExit("PDF selection must validate a replacement once after read, then commit it")
if importer.count("isFileSelectionCancelled") != 2 or importer.count("issue = error.localizedDescription") != 2:
    raise SystemExit("Cancellation and a failed read must stay on separate branches")
if "startAccessingSecurityScopedResource()" not in importer:
    raise SystemExit("The selected Files URL must be read through its security scope")
print("Profile PDF importer: open failure stays distinct from cancellation, and selection follows a successful read")
completion = body_after(importer, "defer")
background = body_after(editor, ".onChange(of: scenePhase)")
if not background.lstrip().startswith("phase in"):
    raise ValueError("Unexpected scene-phase closure")
background = background.lstrip()[len("phase in"):]
changed = body_after(editor, "private var changed: Bool")
occupied = body_after(editor, "private var occupied: Bool")
helper_marker = "private func checkpointBackgroundDraftIfReady()"
if helper_marker not in editor:
    assert "if phase != .active && changed && !occupied" in background
    assert "readingPDF = false" in completion and "keepProfileDraft" not in completion
    print("RED: background occurs while PDF read occupies the editor; read completion has no checkpoint")
    raise SystemExit(1)
helper = body_after(editor, helper_marker)

swift = r'''
import Foundation
import Darwin

private struct CVImportPatch { __CV_PATCH__ }

private enum Phase { case active, inactive, background }

@MainActor private final class Store {
    var busy = false
    var scope = 1
    var message: String?
    var saved: PhoneApplicationProfile?
    var writes = 0
    func keepProfileDraft(_ draft: PhoneApplicationProfile, context: Int) -> Bool {
        guard scope == context && !busy else { message = "Workspace changed or busy"; return false }
        saved = draft; writes += 1; return true
    }
}

@MainActor private final class Editor {
    let model = Store()
    var scenePhase = Phase.active
    var draft = PhoneApplicationProfile()
    var original = PhoneApplicationProfile()
    var context = 1
    var readingPDF = false
    var saving = false
    var closingIntentionally = false
    var checkpointed = false
    var issue: String?
    private var changed: Bool { __CHANGED__ }
    private var occupied: Bool { __OCCUPIED__ }
    private func checkpointBackgroundDraftIfReady() { __HELPER__ }
    func background() {
        let phase = Phase.background
        scenePhase = phase
        __BACKGROUND__
    }
    func finishPDFRead() {
        let scoped = false
        let url = URL(fileURLWithPath: "/tmp/synthetic.pdf")
        __COMPLETION__
    }
}

@main private struct Check {
    @MainActor static func main() throws {
        var before = PhoneApplicationProfile()
        before.cvFieldOwnership.sourceSHA256 = "previous"
        before.city = "Riyadh"
        before.cvFieldOwnership.fields["city"] = .imported("Riyadh")
        var after = before
        after.city = "Jeddah"
        after.email = "fictional@example.invalid"
        after.cvFieldOwnership.sourceSHA256 = "current"
        after.cvFieldOwnership.fields["city"] = .imported("Jeddah")
        after.cvFieldOwnership.fields["email"] = .imported(after.email)
        let patch = CVImportPatch(fingerprint: "current", before: before, after: after, fields: [.city, .email])
        precondition(patch.revertingUntouched(in: after) == before)
        after.cvFieldOwnership.fields["city"] = .manual
        let kept = patch.revertingUntouched(in: after)
        precondition(kept.city == "Jeddah" && kept.cvFieldOwnership.fields["city"] == .manual
                     && kept.email.isEmpty && kept.cvFieldOwnership.fields["email"] == nil)
        print("CV Undo restored prior values and ownership and retained the reconfirmed city")

        let pdf = SyntheticPDF.onePage
        let success = Editor()
        success.draft.firstName = "Edited"
        success.readingPDF = true
        success.background()
        precondition(success.model.writes == 0, "In-flight import must defer the checkpoint")
        var selected = success.draft
        try selected.selectResume(pdf, filename: "Synthetic.pdf")
        success.draft = selected
        success.finishPDFRead()
        precondition(success.model.writes == 1 && success.checkpointed)
        precondition(success.model.saved?.resumeData == pdf)
        precondition(success.model.saved?.resumeSHA256 == success.draft.resumeSHA256)

        let invalid = Editor()
        try invalid.draft.selectResume(pdf, filename: "Previous.pdf")
        invalid.original = invalid.draft
        invalid.draft.firstName = "Keep previous edits"
        invalid.readingPDF = true
        invalid.background()
        do {
            var replacement = invalid.draft
            try replacement.selectResume(Data("invalid".utf8), filename: "invalid.pdf")
            invalid.draft = replacement
            preconditionFailure("Invalid PDF must fail selection")
        } catch {
            invalid.issue = error.localizedDescription
        }
        invalid.finishPDFRead() // The validation failure path leaves the prior draft intact.
        precondition(invalid.model.saved == invalid.draft && invalid.checkpointed)
        precondition(invalid.model.saved?.firstName == "Keep previous edits")
        precondition(invalid.model.saved?.resumeName == "Previous.pdf"
            && invalid.model.saved?.resumeData == pdf
            && invalid.model.saved?.resumeSHA256 == invalid.original.resumeSHA256)
        precondition(invalid.issue != nil)

        let cancelled = Editor()
        try cancelled.draft.selectResume(pdf, filename: "Retained.pdf")
        cancelled.original = cancelled.draft
        cancelled.draft.firstName = "Keep edits after cancellation"
        cancelled.readingPDF = true
        cancelled.background()
        cancelled.finishPDFRead() // No PDF was selected or accepted.
        precondition(cancelled.model.saved == cancelled.draft)
        precondition(cancelled.model.saved?.firstName == "Keep edits after cancellation")
        precondition(cancelled.model.saved?.resumeName == "Retained.pdf"
            && cancelled.model.saved?.resumeData == pdf
            && cancelled.model.saved?.resumeSHA256 == cancelled.original.resumeSHA256)

        let discarded = Editor()
        discarded.draft.firstName = "Discarded"
        discarded.readingPDF = true
        discarded.background()
        discarded.closingIntentionally = true
        discarded.finishPDFRead()
        precondition(discarded.model.writes == 0 && !discarded.checkpointed)

        let differentWorkspace = Editor()
        differentWorkspace.draft.firstName = "Other workspace"
        differentWorkspace.readingPDF = true
        differentWorkspace.background()
        differentWorkspace.model.scope = 2
        differentWorkspace.finishPDFRead()
        precondition(differentWorkspace.model.writes == 0 && !differentWorkspace.checkpointed)
        precondition(differentWorkspace.issue == "Workspace changed or busy")

        let active = Editor()
        active.draft.firstName = "Unsaved active edit"
        active.readingPDF = true
        active.finishPDFRead()
        precondition(active.model.writes == 0, "Active editing remains unsaved until the user acts")
        print("Profile PDF checkpoint: 6 deterministic event orders passed")
    }
}
'''
for marker, value in {
    "__CV_PATCH__": cv_patch,
    "__CHANGED__": changed,
    "__OCCUPIED__": occupied,
    "__HELPER__": helper,
    "__BACKGROUND__": background,
    "__COMPLETION__": completion,
}.items():
    swift = swift.replace(marker, value)

compiler = subprocess.check_output(["xcrun", "--sdk", "macosx", "--find", "swiftc"], text=True).strip()
sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
with tempfile.TemporaryDirectory(prefix="career-profile-pdf-check-") as temporary:
    folder = Path(temporary)
    generated = folder / "Check.swift"
    generated.write_text(swift)
    executable = folder / "check"
    subprocess.run(
        [compiler, "-swift-version", "5", "-Onone", "-parse-as-library", "-sdk", sdk,
         "-module-cache-path", str(folder / "module-cache"),
         str(ROOT / "AhmadCareer/MobileApplicationClient.swift"),
         str(ROOT / "Checks/SyntheticPDF.swift"), str(generated), "-o", str(executable)],
        check=True,
    )
    subprocess.run([str(executable)], check=True)
