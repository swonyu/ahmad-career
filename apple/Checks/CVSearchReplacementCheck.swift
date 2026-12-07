import Foundation
import Darwin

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
    var calls = 0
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
    func state(_ folder: URL) throws -> PhoneApplicationState {
        try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
    }
    func store(_ folder: URL) -> NativeApplicationsStore {
        NativeApplicationsStore(folder: folder, credentials: FixtureTokens(), clientFactory: { _, _ in
            throw MobileApplicationError(message: "This check must never create a network client")
        })
    }
    func fixture(_ name: String) async throws -> (HostStartScreen, FixtureDiscovery, URL, URL, URL, PhoneRecordScope) {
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
        value.searchCV = PhoneSearchCV(filename: "Saved-A.txt", bytes: imported.sourceBytes,
                                      profile: imported.searchProfile, isPartial: imported.isPartial)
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
        try check(current.matchingJobs.map(\.id) == ["greenhouse:fictional:102"] && current.otherJobs.isEmpty,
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
        try check(fresh.matchingJobs.map(\.id) == ["greenhouse:fictional:102"], "Cold reopen searches using B's saved role")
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
        let pageGate = PageGate(); service.nextGate = pageGate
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
                  && old.results.isEmpty && replacement.matchingJobs.map(\.id) == ["greenhouse:fictional:102"],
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

    func run() async throws {
        try await workspaceReplacement(lateFailure: false)
        try await workspaceReplacement(lateFailure: true)
        try await cancelAndReplaceDuringSearch()
        try await lateManualResponse()
        try await pickerAcrossWorkspace()
        print("CV replacement: \(scenarios) deterministic scenarios, \(assertions) assertions passed")
        print("HOST ONLY: actual import/navigation hooks, parser, persistence and matcher; fictional TXT CVs and preserved PDF")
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
