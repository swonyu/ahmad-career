import Foundation

@MainActor
private final class PostingTokens: ApplicationTokenStore {
    let token: String?
    init(_ token: String? = nil) { self.token = token }
    func load(account: String) throws -> String? { token }
    func save(_ token: String, account: String) throws {}
    func remove(account: String) throws {}
}

@MainActor
private final class PostingService: MobileApplicationServing {
    let origin = URL(string: MobileApplicationPolicy.hostedServiceOrigin)!
    let workspace = "synthetic-saved-posting-workspace"
    var token: String?
    var jobs: [[String: ApplicationValue]] = []
    var writes: [[String: ApplicationValue]] = []

    var profile: [String: ApplicationValue] {
        var fields = PhoneApplicationProfile().payload()
        fields["revision"] = .number(1)
        fields["resume"] = .null
        return fields
    }

    func request(_ route: String, method: String, body: [String: ApplicationValue]?) async throws -> [String: ApplicationValue] {
        switch (method, route) {
        case ("GET", "workspace"):
            return ["ok": .bool(true), "workspaceId": .string(workspace), "profile": .object(profile),
                    "jobs": .array(jobs.map(ApplicationValue.object)), "attempts": .array([]),
                    "recoverablePlans": .array([]), "activePlanIds": .array([]), "mode": .string("test")]
        case ("POST", "jobs"):
            let submitted = body ?? [:]
            precondition(Set(submitted.keys) == ["url", "title", "company", "location", "country"])
            writes.append(submitted)
            var server = submitted
            server["id"] = .string("service-job")
            server["sourceName"] = .string("New service label")
            server["checkedAt"] = .string("2026-12-02T16:00:00Z")
            server[PhoneSavedPosting.key] = .object([
                "excerpt": .string("This is not the locally captured posting."),
                "sourceName": .string("Injected service example"),
                "checkedAt": .string("2026-12-02T16:00:00Z"),
                "url": submitted["url"]!
            ])
            jobs = [server]
            return ["ok": .bool(true), "job": .object(server)]
        default:
            preconditionFailure("Unexpected synthetic service route: \(method) \(route)")
        }
    }

    func invalidate() {}
}

@main
enum SavedPostingCheck {
    @MainActor static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("saved-posting-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = PostingService()
        let url = "https://jobs.lever.co/synthetic/11111111-1111-4111-8111-111111111111?lever-source=fixture"
        let checkedAt = "2026-11-30T16:00:00Z"
        let source = "Synthetic board"
        let excerpt = "  Test role responsibilities.\nتشمل المهام مراجعة التقارير."
        let posting = PhoneSavedPosting.capturing(excerpt: excerpt, sourceName: source, checkedAt: checkedAt, url: url)!
        precondition(PhoneSavedPosting.capturing(excerpt: " \n", sourceName: source, checkedAt: checkedAt, url: url) == nil)
        precondition(PhoneSavedPosting.capturing(excerpt: "\0", sourceName: source, checkedAt: checkedAt, url: url) == nil)
        let long = String(repeating: "x", count: 4_095)
        precondition(PhoneSavedPosting.capturing(excerpt: long + "🙂more", sourceName: source, checkedAt: checkedAt, url: url)?.excerpt == long)

        func offline(_ folder: URL) -> NativeApplicationsStore {
            NativeApplicationsStore(folder: folder, credentials: PostingTokens()) { _, _ in
                preconditionFailure("Offline bookmark reads must not call a service")
            }
        }
        func save(in store: NativeApplicationsStore, posting: PhoneSavedPosting?) async -> Bool {
            await store.addJob(url: url, title: "Quality Analyst", company: "Synthetic Studio",
                               location: "Riyadh", country: "SA", sourceName: source, checkedAt: checkedAt, posting: posting)
        }
        func requirePosting(_ store: NativeApplicationsStore, expectedID: String? = nil) {
            precondition(store.savedOpportunities.count == 1)
            let job = store.savedOpportunities[0]
            let snapshot = PhoneSavedPosting(job: job)
            precondition(snapshot?.excerpt == excerpt && snapshot?.sourceName == source
                         && snapshot?.checkedAt == checkedAt && snapshot?.url == url)
            if let expectedID { precondition(job["id"]?.string == expectedID) }
        }

        let guestFolder = root.appendingPathComponent("guest")
        let guest = offline(guestFolder)
        let saved = await save(in: guest, posting: posting)
        precondition(saved)
        let duplicate = await save(in: guest, posting: nil)
        precondition(!duplicate)
        let coldGuest = offline(guestFolder)
        requirePosting(coldGuest)
        let originalID = coldGuest.savedOpportunities[0]["id"]!.string!
        coldGuest.removeLocalJob(originalID)
        precondition(offline(guestFolder).savedOpportunities.isEmpty)

        let connectedFolder = root.appendingPathComponent("connected")
        try FileManager.default.createDirectory(at: connectedFolder, withIntermediateDirectories: false)
        var draft = PhoneApplicationState()
        draft.jobs = [["id": .string("preexisting-local"), "url": .string(url), "title": .string("Legacy title"),
                       "company": .string("Legacy company"), "localOnly": .bool(true)]]
        draft.connect(address: service.origin.absoluteString, workspace: service.workspace,
                      account: "fixture-account", server: try ApplicationServerProfile(service.profile))
        try JSONEncoder().encode(draft).write(to: connectedFolder.appendingPathComponent("phone-draft.json"))
        let connected = NativeApplicationsStore(folder: connectedFolder, credentials: PostingTokens("synthetic-token")) { _, _ in service }
        let refreshed = await connected.refresh()
        precondition(refreshed)
        let synced = await save(in: connected, posting: posting)
        precondition(synced && service.writes.count == 1)
        requirePosting(connected, expectedID: "service-job")
        service.jobs = []
        let refreshedWithoutRemoteJob = await connected.refresh()
        precondition(refreshedWithoutRemoteJob)
        requirePosting(connected)

        let restoredOffline = offline(connectedFolder)
        requirePosting(restoredOffline)
        let openedOtherScope = restoredOffline.openPhoneWorkspace(PhoneRecordScope(), context: restoredOffline.workspaceActionContext)
        precondition(openedOtherScope && restoredOffline.savedOpportunities.count == 1)
        precondition(PhoneSavedPosting(job: restoredOffline.savedOpportunities[0]) == nil,
                     "The other workspace's preexisting link cannot inherit the excerpt")
        let reopenedOriginal = restoredOffline.openPhoneWorkspace(draft.recordScope, context: restoredOffline.workspaceActionContext)
        precondition(reopenedOriginal)
        requirePosting(restoredOffline)

        let exported = restoredOffline.exportWorkspace(context: restoredOffline.workspaceActionContext)!
        defer { try? FileManager.default.removeItem(at: exported) }
        let backup = try JSONDecoder().decode(PhoneWorkspaceBackup.self, from: Data(contentsOf: exported))
        let imported = offline(root.appendingPathComponent("imported"))
        let legacy = await save(in: imported, posting: nil)
        precondition(legacy && PhoneSavedPosting(job: imported.savedOpportunities[0]) == nil)
        precondition(imported.mergeBackup(backup, context: imported.workspaceActionContext, replaceProfile: false))
        requirePosting(imported)
        print("PASS saved posting excerpt: bounds, exact provenance, duplicates, offline relaunch, removal, service boundary, account scope and backup")
    }
}
