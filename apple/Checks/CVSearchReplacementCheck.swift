import Foundation
import Darwin
import CoreGraphics
import CoreText

// The gate deliberately ignores cancellation, like a synchronous decoder that
// returns after its view/workspace has changed. It then runs the real reader.
actor CVReadGate {
    static let shared = CVReadGate()
    private var held = Set<String>()
    private var entered = Set<String>()
    private var continuations: [String: CheckedContinuation<Bool, Never>] = [:]
    private var cancelled: [String: Bool] = [:]
    func hold(_ name: String) { held.insert(name) }
    func didEnter(_ name: String) -> Bool { entered.contains(name) }
    func enter(_ name: String) async -> Bool {
        entered.insert(name)
        guard held.remove(name) != nil else { return false }
        return await withCheckedContinuation { continuations[name] = $0 }
    }
    func finish(_ name: String, fail: Bool = false) { continuations.removeValue(forKey: name)?.resume(returning: fail) }
    func recordCancellation(_ name: String, value: Bool) { cancelled[name] = value }
    func wasCancelled(_ name: String) -> Bool { cancelled[name] == true }
}

enum GatedCVReader {
    static func importForJobSearch(at url: URL, locale: Locale, useAppleIntelligence: Bool) async throws -> CVProfileReader.SearchImport {
        let fail = await CVReadGate.shared.enter(url.lastPathComponent)
        await CVReadGate.shared.recordCancellation(url.lastPathComponent, value: Task.isCancelled)
        if fail { throw MobileApplicationError(message: "Fictional obsolete read failed") }
        return try await CVProfileReader.importForJobSearch(at: url, locale: locale, useAppleIntelligence: useAppleIntelligence)
    }
}

@MainActor private final class FixtureTokens: ApplicationTokenStore {
    func load(account: String) throws -> String? { nil }
    func save(_ token: String, account: String) throws { throw MobileApplicationError(message: "Unexpected token write") }
    func remove(account: String) throws {}
}

@MainActor private final class PageGate {
    var started = false
    var continuation: CheckedContinuation<DiscoveryPage, Never>?
    func wait() async -> DiscoveryPage {
        await withCheckedContinuation { continuation = $0; started = true }
    }
    func finish(_ page: DiscoveryPage) { continuation?.resume(returning: page); continuation = nil }
}

@MainActor private final class FixtureDiscovery: CareerDiscoveryServing {
    let page: DiscoveryPage
    var nextGate: PageGate?
    var nextFeedGate: PageGate?
    var feedUnavailable = false
    var calls = 0
    private(set) var feedTitles: [[String]] = []
    init() {
        let now = Date()
        let stamp = ISO8601DateFormatter().string(from: now)
        func job(_ id: String, _ title: String, country: String = "SA", age: TimeInterval = 86_400) -> DiscoveryJob {
            DiscoveryJob(id: "greenhouse:fictional:\(id)", sourceId: "greenhouse:fictional", sourceName: "Fictional Board",
                         provider: "greenhouse", title: title, company: "Fictional Employer",
                         url: "https://boards.greenhouse.io/fictional/jobs/\(id)",
                         location: country == "SA" ? "Riyadh, Saudi Arabia" : "Paris, France", country: country,
                         remote: false, summary: "Fictional posting for a deterministic local check",
                         publishedAt: ISO8601DateFormatter().string(from: now.addingTimeInterval(-age)),
                         updatedAt: nil, checkedAt: stamp, stale: false)
        }
        let jobs = [job("101", "Software Engineer"), job("102", "Accountant"),
                    job("103", "Accountant", country: "FR"), job("104", "Accountant", age: 31 * 86_400)]
        page = DiscoveryPage(ok: true, version: 1, generatedAt: stamp, status: "complete", jobs: jobs,
                             sources: [DiscoverySourceStatus(id: "greenhouse:fictional", name: "Fictional Board",
                                provider: "greenhouse", boardUrl: "https://boards.greenhouse.io/fictional",
                                status: "fresh", checkedAt: stamp, availableCount: jobs.count,
                                matchedCount: jobs.count, limited: false, error: nil)],
                             nextCursor: nil, totalMatches: jobs.count, limited: false, notice: "Synthetic fixture")
    }
    func catalog() async throws -> DiscoveryCatalog {
        DiscoveryCatalog(ok: true, version: 1, defaultSources: ["greenhouse:fictional"],
                         sources: [DiscoverySource(id: "greenhouse:fictional", name: "Fictional Board",
                            provider: "greenhouse", region: "global", board: "fictional",
                            boardUrl: "https://boards.greenhouse.io/fictional", employerCountry: "SA")],
                         limits: DiscoveryLimits(maxSources: 4, pageSize: 50, maxJobsPerSource: 200), notice: "Synthetic fixture")
    }
    func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
        calls += 1
        if let gate = nextGate { nextGate = nil; return await gate.wait() }
        return page
    }
    func saudiCVFeed(titles: [String]) async throws -> SaudiCVFeedPage? {
        feedTitles.append(titles)
        if feedUnavailable { return nil }
        let response: DiscoveryPage
        if let gate = nextFeedGate { nextFeedGate = nil; response = await gate.wait() }
        else { response = page }
        let jobs = response.jobs.map { job in
            DiscoveryJob(id: "headcount:sa:" + String(job.id.split(separator: ":").last!), sourceId: "headcount:sa",
                         sourceName: "Headcount Labs", provider: "headcount", title: job.title, company: "",
                         url: job.url, location: job.location, country: job.country, remote: job.remote,
                         summary: "", publishedAt: job.publishedAt, updatedAt: nil, checkedAt: job.checkedAt, stale: job.stale)
        }
        return SaudiCVFeedPage(ok: true, version: 1, status: "complete", jobs: jobs, limited: false)
    }
}

@MainActor private final class ReplacementSuite {
    let root: URL
    var assertions = 0
    var scenarios = 0
    init(root: URL) { self.root = root }
    func check(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
        guard try value() else { throw MobileApplicationError(message: "FAIL: " + message) }
        assertions += 1
    }
    func waitUntil(_ condition: () async -> Bool) async throws {
        for _ in 0..<5_000 {
            if await condition() { return }
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        throw MobileApplicationError(message: "Timed out waiting for a fictional fixture")
    }
    func cv(_ role: String, city: String = "Riyadh") -> Data {
        Data("""
        Fictional Candidate
        \(role)
        fictional@example.invalid
        \(city), Saudi Arabia
        Target roles: \(role)
        Professional Summary
        \(role) seeking relevant work in Saudi Arabia
        Experience
        \(role)
        Fictional Employer
        2022 - Present
        Skills
        \(role == "Accountant" ? "Accounting, Excel, Financial Reporting" : "Python, Swift, Software Development")
        """.utf8)
    }
    func pdf(_ role: String, city: String = "Riyadh") -> Data {
        pdf(text: String(decoding: cv(role, city: city), as: UTF8.self))
    }
    func pdf(text: String) -> Data {
        let bytes = CFDataCreateMutable(nil, 0)!
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: CGDataConsumer(data: bytes)!, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        context.textMatrix = .identity
        let font = CTFontCreateWithName("Helvetica" as CFString, 16, nil)
        for (index, line) in text.components(separatedBy: .newlines).enumerated() {
            context.textPosition = CGPoint(x: 60, y: 720 - 28 * index)
            let attributes = [NSAttributedString.Key(kCTFontAttributeName as String): font]
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: attributes)), context)
        }
        context.endPDFPage()
        context.closePDF()
        return bytes as Data
    }
    func state(_ folder: URL) throws -> PhoneApplicationState {
        try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
    }
    func store(_ folder: URL) -> NativeApplicationsStore {
        NativeApplicationsStore(folder: folder, credentials: FixtureTokens(), clientFactory: { _, _ in
            throw MobileApplicationError(message: "This check must never create a network client")
        })
    }
    func fixture(_ name: String, startsWithCV: Bool = true) async throws -> (HostStartScreen, FixtureDiscovery, URL, URL, URL, PhoneRecordScope) {
        let folder = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let aURL = folder.appendingPathComponent(name + "-A.txt"), bURL = folder.appendingPathComponent(name + "-B.txt")
        try cv("Software Engineer").write(to: aURL)
        try cv("Accountant", city: "Jeddah").write(to: bURL)
        let imported = try await CVProfileReader.importForJobSearch(at: aURL, locale: Locale(identifier: "en"), useAppleIntelligence: false)
        try check(imported.searchProfile.targetRoleShortcuts.contains("Software Engineer"),
                  "The actual fictional CV parser identifies the starting role")
        var value = PhoneApplicationState()
        value.profile.firstName = "Fictional"; value.profile.lastName = "Candidate"
        value.profile.email = "fictional@example.invalid"; value.profile.city = "Riyadh"; value.profile.country = "SA"
        value.profile.targetRoles = "Software Engineer"
        try value.profile.selectResume(SyntheticPDF.onePage, filename: "Application-only.pdf")
        if startsWithCV {
            value.searchCV = PhoneSearchCV(filename: "Saved-A.txt", bytes: imported.sourceBytes,
                                          profile: imported.searchProfile, isPartial: imported.isPartial)
        }
        var other = PhoneApplicationState()
        other.serviceAddress = "https://workspace-b.example.invalid"; other.workspaceID = "fictional-b"
        other.profile = value.profile
        let pdfB = Data(String(decoding: SyntheticPDF.onePage, as: UTF8.self)
            .replacingOccurrences(of: "612 792", with: "595 842").utf8)
        try other.profile.selectResume(pdfB, filename: "Workspace-B-application.pdf")
        value.workspaceDrafts = [other.activeDraft]
        try JSONEncoder().encode(value).write(to: folder.appendingPathComponent("phone-draft.json"))
        let service = FixtureDiscovery()
        let discovery = CareerDiscoveryStore(file: folder.appendingPathComponent("discovery-v1.json"), service: service)
        return (HostStartScreen(applications: store(folder), discovery: discovery), service, folder, aURL, bURL, other.recordScope)
    }

    func workspaceReplacement(lateFailure: Bool) async throws {
        let name = lateFailure ? "late-error" : "late-success"
        let (screen, service, folder, aURL, bURL, scopeB) = try await fixture(name)
        let oldID = screen.applications.searchCVIdentifier
        screen.open(screen.discovery.cvJobSearch(for: screen.applications.savedCVSearch!.profile), partialRead: false)
        await CVReadGate.shared.hold(aURL.lastPathComponent)
        screen.pick(.success(aURL))
        try await waitUntil { await CVReadGate.shared.didEnter(aURL.lastPathComponent) }
        let taskA = screen.pendingRead
        try check(screen.readingCV, "Workspace A really has an in-flight import")
        try check(screen.applications.openPhoneWorkspace(scopeB, context: screen.applications.workspaceActionContext),
                  "The production store switches to workspace B")
        screen.workspaceChanged() // Actual Start and root observer bodies.
        let expectedPDF = screen.applications.profile
        try check(expectedPDF.resumeData != SyntheticPDF.onePage, "B starts with its own distinct valid application PDF")
        try check(!screen.readingCV, "Workspace B must enable CV selection before workspace A's read returns")
        try check(screen.navigation.cvJobSearch == nil && screen.applications.savedCVSearch == nil,
                  "Workspace B has no CV results or saved search CV from A")
        await CVReadGate.shared.hold(bURL.lastPathComponent)
        screen.pick(.success(bURL))
        try await waitUntil { await CVReadGate.shared.didEnter(bURL.lastPathComponent) }
        let taskB = screen.pendingRead
        try check(screen.readingCV, "B can start its own import while A is still blocked")
        await CVReadGate.shared.finish(aURL.lastPathComponent, fail: lateFailure)
        await taskA?.value
        let cancelled = await CVReadGate.shared.wasCancelled(aURL.lastPathComponent)
        try check(cancelled, "Workspace cancellation reaches the owned detached read")
        try check(screen.readingCV && screen.cvSearchIssue == nil && screen.applications.savedCVSearch == nil,
                  "A's late completion cannot reset B's busy state, publish an error, or save A's CV")
        await CVReadGate.shared.finish(bURL.lastPathComponent)
        await taskB?.value
        try check(!screen.readingCV && screen.cvSearchIssue == nil, "Only B's completion releases its loading state")
        try check(screen.applications.searchCVFilename == bURL.lastPathComponent
                  && screen.applications.savedCVSearch?.profile.targetRoleShortcuts.contains("Accountant") == true,
                  "B commits its own parsed CV and search role")
        try check(screen.applications.profile.resumeData == expectedPDF.resumeData
                  && screen.applications.profile.resumeSHA256 == expectedPDF.resumeSHA256
                  && screen.applications.profile.resumeName == expectedPDF.resumeName,
                  "Changing the search CV preserves the application PDF bytes, digest, and filename")
        let saved = try state(folder)
        try check(saved.searchCV?.bytes == cv("Accountant", city: "Jeddah")
                  && saved.workspaceDrafts.first(where: { $0.scope.isLocal })?.searchCV?.id == oldID,
                  "The new CV is stored only in B and A retains its previous saved source")
        guard let current = screen.navigation.cvJobSearch else { throw MobileApplicationError(message: "Missing B search") }
        try await waitUntil { current.paginationRevision > 0 && !current.isLoading }
        try check(current.matchingJobs.map(\.id) == ["headcount:sa:102"] && current.otherJobs.isEmpty,
                  "B matches the new role and excludes the old role, foreign job, and 31-day-old job")

        let reopened = store(folder)
        let coldNavigation = NativeCareerNavigation()
        try check(reopened.workspaceScope == scopeB && reopened.searchCVFilename == bURL.lastPathComponent
                  && reopened.profile.resumeData == expectedPDF.resumeData
                  && reopened.profile.resumeSHA256 == expectedPDF.resumeSHA256
                  && reopened.profile.resumeName == expectedPDF.resumeName
                  && coldNavigation.cvJobSearch == nil, "Cold reopen keeps B's CV without reviving an old CV result object")
        let fresh = CVJobSearch(profile: reopened.savedCVSearch!.profile, service: service)
        await fresh.start()
        try check(fresh.matchingJobs.map(\.id) == ["headcount:sa:102"], "Cold reopen searches using B's saved role")
        try check(reopened.openPhoneWorkspace(PhoneRecordScope(), context: reopened.workspaceActionContext)
                  && reopened.searchCVIdentifier == oldID && reopened.profile.resumeData == SyntheticPDF.onePage,
                  "Returning to A restores A's original search CV and application PDF")
        scenarios += 1
        print("PASS \(name): workspace switch, overlapping imports, late completion, PDF preservation, cold reopen")
    }

    func cancelAndReplaceDuringSearch() async throws {
        let (screen, service, folder, _, bURL, _) = try await fixture("replace-search")
        let oldID = screen.applications.searchCVIdentifier
        let old = screen.discovery.cvJobSearch(for: screen.applications.savedCVSearch!.profile)
        let pageGate = PageGate(); service.nextFeedGate = pageGate
        screen.open(old, partialRead: false)
        try await waitUntil { pageGate.started }
        screen.pick(.failure(CocoaError(.userCancelled)))
        try await waitUntil { !screen.readingCV }
        try check(screen.applications.searchCVIdentifier == oldID && screen.navigation.cvJobSearch === old
                  && screen.cvSearchIssue == nil && screen.applications.profile.resumeData == SyntheticPDF.onePage,
                  "Cancelling Files preserves the saved CV, current search, and application PDF")
        screen.pick(.success(bURL))
        try await waitUntil { !screen.readingCV }
        try check(screen.cvSearchIssue == nil && screen.applications.searchCVIdentifier != oldID,
                  "A replacement can complete while the old search is still awaiting a response")
        guard let replacement = screen.navigation.cvJobSearch else { throw MobileApplicationError(message: "Missing replacement search") }
        try check(replacement !== old, "Replacement owns a separate CV search instance")
        try await waitUntil { replacement.paginationRevision > 0 && !replacement.isLoading }
        pageGate.finish(service.page)
        try await waitUntil { old.paginationRevision > 0 && !old.isLoading }
        try check(screen.navigation.cvJobSearch === replacement
                  && old.results.isEmpty && replacement.matchingJobs.map(\.id) == ["headcount:sa:102"],
                  "An old CV search response cannot replace the new CV results")
        try check((try state(folder)).searchCV?.bytes == cv("Accountant", city: "Jeddah")
                  && screen.applications.profile.resumeData == SyntheticPDF.onePage,
                  "Replacement persistence and application PDF remain independent")
        scenarios += 1
        print("PASS replacement: Files cancellation and late old CV search response")
    }

    func lateManualResponse() async throws {
        let (screen, service, folder, _, _, scopeB) = try await fixture("manual-response")
        let pageGate = PageGate(); service.nextGate = pageGate
        screen.discovery.query.keywords = "Software Engineer"
        let task = Task { await screen.discovery.search() }
        try await waitUntil { pageGate.started }
        try check(screen.applications.openPhoneWorkspace(scopeB, context: screen.applications.workspaceActionContext), "Switch before manual search returns")
        screen.workspaceChanged()
        pageGate.finish(service.page); await task.value
        try check(screen.discovery.jobs.isEmpty && screen.discovery.query.keywords.isEmpty
                  && screen.applications.savedCVSearch == nil, "Late manual search cannot populate another workspace")
        let reopened = CareerDiscoveryStore(file: folder.appendingPathComponent("discovery-v1.json"), service: service)
        reopened.attach(to: scopeB)
        try check(reopened.jobs.isEmpty && reopened.query.keywords.isEmpty, "Late manual response stays absent after cold reopen")
        scenarios += 1
        print("PASS manual response: workspace boundary and cold reopen")
    }

    func pickerAcrossWorkspace() async throws {
        let (screen, _, _, aURL, _, scopeB) = try await fixture("picker-switch")
        screen.chooseCV()
        try check(screen.applications.openPhoneWorkspace(scopeB, context: screen.applications.workspaceActionContext), "Switch with Files open")
        screen.workspaceChanged()
        screen.findJobs(.success(aURL))
        try check(!screen.readingCV && screen.applications.savedCVSearch == nil && screen.navigation.cvJobSearch == nil,
                  "A dismissed picker callback cannot import the old workspace CV")
        scenarios += 1
        print("PASS picker: old Files callback rejected after workspace switch")
    }

    func pairedPDFReplacement() async throws {
        let firstPDF = pdf("Software Engineer")
        let nextPDF = pdf("Accountant", city: "Jeddah")
        for (name, initialPDF, removed, shouldReplace) in [
            ("paired", firstPDF, false, true),
            ("distinct", SyntheticPDF.onePage, false, false),
            ("removed", firstPDF, true, false)
        ] {
            let folder = root.appendingPathComponent("pdf-" + name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let firstURL = folder.appendingPathComponent("Search-A.pdf")
            let nextURL = folder.appendingPathComponent("Search-B.pdf")
            try firstPDF.write(to: firstURL)
            try nextPDF.write(to: nextURL)
            let imported = try await CVProfileReader.importForJobSearch(at: firstURL, locale: Locale(identifier: "en"), useAppleIntelligence: false)
            try check(imported.searchProfile.targetRoleShortcuts.contains("Software Engineer"), "The first fictional PDF supplies a real parsed role")
            var value = PhoneApplicationState()
            value.profile.firstName = "Fictional"; value.profile.lastName = "Candidate"
            value.profile.email = "fictional@example.invalid"; value.profile.city = "Riyadh"; value.profile.country = "SA"
            try value.profile.selectResume(initialPDF, filename: shouldReplace ? "Application-A.pdf" : "Search-A.pdf")
            if removed { value.profile.removeResume() }
            value.searchCV = PhoneSearchCV(filename: firstURL.lastPathComponent, bytes: firstPDF,
                                          profile: imported.searchProfile, isPartial: imported.isPartial)
            try JSONEncoder().encode(value).write(to: folder.appendingPathComponent("phone-draft.json"))
            let service = FixtureDiscovery()
            let discovery = CareerDiscoveryStore(file: folder.appendingPathComponent("discovery-v1.json"), service: service)
            let screen = HostStartScreen(applications: store(folder), discovery: discovery)
            try check(screen.applications.applicationPDFMatchesSearchCV == shouldReplace,
                      "Only byte-and-digest paired PDFs can replace the application PDF")
            screen.pick(.success(nextURL))
            try await waitUntil { !screen.readingCV }
            try check(screen.cvSearchIssue == nil && screen.applications.searchCVFilename == nextURL.lastPathComponent,
                      "The actual Start import saves the new fictional search PDF")
            let saved = try state(folder)
            try check(saved.searchCV?.bytes == nextPDF, "The new search PDF is stored in its workspace")
            if shouldReplace {
                try check(saved.profile.resumeData == nextPDF && saved.profile.resumeName == nextURL.lastPathComponent
                          && saved.profile.resumeSHA256 == ApplicationReadWire.sha256(nextPDF)
                          && saved.profile.resumeChanged && !saved.profile.resumeRemoved,
                          "A paired application PDF follows the new CV with verified bytes and digest")
            } else if removed {
                try check(saved.profile.resumeRemoved && saved.profile.resumeData == nil && saved.profile.resumeSHA256 == nil,
                          "An intentionally removed application PDF stays removed")
            } else {
                try check(saved.profile.resumeData == initialPDF && saved.profile.resumeName == firstURL.lastPathComponent
                          && saved.profile.resumeSHA256 == ApplicationReadWire.sha256(initialPDF),
                          "A distinct application PDF survives even when its filename matches the old search CV")
            }
            scenarios += 1
            print("PASS pdf-\(name): real Start import preserves application PDF ownership")
        }
    }

    func rolelessPDFStartsAndColdReopens() async throws {
        let folder = root.appendingPathComponent("roleless-pdf")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("Fictional Graduate.pdf")
        let bytes = pdf(text: """
        Full name: Ada Example
        Email: ada@example.invalid
        Education
        Example University
        Graduated 2026
        """)
        try bytes.write(to: url)
        let input = try await CVProfileReader.importForJobSearch(at: url, locale: Locale(identifier: "en"),
                                                                useAppleIntelligence: false)
        try check(input.suggestions?.values[.email] == "ada@example.invalid"
                  && input.searchProfile.targetRoles.isEmpty && input.searchProfile.headline.isEmpty,
                  "The real parser reads the graduate CV without inventing a role")
        let service = FixtureDiscovery()
        let discoveryFile = folder.appendingPathComponent("discovery-v1.json")
        let screen = HostStartScreen(applications: store(folder),
                                     discovery: CareerDiscoveryStore(file: discoveryFile, service: service))
        screen.pick(.success(url))
        try await waitUntil { !screen.readingCV }
        try check(screen.cvSearchIssue == nil && screen.applications.searchCVFilename == url.lastPathComponent
                  && screen.navigation.selectedTab == 1,
                  "The Start import saves the roleless CV and opens Search without another action")

        func requireBroadOpenings(_ screen: HostStartScreen) async throws {
            try await waitUntil { screen.navigation.cvJobSearch?.lastFinishedAt != nil }
            let search = screen.navigation.cvJobSearch!
            try check(search.matchingJobs.isEmpty && Set(search.results.map(\.job.id)) == ["headcount:sa:101", "headcount:sa:102"]
                      && search.results.allSatisfy { $0.basis == .saudiOpening },
                      "Only recent Saudi postings appear and every row is a broad opening")
        }
        try await requireBroadOpenings(screen)
        let reopened = HostStartScreen(applications: store(folder),
                                       discovery: CareerDiscoveryStore(file: discoveryFile, service: service))
        reopened.coldStart()
        try await requireBroadOpenings(reopened)
        try check(reopened.navigation.selectedTab == 0 && reopened.navigation.cvSource?.id == screen.navigation.cvSource?.id
                  && reopened.navigation.cvJobSearch?.previewResults.isEmpty == false
                  && service.feedTitles == [[], []],
                  "Cold launch loads the same saved CV with a blank title query and provides a preview on Start")

        for (name, document) in [("Not a CV.pdf", pdf(text: "Invoice 724\nContact: ada@example.invalid\nPayment due within 30 days.")),
                                 ("Empty Education.pdf", pdf(text: "Email: ada@example.invalid\nEducation")),
                                 ("Unreadable.pdf", Data("not a PDF".utf8))] {
            let rejected = folder.appendingPathComponent(name)
            try document.write(to: rejected)
            reopened.pick(.success(rejected))
            try await waitUntil { !reopened.readingCV }
            try check(reopened.cvSearchIssue != nil && reopened.applications.searchCVFilename == url.lastPathComponent
                      && service.feedTitles == [[], []],
                      "\(name) keeps the prior CV and does not request discovery")
        }

        service.feedUnavailable = true
        let offline = HostStartScreen(applications: store(folder),
                                      discovery: CareerDiscoveryStore(file: discoveryFile, service: service))
        offline.coldStart()
        try await waitUntil { offline.navigation.cvJobSearch?.lastFinishedAt != nil }
        let failedSearch = offline.navigation.cvJobSearch!
        try check(failedSearch.incomplete && failedSearch.coverageWarning == "No job source could be checked."
                  && failedSearch.results.isEmpty,
                  "An unavailable feed shows missing coverage on cold launch")
        service.feedUnavailable = false
        await failedSearch.refreshWhenDue(after: 0)
        try await requireBroadOpenings(offline)
        try check(!failedSearch.incomplete && service.feedTitles == [[], [], [], []],
                  "A due automatic retry recovers the roleless search without a tap")
        scenarios += 1
        print("PASS roleless PDF: automatic import, Saudi broad openings, cold launch, invalid file rejection and retry")
    }

    func identifierChangeKeepsOpenedSearch() async throws {
        for replacing in [false, true] {
            let name = replacing ? "identifier-replacement" : "identifier-first-import"
            let (screen, service, _, aURL, bURL, scopeB) = try await fixture(name, startsWithCV: replacing)
            // The single-argument SwiftUI observer captures the previous body's values.
            let identifierChanged = screen.cvIdentifierObserver()
            screen.pick(.success(replacing ? bURL : aURL))
            await screen.pendingRead?.value
            guard let opened = screen.navigation.cvJobSearch else {
                throw MobileApplicationError(message: "Missing imported CV search")
            }
            try await waitUntil { opened.paginationRevision > 0 && !opened.isLoading }
            let requests = service.feedTitles.count
            identifierChanged()
            screen.coldStart()
            guard let current = screen.navigation.cvJobSearch else {
                throw MobileApplicationError(message: "Missing current CV search")
            }
            try await waitUntil { current.paginationRevision > 0 && !current.isLoading }
            try check(current === opened && service.feedTitles.count == requests && requests == 1,
                      "The delayed CV identifier observer preserves the opened search without another feed request")
            try check(service.feedTitles.flatMap { $0 }.allSatisfy {
                !$0.localizedCaseInsensitiveContains("Fictional") && !$0.localizedCaseInsensitiveContains("Candidate")
                    && !$0.contains("@")
            }, "The derived title terms exclude the fictional candidate name and email")
            try check(screen.navigation.cvSource?.id == screen.applications.searchCVIdentifier,
                      "The current CV source remains paired with the imported CV")
            try check(screen.applications.openPhoneWorkspace(scopeB, context: screen.applications.workspaceActionContext),
                      "The observer check can move to a separate workspace")
            identifierChanged()
            try check(screen.navigation.cvJobSearch == nil && screen.navigation.cvSource == nil,
                      "The same observer still clears a search that no longer belongs to the active workspace")
            scenarios += 1
            print("PASS \(name): delayed identifier notification, one feed request, workspace invalidation")
        }
    }

    func run() async throws {
        try await identifierChangeKeepsOpenedSearch()
        try await rolelessPDFStartsAndColdReopens()
        try await workspaceReplacement(lateFailure: false)
        try await workspaceReplacement(lateFailure: true)
        try await cancelAndReplaceDuringSearch()
        try await lateManualResponse()
        try await pickerAcrossWorkspace()
        try await pairedPDFReplacement()
        print("CV replacement: \(scenarios) deterministic scenarios, \(assertions) assertions passed")
        print("HOST ONLY: actual import/navigation hooks, parser, persistence and matcher; fictional TXT/PDF CVs")
    }
}

@main private struct Check {
    @MainActor static func main() async {
        do {
            let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
            try await ReplacementSuite(root: root).run()
        } catch {
            print(error.localizedDescription)
            exit(1)
        }
    }
}
