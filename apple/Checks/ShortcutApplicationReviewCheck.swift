import Foundation

@MainActor
private final class ShortcutTokens: ApplicationTokenStore {
    func load(account: String) throws -> String? { "synthetic-token" }
    func save(_ token: String, account: String) throws {}
    func remove(account: String) throws {}
}

@MainActor
private final class ShortcutService: MobileApplicationServing {
    let origin = URL(string: MobileApplicationPolicy.hostedServiceOrigin)!
    let workspaceID = "synthetic-shortcut-workspace"
    var token: String?
    var calls: [String] = []
    var prepared: [String: ApplicationValue]?
    var jobs: [[String: ApplicationValue]] = [
        ["id": .string("job-a"), "url": .string("https://jobs.lever.co/synthetic-studio/job-a"),
         "title": .string("Quality Analyst"), "company": .string("Synthetic Studio")],
        ["id": .string("job-b"), "url": .string("https://jobs.lever.co/synthetic-studio/job-b"),
         "title": .string("Service Designer"), "company": .string("Synthetic Studio")]
    ]

    var profile: [String: ApplicationValue] {
        var profile = PhoneApplicationProfile()
        profile.firstName = "Sam"
        profile.email = "fictional@example.com"
        var fields = profile.payload()
        fields["revision"] = .number(3)
        fields["resume"] = .object(["name": .string("Synthetic-CV.pdf"), "mime": .string("application/pdf"),
                                    "size": .number(609), "sha256": .string(String(repeating: "a", count: 64))])
        return fields
    }

    func request(_ route: String, method: String, body: [String: ApplicationValue]?) async throws -> [String: ApplicationValue] {
        calls.append(method + " " + route)
        switch (method, route) {
        case ("GET", "workspace"):
            return ["ok": .bool(true), "workspaceId": .string(workspaceID), "profile": .object(profile),
                    "jobs": .array(jobs.map(ApplicationValue.object)), "attempts": .array([]),
                    "recoverablePlans": .array(prepared.map { [.object($0)] } ?? []),
                    "activePlanIds": .array([]), "mode": .string("test")]
        case ("POST", "prepare"):
            precondition(Set(body?["jobIds"]?.array.compactMap(\.string) ?? []) == ["job-a", "job-b"])
            precondition(body?["manualAppliedJobIds"]?.array.compactMap(\.string) == ["job-b"])
            let items = jobs.map { job -> ApplicationValue in
                .object(["jobId": job["id"]!, "job": .object(job),
                         "state": .string(job["id"] == .string("job-a") ? "ready" : "blocked")])
            }
            let plan: [String: ApplicationValue] = [
                "id": .string("synthetic-current-review"), "digest": .string("synthetic-digest"),
                "profileRevision": .number(3), "expiresAt": .string(ISO8601DateFormatter().string(from: Date().addingTimeInterval(600))),
                "approvedAt": .null, "items": .array(items)
            ]
            prepared = plan
            return ["ok": .bool(true), "plan": .object(plan)]
        default:
            preconditionFailure("Unexpected service route: \(method) \(route)")
        }
    }

    func invalidate() {}
}

@main
enum ShortcutApplicationReviewCheck {
    @MainActor static func main() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("shortcut-review-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }

        let service = ShortcutService()
        var state = PhoneApplicationState()
        state.connect(address: service.origin.absoluteString, workspace: service.workspaceID,
                      account: "synthetic-account", server: try ApplicationServerProfile(service.profile))
        try JSONEncoder().encode(state).write(to: folder.appendingPathComponent("phone-draft.json"))
        let store = NativeApplicationsStore(folder: folder, credentials: ShortcutTokens()) { _, _ in service }
        if case .issue("No saved jobs yet") = CareerShortcutApplicationReview.preflight(in: store, manualAppliedURLs: []) {} else {
            preconditionFailure("A workspace with no jobs cannot start a review")
        }

        let refreshed = await store.refresh()
        precondition(refreshed)
        store.selected = ["job-a", "job-b"]
        let applied = Set([service.jobs[1]["url"]!.string!])
        guard case .confirm(let obsolete) = CareerShortcutApplicationReview.preflight(in: store, manualAppliedURLs: applied) else {
            preconditionFailure("Real selected jobs should yield a confirmation snapshot")
        }
        store.selected = ["job-a"]
        store.selected = ["job-a", "job-b"]
        let obsoleteResult = await CareerShortcutApplicationReview.prepare(obsolete, in: store, manualAppliedURLs: { applied })
        precondition(obsoleteResult == nil && service.prepared == nil, "Changed selection revisions invalidate confirmation")

        guard case .confirm(let selection) = CareerShortcutApplicationReview.preflight(in: store, manualAppliedURLs: applied) else {
            preconditionFailure("Selected opportunities should still be available for a new confirmation")
        }
        precondition(!service.calls.contains("POST prepare"), "Preflight must be read-only")
        let wrongManual = await CareerShortcutApplicationReview.prepare(selection, in: store, manualAppliedURLs: { [] })
        precondition(wrongManual == nil && service.prepared == nil, "A changed manual-application set invalidates confirmation")
        let prepared = await CareerShortcutApplicationReview.prepare(selection, in: store, manualAppliedURLs: { applied })
        guard let prepared else { preconditionFailure(store.message ?? "Missing prepared review") }
        precondition(prepared.count == 2 && prepared.open(in: store))
        precondition(store.plan?["id"]?.string == prepared.id && store.plan?["approvedAt"]?.string == nil)
        if case .existing(let existing) = CareerShortcutApplicationReview.preflight(in: store, manualAppliedURLs: applied) {
            precondition(existing == prepared)
        } else { preconditionFailure("Pending reviews should reopen without another preparation") }
        service.prepared?["digest"] = .string("synthetic-new-digest")
        let updated = await store.refresh()
        precondition(updated && !prepared.open(in: store), "A changed review digest invalidates the handoff")
        precondition(service.calls.filter { $0.hasPrefix("POST ") } == ["POST prepare"],
                     "The shortcut may prepare once and must never submit, advance or replace the review")
        print("PASS shortcut review: no jobs, stale consent, real preparation, existing review handoff and no dispatch")
    }
}
