#!/usr/bin/env python3
"""Host-only regression for published terms surviving a result-to-detail tap.

Compiles the actual shared SwiftUI component and production localization methods
with inert environment/color adapters. Exercises labels, not rendered geometry.
No app build, simulator, network request, or application state is involved.
"""
import argparse
import json
from pathlib import Path
import platform
import shutil
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[2]
VIEWS = "apple/AhmadCareer/NativeDiscoveryViews.swift"


def block(source, marker):
    start = source.index(marker)
    opening = source.index("{", start)
    depth = 0
    for end in range(opening, len(source)):
        depth += (source[end] == "{") - (source[end] == "}")
        if depth == 0:
            return source[start:end + 1]
    raise AssertionError("Unclosed production declaration: " + marker)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-ref", help="Optional git ref for the expected failing baseline.")
    parser.add_argument("--output-dir", required=True, type=Path)
    args = parser.parse_args()
    output = args.output_dir.resolve()
    output.mkdir(parents=True, exist_ok=True)

    def read(relative):
        if args.source_ref:
            return subprocess.check_output(
                ["git", "show", args.source_ref + ":" + relative], cwd=ROOT, text=True)
        return (ROOT / relative).read_text()

    views = read(VIEWS)
    detail = block(views, "private struct NativeDiscoveryJobDetail: View")
    discovery = read("apple/AhmadCareer/CareerDiscovery.swift")
    assert all(name not in views + discovery for name in (
        "smartRecruitersDescription", "workableDescription",
    )), "Opening SmartRecruiters or Workable results must not fetch employer prose"
    detail_task = detail.split(".task(id: job) {", 1)[1].split(".onChange", 1)[0]
    assert "let source = job.summary" in detail_task and "await Task.detached" in detail_task
    save = block(views, "func saveDiscoveredOpportunity(")
    assert "PhoneSavedPosting.capturing(excerpt: job.summary," in save
    assert "NativeSafariBrowser(url: url)" in detail
    print("PASS detail facts and saved excerpts use only feed summaries; in-app employer link retained", flush=True)
    overview = detail.split("var body: some View {", 1)[1].split("if let cvMatch {", 1)[0]
    invocation = "NativePublishedJobTerms(job: job, presentation: .detail)"
    assert invocation in overview, (
        "Detail overview omits published terms before match explanation and actions")
    assert "job.summary" not in overview and "postingEvidence" not in overview, (
        "Published terms must not depend on a description or extracted evidence")
    assert "NativePublishedJobTerms(job: job)" in views[:views.index("private struct NativePublishedJobTerms")]
    print("PASS detail overview wiring independent of description; result invocation retained", flush=True)

    component = block(views, "private struct NativePublishedJobTerms: View")
    models = discovery[discovery.index("struct DiscoveryJob:"):discovery.index("enum DiscoveryEmployerType:")]
    localization = read("apple/AhmadCareer/NativeLocalization.swift")
    copy = localization[localization.index("struct NativeCopy {"):
                        localization.index("    /// Typed labels and container captions")]
    copy += block(localization, "    func format(") + "\n"
    copy += block(localization, "    func publishedExperience(") + "\n}\n"
    for language in ("en", "ar"):
        folder = output / (language + ".lproj")
        folder.mkdir(exist_ok=True)
        (folder / "Localizable.strings").write_text(
            read("apple/AhmadCareer/" + language + ".lproj/Localizable.strings"))
    (output / "NativeCopyTemplates.json").write_text(
        read("apple/AhmadCareer/NativeCopyTemplates.json"))

    # This fixture invokes only the repository's pure metadata parser.
    fixtures = subprocess.check_output(
        ["node", str(ROOT / "apple/Checks/Fixtures/published-job-terms.mjs")], cwd=ROOT)
    jobs = json.loads(fixtures)
    assert len(jobs) == 4 and all(job["summary"] == "" for job in jobs), "Card fixtures must stay metadata-only"
    (output / "fictional-jobs.json").write_bytes(fixtures)

    adapters = r"""
import Foundation
import SwiftUI

// Host dependency adapters only; production terms and NativeCopy below are unmodified.
@propertyWrapper private struct NativeLocalization {
    var wrappedValue = NativeCopy(locale: Locale(identifier: "en"))
}
private enum NativeDesign {
    static let text = Color.primary
    static let muted = Color.secondary
}
"""
    probe = r"""
@MainActor private extension NativePublishedJobTerms {
    static func inspect(_ job: DiscoveryJob, _ locale: Locale,
                        _ presentation: Presentation) -> [String?] {
        var view = Self(job: job, presentation: presentation)
        view._l10n.wrappedValue = NativeCopy(locale: locale)
        return [view.employment, view.experience, view.accessibilityPrefix]
    }
}

@main private struct PublishedTermsDetailCheck {
    @MainActor static func main() throws {
        let jobs = try JSONDecoder().decode([DiscoveryJob].self,
            from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
        var required = jobs[0]
        required.publishedExperience = PublishedPostingExperience(
            kind: "required", value: "3 years", quantity: 3, upperQuantity: nil,
            unit: "year", atLeast: nil)
        var unsupported = jobs[0]
        unsupported.publishedEmploymentType = "Unstated"
        unsupported.publishedExperience = PublishedPostingExperience(
            kind: "unknown", value: "3 years", quantity: 3, upperQuantity: nil,
            unit: "year", atLeast: nil)
        var invalid = jobs[0]
        invalid.publishedEmploymentType = nil
        invalid.publishedExperience = PublishedPostingExperience(
            kind: "required", value: "5–3 years", quantity: 5, upperQuantity: 3,
            unit: "year", atLeast: nil)
        var legacy = jobs[0]
        legacy.publishedEmploymentType = nil
        legacy.publishedExperience = PublishedPostingExperience(
            kind: "preferred", value: "source duration", quantity: nil,
            upperQuantity: nil, unit: nil, atLeast: nil)
        let cases: [(String, DiscoveryJob, [String?], [String?])] = [
            ("empty description, preferred range", jobs[0],
             ["Part-time", "Preferred experience: 3 to 5 years"],
             ["دوام جزئي", "الخبرة المفضلة: من ٣ إلى ٥ سنوات"]),
            ("empty description, minimum", jobs[1],
             ["Full-time", "Minimum experience: 3 years"],
             ["دوام كامل", "الحد الأدنى للخبرة: ٣ سنوات"]),
            ("absent terms", jobs[2], [nil, nil], [nil, nil]),
            ("contract card", jobs[3], ["Contract", nil], ["عقد", nil]),
            ("required stays required", required,
             ["Part-time", "Required experience: 3 years"],
             ["دوام جزئي", "الخبرة المطلوبة: ٣ سنوات"]),
            ("unsupported terms", unsupported, [nil, nil], [nil, nil]),
            ("invalid range", invalid, [nil, nil], [nil, nil]),
            ("legacy source value", legacy,
             [nil, "Preferred experience: source duration"],
             [nil, "الخبرة المفضلة: source duration"])
        ]
        var count = 0
        var failures: [String] = []
        for (language, code) in [("en", "en"), ("ar", "ar@numbers=arab")] {
            for (name, job, english, arabic) in cases {
                let expected = language == "ar" ? arabic : english
                for presentation in [NativePublishedJobTerms.Presentation.result, .detail] {
                    let actual = NativePublishedJobTerms.inspect(job, Locale(identifier: code), presentation)
                    let labels = actual.prefix(2).map {
                        $0?.replacingOccurrences(of: "\u{2068}", with: "")
                            .replacingOccurrences(of: "\u{2069}", with: "")
                    }
                    let prefix = presentation == .detail ? "discovery.detail" : "cvResults.job"
                    if labels != expected || actual[2] != prefix {
                        failures.append("\(language) \(presentation) \(name): \(actual)")
                    }
                    count += 1
                }
            }
            let sample = NativePublishedJobTerms.inspect(
                jobs[0], Locale(identifier: code), .detail)
            print("Detail \(language) fixture: \(sample[0] ?? "<absent>") | \(sample[1] ?? "<absent>")")
        }
        print("Published terms detail controls \(count); failures \(failures)")
        if !failures.isEmpty { exit(1) }
    }
}
"""
    swift = output / "PublishedTermsDetailCheck.swift"
    swift.write_text(adapters + models + copy + component + probe)
    executable = output / "PublishedTermsDetailCheck"
    compiler = shutil.which("swiftc")
    assert compiler, "A macOS Swift host compiler is required"
    command = [compiler, "-parse-as-library", "-target",
               platform.machine() + "-apple-macosx14.0", "-module-cache-path",
               str(output / "module-cache"), str(swift), "-o", str(executable)]
    print("HOST COMPILE " + json.dumps(command), flush=True)
    subprocess.run(command, check=True)
    subprocess.run([str(executable), str(output / "fictional-jobs.json")], check=True)
    print("PASS host component compile, bilingual labels, qualifier preservation and detail wiring")
    print("LIMIT no native rendering, Dynamic Type geometry, VoiceOver traversal or action reachability checked")


if __name__ == "__main__":
    try:
        main()
    except (AssertionError, subprocess.CalledProcessError) as error:
        print("FAIL " + str(error), file=sys.stderr)
        sys.exit(1)
