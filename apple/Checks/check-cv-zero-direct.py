#!/usr/bin/env python3
"""Area 29 regression: execute current CV search and zero-direct-match presenter branches.
No network or personal files. Production Swift files are compiled without edits.
The actual result bindings, NativeList decisions and Start import guard are extracted verbatim.
A recording view adapter observes copy/actions; this is not rendered iOS evidence.
"""
from pathlib import Path
import argparse, datetime, hashlib, json, os, re, subprocess, sys, time

ROOT = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--source", type=Path, default=ROOT / "apple/AhmadCareer")
parser.add_argument("--output", type=Path, required=True, help="New directory for receipts and build output.")
parser.add_argument("--module-cache", type=Path, help="Stable, caller-owned Swift module-cache directory.")
args = parser.parse_args()
source = args.source.resolve()
run = args.output.resolve()
run.mkdir(parents=True, exist_ok=False)
(run / "tmp").mkdir()
(run / "runner.py").write_bytes(Path(__file__).read_bytes())
resources = {}
for locale in ["en", "ar"]:
    resources[locale] = json.loads(subprocess.check_output(
        ["plutil", "-convert", "json", "-o", "-", str(source / (locale + ".lproj/Localizable.strings"))], text=True))
(run / "resources.json").write_text(json.dumps(resources, ensure_ascii=False))

def sha(data):
    return hashlib.sha256(data).hexdigest()

def block(text, marker, start=0):
    pos = text.index(marker, start)
    opening = text.index("{", pos + len(marker))
    depth, quote, escape, comment = 1, False, False, False
    i = opening + 1
    while i < len(text):
        c = text[i]
        if comment:
            if c == "\n": comment = False
        elif quote:
            if escape: escape = False
            elif c == "\\": escape = True
            elif c == '"': quote = False
        elif text[i:i+2] == "//":
            comment = True
        elif c == '"':
            quote = True
        elif c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0: return pos, opening, i
        i += 1
    raise ValueError("Unclosed marker: " + marker)

view = (source / "NativeDiscoveryViews.swift").read_text()
start, _, end = block(view, "struct NativeCVJobResults: View")
_, body_open, body_end = block(view, "var body: some View", start)
list_start, _, list_end = block(view, "NativeList", body_open)
if not body_open < list_start < list_end < body_end < end:
    raise ValueError("The results NativeList is outside NativeCVJobResults.body.")

# Keep the production bindings and the complete list closure. The VStack holds
# pinned filter controls outside that list; its layout is outside this host check.
before_list = view[body_open + 1:list_start]
wrapper = re.search(r"(?m)^[ \t]*(VStack)\b", before_list)
bindings_end = list_start
if wrapper:
    bindings_end = body_open + 1 + wrapper.start(1)
    _, wrapper_open, wrapper_end = block(view, "VStack", bindings_end)
    if not wrapper_open < list_start < list_end < wrapper_end < body_end:
        raise ValueError("The results NativeList is outside the expected VStack.")
bindings = view[body_open + 1:bindings_end]
body = view[list_start:list_end + 1]
credit = ""
if "NativeJobSourceCredit." in body:
    credit_start, _, credit_end = block(view, "enum NativeJobSourceCredit")
    credit = view[credit_start:credit_end + 1]
_, sector_open, sector_end = block(view, "private enum Sector", start)
sector = view[sector_open + 1:sector_end]
city_start, _, city_end = block(view, "struct NativeCVResultCityFilter")
city_filter = view[city_start:city_end + 1]
_, filter_open, filter_end = block(view, "private var filtersActive: Bool", start)
filter_body = view[filter_open + 1:filter_end]
_, message_open, message_end = block(view, "private var noDirectMatchMessage: String", start)
message = view[message_open + 1:message_end]
home = (source / "NativeCareerViews.swift").read_text()
guard_start, _, guard_end = block(home, "guard let details = imported.suggestions, search.hasCVRole else")
guard = home[guard_start:guard_end + 1]
def source_range(file, text, first, last):
    return {"file": file, "first_line": text.count("\n", 0, first) + 1,
            "last_line": text.count("\n", 0, last - 1) + 1, "sha256": sha(text[first:last].encode())}

evidence = {
    "presenter_bindings": source_range("NativeDiscoveryViews.swift", view, body_open + 1, bindings_end),
    "presenter_body": source_range("NativeDiscoveryViews.swift", view, list_start, list_end + 1),
    "city_filter": source_range("NativeDiscoveryViews.swift", view, city_start, city_end + 1),
    "start_import_guard": source_range("NativeCareerViews.swift", home, guard_start, guard_end + 1),
}
if credit:
    evidence["licensed_source_credit"] = source_range("NativeDiscoveryViews.swift", view, credit_start, credit_end + 1)
for name, value in [("presenter-bindings.swift.txt", bindings), ("presenter-body.swift.txt", body),
                    ("start-import-guard.swift.txt", guard)]:
    (run / name).write_text(value)

template = r'''

import Foundation
import CoreGraphics
import CoreText
import Darwin

// Recording surface only. Production predicates, strings and state are not rewritten.
struct Entry: Codable { let kind: String; let text: String }
struct RecordedView {
    var entries: [Entry] = []
    func labelStyle(_ value: LabelStyle) -> Self { self }
    func font(_ value: Font) -> Self { self }
    func foregroundStyle(_ value: Int) -> Self { self }
    func fixedSize(horizontal: Bool, vertical: Bool) -> Self { self }
    func listRowBackground(_ value: Self) -> Self { self }
    func listRowSeparator(_ value: Visibility) -> Self { self }
    func accessibilityIdentifier(_ value: String) -> Self { self }
    func accessibilityHidden(_ value: Bool) -> Self { self }
    func listRowInsets(_ value: EdgeInsets) -> Self { self }
    func frame(height: Double) -> Self { self }
    func task<T: Hashable>(id: T, _ action: @escaping @MainActor () async -> Void) -> Self { self }
}
enum LabelStyle { case titleAndIcon }
enum Visibility { case hidden }
enum Font { case subheadline, caption; func weight(_ value: Weight) -> Self { self } }
enum Weight { case semibold }
struct EdgeInsets {}
enum Color { static let clear = RecordedView() }
enum NativeDesign { static let accent = 0; static let muted = 0 }
@resultBuilder enum Recorder {
    static func buildBlock(_ parts: RecordedView...) -> RecordedView { .init(entries: parts.flatMap(\.entries)) }
    static func buildOptional(_ value: RecordedView?) -> RecordedView { value ?? .init() }
    static func buildEither(first: RecordedView) -> RecordedView { first }
    static func buildEither(second: RecordedView) -> RecordedView { second }
}
func NativeList(@Recorder _ body: () -> RecordedView) -> RecordedView { body() }
func Text(_ text: String) -> RecordedView { .init(entries: [.init(kind: "text", text: text)]) }
func Text(_ text: AttributedString) -> RecordedView { Text(String(text.characters)) }
__CREDIT__
func Label(_ text: String, systemImage: String) -> RecordedView { .init(entries: [.init(kind: "label", text: text)]) }
func ProgressView(_ text: String) -> RecordedView { .init(entries: [.init(kind: "progress", text: text)]) }
func Button(_ text: String, action: () -> Void) -> RecordedView { .init(entries: [.init(kind: "button", text: text)]) }
struct Navigation { func openSearchForm() {} }
__CITY_FILTER__
@MainActor struct Presenter {
    enum Sector: String, CaseIterable { __SECTOR__ }
    let search: CVJobSearch
    var sector = Sector.all
    var cityFilter = NativeCVResultCityFilter()
    private var filtersActive: Bool { __FILTER__ }
    let navigation = Navigation()
    var l10n: (String) -> String = { $0 }
    private var filterSummary: String { "Active synthetic filters" }
    private func clearFilters() {}
    private func jobs(_ results: [CVJobSearch.Result], title: String) -> RecordedView {
        .init(entries: [.init(kind: "section", text: l10n(title))])
    }
    private var noDirectMatchMessage: String { __MESSAGE__ }
    @Recorder var body: RecordedView { __BODY__ }
}
@MainActor func startImportIssue(_ imported: CVProfileReader.SearchImport, search: CVJobSearch) -> String? {
    var cvSearchIssue: String?
    func actualGuard() {
        __GUARD__
        _ = details
    }
    actualGuard()
    return cvSearchIssue
}


enum Scenario: String, CaseIterable {
    case related = "zero_direct_with_related", empty = "zero_direct_without_related"
    case failed = "failed_sources", limited = "incomplete_without_failure_claim", mixed = "related_with_source_failure"
    case stale = "stale_only", cycled = "cycled_pagination", ambiguous = "ambiguous_coverage"
}
@MainActor final class FixtureService: CareerDiscoveryServing {
    var scenario: Scenario
    var replayStale = false
    var calls: [String] = []
    let board = DiscoverySource(id: "greenhouse:fictional-area29", name: "Fictional Employer", provider: "greenhouse",
        region: "global", board: "fictional-area29", boardUrl: "https://job-boards.greenhouse.io/fictional-area29", employerCountry: "SA")
    init(_ scenario: Scenario) { self.scenario = scenario }
    func catalog() async throws -> DiscoveryCatalog {
        calls.append("catalog")
        return DiscoveryCatalog(ok: true, version: 1, defaultSources: [board.id], sources: [board],
            limits: DiscoveryLimits(maxSources: 4, pageSize: 50, maxJobsPerSource: 500), notice: "Fictional area 29 fixture")
    }
    func saudiCVFeed(titles: [String]) async throws -> SaudiCVFeedPage? {
        calls.append("licensed-feed")
        if scenario == .failed || scenario == .mixed { throw DiscoveryFailure(message: "Fictional source outage", statusCode: 503) }
        return nil
    }
    func posting(_ id: String, title: String, country: String = "SA", age: TimeInterval = 3_600) -> DiscoveryJob {
        let formatter = ISO8601DateFormatter()
        return DiscoveryJob(id: board.id + ":" + id, sourceId: board.id, sourceName: board.name, provider: "greenhouse",
            title: title, company: board.name, url: board.boardUrl + "/jobs/" + id,
            location: country == "SA" ? "Riyadh, Saudi Arabia" : "Dubai, United Arab Emirates",
            country: country, remote: false, summary: "Fictional test posting",
            publishedAt: formatter.string(from: Date().addingTimeInterval(-age)),
            updatedAt: nil, checkedAt: formatter.string(from: Date()), stale: false)
    }
    func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
        calls.append(cursor != nil ? "search:next" : query.keywords.isEmpty ? "search:fallback" : "search:role")
        if scenario == .failed { throw DiscoveryFailure(message: "Fictional source outage", statusCode: 503) }
        let jobs: [DiscoveryJob]
        if query.keywords.isEmpty && (scenario == .related || scenario == .mixed) {
            jobs = [posting("related", title: "Backend Engineer"), posting("foreign", title: "Backend Engineer", country: "AE"),
                    posting("old", title: "Backend Engineer", age: 40 * 86_400)]
        } else if query.keywords.isEmpty && scenario == .empty { jobs = [posting("unrelated", title: "Accountant")] }
        else if scenario == .stale {
            var job = posting("prior", title: "Software Engineer")
            job.stale = replayStale
            jobs = [job]
        }
        else { jobs = [] }
        let stamp = ISO8601DateFormatter().string(from: Date())
        let limited = scenario == .limited
        let status = DiscoverySourceStatus(id: board.id, name: board.name, provider: board.provider,
            boardUrl: board.boardUrl, status: replayStale ? "stale" : "fresh", checkedAt: stamp,
            availableCount: jobs.count, matchedCount: jobs.count, limited: limited, error: nil)
        return DiscoveryPage(ok: true, version: 1, generatedAt: stamp,
            status: limited || replayStale || scenario == .ambiguous ? "partial" : "complete",
            jobs: jobs, sources: [status], nextCursor: scenario == .cycled ? "fictional-cycle" : nil, totalMatches: jobs.count,
            limited: limited, notice: "Fictional area 29 fixture")
    }
}
func fictionalPDF(_ lines: [String]) -> Data {
    let data = CFDataCreateMutable(nil, 0)!
    let consumer = CGDataConsumer(data: data)!
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let context = CGContext(consumer: consumer, mediaBox: &box, nil)!
    context.beginPDFPage(nil)
    context.textMatrix = .identity
    let font = CTFontCreateWithName("Helvetica" as CFString, 16, nil)
    for (index, line) in lines.enumerated() {
        context.textPosition = CGPoint(x: 60, y: 720 - 28 * index)
        let attributes = [NSAttributedString.Key(kCTFontAttributeName as String): font]
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: attributes)), context)
    }
    context.endPDFPage()
    context.closePDF()
    return data as Data
}

struct AssertionRecord: Codable { let name: String; let passed: Bool; let category: String }
struct Observation: Codable {
    let scenario: String
    let incomplete: Bool
    let canLoadMore: Bool
    let hasCVRole: Bool
    let directMatches: Int
    let relatedJobIDs: [String]
    let calls: [String]
    let copy: [Entry]
    let arabicResourceCopy: [Entry]
    let importIssue: String?
}
@MainActor final class Suite {
    var checks: [AssertionRecord] = []
    var observations: [Observation] = []
    let resources: [String: [String: String]] = {
        let data = try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))
        return try! JSONDecoder().decode([String: [String: String]].self, from: data)
    }()
    func check(_ value: Bool, _ name: String, category: String = "semantic") {
        checks.append(.init(name: name, passed: value, category: category))
        print("\(value ? "PASS" : "FAIL") \(name)")
    }
    func observe(_ id: String, _ search: CVJobSearch, service: FixtureService, issue: String? = nil) -> [String] {
        let presenter = Presenter(search: search)
        let copy = presenter.body.entries
        var arabic = presenter
        arabic.l10n = { self.resources["ar"]?[$0] ?? "MISSING:" + $0 }
        let arabicCopy = arabic.body.entries
        check(copy.allSatisfy { resources["en"]?[$0.text] != nil && resources["ar"]?[$0.text]?.isEmpty == false },
              id + " has English and Arabic resources for every displayed message and action")
        let warnings = copy.filter { $0.kind == "label" }
        if let warning = search.coverageWarning {
            let translated = resources["ar"]?[warning]
            check(translated != nil && warnings.map(\.text) == [warning]
                && arabicCopy.filter { $0.kind == "label" }.map(\.text).first == translated
                && arabicCopy.contains { $0.text == resources["ar"]?["Retry this search"] },
                id + " presents one warning and the Retry action in both languages")
        }
        observations.append(.init(scenario: id, incomplete: search.incomplete, canLoadMore: search.canLoadMore,
            hasCVRole: search.hasCVRole, directMatches: search.matchingJobs.count,
            relatedJobIDs: search.otherJobs.map(\.id), calls: service.calls, copy: copy,
            arabicResourceCopy: arabicCopy, importIssue: issue))
        print("OBSERVE \(id): direct=\(search.matchingJobs.count), related=\(search.otherJobs.count), incomplete=\(search.incomplete)")
        for row in copy { print("  \(row.kind): \(row.text)") }
        return copy.map(\.text)
    }
    func run() async {
        var aggregate = SaudiCVEmployerBoards.Snapshot(unavailable: true)
        let failure = SaudiCVEmployerBoards.Snapshot(incomplete: true, unavailable: true)
        aggregate.merge(failure)
        aggregate.merge(failure)
        check(aggregate.incomplete && aggregate.unavailable,
              "the direct-board aggregate preserves all-source outage evidence")
        aggregate.merge(.init())
        check(aggregate.incomplete && !aggregate.unavailable,
              "a successful empty direct board disproves a full outage")
        var paged = SaudiCVEmployerBoards.Snapshot(unavailable: true)
        paged.merge(.init(incomplete: true, paginationIncomplete: true))
        paged.merge(.init())
        check(paged.incomplete && paged.paginationIncomplete && !paged.unavailable,
              "successful direct boards preserve the separately proven paging gap")
        paged.merge(failure)
        check(paged.incomplete && !paged.paginationIncomplete && !paged.unavailable,
              "mixed direct-board failure and pagination leave the reason unclassified")
        let imported = await CVProfileReader.importForJobSearch(
            pdfBytes: fictionalPDF(["Fictional Candidate", "Software Engineer", "Riyadh, Saudi Arabia",
                                   "Skills: Python, Swift", "fictional.candidate@example.org"]),
            locale: Locale(identifier: "en"), useAppleIntelligence: false)
        check(imported.suggestions != nil && !imported.searchProfile.headline.isEmpty,
              "actual reader extracts the fictional Software Engineer CV")
        // Navigation publishes this object before its owned start task runs.
        // A valid role with no request yet is not a completed zero-result search.
        let pendingService = FixtureService(.empty)
        let pending = CVJobSearch(profile: imported.searchProfile, service: pendingService)
        check(pending.hasCVRole && !pending.isLoading && !pending.canLoadMore
            && !pending.incomplete && pendingService.calls.isEmpty,
            "the initial recognized-role search has not requested any source")
        let pendingCopy = observe("awaiting_initial_search", pending, service: pendingService)
        check(pendingCopy == ["Searching employer boards…"],
            "a search awaiting its first request presents only searching, without a zero-result conclusion")
        var filteredPending = Presenter(search: pending)
        filteredPending.sector = .government
        let filteredPendingCopy = filteredPending.body.entries.map(\.text)
        check(filteredPendingCopy == ["Searching employer boards…"],
            "initial filters do not turn an unstarted search into a filter-empty conclusion")

        // Cancellation resets the start guard. Its incomplete result must remain
        // distinguishable from an object whose first attempt has not begun.
        let interruptedService = FixtureService(.empty)
        let interrupted = CVJobSearch(profile: imported.searchProfile, service: interruptedService)
        let interruptedTask = Task { @MainActor in await interrupted.start() }
        interruptedTask.cancel()
        await interruptedTask.value
        check(interrupted.incomplete && !interrupted.isLoading && !interrupted.canLoadMore,
            "an interrupted first attempt settles with incomplete coverage")
        let interruptedCopy = observe("interrupted_initial_search", interrupted, service: interruptedService)
        check(interruptedCopy.contains("Some job sources could not be fully checked.")
            && interruptedCopy.contains("Retry this search")
            && !interruptedCopy.contains("Searching employer boards…")
            && !interruptedCopy.contains("No matching Saudi jobs from the past 30 days in the sources we checked."),
            "interruption retains its warning and recovery instead of an initial spinner or completed zero")

        var signatures: [String: [String]] = [:]
        for scenario in Scenario.allCases {
            let service = FixtureService(scenario)
            let search = CVJobSearch(profile: imported.searchProfile, service: service, includeSaudiBoards: true,
                directBoards: {
                    if service.scenario == .failed || service.replayStale {
                        return SaudiCVEmployerBoards.Snapshot(incomplete: true, unavailable: true)
                    }
                    return .init(incomplete: service.scenario == .mixed)
                })
            check(startImportIssue(imported, search: search) == nil, scenario.rawValue + " passes the actual Start import guard")
            await search.start()
            if scenario == .stale {
                check(search.matchingJobs.count == 1 && search.coverageWarning == nil,
                      "stale fixture starts with one current direct match")
                service.replayStale = true
                await search.retry()
            }
            check(!search.isLoading && !search.canLoadMore, scenario.rawValue + " completes the bounded fixture")
            let strings = observe(scenario.rawValue, search, service: service)
            signatures[scenario.rawValue] = strings
            switch scenario {
            case .related, .mixed:
                check(search.matchingJobs.isEmpty && search.otherJobs.map(\.id) == [service.board.id + ":related"],
                      scenario.rawValue + " keeps only the recent Saudi related job and rejects foreign and old rows")
                check(service.calls.contains("search:role") && service.calls.contains("search:fallback"),
                      scenario.rawValue + " reaches related results through the real fallback search")
                let title = scenario == .mixed ? "No direct CV matches from the sources checked so far."
                    : "No direct CV matches from the past 30 days in the sources we checked."
                check(strings.contains(title) && strings.contains("Related jobs in Saudi Arabia") &&
                      !strings.contains("Jobs matching your CV") &&
                      !strings.contains("No matching Saudi jobs from the past 30 days in the sources we checked."),
                      scenario.rawValue + " separates direct zero from the retained related section")
                if scenario == .mixed {
                    check(search.incomplete && strings.contains("Retry this search") &&
                          strings.contains("Some job sources could not be fully checked.") &&
                          !strings.contains("Some job sources returned partial results."),
                          "a source failure preserves related rows and gives a truthful coverage warning")
                }
            case .empty:
                check(search.matchingJobs.isEmpty && search.otherJobs.isEmpty && !search.incomplete,
                      "fresh unrelated Accountant does not become a related Software Engineer result")
                check(strings.contains("No matching Saudi jobs from the past 30 days in the sources we checked.") &&
                      strings.contains("Search other roles") && !strings.contains("Retry this search"),
                      "completed zero has its own empty state and manual search recovery")
            case .failed, .limited, .cycled, .ambiguous:
                let expected: String
                switch scenario {
                case .failed: expected = "No job source could be checked."
                case .limited, .cycled: expected = "Some result pages could not be fully checked."
                default: expected = "Some job sources could not be fully checked."
                }
                check(search.matchingJobs.isEmpty && search.otherJobs.isEmpty && search.incomplete,
                      scenario.rawValue + " remains incomplete with zero accepted jobs")
                check(strings.contains(expected) &&
                      strings.contains("Retry this search") &&
                      !strings.contains("No matching Saudi jobs from the past 30 days in the sources we checked.") &&
                      !strings.contains("Some job sources returned partial results."),
                      scenario.rawValue + " cannot imply a completed zero or invented returned results")
                if scenario == .cycled {
                    check(service.calls.filter { $0 == "search:next" }.count == 2,
                          "one repeated cursor per role and fallback query terminates both pagination chains")
                }
                if scenario == .failed {
                    service.scenario = .empty
                    await search.retry()
                    let recovered = observe("recovery_complete_empty", search, service: service)
                    check(!search.incomplete && recovered.contains("No matching Saudi jobs from the past 30 days in the sources we checked.")
                        && !recovered.contains(expected) && !recovered.contains("Retry this search"),
                        "Retry clears prior outage evidence only after a complete empty response")
                }
            case .stale:
                let warning = "Only earlier listings are available. Current openings could not be checked."
                check(search.matchingJobs.count == 1 && search.matchingJobs.allSatisfy(\.stale) && strings.contains(warning),
                      "a stale-only response keeps the earlier row and gives a dedicated warning")
                service.replayStale = false
                await search.retry()
                let recovered = observe("recovery_current_row", search, service: service)
                check(!search.incomplete && search.matchingJobs.count == 1
                    && search.matchingJobs.allSatisfy { !$0.stale } && !recovered.contains(warning)
                    && !recovered.contains("Retry this search"),
                    "Retry restores the same current row and clears the stale-only warning")
            }
        }
        let contactOnly = await CVProfileReader.importForJobSearch(
            pdfBytes: fictionalPDF(["Fictional Candidate", "fictional.candidate@example.org", "Riyadh, Saudi Arabia"]),
            locale: Locale(identifier: "en"), useAppleIntelligence: false)
        let service = FixtureService(.empty)
        let noRole = CVJobSearch(profile: contactOnly.searchProfile, service: service)
        let issue = startImportIssue(contactOnly, search: noRole)
        check(contactOnly.suggestions != nil && !noRole.hasCVRole && issue != nil,
              "actual Start guard rejects readable contact-only CV details without a recognized role")
        let noRoleCopy = observe("no_recognized_role", noRole, service: service, issue: issue)
        signatures["no_recognized_role"] = noRoleCopy
        check(noRoleCopy.contains("We couldn’t identify a job title in your CV.") &&
              noRoleCopy.contains("Search jobs") &&
              !noRoleCopy.contains("No matching Saudi jobs from the past 30 days in the sources we checked."),
              "defensive empty results state explains missing role and offers manual search")
        var filtered = Presenter(search: noRole)
        filtered.sector = .government
        let filteredCopy = filtered.body.entries.map(\.text)
        check(filteredCopy.contains("We couldn’t identify a job title in your CV.") &&
              !filteredCopy.contains("No loaded jobs match these filters."),
              "missing role takes priority over a filter-empty explanation")
        let four = [signatures["zero_direct_with_related"]!, signatures["zero_direct_without_related"]!,
                    signatures["failed_sources"]!, signatures["no_recognized_role"]!]
        check(Set(four.map { $0.joined(separator: "\n") }).count == 4,
              "the four assigned area 29 states have distinct recorded presentations")
    }
}
@main struct Main {
    @MainActor static func main() async throws {
        let suite = Suite()
        await suite.run()
        struct Receipt: Codable {
            let scenarios: Int
            let assertions: Int
            let passed: Int
            let failed: Int
            let observations: [Observation]
            let checks: [AssertionRecord]
        }
        let failed = suite.checks.filter { !$0.passed }.count
        let receipt = Receipt(scenarios: suite.observations.count, assertions: suite.checks.count,
            passed: suite.checks.count - failed, failed: failed, observations: suite.observations, checks: suite.checks)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(receipt).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
        print("RESULT \(receipt.scenarios) scenarios; \(receipt.assertions) assertions; \(receipt.passed) pass; \(failed) fail")
        exit(failed == 0 ? 0 : 1)
    }
}

'''
for key, value in {"__SECTOR__": sector, "__CITY_FILTER__": city_filter, "__FILTER__": filter_body, "__MESSAGE__": message,
                   "__BODY__": bindings + body, "__CREDIT__": credit, "__GUARD__": guard}.items():
    template = template.replace(key, value)
harness = run / "CVZeroDirectCheck.swift"
harness.write_text(template)
inputs = ["MobileApplicationClient.swift", "MobileApplicationState.swift", "CareerFeed.swift",
          "CareerDiscovery.swift", "CVProfileReader.swift"]
manifest = {
    "started_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
    "runner_sha256": sha(Path(__file__).read_bytes()), "source": str(source),
    "capture": json.loads((source / "capture.json").read_text()) if (source / "capture.json").exists() else None,
    "input_sha256": {name: sha((source / name).read_bytes()) for name in inputs + ["NativeDiscoveryViews.swift","NativeCareerViews.swift"]},
    "extraction": evidence, "harness_sha256": sha(harness.read_bytes()),
    "scope": "Offline host semantics of actual source; recording adapter; no simulator or live provider."
}
manifest["source_commit"] = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
manifest["working_tree"] = subprocess.check_output(["git", "status", "--short"], cwd=ROOT, text=True)
compiler = subprocess.check_output(["xcrun", "--sdk", "macosx", "--find", "swiftc"], text=True).strip()
sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
command = [compiler, "-swift-version", "5", "-Onone", "-parse-as-library", "-sdk", sdk,
           "-module-cache-path", str(args.module_cache.resolve() if args.module_cache else run / "module-cache")] + [str(source / name) for name in inputs] + [
               str(harness), "-o", str(run / "cv-zero-direct-check")]
env = dict(os.environ, TMPDIR=str(run / "tmp"))
manifest["compile_command"] = command
stamp = time.monotonic()
print("Compiling actual source into", run, flush=True)
with (run / "compile.log").open("w") as log:
    built = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, env=env)
manifest["compile_exit_code"] = built.returncode
manifest["compile_seconds"] = round(time.monotonic()-stamp, 3)
if built.returncode == 0:
    stamp = time.monotonic()
    executed = subprocess.run([str(run / "cv-zero-direct-check"), str(run / "results.json"), str(run / "resources.json")],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=env)
    (run / "run.log").write_text(executed.stdout)
    print(executed.stdout, end="", flush=True)
    manifest["run_exit_code"] = executed.returncode
    manifest["run_seconds"] = round(time.monotonic()-stamp, 3)
    (run / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2)+"\n")

else:
    print((run / "compile.log").read_text()[-14000:], flush=True)
manifest["finished_at_utc"] = datetime.datetime.now(datetime.timezone.utc).isoformat()
(run / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2)+"\n")
sys.exit(manifest.get("run_exit_code", built.returncode))
