import Foundation
import CoreGraphics
import Darwin
import UserNotifications

@MainActor
private final class TestTokens: ApplicationTokenStore {
    var values: [String: String] = [:]
    var failLoad = false
    var failRemoveAccount: String?
    var onSave: ((String) throws -> Void)?
    var onRemove: ((String) throws -> Void)?
    func load(account: String) throws -> String? {
        if failLoad { throw MobileApplicationError(message: "Keychain temporarily locked") }
        return values[account]
    }
    func save(_ token: String, account: String) throws { values[account] = token; try onSave?(account) }
    func remove(account: String) throws {
        try onRemove?(account)
        if failRemoveAccount == account {
            throw MobileApplicationError(message: "The saved connection token could not be removed from this phone.")
        }
        values.removeValue(forKey: account)
    }
}

@MainActor
private final class TestService: MobileApplicationServing {
    struct Call { let route: String; let method: String; let body: [String: ApplicationValue]? }
    let origin: URL
    var token: String?
    var calls: [Call] = []
    var invalidations = 0
    var journalMutations = false
    var expectedWorkspaceID: String?
    var acknowledgementObserver: ((ApplicationMutationAcknowledgement) throws -> Void)?
    var mutationIntentObserver: ((ApplicationMutationIntent) throws -> Void)?
    var mutationFinishedObserver: ((String) -> Void)?
    var handle: (Call) async throws -> [String: ApplicationValue] = { _ in ["ok": .bool(true)] }
    init(_ origin: String = "https://first.example") { self.origin = URL(string: origin)! }
    func request(_ route: String, method: String, body: [String: ApplicationValue]?) async throws -> [String: ApplicationValue] {
        let call = Call(route: route, method: method, body: body); calls.append(call)
        let journalID = journalMutations && method == "POST" ? UUID().uuidString : nil
        if let journalID, let workspace = expectedWorkspaceID {
            try mutationIntentObserver?(ApplicationMutationIntent(journalID: journalID, route: route, workspaceId: workspace))
        }
        defer { if let journalID { mutationFinishedObserver?(journalID) } }
        return try await handle(call)
    }
    func invalidate() { invalidations += 1 }
}

@MainActor
private final class DelayedResponse {
    var started = false
    var continuation: CheckedContinuation<[String: ApplicationValue], Error>?
    func wait() async throws -> [String: ApplicationValue] {
        try await withCheckedThrowingContinuation { continuation = $0; started = true }
    }
    func finish(_ value: [String: ApplicationValue]) { continuation?.resume(returning: value); continuation = nil }
    func fail(_ error: Error) { continuation?.resume(throwing: error); continuation = nil }
}

@MainActor
private final class LifecycleSuite {
    var checks = 0
    var scenarios = 0
    var folders: [URL] = []
    var notificationFixture: URL?
    let pdf = SyntheticPDF.onePage
    func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        guard try condition() else { throw MobileApplicationError(message: "FAILED: " + message) }
        checks += 1
    }
    func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<2000 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        throw MobileApplicationError(message: "Timed out waiting for a deterministic fixture")
    }
    func server(_ revision: Int, name: String = "Example", resume: ApplicationValue = .null, linkedin: String? = nil) -> [String: ApplicationValue] {
        var value = PhoneApplicationProfile(); value.firstName = name; value.email = "example@example.invalid"
        var object = value.payload(); object["revision"] = .number(Double(revision)); object["resume"] = resume
        if let linkedin { object["linkedin"] = .string(linkedin) }
        return object
    }
    func metadata(_ profile: PhoneApplicationProfile) -> ApplicationValue {
        .object(["name": .string(profile.resumeName), "mime": .string("application/pdf"),
                 "size": .number(Double(profile.resumeSize ?? 0)), "sha256": .string(profile.resumeSHA256 ?? "")])
    }
    /// The service résumé contract: the request carries name, mime, and dataBase64.
    /// The stored public résumé is name, mime, size, and the SHA-256 of the decoded bytes.
    func acceptedPublicResume(_ upload: [String: ApplicationValue]) throws -> [String: ApplicationValue] {
        let allowed: Set<String> = ["name", "mime", "dataBase64"]
        guard upload.keys.allSatisfy(allowed.contains),
              let rawName = upload["name"]?.string, rawName.utf16.count <= 180,
              upload["mime"]?.string == "application/pdf",
              let encoded = upload["dataBase64"]?.string,
              encoded.utf8.count <= ((MobileApplicationPolicy.maximumResumeBytes + 2) / 3) * 4,
              let bytes = ApplicationReadWire.canonicalBase64(encoded),
              (8...MobileApplicationPolicy.maximumResumeBytes).contains(bytes.count),
              bytes.starts(with: Data("%PDF-".utf8)) else {
            throw MobileApplicationError(message: "The uploaded résumé is not a valid PDF byte stream.")
        }
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.lowercased().hasSuffix(".pdf"), !name.hasPrefix("."),
              !name.contains("/"), !name.contains("\\"), !name.contains(":") else {
            throw MobileApplicationError(message: "Choose a PDF résumé with a plain filename.")
        }
        return ["name": .string(name), "mime": .string("application/pdf"),
                "size": .number(Double(bytes.count)), "sha256": .string(ApplicationReadWire.sha256(bytes))]
    }
    func initial(_ revision: Int = 3) throws -> PhoneApplicationState {
        var state = PhoneApplicationState(); state.acknowledge(try ApplicationServerProfile(server(revision)))
        state.serviceAddress = "https://first.example"; state.workspaceID = "workspace-a"
        state.connectionEnabled = true; state.credentialAccount = "fixture-account"
        return state
    }
    func workspace(_ revision: Int, name: String = "Example", jobs: [[String: ApplicationValue]] = [],
                   attempts: [[String: ApplicationValue]] = [], plans: [[String: ApplicationValue]] = [],
                   workspace: String = "workspace-a", resume: ApplicationValue = .null,
                   active: [String] = [], continuation: ApplicationValue? = nil,
                   liveEnabled: ApplicationValue? = nil, linkedInSupport: ApplicationValue? = nil, linkedin: String? = nil) -> [String: ApplicationValue] {
        var value: [String: ApplicationValue] = ["ok": .bool(true), "workspaceId": .string(workspace), "profile": .object(server(revision, name: name, resume: resume, linkedin: linkedin)),
         "jobs": .array(jobs.map(ApplicationValue.object)), "attempts": .array(attempts.map(ApplicationValue.object)),
         "recoverablePlans": .array(plans.map(ApplicationValue.object)), "activePlanIds": .array(active.map(ApplicationValue.string)), "mode": .string("test")]
        var capabilities: [String: ApplicationValue] = [:]
        if let continuation { capabilities["dispatchContinuation"] = continuation }
        if let liveEnabled { capabilities["liveEnabled"] = liveEnabled }
        if let linkedInSupport { capabilities["linkedinProfile"] = linkedInSupport }
        if !capabilities.isEmpty { value["capabilities"] = .object(capabilities) }
        return value
    }
    func review(_ id: String, revision: Int = 3, approved: Bool = false, itemState: String = "ready") -> [String: ApplicationValue] {
        ["id": .string(id), "digest": .string("digest-" + id), "profileRevision": .number(Double(revision)),
         "expiresAt": .string(ISO8601DateFormatter().string(from: Date().addingTimeInterval(3600))),
         "stopped": .bool(false), "approvedAt": approved ? .string("2026-01-01T00:00:00Z") : .null,
         "items": .array([.object(["jobId": .string("job-1"), "state": .string(itemState),
                                  "job": .object(["title": .string("Synthetic role"), "company": .string("Fixture")]),
                                  "payloadSummary": .object(["consentMarketing": .bool(false)])])])]
    }
    func linkedInReview(_ value: ApplicationValue?, state: String = "ready") -> [String: ApplicationValue] {
        var plan = review("linkedin-review", itemState: state)
        var item = plan["items"]!.array[0].object, summary = item["payloadSummary"]!.object
        if let value { summary["linkedin"] = value }
        item["payloadSummary"] = .object(summary); plan["items"] = .array([.object(item)])
        return plan
    }
    func fixture(_ state: PhoneApplicationState, service: TestService, tokens: TestTokens? = nil,
                 factory: NativeApplicationsStore.ClientFactory? = nil,
                 clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) throws -> (NativeApplicationsStore, URL, TestTokens) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("career-lifecycle-" + UUID().uuidString)
        folders.append(folder); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: folder.appendingPathComponent("phone-draft.json"))
        let tokens = tokens ?? TestTokens(); tokens.values[state.tokenAccount] = "synthetic-token"
        let create: NativeApplicationsStore.ClientFactory = factory ?? { _, token in service.token = token; return service }
        return (NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: create, monotonicTime: clock), folder, tokens)
    }
    func cleanup() { for folder in folders { try? FileManager.default.removeItem(at: folder) } }

    func sharedPortableFixture(_ url: URL) throws {
        let backup = try NativeApplicationsStore.readWorkspaceBackup(at: url)
        try check(backup.valid && backup.draft.scope.origin == "https://fixture.example.org"
                  && backup.draft.scope.workspaceID == "portable-fixture-workspace",
                  "The exact shared Android fixture decodes into its declared workspace scope")
        try check(backup.recordDrafts.count == 1 && backup.recordDrafts[0].recordID == nil
                  && backup.recordDrafts[0].revision == nil && backup.recordDrafts[0].draft.note.hasPrefix("New unfinished edit:"),
                  "A new record checkpoint with absent recordID and revision imports without inventing an existing-record base")
        try check(backup.records.count == 2 && backup.records.filter(\.archived).count == 1
                  && backup.records.contains { $0.archived && $0.appliedElsewhere && $0.appliedOn == "2024-02-29" },
                  "Current private notes and archived self-reported history retain their distinct meanings")
        try check(backup.records.contains { $0.note.unicodeScalars.contains { $0.value == 0x301 } && $0.note.contains("مرحبا") && $0.note.contains("😀") },
                  "Cross-platform notes preserve combining accents, Arabic and emoji")
        try check(backup.draft.jobs.first?["url"]?.string?.utf16.count == 4_096
                  && backup.draft.jobs.first?["title"]?.string?.utf16.count == 500,
                  "The common URL and title boundary lengths remain portable")
        try check(backup.draft.profile.resumeData?.count == 624
                  && backup.draft.profile.resumeSHA256 == "bb5c2715eb26f653ce4b8ac581bdb54322bb9c4976e07bcab17c100776006b4b",
                  "The fixture's actual readable PDF survives exact byte and hash validation")
        let service = TestService()
        let (store, folder, _) = try fixture(PhoneApplicationState(), service: service)
        try check(store.mergeBackup(backup, context: store.workspaceActionContext), "The shared fixture merges into an explicitly selected phone workspace")
        let saved = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
        try check(saved.applicationRecords.count == 2 && saved.recordDrafts.count == 1 && saved.submissionHolds.isEmpty
                  && !saved.connectionEnabled && service.calls.isEmpty,
                  "Cross-account import retains private drafts/history without importing service holds, credentials or sending an application")
        scenarios += 1
    }


    func savedComparisonLifecycle() async throws {
        let url = "https://jobs.lever.co/synthetic-harbor/comparison-a"
        let source = "Synthetic Harbor board", checked = "2026-11-21T18:00:00Z"
        var remote: [String: ApplicationValue] = ["id": .string("service-compare-a"), "url": .string(url),
            "title": .string("Canonical Service Designer"), "company": .string("Synthetic Harbor"),
            "location": .string("Riyadh"), "country": .string("SA")]
        let service = TestService()
        service.handle = { call in
            if call.route == "jobs" && call.method == "POST" { return ["ok": .bool(true), "job": .object(remote)] }
            if call.route == "workspace" && call.method == "GET" { return self.workspace(3, jobs: [remote]) }
            throw MobileApplicationError(message: "Unexpected synthetic comparison route")
        }
        let (store, folder, tokens) = try fixture(initial(), service: service)
        let saved = await store.addJob(url: url + "/apply?utm_source=fixture", title: "Service Designer",
            company: "Synthetic Harbor", location: "Riyadh", country: "SA", sourceName: source, checkedAt: checked)
        try check(saved && store.jobs.count == 1 && store.jobs[0]["id"]?.string == "service-compare-a",
                  "Actual save/import/refresh retains one canonical opportunity")
        let posts = service.calls.filter { $0.method == "POST" }
        try check(posts.count == 1 && posts[0].route == "jobs"
                  && Set(posts[0].body!.keys) == ["url", "title", "company", "location", "country"],
                  "New local source/check metadata never changes the five-field public job POST")
        try check(store.jobs[0]["sourceName"]?.string == source && store.jobs[0]["checkedAt"]?.string == checked
                  && store.jobs[0]["title"] == remote["title"], "Service canonical details and local observed facts both survive synchronization")
        let path = folder.appendingPathComponent("phone-draft.json")
        let savedState = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: path))
        try check(savedState.jobs[0]["sourceName"]?.string == source && savedState.jobs[0]["checkedAt"]?.string == checked,
                  "rememberImported durably retains comparison metadata in the local backup row")
        let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
        try check(reopened.jobs[0]["checkedAt"]?.string == checked && reopened.jobs[0]["sourceName"]?.string == source,
                  "A real store reopen retains the observed facts before any new request")
        let key = store.savedComparisonKey(for: store.jobs[0])!
        remote["id"] = .string("service-compare-replacement")
        let refreshed = await store.refresh()
        try check(refreshed && store.savedComparisonItem(for: key) == nil
                  && store.jobs[0]["checkedAt"]?.string == checked,
                  "A changed row ID invalidates the captured comparison instead of silently substituting a same-posting row")
        scenarios += 1

        let offline = TestService(); offline.handle = { _ in throw URLError(.notConnectedToInternet) }
        let (offlineStore, offlineFolder, offlineTokens) = try fixture(initial(), service: offline)
        let kept = await offlineStore.addJob(url: "https://careers.example.com/offline-comparison", title: "Nurse",
            company: "Synthetic clinic", location: "Toronto", country: "CA", sourceName: source, checkedAt: checked)
        let restored = NativeApplicationsStore(folder: offlineFolder, credentials: offlineTokens, clientFactory: { _, _ in offline })
        try check(kept && restored.jobs.first?["sourceName"]?.string == source && restored.jobs.first?["checkedAt"]?.string == checked,
                  "A failed network save preserves source/check facts across restart")
        let before = try Data(contentsOf: offlineFolder.appendingPathComponent("phone-draft.json")), calls = offline.calls.count
        let invalid = await restored.addJob(url: "https://careers.example.com/invalid-comparison", title: "Nurse",
            company: "Synthetic clinic", location: "Toronto", country: "CA", sourceName: source, checkedAt: "not-a-date")
        let after = try Data(contentsOf: offlineFolder.appendingPathComponent("phone-draft.json"))
        try check(!invalid && before == after && offline.calls.count == calls,
                  "Invalid new metadata fails before any file mutation or outbound request")
        scenarios += 1

        let first = TestService(), second = TestService("https://second.example")
        first.handle = { _ in ["ok": .bool(true)] }
        var other = remote; other["location"] = .string("Jeddah")
        second.handle = { call in
            if call.route == "session" {
                return ["sessionToken": .string("synthetic-second-token"), "workspaceId": .string("workspace-b"),
                        "profile": .object(self.server(0, name: "Synthetic B"))]
            }
            if call.route == "workspace" { return self.workspace(0, name: "Synthetic B", jobs: [other], workspace: "workspace-b") }
            throw MobileApplicationError(message: "Unexpected synthetic owner route")
        }
        var initialState = try initial()
        var local = remote; local["localOnly"] = .bool(true); local["sourceName"] = .string(source); local["checkedAt"] = .string(checked)
        initialState.jobs = [local]
        let (switching, switchFolder, _) = try fixture(initialState, service: first,
            factory: { origin, _ in origin.host == "second.example" ? second : first })
        let captured = switching.savedComparisonKey(for: local)!
        let connected = await switching.connect(address: "https://second.example", code: "synthetic-fixture-code")
        try check(connected && switching.workspaceScope.workspaceID == "workspace-b"
                  && switching.savedComparisonItem(for: captured) == nil, "Actual workspace switching invalidates the old comparison owner")
        let switched = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: switchFolder.appendingPathComponent("phone-draft.json")))
        let parked = switched.workspaceDrafts.first { $0.scope.workspaceID == "workspace-a" }
        try check(parked?.jobs.first?["checkedAt"]?.string == checked && parked?.jobs.first?["sourceName"]?.string == source
                  && switching.jobs.first?["location"]?.string == "Jeddah" && switching.jobs.first?["sourceName"] == nil,
                  "Account A's parked facts remain intact and never enrich account B's coincident row ID")
        scenarios += 1
    }

    func reviewAnswerDraftLifecycle() async throws {
        let job: [String: ApplicationValue] = ["id": .string("job-1"), "title": .string("Synthetic role"),
            "company": .string("Fixture"), "url": .string("https://jobs.example/draft-role")]
        var original = review("checkpoint-review")
        var item = original["items"]!.array[0].object
        item["job"] = .object(job)
        original["items"] = .array([.object(item)])
        var offeredReview = original
        let service = TestService()
        service.handle = { call in
            guard call.route == "workspace" else { throw MobileApplicationError(message: "Unexpected application write") }
            return self.workspace(3, jobs: [job], plans: [offeredReview])
        }
        let (store, folder, tokens) = try fixture(initial(), service: service)
        let file = folder.appendingPathComponent("phone-draft.json")
        let originalLoaded = await store.refresh()
        try check(originalLoaded && store.resumeReview(original), "The existing application review can be opened")
        let edited: [String: ApplicationValue] = ["comments": .string("Synthetic draft\nمسودة"), "consentMarketing": .bool(true)]
        store.answers["job-1"] = edited
        let beforeSave = service.calls.count
        try check(store.keepReviewAnswerDraft() && service.calls.count == beforeSave,
                  "Backgrounding saves the user's edits without contacting the service")
        let saved = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: file))
        try check(saved.reviewAnswerDrafts.count == 1 && saved.reviewAnswerDrafts.first?.answers == ["job-1": edited],
                  "The protected phone file contains only the intended review answers")

        let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
        let reopenedLoaded = await reopened.refresh()
        try check(reopenedLoaded && reopened.resumeReview(original)
                  && reopened.answers["job-1"] == edited && reopened.editedReviewAnswerJobIDs == ["job-1"],
                  "The same active review restores the exact local edits after restart")
        let approval = ApplicationReviewPolicy.approval(for: original, revision: 3)
        let beforeApproval = service.calls.count
        let submitted = await reopened.submitReviewed(approval: approval)
        try check(approval != nil && !submitted && service.calls.count == beforeApproval,
                  "The unupdated draft cannot authorize a submit request")

        var otherAccount = saved
        otherAccount.credentialAccount = "synthetic-different-account"
        let (other, _, _) = try fixture(otherAccount, service: service)
        let otherLoaded = await other.refresh()
        try check(otherLoaded && other.resumeReview(original) && other.editedReviewAnswerJobIDs.isEmpty
                  && other.answers["job-1"] == ["consentMarketing": .bool(false)],
                  "An account change cannot restore private answers even when IDs coincide")
        offeredReview["digest"] = .string("replacement-digest")
        let (replacement, _, _) = try fixture(saved, service: service)
        let replacementLoaded = await replacement.refresh()
        try check(replacementLoaded && replacement.resumeReview(offeredReview)
                  && replacement.editedReviewAnswerJobIDs.isEmpty
                  && replacement.answers["job-1"] == ["consentMarketing": .bool(false)],
                  "A changed review cannot inherit an older answer draft")

        guard let id = original["id"]?.string, let digest = original["digest"]?.string else {
            throw MobileApplicationError(message: "Invalid review fixture")
        }
        let beforeDiscard = service.calls.count
        try check(reopened.discardReviewAnswerEdits(planID: id, digest: digest, context: reopened.workspaceActionContext)
                  && reopened.editedReviewAnswerJobIDs.isEmpty && service.calls.count == beforeDiscard,
                  "Discard removes the saved edit without contacting the service")
        let discarded = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: file))
        try check(discarded.reviewAnswerDrafts.isEmpty, "A discarded edit cannot reappear on the next restart")
        scenarios += 1
    }

    /// Exercise the real store while requests are suspended; no UI, credentials or network.
    func replacementReviewTransitions() async throws {
        let job: [String: ApplicationValue] = ["id": .string("job-1"), "url": .string("https://jobs.example/one"),
            "title": .string("Service Designer"), "company": .string("Synthetic Harbor"), "location": .string("Riyadh")]
        let choices: [String: ApplicationValue] = ["comments": .string("Fictional updated message"),
            "consentStore": .bool(true), "consentMarketing": .bool(false)]
        func detailedReview(_ id: String, revision: Int = 3) -> [String: ApplicationValue] {
            var value = review(id, revision: revision)
            var item = value["items"]!.array[0].object
            item["job"] = .object(job)
            item["payloadSummary"] = .object(choices)
            item["resume"] = .object(["name": .string("CV-A.pdf")])
            value["items"] = .array([.object(item)])
            return value
        }

        for failReplacement in [false, true] {
            let service = TestService(), gate = DelayedResponse()
            let original = review("before-replacement"), replacement = detailedReview("after-replacement")
            var plans = [original]
            service.handle = { call in
                if call.route == "stop" { plans = []; return ["ok": .bool(true)] }
                if call.route == "prepare" { return try await gate.wait() }
                return self.workspace(3, jobs: [job], plans: plans)
            }
            let (store, _, _) = try fixture(initial(), service: service)
            await store.refresh()
            try check(store.resumeReview(original), "The synthetic unapproved review opens before editing")
            store.answers["job-1"] = choices
            let preparing = Task { await store.prepare(replacingUnapprovedReview: true) }
            try await waitUntil { gate.started }
            try check(store.busy && store.plan == original && store.heldPlanIDs.contains("before-replacement"),
                      "During replacement the original review stays mounted, disabled and held from submission")
            let addedWhileBusy = await store.addJob(url: "https://careers.example.com/jobs/another", title: "Designer",
                                                   company: "", location: "", country: "")
            try check(!addedWhileBusy && store.message == "Please wait before trying this action again.",
                      "A busy workspace does not report a valid job link as invalid")
            try check(service.calls.first(where: { $0.route == "prepare" })?.body?["answers"]?.object["job-1"] == .object(choices),
                      "Replacement prepares exactly the edited message and explicit consent choices")
            if failReplacement { gate.fail(URLError(.notConnectedToInternet)) }
            else { plans = [replacement]; gate.finish(["ok": .bool(true), "plan": .object(replacement)]) }
            await preparing.value
            if failReplacement {
                try check(!store.busy && store.plan == nil && store.message?.isEmpty == false
                          && store.selected == ["job-1"] && store.answers["job-1"] == choices,
                          "A failed replacement after acknowledged Stop returns to Apply with its error and retry choices")
                service.handle = { call in
                    if call.route == "prepare" { plans = [replacement]; return ["ok": .bool(true), "plan": .object(replacement)] }
                    return self.workspace(3, jobs: [job], plans: plans)
                }
                await store.prepare()
            }
            try check(!store.busy && store.plan == replacement
                      && ApplicationCVDetails(reviewItem: store.plan!["items"]!.array[0].object, plan: store.plan!).resumeName == "CV-A.pdf"
                      && store.plan!["items"]!.array[0].object["payloadSummary"] == .object(choices),
                      "Success or explicit retry exposes the exact new job, reviewed filename and answer snapshot")
            try check(!service.calls.contains(where: { $0.route == "submit" || $0.route == "advance" }),
                      "Replacing or retrying a review never approves or dispatches it")
            scenarios += 1
        }

        for outcome in ["not stopped", "stopped", "dispatch evidence", "blocked only"] {
            let service = TestService(), id = "stop-not-acknowledged"
            let workspaceID = "00000000-0000-4000-8000-000000000702"
            let onlyBlocked = outcome == "blocked only"
            let original = review(id, itemState: onlyBlocked ? "blocked" : "ready")
            let replacement = detailedReview("stop-retried")
            var stopFails = true, plans = onlyBlocked ? [] : [original]
            var attempts: [[String: ApplicationValue]] = onlyBlocked ? [] : [[
                "id": .string("attempt-stop"), "planId": .string(id), "jobId": .string("job-1"),
                "url": job["url"]!, "state": .string("ready"), "dispatchCount": .number(0), "dispatchedAt": .null
            ]]
            service.journalMutations = true
            service.handle = { call in
                if call.route == "stop" {
                    if stopFails {
                        if outcome == "stopped" || outcome == "dispatch evidence" {
                            plans = []
                            attempts[0]["state"] = .string("cancelled")
                            if outcome == "dispatch evidence" { attempts[0]["dispatchCount"] = .number(1) }
                        }
                        throw URLError(.notConnectedToInternet)
                    }
                    plans = []; return ["ok": .bool(true)]
                }
                if call.route == "prepare" {
                    if onlyBlocked && stopFails { return ["ok": .bool(true), "plan": .object(original)] }
                    plans = [replacement]
                    return ["ok": .bool(true), "plan": .object(replacement)]
                }
                return self.workspace(3, jobs: [job], attempts: attempts, plans: plans, workspace: workspaceID)
            }
            var state = try initial(); state.workspaceID = workspaceID
            let (store, _, _) = try fixture(state, service: service)
            await store.refresh()
            if onlyBlocked {
                store.selected = ["job-1"]
                await store.prepare(searchStillCurrent: { true })
            } else {
                try check(store.resumeReview(original), "The unacknowledged Stop fixture can open its original review")
            }
            try check(store.plan == original, "The original review opens before the update")
            store.answers["job-1"] = choices
            let beforeStop = service.calls.count
            await store.prepare(replacingUnapprovedReview: true)
            try check(store.plan == original && !store.busy && store.heldPlanIDs.contains(id) && store.reconciliationRequired
                      && Array(service.calls.dropFirst(beforeStop)).map(\.route) == ["stop"],
                      "An unacknowledged Stop records a pending operation and holds the original review")
            if outcome == "not stopped" {
                let context = store.workspaceActionContext
                let stale = PhoneWorkspaceActionContext(scope: context.scope, connection: UUID(), content: context.content)
                let digest = "digest-" + id, selection = store.selected, callCount = service.calls.count
                store.answers["another-job"] = choices
                try check(!store.discardReviewAnswerEdits(planID: id, digest: digest, context: stale)
                          && !store.discardReviewAnswerEdits(planID: id, digest: "stale", context: context)
                          && store.answers["job-1"] == choices,
                          "An old discard confirmation cannot overwrite the current review answers")
                try check(store.discardReviewAnswerEdits(planID: id, digest: digest, context: context)
                          && store.answers["job-1"] == ["consentMarketing": .bool(false)]
                          && store.answers["another-job"] == choices && store.plan == original
                          && store.selected == selection && store.heldPlanIDs.contains(id) && store.reconciliationRequired
                          && service.calls.count == callCount,
                          "Discard restores only the visible review answers without changing selection, Stop or the service")
                store.answers["job-1"] = choices
            }
            let beforeCheck = service.calls.count
            var stoppedReview: String?
            let checked = await store.refresh(onVerifiedStoppedReviewUpdate: { stoppedReview = $0 })
            let retainsOriginal = outcome == "not stopped" || onlyBlocked
            try check(checked && !store.reconciliationRequired && store.answers["job-1"] == choices
                      && stoppedReview == (outcome == "stopped" ? id : nil)
                      && store.plan == (retainsOriginal ? original : nil)
                      && Array(service.calls.dropFirst(beforeCheck)).map(\.route) == ["workspace"],
                      "Checking the old review reads the workspace and reports only a verified, never-dispatched Stop: \(outcome)")
            if retainsOriginal {
                stopFails = false
                await store.prepare(replacingUnapprovedReview: true)
                try check(store.plan == replacement && service.calls.filter { $0.route == "stop" }.count == 2,
                          "An explicit guarded retry can update the same checked review")
            }
            try check(!service.calls.contains(where: { $0.route == "submit" || $0.route == "advance" }),
                      "Checking status and updating a review never approve or dispatch it")
            scenarios += 1
        }

        // Only the new catch branch is under test here: a late failed old-owner replacement cannot clear a new review.
        do {
            let service = TestService(), second = TestService("https://second.example"), gate = DelayedResponse()
            let original = review("old-owner-review"), newer = detailedReview("new-owner-review", revision: 0)
            service.handle = { call in
                if call.route == "prepare" { return try await gate.wait() }
                if call.route == "stop" || call.route == "session/revoke" { return ["ok": .bool(true)] }
                return self.workspace(3, jobs: [job], plans: [original])
            }
            second.handle = { call in
                if call.route == "session" {
                    return ["ok": .bool(true), "sessionToken": .string("synthetic-new-token"), "workspaceId": .string("workspace-b"),
                            "profile": .object(self.server(0))]
                }
                return self.workspace(0, jobs: [job], plans: [newer], workspace: "workspace-b")
            }
            let (store, _, _) = try fixture(initial(), service: service, factory: { origin, token in
                let selected = origin == second.origin ? second : service; selected.token = token; return selected
            })
            await store.refresh(); try check(store.resumeReview(original), "Old-owner replacement fixture opens its review")
            store.answers["job-1"] = choices
            let preparing = Task { await store.prepare(replacingUnapprovedReview: true) }
            try await waitUntil { gate.started }
            await store.disconnect()
            let connected = await store.connect(address: second.origin.absoluteString, code: "SYNTHETIC")
            try check(connected && store.resumeReview(newer), "Another workspace opens its own current review")
            gate.fail(URLError(.notConnectedToInternet)); await preparing.value
            try check(store.connected && store.workspaceScope.workspaceID == "workspace-b" && store.plan == newer,
                      "Late failed replacement cannot clear a newer workspace's review")
            try check(!(service.calls + second.calls).contains(where: { $0.route == "submit" || $0.route == "advance" }),
                      "Neither owner gains approval from a replacement or connection transition")
            scenarios += 1
        }

        do {
            let service = TestService()
            let shown: [String: ApplicationValue] = ["comments": .string("Shown message"),
                "consentStore": .bool(true), "consentMarketing": .bool(false)]
            var prepared = review("shown-choices")
            var item = prepared["items"]!.array[0].object
            item["job"] = .object(job); item["payloadSummary"] = .object(shown)
            prepared["items"] = .array([.object(item)])
            service.handle = { call in
                if call.route == "prepare" { return ["ok": .bool(true), "plan": .object(prepared)] }
                return self.workspace(3, jobs: [job], plans: [prepared])
            }
            let (store, _, _) = try fixture(initial(), service: service)
            let refreshed = await store.refresh()
            try check(refreshed && store.answers.isEmpty, "The shown-choice fixture starts with no local draft")
            store.selected = ["job-1"]
            await store.prepare()
            try check(store.plan?["id"]?.string == "shown-choices" && store.answers["job-1"] == shown,
                      "The choice editor starts from the message and permissions shown on the prepared review")
            try check(service.calls.filter { $0.route == "prepare" }.count == 1
                      && !service.calls.contains { ["submit", "advance", "stop"].contains($0.route) },
                      "Opening shown choices makes one prepare and does not send, advance, or stop an application")
            scenarios += 1
        }
    }

    func linkedInSuggestionLifecycle() async throws {
        let offered: ApplicationValue = .object([
            "source": .string("linkedin"), "givenName": .string("LinkedIn name"),
            "familyName": .string("نور"), "verifiedEmail": .string("verified@example.com")
        ])
        guard let suggestion = LinkedInProfileSuggestion(offered) else {
            throw MobileApplicationError(message: "A valid LinkedIn profile suggestion did not parse")
        }
        var draft = PhoneApplicationProfile()
        draft.firstName = "My own name"; draft.email = "mine@example.com"; draft.city = "Riyadh"
        try draft.selectResume(pdf, filename: "My-CV.pdf")
        let defaults = suggestion.defaultFields(in: draft)
        try check(defaults == [.familyName], "Only a blank name field is selected when other profile fields already have user values")
        let accepted = suggestion.applying(defaults, to: draft)
        try check(accepted.firstName == draft.firstName && accepted.lastName == "نور" && accepted.email == draft.email,
                  "Default suggestion applies only the missing family name")
        try check(accepted.resumeData == pdf && accepted.resumeName == draft.resumeName && accepted.city == draft.city,
                  "Adding LinkedIn contact details preserves the selected PDF and unrelated draft fields")
        let explicitlySelected = suggestion.applying([.givenName, .verifiedEmail], to: draft)
        try check(explicitlySelected.firstName == "LinkedIn name" && explicitlySelected.email == "verified@example.com"
                  && explicitlySelected.lastName == draft.lastName && explicitlySelected.resumeData == pdf,
                  "Explicit choices can replace only their named fields without touching the CV")
        var missingEmail = offered.object
        missingEmail["verifiedEmail"] = .null
        try check(LinkedInProfileSuggestion(.object(missingEmail))?.verifiedEmail == nil,
                  "A LinkedIn member can suggest names without a verified email")
        missingEmail["givenName"] = .string("  untrimmed")
        try check(LinkedInProfileSuggestion(.object(missingEmail)) == nil,
                  "Malformed provider values cannot be copied into a phone draft")
        missingEmail["givenName"] = .string("Name\u{200E}")
        try check(LinkedInProfileSuggestion(.object(missingEmail)) == nil,
                  "Invisible direction controls cannot be copied as a provider name")
        let status: [String: ApplicationValue] = ["ok": .bool(true), "providers": .object([
            "linkedin": .object(["configured": .bool(true), "signInSupported": .bool(true)])
        ])]
        try check(LinkedInSignInStatus.available(status) == true,
                  "Only a configured, sign-in-capable hosted LinkedIn provider enables its browser entry")
        var disabled = status; disabled["providers"] = .object([
            "linkedin": .object(["configured": .bool(false), "signInSupported": .bool(true)])
        ])
        try check(LinkedInSignInStatus.available(disabled) == false && LinkedInSignInStatus.available([:]) == nil,
                  "A disabled or unreadable provider status cannot enable the browser entry")
        let incomplete: [String: ApplicationValue] = ["ok": .bool(true), "providers": .object([
            "linkedin": .object(["configured": .bool(true)])
        ])]
        try check(LinkedInSignInStatus.available(incomplete) == nil,
                  "Missing sign-in capability is unknown rather than a false claim that the provider is disabled")
        try check(LinkedInSignInStatus.signInURL.absoluteString == MobileApplicationPolicy.hostedServiceOrigin
                  + "/auth/linkedin/start?return_to=%2Fphone", "Browser sign-in returns to the existing phone pairing page")

        var response = workspace(3)
        response["profileSuggestion"] = offered
        let hostedOrigin = MobileApplicationPolicy.hostedServiceOrigin
        var state = try initial(); state.serviceAddress = hostedOrigin
        let service = TestService(hostedOrigin); service.handle = { _ in response }
        let (store, _, _) = try fixture(state, service: service)
        let context = store.editContext
        try check(store.currentLinkedInSuggestion(for: context) == nil,
                  "A restored phone session cannot show a suggestion before a fresh authenticated workspace read")
        let firstRead = await store.refresh()
        try check(firstRead && store.currentLinkedInSuggestion(for: context) == suggestion,
                  "A fresh hosted workspace exposes its scoped provider suggestion")
        let otherContext = ApplicationProfileEditContext(serviceAddress: hostedOrigin,
                                                         workspaceID: "another-workspace", revision: context.revision)
        try check(store.currentLinkedInSuggestion(for: otherContext) == nil,
                  "A suggestion cannot cross into a different editor workspace")
        try check(service.calls.allSatisfy { $0.route == "workspace" && $0.method == "GET" },
                  "Reading a suggestion does not upload a profile, CV or application")
        var withoutSuggestion = workspace(3); withoutSuggestion["profileSuggestion"] = .null
        service.handle = { _ in withoutSuggestion }
        let clearedRead = await store.refresh()
        try check(clearedRead && store.currentLinkedInSuggestion(for: context) == nil,
                  "A subsequent null response clears the prior suggestion")
        service.handle = { _ in response }
        let restoredRead = await store.refresh()
        try check(restoredRead && store.currentLinkedInSuggestion(for: context) == suggestion,
                  "The same workspace may later offer a fresh suggestion again")
        await store.disconnect()
        try check(store.currentLinkedInSuggestion(for: context) == nil && store.offersHostedLinkedInSignIn,
                  "Disconnect discards suggestion authority and still offers LinkedIn sign-in for the hosted workspace")

        let custom = TestService("https://custom.example")
        custom.handle = { _ in response }
        let (customStore, _, _) = try fixture(try initial(), service: custom)
        let customRead = await customStore.refresh()
        try check(customRead && customStore.currentLinkedInSuggestion(for: customStore.editContext) == nil
                  && !customStore.offersHostedLinkedInSignIn,
                  "A custom service cannot impersonate the hosted LinkedIn suggestion source")
        await customStore.disconnect()
        try check(!customStore.connected && customStore.serviceAddress == "https://first.example"
                  && !customStore.offersHostedLinkedInSignIn && customStore.currentLinkedInSuggestion(for: customStore.editContext) == nil,
                  "Disconnecting a custom service keeps that address and does not offer hosted LinkedIn sign-in")
        scenarios += 1
    }

    func blankPairingCodeRejection() async throws {
        let service = TestService()
        service.handle = { call in
            throw MobileApplicationError(message: "Synthetic transport refused \(call.method) \(call.route)")
        }
        final class TransportCount { var value = 0 }
        let transports = TransportCount()
        var state = PhoneApplicationState()
        state.profile.firstName = "Kept"
        let (store, folder, _) = try fixture(state, service: service, factory: { _, _ in
            transports.value += 1
            return service
        })
        let draftURL = folder.appendingPathComponent("phone-draft.json")
        let preserved = try Data(contentsOf: draftURL)
        try check(transports.value == 0 && service.calls.isEmpty && !store.connected && !store.busy
                  && store.profile.firstName == "Kept",
                  "A disconnected phone with a saved draft does not open a transport")
        let blanks = ["", " ", "\n", "\t", " \n\t ", "\u{00a0}", "\u{2003}\u{000c}"]
        for code in blanks {
            try check(NativeApplicationsStore.acceptedPairingCode(code) == nil,
                      "The connection button treats a blank code as ineligible")
            let accepted = await store.connect(address: "https://first.example", code: code)
            try check(!accepted && transports.value == 0 && service.calls.isEmpty && !store.connected && !store.busy
                      && store.profile.firstName == "Kept"
                      && store.message == "Enter the one-time pairing code from your service.",
                      "A blank or whitespace-only pairing code is refused before any transport")
        }
        let wrongAddress = await store.connect(address: "http://insecure.example", code: "  SYNTHETIC  ")
        try check(!wrongAddress && transports.value == 0 && service.calls.isEmpty && !store.connected
                  && store.profile.firstName == "Kept"
                  && store.message == "Enter the HTTPS address from your application-service invitation.",
                  "An invalid service address is refused before the pairing transport")
        let kept = [("  SYNTHETIC  ", "SYNTHETIC"), ("SYNTHETIC\n", "SYNTHETIC"), (" AB CD ", "AB CD")]
        for (entered, expected) in kept {
            try check(NativeApplicationsStore.acceptedPairingCode(entered) == expected,
                      "A usable pairing code keeps its trimmed text")
            let before = transports.value
            let accepted = await store.connect(address: "https://first.example", code: entered)
            try check(!accepted && transports.value == before + 1 && service.calls.count == transports.value
                      && service.calls.last?.route == "session" && service.calls.last?.method == "POST"
                      && service.calls.last?.body?["pairingCode"] == .string(expected)
                      && !store.connected && !store.busy && store.profile.firstName == "Kept",
                      "A trimmed pairing code is the only value offered to the refusing transport")
        }
        let after = try Data(contentsOf: draftURL)
        try check(after == preserved, "Rejected and refused pairing attempts leave the saved phone draft unchanged")
        scenarios += 1
    }

    func expiredConnectionKeepsDrafts() async throws {
        let expiry = "Your connection has expired or been revoked. Open connection setup and request a new code for the same workspace. Your phone draft is kept."
        let job: [String: ApplicationValue] = ["id": .string("local-expiry"), "url": .string("https://jobs.example.com/expiry-note"),
            "title": .string("Expiry role"), "company": .string("Synthetic"), "localOnly": .bool(true)]
        func prepared() throws -> PhoneApplicationState {
            var state = try initial()
            state.jobs = [job]
            var parked = PhoneApplicationProfile(); parked.firstName = "Workspace B"
            state.workspaceDrafts = [PhoneWorkspaceDraft(scope: PhoneRecordScope(origin: "https://first.example", workspaceID: "workspace-b"),
                profile: parked, profileNeedsSync: false, profileRevision: nil, latestServerRevision: nil, latestServerProfile: nil,
                jobs: [], opportunityDraft: PhoneOpportunityDraft())]
            return state
        }
        // A cancelled read returns to the open editor without dropping the session or the local note.
        do {
            let service = TestService(); service.handle = { _ in throw CancellationError() }
            let (store, _, tokens) = try fixture(try prepared(), service: service)
            guard let context = store.recordEditContext(for: job) else { throw MobileApplicationError(message: "Missing cancellation context") }
            await store.refresh()
            var note = PhoneRecordDraft(); note.note = "Note kept after cancellation"
            var profile = store.profile; profile.firstName = "Kept after cancellation"
            try check(store.connected && !tokens.values.isEmpty && store.message == nil
                      && NativeApplicationsStore.endedConnectionNotice(connected: store.connected, message: store.message) == nil,
                      "Cancelling a workspace read leaves the phone connected and does not invent a reconnect notice")
            try check(store.keepRecordDraft(note, context: context) && store.keepProfileDraft(profile, context: store.editContext)
                      && store.restoredRecordDraft(for: context)?.note == note.note && store.profile.firstName == profile.firstName,
                      "Return after cancellation keeps the unfinished note and profile edit")
            try check(service.calls.allSatisfy { $0.route == "workspace" && $0.method == "GET" }, "Cancellation performs no profile save or application request")
            scenarios += 1
        }
        // Expiry while editing disconnects, names the next action, and still accepts the open editor's note.
        do {
            let service = TestService(); service.handle = { _ in throw MobileApplicationError(message: expiry, statusCode: 401) }
            let (store, folder, tokens) = try fixture(try prepared(), service: service)
            guard let context = store.recordEditContext(for: job) else { throw MobileApplicationError(message: "Missing expiry context") }
            var profile = store.profile; profile.firstName = "Kept locally"
            try check(store.keepProfileDraft(profile, context: store.editContext), "The open profile edit is checkpointed before the session expires")
            await store.refresh()
            try check(!store.connected && tokens.values.isEmpty && store.message == expiry
                      && NativeApplicationsStore.endedConnectionNotice(connected: store.connected, message: store.message) == expiry
                      && store.profile.firstName == "Kept locally" && store.profileNeedsSync,
                      "A 401 expires the session, keeps the phone profile, and shows one reconnect notice")
            var temporary = PhoneRecordDraft(); temporary.note = "Discarded after expiry"
            try check(store.keepRecordDraft(temporary, context: context) && store.discardRecordDraft(context: context)
                      && store.restoredRecordDraft(for: context) == nil, "Discard after expiry still removes only the unfinished note")
            var note = PhoneRecordDraft(); note.note = "ملاحظة أثناء انتهاء الاتصال"
            try check(!store.saveRecord(note, context: context) && store.restoredRecordDraft(for: context)?.note == note.note
                      && store.message == "The connection changed or is busy. Your record draft is kept; reopen this opportunity before saving."
                      && !store.connected && store.profile.firstName == "Kept locally",
                      "Saving after expiry keeps the unfinished note locally and does not commit it")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            guard let restored = reopened.recordEditContext(for: job) else { throw MobileApplicationError(message: "Missing restored expiry context") }
            try check(!reopened.connected && reopened.profile.firstName == "Kept locally"
                      && reopened.restoredRecordDraft(for: restored)?.note == note.note && service.calls.allSatisfy { $0.route == "workspace" },
                      "Relaunch after expiry stays disconnected and restores the profile and note")
            scenarios += 1
        }
        // Expiry still names the reconnect action when the keychain keeps the session token.
        do {
            let service = TestService(); service.handle = { _ in throw MobileApplicationError(message: expiry, statusCode: 401) }
            let locked = TestTokens(); locked.failRemoveAccount = "fixture-account"
            let (store, folder, tokens) = try fixture(try prepared(), service: service, tokens: locked)
            var profile = store.profile; profile.firstName = "Kept locally"
            try check(store.keepProfileDraft(profile, context: store.editContext), "The open profile edit is checkpointed before a locked expiry")
            await store.refresh()
            let notice = expiry + " Disconnected for this session. The saved connection token could not be removed from this phone."
            try check(!store.connected && tokens.values == ["fixture-account": "synthetic-token"]
                      && store.message == notice && store.needsDisconnectCleanup
                      && NativeApplicationsStore.endedConnectionNotice(connected: store.connected, message: store.message) == notice
                      && store.profile.firstName == "Kept locally" && store.profileNeedsSync
                      && service.calls.allSatisfy { $0.route == "workspace" } && service.invalidations == 1,
                      "A 401 that cannot remove the token keeps it, the draft, and both notices")
            let persisted = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
            try check(!persisted.connectionEnabled && persisted.credentialAccount == "fixture-account",
                      "The expired phone file stays disconnected and still names the token account")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(!reopened.connected && reopened.profile.firstName == "Kept locally" && tokens.values == ["fixture-account": "synthetic-token"],
                      "Relaunch after a locked expiry does not restore the session or drop the token")
            scenarios += 1
        }
        // Explicit disconnect keeps the same local edits and names the disconnected state.
        do {
            let service = TestService(); service.handle = { call in
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                return self.workspace(3)
            }
            let (store, folder, tokens) = try fixture(try prepared(), service: service)
            guard let context = store.recordEditContext(for: job) else { throw MobileApplicationError(message: "Missing disconnect context") }
            var profile = store.profile; profile.firstName = "Kept after disconnect"
            try check(store.keepProfileDraft(profile, context: store.editContext), "Disconnect starts from a checkpointed profile edit")
            await store.disconnect()
            var note = PhoneRecordDraft(); note.note = "Note kept after disconnect"
            try check(!store.connected && tokens.values.isEmpty
                      && NativeApplicationsStore.endedConnectionNotice(connected: store.connected, message: store.message) == store.message
                      && store.message?.hasPrefix("Disconnected on this phone") == true
                      && store.keepRecordDraft(note, context: context) && store.profile.firstName == profile.firstName,
                      "Explicit disconnect removes the token, keeps local edits, and shows the disconnected next action")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            guard let restored = reopened.recordEditContext(for: job) else { throw MobileApplicationError(message: "Missing restored disconnect context") }
            try check(!reopened.connected && reopened.profile.firstName == profile.firstName
                      && reopened.restoredRecordDraft(for: restored)?.note == note.note,
                      "Relaunch after an explicit disconnect does not restore the session and keeps the note")
            scenarios += 1
        }
        // A locked keychain disconnects the session but keeps the named token and tells the person.
        do {
            let service = TestService(); service.handle = { call in
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                return self.workspace(3)
            }
            let tokens = TestTokens(); tokens.failRemoveAccount = "fixture-account"
            let (store, folder, _) = try fixture(try prepared(), service: service, tokens: tokens)
            guard let context = store.recordEditContext(for: job) else { throw MobileApplicationError(message: "Missing locked-disconnect context") }
            var profile = store.profile; profile.firstName = "Kept after locked disconnect"
            var note = PhoneRecordDraft(); note.note = "ملاحظة تبقى عندما يتعذر حذف الرمز"
            try check(store.keepProfileDraft(profile, context: store.editContext) && store.keepRecordDraft(note, context: context),
                      "The private profile and Arabic note are stored before a locked disconnect")
            await store.disconnect()
            let saved = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
            try check(!store.connected && tokens.values == ["fixture-account": "synthetic-token"]
                      && store.message == "Disconnected for this session. The saved connection token could not be removed from this phone."
                      && NativeApplicationsStore.endedConnectionNotice(connected: store.connected, message: store.message) == store.message
                      && NativeApplicationsStore.connectionFailureIssue(connected: store.connected, message: store.message) == nil
                      && saved.credentialAccount == "fixture-account" && !saved.connectionEnabled
                      && saved.profile.firstName == profile.firstName
                      && store.restoredRecordDraft(for: context)?.note == note.note
                      && !service.calls.contains { ["profile", "submit", "advance"].contains($0.route) },
                      "A locked keychain leaves the named token, disables the connection, and keeps the draft")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(!reopened.connected && reopened.needsDisconnectCleanup && reopened.profile.firstName == profile.firstName,
                      "Relaunch keeps the retry action for the named token without restoring the session")
            tokens.failRemoveAccount = nil
            await store.disconnect()
            let removed = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
            try check(!store.connected && !store.needsDisconnectCleanup && tokens.values.isEmpty && removed.credentialAccount == nil
                      && store.message?.hasPrefix("Disconnected on this phone") == true
                      && store.profile.firstName == profile.firstName,
                      "Disconnecting again removes the token that the locked attempt kept")
            let views = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("AhmadCareer/NativeApplicationsViews.swift")
            let source = try String(contentsOf: views, encoding: .utf8)
            try check(source.contains("if !model.connected && !model.needsDisconnectCleanup { dismiss() }")
                      && source.contains("connection.retryDisconnect"),
                      "The connection sheet stays open and can retry when the token remains")
            scenarios += 1
        }
        // If the token was removed but the file remained enabled, retry must save even unchanged in-memory state.
        do {
            var legacy = try prepared()
            legacy.credentialAccount = nil
            let service = TestService()
            service.handle = { _ in throw MobileApplicationError(message: "Synthetic offline service") }
            let (store, folder, tokens) = try fixture(legacy, service: service)
            let file = folder.appendingPathComponent("phone-draft.json")
            let backup = folder.appendingPathComponent("original.json")
            try FileManager.default.moveItem(at: file, to: backup)
            try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
            await store.disconnect()
            for _ in 0..<100 where service.invalidations == 0 { await Task.yield() }
            try check(service.invalidations > 0 && !store.connected && store.needsDisconnectCleanup
                      && tokens.values.isEmpty && store.message?.contains("could not record") == true,
                      "The failed local write remains actionable even after remote revocation also fails")
            try FileManager.default.removeItem(at: file)
            try FileManager.default.moveItem(at: backup, to: file)
            await store.disconnect()
            let disk = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: file))
            try check(!disk.connectionEnabled && disk.credentialAccount == nil && !store.needsDisconnectCleanup
                      && disk.profile == legacy.profile && disk.jobs == legacy.jobs,
                      "Retry durably disables the old connection and preserves the workspace")
            scenarios += 1
        }
        // Switching workspaces parks the unfinished note with its original workspace.
        do {
            let service = TestService(); service.handle = { call in
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                return ["ok": .bool(true)]
            }
            var state = try prepared(); state.profile.firstName = "Workspace A"
            let (store, folder, tokens) = try fixture(state, service: service)
            guard let context = store.recordEditContext(for: job) else { throw MobileApplicationError(message: "Missing switch context") }
            let other = PhoneRecordScope(origin: "https://first.example", workspaceID: "workspace-b")
            try check(store.openPhoneWorkspace(other, context: store.workspaceActionContext) && store.profile.firstName == "Workspace B"
                      && NativeApplicationsStore.endedConnectionNotice(connected: store.connected, message: store.message)?.hasPrefix("Opened the saved phone workspace.") == true,
                      "Opening another workspace disconnects and names reconnecting as the next action")
            var note = PhoneRecordDraft(); note.note = "Note kept while switching"
            try check(store.keepRecordDraft(note, context: context) && store.profile.firstName == "Workspace B",
                      "The open editor can still checkpoint its note after the workspace switch")
            let original = PhoneRecordScope(origin: "https://first.example", workspaceID: "workspace-a")
            try check(store.openPhoneWorkspace(original, context: store.workspaceActionContext) && store.profile.firstName == "Workspace A",
                      "Returning to the original workspace restores its profile and not the other workspace's")
            guard let restored = store.recordEditContext(for: job) else { throw MobileApplicationError(message: "Missing returned switch context") }
            let parked = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
            try check(store.restoredRecordDraft(for: restored)?.note == note.note
                      && parked.workspaceDrafts.first { $0.scope.workspaceID == "workspace-b" }?.profile.firstName == "Workspace B",
                      "The unfinished note returns with its workspace and the other profile stays parked")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(!reopened.connected && reopened.profile.firstName == "Workspace A" && tokens.values.isEmpty
                      && parked.credentialAccount == nil,
                      "Relaunch stays on the workspace that was open and the removed token is not named")
            scenarios += 1
        }
        // Switching cannot drop the account name while its token is still stored.
        do {
            let service = TestService()
            let tokens = TestTokens(); tokens.failRemoveAccount = "fixture-account"
            let (store, folder, _) = try fixture(try prepared(), service: service, tokens: tokens)
            let other = PhoneRecordScope(origin: "https://first.example", workspaceID: "workspace-b")
            try check(store.openPhoneWorkspace(other, context: store.workspaceActionContext)
                      && store.profile.firstName == "Workspace B" && !store.connected
                      && tokens.values["fixture-account"] == "synthetic-token"
                      && store.needsDisconnectCleanup
                      && store.message == "Disconnected for this session. The saved connection token could not be removed from this phone.",
                      "A failed deletion opens the selected workspace and explains the remaining token cleanup")
            let saved = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
            try check(saved.workspaceID == "workspace-b" && saved.profile.firstName == "Workspace B"
                      && !saved.connectionEnabled && saved.credentialAccount == "fixture-account",
                      "The previous account locator stays with the opened workspace until its token can be removed")
            scenarios += 1
        }
        // Clearing the phone workspace still rejects the editor that was open before the clear,
        // including after that workspace was left and opened again.
        do {
            let service = TestService(); service.handle = { call in
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                return ["ok": .bool(true)]
            }
            let (store, _, _) = try fixture(try prepared(), service: service)
            guard let context = store.recordEditContext(for: job) else { throw MobileApplicationError(message: "Missing clear context") }
            let other = PhoneRecordScope(origin: "https://first.example", workspaceID: "workspace-b")
            let original = PhoneRecordScope(origin: "https://first.example", workspaceID: "workspace-a")
            try check(store.openPhoneWorkspace(other, context: store.workspaceActionContext)
                      && store.openPhoneWorkspace(original, context: store.workspaceActionContext)
                      && store.clearWorkspaceOnPhone(context: store.workspaceActionContext),
                      "Clearing succeeds after the workspace is left and reopened")
            var note = PhoneRecordDraft(); note.note = "Must not return after clear"
            try check(!store.keepRecordDraft(note, context: context) && store.restoredRecordDraft(for: context) == nil
                      && store.profile.firstName.isEmpty && service.calls.allSatisfy { $0.route == "session/revoke" },
                      "A cleared workspace does not accept the editor that was open before the clear")
            scenarios += 1
        }
        // Cancelled pairing keeps the expiry notice. A later valid code for the same custom workspace restores the session and the private draft.
        do {
            let service = TestService()
            var phase = "expire"
            service.handle = { call in
                if call.route == "session" && call.method == "POST" {
                    if phase == "cancel" { throw CancellationError() }
                    return ["sessionToken": .string("renewed-synthetic-token"), "workspaceId": .string("workspace-a"),
                            "profile": .object(self.server(3, name: "Server person"))]
                }
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                if phase == "expire" { throw MobileApplicationError(message: expiry, statusCode: 401) }
                return self.workspace(3, name: "Server person")
            }
            let (store, folder, tokens) = try fixture(try prepared(), service: service)
            guard let context = store.recordEditContext(for: job) else { throw MobileApplicationError(message: "Missing re-pair context") }
            var profile = store.profile; profile.firstName = "Private before expiry"
            var note = PhoneRecordDraft(); note.note = "ملاحظة تبقى بعد إعادة الربط"
            try check(store.keepProfileDraft(profile, context: store.editContext) && store.keepRecordDraft(note, context: context),
                      "The private profile and Arabic note are checkpointed before expiry")
            await store.refresh()
            try check(!store.connected && tokens.values.isEmpty
                      && NativeApplicationsStore.endedConnectionNotice(connected: store.connected, message: store.message) == expiry
                      && store.profile.firstName == "Private before expiry" && store.profileNeedsSync
                      && store.restoredRecordDraft(for: context)?.note == note.note,
                      "Expired fake auth disconnects the custom workspace and keeps the private draft")
            phase = "cancel"
            let cancelled = await store.connect(address: "https://first.example", code: "CANCELLED")
            try check(!cancelled && !store.connected && tokens.values.isEmpty
                      && store.message == expiry
                      && NativeApplicationsStore.endedConnectionNotice(connected: store.connected, message: store.message) == expiry
                      && NativeApplicationsStore.connectionFailureIssue(connected: store.connected, message: store.message) == nil
                      && NativeApplicationsStore.connectionFailureIssue(connected: false, message: "The pairing code was not accepted.") == "The pairing code was not accepted."
                      && store.profile.firstName == "Private before expiry"
                      && store.restoredRecordDraft(for: context)?.note == note.note
                      && service.calls.contains { $0.route == "session" && $0.method == "POST" && $0.body?["pairingCode"] == .string("CANCELLED") }
                      && !service.calls.contains { ["profile", "submit", "advance"].contains($0.route) },
                      "Cancelling fake pairing does not connect, upload, or replace the reconnect notice")
            phase = "valid"
            let paired = await store.connect(address: "https://first.example", code: " VALID ")
            try check(paired && store.connected && !tokens.values.isEmpty
                      && store.serviceAddress == "https://first.example" && !store.offersHostedLinkedInSignIn
                      && NativeApplicationsStore.endedConnectionNotice(connected: store.connected, message: store.message) == nil
                      && store.profile.firstName == "Private before expiry" && store.profileNeedsSync
                      && store.restoredRecordDraft(for: context)?.note == note.note
                      && service.calls.contains { $0.route == "session" && $0.method == "POST" && $0.body?["pairingCode"] == .string("VALID") }
                      && !service.calls.contains { ["profile", "submit", "advance"].contains($0.route) },
                      "A valid code reconnects the same custom workspace and keeps the private draft")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            guard let restored = reopened.recordEditContext(for: job) else { throw MobileApplicationError(message: "Missing relaunched re-pair context") }
            let resumed = await reopened.refresh()
            try check(resumed && reopened.connected && reopened.serviceAddress == "https://first.example"
                      && !reopened.offersHostedLinkedInSignIn
                      && reopened.profile.firstName == "Private before expiry"
                      && reopened.restoredRecordDraft(for: restored)?.note == note.note,
                      "Relaunch after a valid re-pair restores the custom connection and the private draft")
            scenarios += 1
        }
        // A replacement pairing that cannot remove the previous token must keep that token and connection.
        do {
            let service = TestService()
            service.handle = { call in
                if call.route == "session" && call.method == "POST" {
                    return ["ok": .bool(true), "sessionToken": .string("replacement-token"), "workspaceId": .string("workspace-a"),
                            "profile": .object(self.server(3, name: "Replacement"))]
                }
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                return self.workspace(3)
            }
            let tokens = TestTokens(); tokens.failRemoveAccount = "fixture-account"
            let (store, folder, _) = try fixture(try initial(), service: service, tokens: tokens)
            let before = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
            let replaced = await store.connect(address: "https://first.example", code: "SYNTHETIC")
            let after = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
            try check(!replaced && store.connected && store.profile.firstName == "Example"
                      && store.message == "The saved connection token could not be removed from this phone."
                      && tokens.values == ["fixture-account": "synthetic-token"]
                      && after == before
                      && service.calls.contains { $0.route == "session" && $0.method == "POST" && $0.body?["pairingCode"] == .string("SYNTHETIC") }
                      && !service.calls.contains { ["profile", "submit", "advance", "workspace"].contains($0.route) },
                      "A locked previous token keeps the current connection and stores no replacement token")
            scenarios += 1
        }
        // A save while pairing is in flight must checkpoint the note, not merely say that it did.
        do {
            let service = TestService()
            let gate = DelayedResponse()
            service.handle = { call in
                if call.route == "session" && call.method == "POST" { return try await gate.wait() }
                return self.workspace(3)
            }
            let (store, _, tokens) = try fixture(try prepared(), service: service)
            guard let context = store.recordEditContext(for: job) else { throw MobileApplicationError(message: "Missing busy-save context") }
            let originalConnection = store.editContext, originalTokens = tokens.values
            try check(store.connected && !originalTokens.isEmpty, "The pairing retry starts with an existing phone connection")
            let connecting = Task { _ = await store.connect(address: "https://first.example", code: "BUSY") }
            try await waitUntil { gate.started }
            var note = PhoneRecordDraft(); note.note = "Note kept while pairing is busy"
            try check(store.busy && !store.saveRecord(note, context: context)
                      && store.restoredRecordDraft(for: context)?.note == note.note
                      && store.message == "The connection changed or is busy. Your record draft is kept; reopen this opportunity before saving."
                      && !service.calls.contains { ["profile", "submit", "advance"].contains($0.route) },
                      "Saving during a pairing request checkpoints the private note and does not upload it")
            gate.fail(CancellationError())
            _ = await connecting.value
            try check(store.connected && store.editContext == originalConnection && tokens.values == originalTokens
                      && store.restoredRecordDraft(for: context)?.note == note.note
                      && store.message == "The connection changed or is busy. Your record draft is kept; reopen this opportunity before saving.",
                      "Cancelling the busy pairing keeps the original token, workspace, checkpointed note, and notice")
            scenarios += 1
        }
        // Removing the saved link must still store the open note. The refusal already says that it does.
        do {
            let service = TestService()
            let (store, _, _) = try fixture(try prepared(), service: service)
            guard let context = store.recordEditContext(for: job),
                  let removal = store.removalContext("local-expiry"), store.removeLocalJob(removal) else {
                throw MobileApplicationError(message: "Missing removed-link context")
            }
            var note = PhoneRecordDraft(); note.note = "Note kept after the saved link was removed"
            try check(!store.saveRecord(note, context: context)
                      && store.restoredRecordDraft(for: context)?.note == note.note
                      && store.message == "This opportunity changed or was removed. Your record draft is kept; reopen its current details before saving."
                      && service.calls.isEmpty && store.currentRecord(for: job) == nil,
                      "A removed saved link checkpoints the open private note and does not upload it")
            scenarios += 1
        }
        // A second tap while pairing is in flight must not replace the reconnect notice or send another code.
        do {
            let service = TestService()
            let gate = DelayedResponse()
            var phase = "expire"
            service.handle = { call in
                if call.route == "session" && call.method == "POST" { return try await gate.wait() }
                if phase == "expire" { throw MobileApplicationError(message: expiry, statusCode: 401) }
                return self.workspace(3)
            }
            let (store, _, _) = try fixture(try prepared(), service: service)
            guard let context = store.recordEditContext(for: job) else { throw MobileApplicationError(message: "Missing second-pairing context") }
            var note = PhoneRecordDraft(); note.note = "Note kept when pairing is already running"
            try check(store.keepRecordDraft(note, context: context), "The private note is stored before the second pairing attempt")
            await store.refresh()
            phase = "pair"
            let connecting = Task { _ = await store.connect(address: "https://first.example", code: "FIRST") }
            try await waitUntil { gate.started && store.busy }
            let second = await store.connect(address: "https://first.example", code: "SECOND")
            let sessionPosts = service.calls.filter { $0.route == "session" && $0.method == "POST" }
            try check(!second && store.busy && store.message == expiry
                      && sessionPosts.count == 1 && sessionPosts.first?.body?["pairingCode"] == .string("FIRST")
                      && store.restoredRecordDraft(for: context)?.note == note.note
                      && !service.calls.contains { ["profile", "submit", "advance"].contains($0.route) },
                      "A second pairing attempt keeps the expiry notice, the private note, and sends no other code")
            gate.fail(CancellationError())
            _ = await connecting.value
            try check(!store.connected && store.message == expiry && store.restoredRecordDraft(for: context)?.note == note.note,
                      "Cancelling the in-flight pairing leaves the expiry notice and the private note")
            scenarios += 1
        }
    }

    private func blockedDraftFile(_ folder: URL) throws -> URL {
        let file = folder.appendingPathComponent("phone-draft.json")
        let backup = folder.appendingPathComponent("blocked-draft.json")
        try FileManager.default.moveItem(at: file, to: backup)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        return backup
    }
    private func restoreBlockedDraftFile(_ folder: URL, backup: URL) throws {
        let file = folder.appendingPathComponent("phone-draft.json")
        try FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: backup, to: file)
    }
    private func storedDraft(_ folder: URL) throws -> PhoneApplicationState {
        try JSONDecoder().decode(PhoneApplicationState.self,
            from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
    }
    func tokenCleanupTransactions() async throws {
        let second = PhoneRecordScope(origin: "https://second.example", workspaceID: "workspace-b")
        func legacyWithParkedWorkspace() throws -> PhoneApplicationState {
            var state = try initial()
            state.credentialAccount = nil
            var profile = PhoneApplicationProfile(); profile.firstName = "Other synthetic person"
            state.workspaceDrafts = [PhoneWorkspaceDraft(scope: second, profile: profile, profileNeedsSync: false,
                profileRevision: nil, latestServerRevision: nil, latestServerProfile: nil,
                jobs: [], opportunityDraft: PhoneOpportunityDraft())]
            return state
        }
        func pairingService() -> TestService {
            let service = TestService("https://second.example")
            service.handle = { call in
                if call.route == "session" {
                    return ["sessionToken": .string("new-synthetic-token"), "workspaceId": .string("workspace-b"),
                        "profile": .object(self.server(1, name: "Other synthetic person"))]
                }
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                return self.workspace(1, name: "Other synthetic person", workspace: "workspace-b")
            }
            return service
        }
        // A legacy token uses the old origin as its account; switching origin must not lose that key.
        do {
            let state = try legacyWithParkedWorkspace(), service = TestService()
            let tokens = TestTokens(); tokens.failRemoveAccount = state.tokenAccount
            let (store, folder, _) = try fixture(state, service: service, tokens: tokens)
            try check(store.openPhoneWorkspace(second, context: store.workspaceActionContext),
                      "A workspace switch completes even when its old legacy token cannot be deleted")
            let saved = try storedDraft(folder)
            try check(!store.connected && store.needsDisconnectCleanup && saved.recordScope == second
                      && saved.credentialAccount == "https://first.example" && !saved.connectionEnabled
                      && tokens.values["https://first.example"] == "synthetic-token",
                      "The changed origin retains the old legacy token locator and leaves private workspace data separated")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(!reopened.connected && reopened.needsDisconnectCleanup && reopened.profile.firstName == "Other synthetic person"
                      && reopened.message == "Disconnected for this session. Open connection setup to finish local token cleanup.",
                      "A relaunch stays in the selected workspace and offers token cleanup")
            tokens.failRemoveAccount = nil; await reopened.disconnect()
            try check(tokens.values.isEmpty && !reopened.needsDisconnectCleanup
                      && (try storedDraft(folder)).credentialAccount == nil,
                      "Retry removes the old-origin token without reconnecting either workspace")
            scenarios += 1
        }
        // Deletion may succeed while the second file write fails. The first write still records the result.
        do {
            var state = try legacyWithParkedWorkspace(); state.credentialAccount = "fixture-account"
            let service = TestService(), tokens = TestTokens()
            let (store, folder, _) = try fixture(state, service: service, tokens: tokens)
            var backup: URL?
            tokens.onRemove = { account in
                if account == "fixture-account" && backup == nil { backup = try self.blockedDraftFile(folder) }
            }
            try check(store.openPhoneWorkspace(second, context: store.workspaceActionContext) && store.needsDisconnectCleanup,
                      "A switched workspace stays selected when its locator-clear write fails")
            try check(tokens.values.isEmpty && store.message?.hasPrefix("Disconnected for this session.") == true,
                      "A completed token deletion with failed second write is shown as unfinished cleanup")
            try restoreBlockedDraftFile(folder, backup: backup!)
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(!reopened.connected && reopened.needsDisconnectCleanup && (try storedDraft(folder)).recordScope == second,
                      "Relaunch reads the selected scope and the stale, retryable locator")
            tokens.onRemove = nil; await reopened.disconnect()
            try check(!reopened.needsDisconnectCleanup && (try storedDraft(folder)).credentialAccount == nil,
                      "Retry clears a locator after the token was already removed")
            scenarios += 1
        }
        do {
            let service = TestService(), tokens = TestTokens()
            let (store, folder, _) = try fixture(initial(), service: service, tokens: tokens)
            var backup: URL?
            tokens.onRemove = { account in
                if account == "fixture-account" && backup == nil { backup = try self.blockedDraftFile(folder) }
            }
            try check(store.clearWorkspaceOnPhone(context: store.workspaceActionContext)
                      && store.profile.firstName.isEmpty && !store.connected && store.needsDisconnectCleanup,
                      "Phone clear reports success and drops visible private data despite a failed locator-clear write")
            try check(store.message == "Phone data cleared and reconnect disabled. The saved token was removed, but the phone file could not finish cleanup. Retry disconnect in connection setup."
                      && NativeApplicationsStore.endedConnectionNotice(connected: false, message: store.message) == store.message,
                      "A clear with completed token deletion gives the accurate retry action in the connection sheet")
            try restoreBlockedDraftFile(folder, backup: backup!)
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(!reopened.connected && reopened.profile.firstName.isEmpty && reopened.needsDisconnectCleanup
                      && (try storedDraft(folder)).credentialAccount == "fixture-account",
                      "Relaunch keeps the cleared data state and permits cleanup after the second write failed")
            tokens.onRemove = nil; await reopened.disconnect()
            try check(!reopened.needsDisconnectCleanup && tokens.values.isEmpty
                      && (try storedDraft(folder)).credentialAccount == nil,
                      "A second disconnect finishes the local clear without restoring private data")
            scenarios += 1
        }
        // Clearing private data must keep the locator while Keychain still holds the token.
        do {
            var state = try initial(); state.profile.firstName = "Person to clear"
            let service = TestService(), tokens = TestTokens()
            tokens.failRemoveAccount = "fixture-account"
            let (store, folder, _) = try fixture(state, service: service, tokens: tokens)
            try check(store.clearWorkspaceOnPhone(context: store.workspaceActionContext)
                      && !store.connected && store.profile.firstName.isEmpty && store.needsDisconnectCleanup
                      && tokens.values == ["fixture-account": "synthetic-token"]
                      && store.message == "Phone data cleared and reconnect disabled. Secure token removal needs another attempt: The saved connection token could not be removed from this phone.",
                      "A locked token removal clears private data but keeps the named token and retry action")
            let saved = try storedDraft(folder)
            try check(!saved.connectionEnabled && saved.credentialAccount == "fixture-account"
                      && saved.profile.firstName.isEmpty,
                      "The cleared phone file retains only the account locator needed for cleanup")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(!reopened.connected && reopened.needsDisconnectCleanup
                      && reopened.profile.firstName.isEmpty
                      && (try storedDraft(folder)).credentialAccount == "fixture-account",
                      "Relaunch keeps the cleared data and offers token cleanup")
            tokens.failRemoveAccount = nil; await reopened.disconnect()
            try check(tokens.values.isEmpty && !reopened.needsDisconnectCleanup
                      && (try storedDraft(folder)).credentialAccount == nil
                      && (try storedDraft(folder)).profile.firstName.isEmpty,
                      "A later disconnect removes the retained token without restoring cleared data")
            scenarios += 1
        }
        // A failed old-token deletion can restore the old connection before any new token is saved.
        do {
            let service = pairingService(), tokens = TestTokens()
            tokens.failRemoveAccount = "fixture-account"
            let (store, folder, _) = try fixture(initial(), service: TestService(), tokens: tokens,
                factory: { url, _ in url.host == "second.example" ? service : TestService() })
            let paired = await store.connect(address: service.origin.absoluteString, code: "SYNTHETIC")
            try check(!paired && store.connected && !store.needsDisconnectCleanup
                      && tokens.values == ["fixture-account": "synthetic-token"]
                      && (try storedDraft(folder)).connectionEnabled,
                      "Failed old-token deletion rolls back to the original connected file without saving the candidate token")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in TestService() })
            try check(reopened.connected && reopened.serviceAddress == "https://first.example",
                      "Relaunch restores only the old connection after a successful pairing rollback")
            scenarios += 1
        }
        // If the rollback file write also fails, the staged old locator survives for retry.
        do {
            let service = pairingService(), tokens = TestTokens()
            tokens.failRemoveAccount = "fixture-account"
            let (store, folder, _) = try fixture(initial(), service: TestService(), tokens: tokens,
                factory: { url, _ in url.host == "second.example" ? service : TestService() })
            var backup: URL?
            tokens.onRemove = { account in
                if account == "fixture-account" && backup == nil { backup = try self.blockedDraftFile(folder) }
            }
            let paired = await store.connect(address: service.origin.absoluteString, code: "SYNTHETIC")
            try check(!paired && !store.connected && store.needsDisconnectCleanup
                      && tokens.values == ["fixture-account": "synthetic-token"]
                      && store.message == "Disconnected for this session. The new connection was not saved. Tap Disconnect this phone to finish cleanup before trying again.",
                      "A failed rollback detaches the old client and keeps the old token named")
            try restoreBlockedDraftFile(folder, backup: backup!)
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in TestService() })
            try check(!reopened.connected && reopened.needsDisconnectCleanup
                      && (try storedDraft(folder)).credentialAccount == "fixture-account",
                      "Relaunch from the interrupted rollback stays disconnected with the old token locator")
            tokens.onRemove = nil; tokens.failRemoveAccount = nil; await reopened.disconnect()
            try check(tokens.values.isEmpty && !reopened.needsDisconnectCleanup,
                      "Retry clears the old token after the rollback write failure")
            scenarios += 1
        }
        // A new token saved just before the final file write is still named by the staged file.
        do {
            let service = pairingService(), tokens = TestTokens()
            let (store, folder, _) = try fixture(initial(), service: TestService(), tokens: tokens,
                factory: { url, _ in url.host == "second.example" ? service : TestService() })
            var backup: URL?, newAccount: String?
            tokens.onSave = { account in
                newAccount = account; tokens.failRemoveAccount = account
                backup = try self.blockedDraftFile(folder)
            }
            let paired = await store.connect(address: service.origin.absoluteString, code: "SYNTHETIC")
            try check(!paired && !store.connected && store.needsDisconnectCleanup && newAccount != nil
                      && tokens.values == [newAccount!: "new-synthetic-token"]
                      && store.message == "Disconnected for this session. The new connection was not saved. Tap Disconnect this phone to finish cleanup before trying again.",
                      "Failed final write and failed cleanup retain only the newly saved token with its locator")
            try restoreBlockedDraftFile(folder, backup: backup!)
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in TestService() })
            try check(!reopened.connected && reopened.needsDisconnectCleanup
                      && (try storedDraft(folder)).credentialAccount == newAccount
                      && reopened.serviceAddress == "https://first.example",
                      "Relaunch from a saved but uncommitted new token stays on the original disconnected workspace")
            tokens.failRemoveAccount = nil; await reopened.disconnect()
            try check(tokens.values.isEmpty && !reopened.needsDisconnectCleanup
                      && (try storedDraft(folder)).credentialAccount == nil,
                      "Retry removes the interrupted candidate token without activating it")
            scenarios += 1
        }
        // A failed final pairing write can clean the new token and locator immediately;
        // the screen must still say that the requested pairing did not finish.
        do {
            let service = pairingService(), tokens = TestTokens()
            let (store, folder, _) = try fixture(initial(), service: TestService(), tokens: tokens,
                factory: { url, _ in url.host == "second.example" ? service : TestService() })
            var backup: URL?
            tokens.onSave = { _ in backup = try self.blockedDraftFile(folder) }
            tokens.onRemove = { account in
                if account != "fixture-account", let saved = backup {
                    try self.restoreBlockedDraftFile(folder, backup: saved)
                    backup = nil
                }
            }
            let paired = await store.connect(address: service.origin.absoluteString, code: "SYNTHETIC")
            try check(!paired && !store.connected && !store.needsDisconnectCleanup && tokens.values.isEmpty
                      && (try storedDraft(folder)).credentialAccount == nil
                      && store.message == "Disconnected on this phone. The new connection was not saved. Try pairing again.",
                      "A cleaned pairing failure names the unfinished connection instead of showing only a generic disconnect")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in TestService() })
            try check(!reopened.connected && !reopened.needsDisconnectCleanup
                      && reopened.profile.firstName == "Example",
                      "Relaunch after successful candidate cleanup preserves only the original disconnected draft")
            scenarios += 1
        }
    }

    func cvSectionsLifecycle() async throws {
        let sections = [CVProfileSection(title: "Experience", text: "Built a synthetic service.\nReviewed <b>literal</b> & quoted \"text\"."),
                        CVProfileSection(title: "التعليم", text: "بيانات تدريب تجريبية")]
        var selected = PhoneApplicationProfile()
        selected.firstName = "Example"; selected.email = "example@example.invalid"
        try selected.selectResume(pdf, filename: "Synthetic-A.pdf")
        selected.cvSections = sections
        let linkedInHistory = [CVProfileSection(title: "Education", text: "Synthetic LinkedIn education")]
        selected.linkedInSections = linkedInHistory

        var legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(selected)) as! [String: Any]
        legacy.removeValue(forKey: "cvSections")
        legacy.removeValue(forKey: "linkedInSections")
        let oldProfile = try JSONDecoder().decode(PhoneApplicationProfile.self, from: JSONSerialization.data(withJSONObject: legacy))
        try check(oldProfile.cvSections.isEmpty && oldProfile.linkedInSections.isEmpty && oldProfile.resumeSHA256 == selected.resumeSHA256,
                  "A pre-sections phone profile still decodes with an empty section list")
        var samePDF = selected
        try samePDF.selectResume(pdf, filename: "Renamed-A.pdf")
        try check(samePDF.cvSections == sections, "Selecting identical PDF bytes keeps its edited sections")
        var replacement = selected
        try replacement.selectResume(pdf + Data("\n% synthetic replacement".utf8), filename: "Synthetic-B.pdf")
        try check(replacement.cvSections.isEmpty && replacement.linkedInSections == linkedInHistory,
                  "Replacing the application CV keeps the separately imported LinkedIn history")
        var removed = selected; removed.removeResume()
        try check(removed.cvSections.isEmpty, "Removing the PDF clears its sections")
        var metadataOnly = selected; metadataOnly.adoptResumeMetadata(from: selected)
        try check(metadataOnly.cvSections == sections && metadataOnly.resumeData == nil,
                  "Acknowledging metadata for the same PDF keeps private sections")
        metadataOnly.adoptResumeMetadata(from: replacement)
        try check(metadataOnly.cvSections.isEmpty, "Adopting a different service PDF clears old sections")
        try check(selected.payload()["cvSections"] == nil && selected.payload()["linkedInSections"] == nil,
                  "Private CV and LinkedIn sections do not enter the hosted profile payload")
        let linkedIn = LinkedInProfileSuggestion(.object(["source": .string("linkedin"), "givenName": .string("Example"),
            "familyName": .string("Person"), "verifiedEmail": .string("example@example.invalid")]))!
        try check(linkedIn.fillingAfterCV(into: selected).lastName == "Person", "LinkedIn may fill a missing field after CV import")
        var conflicting = selected; conflicting.email = "different@example.invalid"
        try check(linkedIn.fillingAfterCV(into: conflicting) == conflicting, "LinkedIn contacts are not combined when e-mails disagree")
        scenarios += 1

        do {
            var legacy = PhoneApplicationState()
            legacy.profile = selected
            let service = TestService()
            let (local, folder, tokens) = try fixture(legacy, service: service)
            let context = local.editContext
            try check(local.profile.needsCVAutofill && !local.profileNeedsSync,
                      "A local legacy PDF can need a read without an online profile change")
            try check(!local.completeLocalCVAutofill(for: "wrong-digest", context: context, originalProfile: selected),
                      "A stale read cannot complete a different PDF")
            try check(local.completeLocalCVAutofill(for: selected.resumeSHA256!, context: context, originalProfile: selected)
                      && !local.profile.needsCVAutofill && !local.profileNeedsSync && service.calls.isEmpty,
                      "A no-change read records only local completion without dirtying or sending the profile")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(!reopened.profile.needsCVAutofill && !reopened.profileNeedsSync && reopened.profile.resumeData == pdf,
                      "Cold reopening preserves the completed local PDF read")
            scenarios += 1
        }

        do {
            let service = TestService()
            let (local, folder, tokens) = try fixture(PhoneApplicationState(), service: service)
            let localSaved = await local.saveProfile(selected, context: local.editContext)
            try check(localSaved, "Local Save accepts synthetic CV sections")
            let cold = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(cold.profile.cvSections == sections && cold.profile.resumeSHA256 == selected.resumeSHA256
                      && cold.profile.resumeData == pdf && service.calls.isEmpty,
                      "Local Save and cold load retain the exact sections and PDF without transport")
            scenarios += 1
        }

        do {
            var phone = try initial()
            phone.retainDraft(selected, basedOn: 3)
            let serviceA = TestService(), serviceB = TestService("https://second.example")
            serviceA.handle = { call in
                if call.route == "profile" {
                    let submitted = call.body?["profile"]?.object ?? [:]
                    let upload = submitted["resume"]?.object ?? [:]
                    let publicResume = try self.acceptedPublicResume(upload)
                    return ["ok": .bool(true), "profile": .object(self.server(4, resume: .object(publicResume)))]
                }
                if call.route == "session" {
                    return ["sessionToken": .string("synthetic-a-token"), "workspaceId": .string("workspace-a"),
                            "profile": .object(self.server(4, resume: self.metadata(selected)))]
                }
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                return self.workspace(4, resume: self.metadata(selected))
            }
            serviceB.handle = { call in
                if call.route == "session" {
                    return ["sessionToken": .string("synthetic-b-token"), "workspaceId": .string("workspace-b"),
                            "profile": .object(self.server(1, name: "Person B"))]
                }
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                return self.workspace(1, name: "Person B", workspace: "workspace-b")
            }
            let factory: NativeApplicationsStore.ClientFactory = { origin, token in
                let service = origin.host == "second.example" ? serviceB : serviceA
                service.token = token
                return service
            }
            let (connected, folder, tokens) = try fixture(phone, service: serviceA, factory: factory)
            let connectedSaved = await connected.saveProfile(selected, context: connected.editContext)
            try check(connectedSaved,
                      "Connected Save accepts the synthetic PDF and its local sections")
            let submitted = serviceA.calls.first(where: { $0.route == "profile" })?.body?["profile"]?.object ?? [:]
            try check(submitted["cvSections"] == nil && submitted["resume"]?.object != nil
                      && connected.profile.cvSections == sections && connected.profile.resumeData == nil
                      && !connected.profileNeedsSync,
                      "Connected Save uploads only contract fields and retains sections after metadata acknowledgement")
            let cold = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: factory)
            try check(cold.profile.cvSections == sections && cold.profile.resumeSHA256 == selected.resumeSHA256,
                      "Connected cold load retains sections even though the saved profile has metadata only")
            let refreshed = await cold.refresh()
            try check(refreshed && cold.profile.cvSections == sections,
                      "A same-PDF service refresh retains the local section text")
            let latestSelected = cold.useLatestProfile(context: cold.editContext)
            try check(latestSelected && cold.profile.cvSections == sections
                      && cold.latestServerProfile?.cvSections.isEmpty == true,
                      "Choosing the latest same-PDF service profile keeps only the phone's private sections")
            let switchedToB = await cold.connect(address: "https://second.example", code: "SYNTHETIC")
            try check(switchedToB
                      && cold.profile.cvSections.isEmpty && cold.profile.firstName == "Person B",
                      "Switching to another workspace does not display the first workspace's sections")
            let switchedBack = await cold.connect(address: "https://first.example", code: "SYNTHETIC")
            try check(switchedBack
                      && cold.profile.cvSections == sections && cold.profile.resumeSHA256 == selected.resumeSHA256,
                      "Returning to the original workspace restores sections only for its matching PDF")
            serviceA.handle = { call in
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                return self.workspace(5, resume: self.metadata(replacement))
            }
            let changedPDF = await cold.refresh()
            try check(changedPDF && cold.profile.cvSections.isEmpty
                      && cold.profile.resumeSHA256 == replacement.resumeSHA256,
                      "A different server PDF retires the previous local section text")
            scenarios += 1
        }

        do {
            var state = PhoneApplicationState(); state.profile = selected
            let backup = PhoneWorkspaceBackup(draft: state.activeDraft, records: [], recordDrafts: [], submissionHolds: [])
            let encoded = try JSONEncoder().encode(backup)
            let wire = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
            let data = wire["data"] as! [String: Any]
            let exportedProfile = data["profile"] as! [String: Any]
            let extensionFields = (wire["extensions"] as! [String: Any])["ios"] as! [String: Any]
            try check(exportedProfile["cvSections"] == nil
                      && extensionFields["cvSectionsSHA256"] as? String == selected.resumeSHA256
                      && (extensionFields["cvSections"] as? [[String: String]])?.count == sections.count,
                      "Portable export keeps sections in the iPhone extension without changing the common profile contract")
            let imported = try JSONDecoder().decode(PhoneWorkspaceBackup.self, from: encoded).draft.profile
            try check(imported.cvSections == sections && imported.linkedInSections == linkedInHistory && imported.resumeData == pdf,
                      "A backup with verified PDF bytes restores exact bilingual and literal markup text")
            let (importStore, _, _) = try fixture(PhoneApplicationState(), service: TestService())
            let merged = importStore.mergeBackup(try JSONDecoder().decode(PhoneWorkspaceBackup.self, from: encoded),
                                                 context: importStore.workspaceActionContext)
            try check(merged && importStore.profile.cvSections == sections && importStore.profile.linkedInSections == linkedInHistory
                      && importStore.profile.resumeData == pdf,
                      "The actual phone import retains sections only with its verified PDF")
            var tampered = wire
            var extensions = tampered["extensions"] as! [String: Any]
            var ios = extensions["ios"] as! [String: Any]
            ios["cvSectionsSHA256"] = String(repeating: "0", count: 64)
            extensions["ios"] = ios; tampered["extensions"] = extensions
            try check((try? JSONDecoder().decode(PhoneWorkspaceBackup.self,
                from: JSONSerialization.data(withJSONObject: tampered))) == nil,
                "A section extension with the wrong PDF hash is rejected")
            state.profile = selected; state.profile.adoptResumeMetadata(from: selected)
            let metadataBackup = PhoneWorkspaceBackup(draft: state.activeDraft, records: [], recordDrafts: [], submissionHolds: [])
            let metadataWire = try JSONSerialization.jsonObject(with: JSONEncoder().encode(metadataBackup)) as! [String: Any]
            let metadataIOS = (metadataWire["extensions"] as! [String: Any])["ios"] as! [String: Any]
            let metadataImport = try JSONDecoder().decode(PhoneWorkspaceBackup.self, from: JSONEncoder().encode(metadataBackup))
            try check(metadataIOS["cvSectionsSHA256"] as? String == selected.resumeSHA256
                      && metadataImport.draft.profile.cvSections.isEmpty,
                      "Metadata-only export keeps readable section text, but import does not attach it without verified PDF bytes")
            scenarios += 1
        }
    }

    func retainedSearchCVLifecycle() throws {
        let service = TestService()
        var state = try initial()
        try state.profile.selectResume(SyntheticPDF.onePage, filename: "Application CV.pdf")
        let originalProfile = state.profile
        let other = PhoneRecordScope(origin: service.origin.absoluteString, workspaceID: "workspace-b")
        var otherState = PhoneApplicationState()
        otherState.serviceAddress = other.origin
        otherState.workspaceID = other.workspaceID
        state.workspaceDrafts = [otherState.activeDraft]
        let (store, folder, _) = try fixture(state, service: service)
        var profile = originalProfile; profile.city = "Riyadh"
        var searchProfile = PhoneApplicationProfile()
        searchProfile.targetRoles = "Software Engineer"
        searchProfile.headline = "Platform Engineer"
        searchProfile.city = "Jeddah"; searchProfile.country = "SA"
        searchProfile.email = "synthetic-private@example.invalid"
        let sourceName = "Original CV.txt"
        let bytes = Data("Synthetic CV retention check".utf8)
        let firstContext = store.editContext
        try check(store.searchCVFilename == nil && store.savedCVSearch == nil, "A legacy workspace has no retained search CV")
        store.profileEditing = true
        try check(!store.keepCVImport(profile, sourceName: sourceName, sourceBytes: bytes, searchProfile: searchProfile,
                                      isPartial: true, context: firstContext, originalProfile: originalProfile)
                  && store.searchCVFilename == nil, "An open profile editor prevents the CV import from mutating its draft")
        store.profileEditing = false
        try check(store.keepCVImport(profile, sourceName: sourceName, sourceBytes: bytes, searchProfile: searchProfile,
                                     isPartial: true, context: firstContext, originalProfile: originalProfile),
                  "The search original and resulting application profile persist together")
        try check(service.calls.isEmpty && store.profile.resumeData == SyntheticPDF.onePage
                  && store.profile.resumeName == "Application CV.pdf" && store.profile.firstName == originalProfile.firstName,
                  "Retention does not contact the account or displace its existing PDF or manual fields")
        let persisted = try storedDraft(folder)
        try check(persisted.searchCV?.bytes == bytes && persisted.searchCV?.filename == sourceName,
                  "The phone draft stores exact original bytes and filename")
        var switched = persisted
        let server = try ApplicationServerProfile(self.server(3))
        switched.connect(address: service.origin.absoluteString, workspace: "workspace-c", account: "other-token", server: server)
        try check(switched.searchCV == nil && switched.workspaceDrafts.first { $0.scope == persisted.recordScope }?.searchCV?.bytes == bytes,
                  "Pairing a new workspace parks the source bytes in the original scope only")
        var conflicting = persisted
        conflicting.receive(try ApplicationServerProfile(self.server(4)))
        let (conflictStore, conflictFolder, _) = try fixture(conflicting, service: service)
        try check(conflictStore.profileHasConflict
                  && !conflictStore.keepCVImport(profile, sourceName: "Conflict.txt", sourceBytes: bytes, searchProfile: searchProfile,
                                                isPartial: false, context: conflictStore.editContext, originalProfile: profile)
                  && (try storedDraft(conflictFolder)).searchCV?.filename == sourceName,
                  "An unresolved server profile conflict preserves the previously saved search CV")
        let reopened = NativeApplicationsStore(folder: folder, credentials: TestTokens(),
                                               clientFactory: { _, _ in service })
        let saved = reopened.savedCVSearch
        searchProfile.email = ""
        try check(reopened.searchCVFilename == sourceName && saved?.isPartial == true && saved?.profile == searchProfile,
                  "Cold reload retrieves only the four search fields and partial flag")
        if let backupURL = reopened.exportWorkspace(context: reopened.workspaceActionContext) {
            defer { try? FileManager.default.removeItem(at: backupURL) }
            let backup = try JSONDecoder().decode(PhoneWorkspaceBackup.self, from: Data(contentsOf: backupURL))
            try check(backup.draft.searchCV == nil && backup.draft.profile.resumeData == SyntheticPDF.onePage,
                      "The portable backup excludes the search file and preserves normal application PDF export")
        } else {
            try check(false, "The local workspace backup can be created")
        }
        try check(!store.keepCVImport(originalProfile, sourceName: "Stale.txt", sourceBytes: bytes,
                                      searchProfile: searchProfile, isPartial: false, context: firstContext,
                                      originalProfile: originalProfile) && store.searchCVFilename == sourceName,
                  "A profile edited after capture rejects the stale import")
        try check(!store.keepCVImport(profile, sourceName: "../unsafe.txt", sourceBytes: bytes,
                                      searchProfile: searchProfile, isPartial: false, context: store.editContext,
                                      originalProfile: profile) && store.searchCVFilename == sourceName,
                  "An invalid filename leaves the original untouched")
        let oversized = Data(count: MobileApplicationPolicy.maximumSearchCVBytes + 1)
        try check(!store.keepCVImport(profile, sourceName: "Too large.txt", sourceBytes: oversized,
                                      searchProfile: searchProfile, isPartial: false, context: store.editContext,
                                      originalProfile: profile) && store.searchCVFilename == sourceName,
                  "An oversized replacement leaves the original untouched")
        let blocked = try blockedDraftFile(folder)
        let writeSucceeded = store.removeSearchCV(context: store.editContext)
        try restoreBlockedDraftFile(folder, backup: blocked)
        try check(!writeSucceeded && store.searchCVFilename == sourceName && (try storedDraft(folder)).searchCV?.bytes == bytes,
                  "An atomic write failure preserves the original on disk and in memory")
        try check(reopened.openPhoneWorkspace(other, context: reopened.workspaceActionContext)
                  && reopened.searchCVFilename == nil && reopened.savedCVSearch == nil,
                  "The restored second workspace does not inherit the original or search fields")
        try check(!reopened.removeSearchCV(context: firstContext), "A stale workspace context cannot remove a CV")
        try check(reopened.openPhoneWorkspace(state.recordScope, context: reopened.workspaceActionContext)
                  && reopened.searchCVFilename == sourceName, "The parked workspace reloads its own original")
        try check(reopened.removeSearchCV(context: reopened.editContext) && reopened.savedCVSearch == nil
                  && reopened.profile.resumeData == SyntheticPDF.onePage,
                  "Removing the search CV leaves the saved application PDF untouched")
        try check(reopened.keepCVImport(reopened.profile, sourceName: sourceName, sourceBytes: bytes,
                                        searchProfile: searchProfile, isPartial: false, context: reopened.editContext,
                                        originalProfile: reopened.profile)
                  && reopened.clearWorkspaceOnPhone(context: reopened.workspaceActionContext)
                  && reopened.searchCVFilename == nil && (try storedDraft(folder)).searchCV == nil,
                  "Clearing a workspace deletes its local search original")

        let malformed = Data("%PDF-1.7\nThis synthetic byte sequence is malformed.".utf8)
        let malformedIssue = MobileApplicationPolicy.resumeError(malformed, filename: "Malformed.pdf")
        try check(malformedIssue != nil && malformedIssue?.contains("password") == false,
                  "A corrupt PDF is reported as unreadable rather than password protected")
        let encryptedData = CFDataCreateMutable(nil, 0)!
        let consumer = CGDataConsumer(data: encryptedData)!
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let options = [kCGPDFContextUserPassword as String: "synthetic-reader",
                       kCGPDFContextOwnerPassword as String: "synthetic-owner"] as CFDictionary
        let pdf = CGContext(consumer: consumer, mediaBox: &box, options)!
        pdf.beginPDFPage(nil); pdf.endPDFPage(); pdf.closePDF()
        try check(MobileApplicationPolicy.resumeError(encryptedData as Data, filename: "Locked.pdf")?.contains("password") == true,
                  "An actual encrypted PDF keeps the password-specific error")
        scenarios += 1
    }

    func unpairedSearchCVLifecycle() async throws {
        let service = TestService()
        service.handle = { call in
            if call.route == "session" {
                return ["sessionToken": .string("fixture-token"), "workspaceId": .string("workspace-a"), "profile": .object(self.server(3))]
            }
            return self.workspace(3)
        }
        let (guest, folder, tokens) = try fixture(PhoneApplicationState(), service: service)
        var criteria = PhoneApplicationProfile(); criteria.targetRoles = "Accountant"; criteria.city = "Riyadh"
        let name = "Guest CV.txt", bytes = Data("Fictional accounting CV".utf8)
        try check(guest.keepCVImport(guest.profile, sourceName: name, sourceBytes: bytes, searchProfile: criteria,
                                     isPartial: true, context: guest.editContext, originalProfile: guest.profile),
                  "A guest can keep a search CV without editing an application profile")
        let original = try storedDraft(folder).searchCV
        let paired = await guest.connect(address: service.origin.absoluteString, code: "PAIR")
        try check(paired && guest.searchCVFilename == nil && guest.unpairedDraftSummary?.searchCVFilename == name
                  && guest.unpairedDraftSummary?.hasProfile == false,
                  "Pairing offers a search-only guest draft for review and keeps it out of the linked workspace")
        let callsAfterPairing = service.calls.count
        func reopen() -> NativeApplicationsStore { NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service }) }
        let linked = reopen()
        try check(linked.savedCVSearch == nil && linked.unpairedDraftSummary?.searchCVFilename == name,
                  "Leaving the copy unconfirmed keeps the file separate across restart")
        let linkedProfile = linked.profile, stale = linked.workspaceActionContext
        let otherName = "Linked CV.txt"
        try check(linked.keepCVImport(linkedProfile, sourceName: otherName, sourceBytes: Data("Own fictional CV".utf8),
                                      searchProfile: linkedProfile, isPartial: false, context: linked.editContext, originalProfile: linkedProfile),
                  "The linked workspace can retain its own search CV while a copy confirmation is pending")
        let ownCV = try storedDraft(folder).searchCV
        try check(!linked.importUnpairedDraft(context: stale) && linked.importUnpairedDraft(context: linked.workspaceActionContext)
                  && (try storedDraft(folder)).searchCV == ownCV && linked.searchCVFilename == otherName,
                  "A stale copy is refused and a fresh copy preserves the linked workspace's existing original")
        try check(linked.removeSearchCV(context: linked.editContext) && linked.importUnpairedDraft(context: linked.workspaceActionContext),
                  "A confirmed copy fills an empty search CV slot")
        let persisted = try storedDraft(folder), cold = reopen()
        try check(original?.bytes == bytes && persisted.searchCV == original
                  && persisted.workspaceDrafts.first(where: { $0.scope.isLocal })?.searchCV == original,
                  "Both workspaces keep the same complete guest file, identity and extracted search fields")
        try check(cold.searchCVFilename == name && cold.savedCVSearch?.profile == criteria && cold.savedCVSearch?.isPartial == true
                  && cold.profile == linkedProfile && !cold.profileNeedsSync && service.calls.count == callsAfterPairing,
                  "Cold Find jobs from my CV has its saved search data without touching the linked profile or calling the service")
        let (fileImport, _, _) = try fixture(PhoneApplicationState(), service: service)
        let backup = PhoneWorkspaceBackup(draft: persisted.activeDraft, records: [], recordDrafts: [], submissionHolds: [])
        try check(fileImport.mergeBackup(backup, context: fileImport.workspaceActionContext) && fileImport.savedCVSearch == nil,
                  "A separate backup import cannot opt into copying private search CV bytes")
        scenarios += 1

        var neutral = PhoneApplicationProfile()
        neutral.protectUnattributedCVPreferences()
        neutral.cvFieldOwnership.sourceSHA256 = String(repeating: "a", count: 64)
        neutral.cvFieldOwnership.fields[CVProfileField.experienceLevel.rawValue] = .imported("any")
        try check(!PhoneApplicationProfile().hasContent && !neutral.hasContent,
                  "An empty profile, imported defaults and legacy uncertainty alone do not offer a profile copy")

        for field in [CVProfileField.email, .experienceLevel] {
            let (source, directory, credentials) = try fixture(PhoneApplicationState(), service: service)
            var draft = source.profile
            if field == .email {
                draft.email = "guest@example.invalid"
                try check(source.keepProfileDraft(draft, context: source.editContext), "Keep the typed guest email before clearing it")
                draft.email = ""
            }
            draft.cvFieldOwnership.fields[field.rawValue] = .manual
            try check(source.keepProfileDraft(draft, context: source.editContext), "Keep a manual clear or neutral career stage on the phone")
            func reopenGuestOrWorkspace() -> NativeApplicationsStore {
                NativeApplicationsStore(folder: directory, credentials: credentials, clientFactory: { _, _ in service })
            }
            let coldGuest = reopenGuestOrWorkspace()
            let connected = await coldGuest.connect(address: service.origin.absoluteString, code: "PAIR")
            let destination = reopenGuestOrWorkspace(), callsBeforeCopy = service.calls.count
            try check(connected && destination.profile.email == "example@example.invalid" && destination.unpairedDraftSummary?.hasProfile == true,
                      "A cold workspace offers the archived manual-only profile for review and keeps its current profile until confirmation")
            try check(destination.importUnpairedDraft(context: destination.workspaceActionContext), "Confirm copying the guest profile into this workspace")
            let copied = reopenGuestOrWorkspace().profile
            try check(copied.email.isEmpty && copied.firstName.isEmpty && copied.experienceLevel == "any"
                      && copied.cvFieldOwnership.manualFields == [field.rawValue]
                      && (try storedDraft(directory)).workspaceDrafts.first(where: { $0.scope.isLocal })?.profile == draft
                      && service.calls.count == callsBeforeCopy,
                      "The confirmed local copy preserves the chosen field, the original guest and the service profile")
            scenarios += 1
        }
    }

    func run() async throws {
        try retainedSearchCVLifecycle()
        try await unpairedSearchCVLifecycle()
        try await cvSectionsLifecycle()
        try await tokenCleanupTransactions()
        try await blankPairingCodeRejection()
        try await expiredConnectionKeepsDrafts()
        try await linkedInSuggestionLifecycle()
        try await reviewAnswerDraftLifecycle()
        try await replacementReviewTransitions()
        try await savedComparisonLifecycle()
        // Both keyboard commas describe the same lists in sharing, shortcuts and portable backups.
        do {
            func backupData(_ profile: PhoneApplicationProfile) throws -> Data {
                var state = PhoneApplicationState(); state.profile = profile
                return try JSONEncoder().encode(PhoneWorkspaceBackup(draft: state.activeDraft, records: [], recordDrafts: [], submissionHolds: []))
            }
            var profile = PhoneApplicationProfile()
            profile.skills = " Swift، Kotlin, العربية ، Swift "
            profile.targetRoles = "محاسب، محلل بيانات,,\u{00a0}مصمم\u{00a0}، محاسب"
            profile.targetCountries = " sa ، US, ae "
            let encoded = try backupData(profile)
            let document = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
            let data = document["data"] as! [String: Any]
            let savedProfile = data["profile"] as! [String: Any]
            try check(savedProfile["skills"] as? [String] == ["Swift", "Kotlin", "العربية", "Swift"],
                      "Portable export splits both commas without dropping duplicate skills")
            try check(savedProfile["targetRoles"] as? [String] == ["محاسب", "محلل بيانات", "مصمم", "محاسب"],
                      "Portable export preserves separate Arabic target roles and their order")
            try check(savedProfile["targetCountries"] as? [String] == ["sa", "US", "ae"],
                      "Portable export retains existing country spelling while separating either comma")
            let restored = try JSONDecoder().decode(PhoneWorkspaceBackup.self, from: encoded).draft.profile
            try check(restored.payload() == profile.payload() && restored.targetRoleShortcuts == profile.targetRoleShortcuts,
                      "Portable restore keeps the same shared profile and distinct search shortcuts")
            profile.targetRoles = (0..<30).map { "وظيفة \($0)" }.joined(separator: "،")
            let atLimit = try JSONDecoder().decode(PhoneWorkspaceBackup.self, from: backupData(profile))
            try check(atLimit.draft.profile.targetRoleShortcuts.count == 30, "All 30 Arabic-delimited roles survive the existing portable backup limit")
            profile.targetRoles += "،وظيفة 30"
            let aboveLimit = try backupData(profile)
            try check((try? JSONDecoder().decode(PhoneWorkspaceBackup.self, from: aboveLimit)) == nil,
                      "Arabic delimiters cannot evade the portable backup's 30-item limit")
            try check(profile.payload()["targetRoles"]?.array.count == 31,
                      "An over-limit draft is not silently truncated before service validation")
            profile.targetRoles = Array(repeating: "محاسب", count: 31).joined(separator: "،")
            let duplicateLimit = try backupData(profile)
            try check((try? JSONDecoder().decode(PhoneWorkspaceBackup.self, from: duplicateLimit)) == nil,
                      "Portable backup limits continue counting duplicate iPhone entries")
            profile.targetRoles = "محاسب"
            profile.skills = "Swift،" + String(repeating: "م", count: 1_000)
            let maximumEntry = try JSONDecoder().decode(PhoneWorkspaceBackup.self, from: backupData(profile))
            try check(maximumEntry.draft.profile.payload()["skills"]?.array.count == 2,
                      "Portable backups retain the existing 1000-unit per-entry draft allowance")
            profile.skills += "م"
            let oversizedEntry = try backupData(profile)
            try check((try? JSONDecoder().decode(PhoneWorkspaceBackup.self, from: oversizedEntry)) == nil,
                      "Arabic-delimited oversized entries still fail portable backup validation")
            scenarios += 1
        }
        // Cross-account switches preserve the exact A draft, and never display or upload it as B.
        do {
            var state = try initial(), draft = PhoneApplicationProfile()
            draft.firstName = "Private A"; draft.email = "a@example.invalid"; try draft.selectResume(pdf, filename: "A.pdf")
            state.retainDraft(draft, basedOn: 3)
            state.opportunityDraft = PhoneOpportunityDraft(url: "https://jobs.example.com/a", title: "Private unfinished A")
            state.jobs = [["id": .string("local-a"), "url": .string("https://jobs.example.com/a"), "title": .string("A role"), "company": .string("A employer"), "localOnly": .bool(true)]]
            let original = state.activeDraft
            state.connect(address: "https://second.example", workspace: "workspace-b", account: "b", server: try ApplicationServerProfile(server(0, name: "Person B")))
            try check(state.profile.firstName == "Person B" && state.profile.resumeData == nil && !state.profileNeedsSync && state.jobs.isEmpty && !state.opportunityDraft.hasContent,
                      "A fresh B workspace contains none of A's draft, PDF, links or unfinished opportunity")
            var b = state.profile; b.city = "B-only city"; state.retainDraft(b, basedOn: 0)
            state = try JSONDecoder().decode(PhoneApplicationState.self, from: JSONEncoder().encode(state))
            state.connect(address: "https://first.example", workspace: "workspace-a", account: "a-again", server: try ApplicationServerProfile(server(3)))
            try check(state.profile == original.profile && state.jobs == original.jobs && state.opportunityDraft == original.opportunityDraft && state.profileNeedsSync,
                      "A to B to relaunch to A restores A's exact selected PDF and all unfinished work")
            state.connect(address: "https://second.example", workspace: "workspace-b", account: "b-again", server: try ApplicationServerProfile(server(0, name: "Person B")))
            try check(state.profile.city == "B-only city" && state.profile.firstName == "Person B", "B's independently saved draft also survives switching back")
            scenarios += 1
        }
        // Stop intent survives offline failure, 401, process restart and deliberate pairing to the same account.
        for unauthorized in [false, true] {
            let service = TestService(), heldReview = review("held-review", approved: true)
            service.handle = { call in
                if call.route == "stop" {
                    if unauthorized { throw MobileApplicationError(message: "Expired", statusCode: 401) }
                    throw URLError(.notConnectedToInternet)
                }
                if call.route == "session" { return ["sessionToken": .string("fresh-token"), "workspaceId": .string("workspace-a"), "profile": .object(self.server(3))] }
                return self.workspace(3, plans: [heldReview], active: ["held-review"], continuation: .string("client"))
            }
            let (store, folder, tokens) = try fixture(initial(), service: service)
            await store.refresh()
            if unauthorized { await store.stopReview("held-review") } else { await store.stop() }
            let persisted = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
            try check(persisted.holdsSubmission("held-review"), "Stop is durable before a failed or unauthorized server response")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            if unauthorized { _ = await reopened.connect(address: "https://first.example", code: "REPAIR") }
            await reopened.pollApprovedApplications()
            try check(!service.calls.contains(where: { $0.route == "advance" }), "A fresh server active-plan list cannot resume a held review after restart or re-pair")
            try check(!reopened.resumeReview(heldReview), "A held approved review cannot be reopened as permission to send")
            scenarios += 1
        }
        // Explicit unpaired import is destination-bound; portable recovery preserves removed bookmarks and history.
        do {
            var state = PhoneApplicationState(); var local = state.profile
            local.firstName = "Unpaired person"; try local.selectResume(pdf, filename: "Unpaired.pdf"); state.retainDraft(local, basedOn: nil)
            let savedJob: [String: ApplicationValue] = ["id": .string("local-recovery"), "url": .string("https://jobs.example.com/recovery"), "title": .string("Recovery role"), "company": .string("Synthetic employer"), "localOnly": .bool(true)]
            var retained = PhoneOpportunityRecord(scope: PhoneRecordScope(), job: PhoneRecordJob(savedJob))
            retained.stage = .applied; retained.appliedElsewhere = true; retained.note = "Retained without bookmark"
            state.applicationRecords = [retained]
            let service = TestService()
            service.handle = { call in
                if call.route == "session" { return ["sessionToken": .string("fresh-token"), "workspaceId": .string("workspace-a"), "profile": .object(self.server(0, name: ""))] }
                return self.workspace(0, name: "")
            }
            let (store, _, _) = try fixture(state, service: service)
            _ = await store.connect(address: "https://first.example", code: "PAIR")
            try check(store.profile.firstName.isEmpty && store.profile.resumeData == nil && store.unpairedDraftSummary != nil,
                      "Connecting leaves the original unpaired profile and PDF separate")
            let stale = store.workspaceActionContext
            _ = store.keepOpportunityDraft(PhoneOpportunityDraft(title: "A newer edit"))
            try check(!store.importUnpairedDraft(context: stale), "A stale import confirmation cannot replace a newer destination draft")
            try check(store.importUnpairedDraft(context: store.workspaceActionContext) && store.profile == local,
                      "Only an explicit current-target import copies the unpaired person's exact draft")
            guard let exported = store.exportWorkspace(context: store.workspaceActionContext) else { throw MobileApplicationError(message: "Missing workspace export") }
            let backup = try NativeApplicationsStore.readWorkspaceBackup(at: exported)
            try check(backup.records.count == 1 && backup.records[0].note == retained.note && backup.draft.jobs.isEmpty,
                      "Export retains private record-only history without recreating a removed bookmark")
            let exportedBytes = try Data(contentsOf: exported)
            var wire = try JSONSerialization.jsonObject(with: exportedBytes) as! [String: Any]
            try check(wire["format"] as? String == "career-finder-phone-workspace" && wire["version"] as? Int == 1,
                      "Native export uses the shared versioned iPhone and Android envelope")
            try check(!String(decoding: exportedBytes, as: UTF8.self).contains("fresh-token") && wire["credentialAccount"] == nil,
                      "Portable export contains neither pairing credentials nor the active token")
            wire["platform"] = "android"; wire["extensions"] = ["android": ["receiptArchive": ["evidenceMode": "imported"]]]
            let portable = try JSONDecoder().decode(PhoneWorkspaceBackup.self, from: JSONSerialization.data(withJSONObject: wire))
            try check(portable.records.map(\.note) == backup.records.map(\.note) && portable.draft.profile.resumeData == pdf,
                      "Common Android envelope fields recover private history and exact CV without reading platform receipt claims")
            var unknown = backup; unknown.schemaVersion = 99
            let before = store.profile
            try check(!store.mergeBackup(unknown, context: store.workspaceActionContext) && store.profile == before,
                      "Future backup schema cannot alter a phone workspace")
            try check(store.clearWorkspaceOnPhone(context: store.workspaceActionContext) && store.profile.firstName.isEmpty && !store.connected,
                      "Explicit local clear disables the connection and removes only this scope's personal draft")
            try check(store.unpairedDraftSummary != nil, "Clearing the connected scope preserves the separate unpaired original")
            try check(store.mergeBackup(backup, context: store.workspaceActionContext) && store.profile.firstName == local.firstName,
                      "The exported backup restores the local draft without reconnecting or approving anything")
            try check(!service.calls.contains(where: { ["profile", "submit", "advance"].contains($0.route) }),
                      "Import, export and local recovery send no profile or employer application")
            scenarios += 1
        }
        // Clearing personal phone data cannot erase a Stop barrier for an active service review.
        do {
            var state = try initial(); state.holdSubmissions(["held-after-clear"])
            let service = TestService(); service.handle = { _ in self.workspace(3, active: ["held-after-clear"], continuation: .string("client")) }
            let (store, folder, tokens) = try fixture(state, service: service)
            await store.refresh()
            try check(store.clearWorkspaceOnPhone(context: store.workspaceActionContext), "A target-bound local clear succeeds")
            let saved = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
            try check(saved.holdsSubmission("held-after-clear") && !saved.connectionEnabled && saved.credentialAccount == nil
                      && saved.profile.firstName.isEmpty && tokens.values.isEmpty,
                      "A clear removes personal draft content and the account locator while keeping restrictive Stop intent")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            await reopened.pollApprovedApplications()
            try check(!reopened.connected && !service.calls.contains(where: { $0.route == "advance" }), "Relaunch after clearing cannot revive an approved queue")
            scenarios += 1
        }
        // Unfinished private notes recover with their exact base revision; an explicit discard is durable.
        do {
            var state = PhoneApplicationState()
            let job: [String: ApplicationValue] = ["id": .string("local-note"), "url": .string("https://jobs.example.com/note"), "title": .string("Note role"), "company": .string("Synthetic"), "localOnly": .bool(true)]
            state.jobs = [job]
            let service = TestService(); let (store, folder, tokens) = try fixture(state, service: service)
            guard let context = store.recordEditContext(for: job) else { throw MobileApplicationError(message: "Missing draft context") }
            var draft = PhoneRecordDraft(); draft.note = "Unfinished private note"; draft.followUpOn = "2026-12-01"
            try check(store.keepRecordDraft(draft, context: context), "Background checkpoint stores an unfinished record without committing its stage")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            guard let restoredContext = reopened.recordEditContext(for: job) else { throw MobileApplicationError(message: "Missing restored context") }
            try check(reopened.restoredRecordDraft(for: restoredContext) == draft && reopened.currentRecord(for: job) == nil,
                      "Relaunch restores the note editor while the saved application mark remains unchanged")
            try check(reopened.discardRecordDraft(context: restoredContext) && reopened.restoredRecordDraft(for: restoredContext) == nil,
                      "Discard clears the unfinished checkpoint without changing saved records")
            scenarios += 1
        }
        // Older stored drafts gain an empty LinkedIn field without changing their existing data.
        do {
            var state = try initial(); var draft = state.profile
            draft.firstName = "Legacy person"; try draft.selectResume(pdf, filename: "Legacy.pdf")
            state.retainDraft(draft, basedOn: 3)
            let service = TestService(); let (_, folder, tokens) = try fixture(state, service: service)
            var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as! [String: Any]
            for key in ["profile", "latestServerProfile"] {
                if var old = json[key] as? [String: Any] { old.removeValue(forKey: "linkedin"); json[key] = old }
            }
            try JSONSerialization.data(withJSONObject: json).write(to: folder.appendingPathComponent("phone-draft.json"))
            let restored = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(restored.profile == draft && restored.profile.linkedin.isEmpty && restored.profileNeedsSync,
                      "Profiles from before LinkedIn migrate with exact pending PDF bytes and original fields")
            try check(restored.latestServerProfile?.linkedin == "" && restored.linkedInProfileSupported == nil,
                      "Historical server profiles migrate without manufacturing current service capability")
            scenarios += 1
        }
        // Unknown or explicitly unsupported services cannot silently drop a new link or a removal.
        let unsupportedLinkedInServices: [ApplicationValue?] = [nil, .bool(false)]
        for capability in unsupportedLinkedInServices {
            let service = TestService()
            service.handle = { _ in self.workspace(3, linkedInSupport: capability) }
            let (store, folder, tokens) = try fixture(initial(), service: service)
            await store.refresh()
            var draft = store.profile; draft.linkedin = "https://sa.linkedin.com/in/Jos%C3%A9-42/?trk=discard"; draft.firstName = "Kept draft"
            try draft.selectResume(pdf, filename: "LinkedIn.pdf")
            let accepted = await store.saveProfile(draft, context: store.editContext)
            try check(!accepted && !service.calls.contains(where: { $0.route == "profile" }), "An unsupported service receives no profile PUT containing a new link")
            try check(store.profile.linkedin == "https://www.linkedin.com/in/Jos%C3%A9-42" && store.profile.resumeData == pdf && store.profileNeedsSync,
                      "A refused LinkedIn sync keeps the canonical link, profile changes and exact CV bytes locally")
            let restored = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(restored.profile == store.profile && restored.profileNeedsSync, "Unsupported-service drafts survive relaunch")
            scenarios += 1
        }
        do {
            let link = "https://www.linkedin.com/in/example-profile"
            var state = try initial(); state.acknowledge(try ApplicationServerProfile(server(3, linkedin: link)))
            let service = TestService(); service.handle = { _ in self.workspace(3, linkedin: link) }
            let (store, _, _) = try fixture(state, service: service)
            await store.refresh(); var draft = store.profile; draft.linkedin = ""
            let accepted = await store.saveProfile(draft, context: store.editContext)
            try check(!accepted && store.profile.linkedin.isEmpty && store.profileNeedsSync && !service.calls.contains(where: { $0.route == "profile" }),
                      "Removing a known link on an unverified service remains an explicit preserved draft")
            scenarios += 1
        }
        // Supported updates send exactly one canonical value and require that value in the acknowledgement.
        for omitAcknowledgement in [false, true] {
            let link = "https://www.linkedin.com/in/Jos%C3%A9-42"
            let service = TestService()
            service.handle = { call in
                if call.route == "profile" { return ["ok": .bool(true), "profile": .object(self.server(4, linkedin: omitAcknowledgement ? nil : link))] }
                return self.workspace(3, linkedInSupport: .bool(true))
            }
            let (store, _, _) = try fixture(initial(), service: service)
            await store.refresh(); var draft = store.profile; draft.linkedin = "https://SA.linkedin.com:443/in/Jos%C3%A9-42/?tracking=discard#about"
            let accepted = await store.saveProfile(draft, context: store.editContext)
            let updates = service.calls.filter { $0.route == "profile" }
            try check(updates.count == 1 && updates[0].body?["profile"]?.object["linkedin"] == .string(link),
                      "A supported service receives exactly the canonical profile URL, without tracking or credentials")
            try check(accepted == !omitAcknowledgement && store.profile.linkedin == link && store.profileNeedsSync == omitAcknowledgement,
                      "A missing LinkedIn acknowledgement cannot erase the locally retained new link")
            scenarios += 1
        }
        do {
            let link = "https://www.linkedin.com/in/example-profile"
            let service = TestService()
            service.handle = { call in
                if call.route == "profile" { return ["ok": .bool(true), "profile": .object(self.server(4, linkedin: ""))] }
                return self.workspace(3, linkedInSupport: .bool(true), linkedin: link)
            }
            let (store, _, _) = try fixture(initial(), service: service)
            await store.refresh(); var draft = store.profile; draft.linkedin = ""
            let accepted = await store.saveProfile(draft, context: store.editContext)
            try check(accepted && store.profile.linkedin.isEmpty && !store.profileNeedsSync,
                      "A confirmed service supports explicit LinkedIn link removal")
            try check(service.calls.last?.body?["profile"]?.object["linkedin"] == .string(""), "Removal sends an explicit empty profile field")
            scenarios += 1
        }
        // A malformed new field or capability rejects the entire response and preserves previous evidence.
        do {
            let link = "https://www.linkedin.com/in/example-profile"
            let service = TestService(); var response = workspace(3, linkedInSupport: .bool(true), linkedin: link)
            service.handle = { _ in response }
            let (store, folder, tokens) = try fixture(initial(), service: service)
            await store.refresh()
            let before = try Data(contentsOf: folder.appendingPathComponent("phone-draft.json"))
            for invalid in [ApplicationValue.null, .number(1), .string("true"), .array([]), .object([:])] {
                response = workspace(4, name: "Must not replace", linkedInSupport: invalid, linkedin: link)
                let accepted = await store.refresh()
                try check(!accepted && store.linkedInProfileSupported == true && store.profile.firstName == "Example" && store.revision == 3,
                          "Malformed LinkedIn capability cannot partially install a newer workspace")
            }
            for invalid in [ApplicationValue.null, .bool(false), .number(1), .string("https://linkedin.com.evil.example/in/person"), .string("https://www.linkedin.com/in/a%2Fb")] {
                response = workspace(4, linkedInSupport: .bool(true))
                var profile = response["profile"]!.object; profile["linkedin"] = invalid; response["profile"] = .object(profile)
                let accepted = await store.refresh()
                try check(!accepted && store.profile.linkedin == link && store.revision == 3,
                          "Invalid server LinkedIn profile values are rejected without discarding the previous profile")
            }
            let after = try Data(contentsOf: folder.appendingPathComponent("phone-draft.json"))
            try check(after == before,
                      "Rejected LinkedIn snapshots do not overwrite the saved phone workspace")
            let restored = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(restored.profile.linkedin == link && restored.linkedInProfileSupported == nil,
                      "Relaunch retains the profile link but requires fresh capability confirmation")
            response = workspace(3, linkedin: link); await store.refresh()
            try check(store.linkedInProfileSupported == nil, "Missing capability clears previously verified support")
            response = workspace(3, linkedInSupport: .bool(true), linkedin: link); await store.refresh(); await store.disconnect()
            try check(store.linkedInProfileSupported == nil && store.profile.linkedin == link, "Disconnect clears LinkedIn service capability while keeping the person's draft")
            scenarios += 1
        }
        // A resumed review may be read for inspection even when its two posting links disagree.
        do {
            let service = TestService()
            let first = "https://jobs.example/first", other = "https://jobs.example/other"
            let job: [String: ApplicationValue] = ["id": .string("job-1"), "url": .string(first),
                "title": .string("Role"), "company": .string("Fixture")]
            var crossed = review("crossed-posting")
            var item = crossed["items"]!.array[0].object, nested = job
            item["url"] = .string(first); nested["url"] = .string(other); item["job"] = .object(nested)
            crossed["items"] = .array([.object(item)])
            let snapshot = workspace(3, jobs: [job], plans: [crossed])
            service.handle = { _ in snapshot }
            let (store, _, _) = try fixture(try initial(), service: service)
            await store.refresh()
            try check(store.resumeReview(crossed), "The synthetic review can be inspected")
            let approval = ApplicationReviewPolicy.approval(for: crossed, revision: store.revision)
            let submitted = await store.submitReviewed(approval: approval)
            try check(!submitted && store.message == "This review no longer matches the prepared jobs. No application was sent."
                      && !service.calls.contains { $0.route == "submit" },
                      "Direct approval of contradictory posting links makes no submission request")
            scenarios += 1
        }
        // A retry becoming eligible changes the approved jobs even if the plan digest stays the same.
        do {
            let now = Date(), clock = ISO8601DateFormatter()
            let service = TestService()
            var plan = review("approved-jobs")
            plan["approvalGeneration"] = .number(0)
            let first = plan["items"]!.array[0].object
            var retry = first
            retry["jobId"] = .string("job-2")
            retry["state"] = .string("rate_limited")
            retry["retryAt"] = .string(clock.string(from: now.addingTimeInterval(-10)))
            plan["items"] = .array([.object(first), .object(retry)])
            let initialConsent = ApplicationReviewPolicy.approval(for: plan, revision: 3, at: now.addingTimeInterval(-30))
            let latestConsent = ApplicationReviewPolicy.approval(for: plan, revision: 3, at: now)
            try check(initialConsent?.jobIDs == ["job-1"] && latestConsent?.jobIDs == ["job-1", "job-2"]
                      && initialConsent?.digest == latestConsent?.digest
                      && ApplicationReviewPolicy.approval(for: plan, revision: 3, at: now.addingTimeInterval(7200)) == nil,
                      "Eligible job IDs and review expiry both bound the iPhone approval")
            var view = workspace(3, plans: [plan])
            view["capabilities"] = .object(["approvedJobIds": .bool(true)])
            var rejectOnce = true
            service.handle = { call in
                if call.route == "submit" {
                    if rejectOnce {
                        rejectOnce = false
                        throw MobileApplicationError(message: "Changed fixture.", statusCode: 409, code: "approval_scope_changed")
                    }
                    return ["ok": .bool(true)]
                }
                return view
            }
            let (store, _, _) = try fixture(try initial(), service: service)
            await store.refresh()
            try check(store.supportsApprovedJobIDs && store.resumeReview(plan), "The iPhone reads the exact-job approval capability")
            let stale = await store.submitReviewed(approval: initialConsent)
            let empty = await store.submitReviewed(approval: nil)
            try check(!stale && !empty && !service.calls.contains { $0.route == "submit" },
                      "An earlier or absent consent sends no request after the eligible set changes")
            plan["approvalGeneration"] = .number(1)
            view["recoverablePlans"] = .array([.object(plan)])
            await store.refresh()
            let replay = await store.submitReviewed(approval: latestConsent)
            try check(!replay && !service.calls.contains { $0.route == "submit" },
                      "Another device's approval invalidates earlier consent even for identical jobs and digest")
            let renewedConsent = ApplicationReviewPolicy.approval(for: plan, revision: 3, requireGeneration: true)
            let declined = await store.submitReviewed(approval: renewedConsent)
            try check(!declined && !store.approvalResultUnconfirmed && store.plan?["id"] == plan["id"]
                      && store.message == "This review changed. Check the jobs and approve again.",
                      "A documented server scope conflict keeps the review available without an automatic retry")
            let accepted = await store.submitReviewed(approval: renewedConsent)
            let posts = service.calls.filter { $0.route == "submit" }
            try check(accepted && posts.count == 2 && posts.allSatisfy {
                $0.body?["approvedJobIds"] == .array([.string("job-1"), .string("job-2")]) &&
                $0.body?["expectedApprovalGeneration"] == .number(1)
            }, "Each explicit approval sends the exact visible jobs and approval generation")
            plan.removeValue(forKey: "approvalGeneration")
            view["recoverablePlans"] = .array([.object(plan)])
            await store.refresh()
            _ = store.resumeReview(plan)
            let missingGeneration = ApplicationReviewPolicy.approval(for: plan, revision: 3)
            let incomplete = await store.submitReviewed(approval: missingGeneration)
            try check(!incomplete && service.calls.filter { $0.route == "submit" }.count == 2,
                      "An exact-scope service missing the approval generation cannot submit")
            for invalid in [ApplicationValue.null, .string("1"), .number(-1), .number(0.5), .number(9_007_199_254_740_992)] {
                var malformed = plan
                malformed["approvalGeneration"] = invalid
                try check(ApplicationReviewPolicy.approval(for: malformed, revision: 3, requireGeneration: true) == nil,
                          "An invalid approval generation cannot authorize the review")
            }
            retry["retryAt"] = .string(clock.string(from: now.addingTimeInterval(600)))
            plan["items"] = .array([.object(first), .object(retry)])
            view = workspace(3, plans: [plan])
            await store.refresh()
            try check(!store.supportsApprovedJobIDs && store.resumeReview(plan), "A legacy service clears the new capability")
            let legacy = await store.submitReviewed(approval: ApplicationReviewPolicy.approval(for: plan, revision: 3))
            try check(!legacy && service.calls.filter { $0.route == "submit" }.count == 2,
                      "An older connection cannot authorize a job that may become eligible during the request")
            plan["expiresAt"] = .string(clock.string(from: now.addingTimeInterval(-1)))
            view = workspace(3, plans: [plan])
            await store.refresh()
            let expired = await store.submitReviewed(approval: latestConsent)
            try check(!expired && store.plan == nil && service.calls.filter { $0.route == "submit" }.count == 2,
                      "An expired review rejects its previously captured approval without an outgoing request")
            scenarios += 1
        }
        // Reviews must display the exact link and both prepare and approval negotiate schema three.
        do {
            let link = "https://www.linkedin.com/in/example-profile", ready = linkedInReview(.string("https://www.linkedin.com/in/example-profile"))
            let job: [String: ApplicationValue] = ["id": .string("job-1"), "url": .string("https://jobs.example/role"), "title": .string("Role"), "company": .string("Fixture")]
            let service = TestService(); var prepared = false, approved = false
            service.handle = { call in
                if call.route == "prepare" { prepared = true; return ["ok": .bool(true), "plan": .object(ready)] }
                if call.route == "submit" { approved = true; return ["ok": .bool(true)] }
                return self.workspace(3, jobs: [job], plans: prepared && !approved ? [ready] : [], linkedInSupport: .bool(true), linkedin: link)
            }
            let (store, _, _) = try fixture(initial(), service: service)
            await store.refresh(); store.selected = ["job-1"]; await store.prepare()
            try check(store.plan == ready && service.calls.first(where: { $0.route == "prepare" })?.body?["reviewSchema"] == .number(3),
                      "Preparing with LinkedIn advertises the review field and retains the exact visible plan")
            let approval = ApplicationReviewPolicy.approval(for: ready, revision: store.revision)
            let submitted = await store.submitReviewed(approval: approval)
            try check(submitted && service.calls.first(where: { $0.route == "submit" })?.body?["reviewSchema"] == .number(3),
                      "Approval explicitly supports the LinkedIn field in the exact reviewed payload")
            try check(service.calls.filter { $0.route == "submit" }.count == 1, "LinkedIn approval never creates an extra submission")
            scenarios += 1
        }
        let unsafeLinkedInReviews: [ApplicationValue?] = [nil, .string(""), .string("https://www.linkedin.com/in/different-person"), .null, .bool(true), .string("https://evil.example/in/person")]
        for candidate in unsafeLinkedInReviews {
            let link = "https://www.linkedin.com/in/example-profile", plan = linkedInReview(candidate)
            let service = TestService(); service.handle = { _ in self.workspace(3, plans: [plan], linkedInSupport: .bool(true), linkedin: link) }
            let (store, _, _) = try fixture(initial(), service: service)
            await store.refresh()
            try check(!store.resumeReview(plan), "An omitted, different or malformed LinkedIn summary cannot be reopened for approval")
            let approval = ApplicationReviewPolicy.approval(for: plan, revision: store.revision)
            let submitted = await store.submitReviewed(approval: approval)
            try check(!submitted && !service.calls.contains(where: { $0.route == "submit" }), "Unsafe LinkedIn review data produces no application approval")
            scenarios += 1
        }
        // A dirty revision must survive disk reload; a later GET cannot silently rebase it.
        do {
            var state = try initial(7); var draft = state.profile; draft.firstName = "Phone draft"
            try draft.selectResume(pdf, filename: "Chosen.pdf"); state.retainDraft(draft, basedOn: 7)
            let service = TestService(); service.handle = { _ in self.workspace(8, name: "Other device") }
            let (store, folder, tokens) = try fixture(state, service: service)
            await store.refresh()
            try check(store.profile.firstName == "Phone draft" && store.profile.resumeData == pdf, "Refresh preserves dirty fields and exact CV bytes")
            try check(store.revision == 7 && store.latestServerRevision == 8 && store.profileHasConflict, "Dirty base stays at revision seven")
            let restored = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(restored.revision == 7 && restored.profileHasConflict, "Conflict base and latest revision persist across reload")
            let refused = await restored.saveProfile(restored.profile, context: restored.editContext)
            try check(!refused && !service.calls.contains(where: { $0.route == "profile" }), "Unresolved conflict performs no PUT")
            try check(restored.keepDraftAfterReview(restored.profile, context: restored.editContext, serverRevision: 8), "Explicit version choice rebases the kept draft")
            try check(restored.revision == 8 && restored.profile.resumeData == pdf && restored.profileNeedsSync, "Rebase keeps pending PDF bytes")
            service.handle = { call in
                if call.route == "profile" { return ["ok": .bool(true), "profile": .object(self.server(9, name: "Phone draft", resume: self.metadata(draft)))] }
                throw URLError(.notConnectedToInternet)
            }
            let saved = await restored.saveProfile(restored.profile, context: restored.editContext)
            try check(saved && restored.revision == 9 && !restored.profileNeedsSync, "Successful PUT is reconciled without a second GET")
            try check(restored.profile.resumeData == nil && restored.profile.resumeSHA256 == draft.resumeSHA256, "Acknowledgement replaces pending bytes with exact server metadata")
            let persisted = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
            try check(persisted.profileRevision == 9 && !persisted.profileNeedsSync, "Successful acknowledgement is durable before returning")
            var reduced = persisted; reduced.receive(try ApplicationServerProfile(server(2)))
            try check(reduced.profileRevision == 9 && reduced.latestServerRevision == 9, "State reducer never regresses a confirmed revision within one workspace")
            try check(service.calls.last?.body?["expectedRevision"]?.integer == 8, "The explicitly reviewed base is sent")
            scenarios += 1
        }
        // A successful HTTP response can still omit or misidentify the selected CV.
        do {
            var state = try initial(), previous = PhoneApplicationProfile()
            try previous.selectResume(pdf, filename: "Previous.pdf")
            state.acknowledge(try ApplicationServerProfile(server(3, resume: metadata(previous))))
            var replacement = state.profile
            try replacement.selectResume(pdf, filename: "\u{feff} New.pdf")
            var stored = metadata(replacement).object
            stored["name"] = .string("New.pdf")
            stored["sha256"] = .string(replacement.resumeSHA256!.uppercased())
            var wrongSize = stored, wrongHash = stored
            wrongSize["size"] = .number(Double(pdf.count + 1))
            wrongHash["sha256"] = .string(String(repeating: "f", count: 64))
            let incorrect: [ApplicationValue?] = [nil, .null, metadata(previous), .object(wrongSize), .object(wrongHash)]
            for reply in incorrect {
                let service = TestService()
                service.handle = { _ in
                    var response = self.server(4); response["resume"] = reply
                    return ["ok": .bool(true), "profile": .object(response)]
                }
                let (store, folder, tokens) = try fixture(state, service: service)
                let saved = await store.saveProfile(replacement, context: store.editContext)
                try check(!saved && store.profileNeedsSync && store.profile == replacement && store.revision == 3,
                          "A missing or mismatched CV acknowledgement keeps the exact replacement pending")
                let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
                try check(reopened.profile == replacement && reopened.profileNeedsSync && reopened.revision == 3,
                          "Reopening after an unconfirmed save keeps the replacement bytes and revision")
                scenarios += 1
            }
            let service = TestService()
            var reply = ApplicationValue.object(stored), revision = 4
            service.handle = { _ in ["ok": .bool(true), "profile": .object(self.server(revision, resume: reply))] }
            let (store, folder, tokens) = try fixture(state, service: service)
            let replaced = await store.saveProfile(replacement, context: store.editContext)
            try check(replaced && store.profile.resumeName == "New.pdf" && store.profile.resumeData == nil
                      && !store.profileNeedsSync && store.revision == 4,
                      "The exact PDF with the service-trimmed filename and equivalent digest is confirmed")

            revision = 5
            var removal = store.profile; removal.removeResume()
            let rejected = await store.saveProfile(removal, context: store.editContext)
            try check(!rejected && store.profile == removal && store.profileNeedsSync && store.revision == 4,
                      "An uncleared server CV keeps the explicit removal pending")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(reopened.profile.resumeRemoved && reopened.profileNeedsSync,
                      "The explicit removal survives relaunch until confirmed")
            reply = .null
            let removed = await reopened.saveProfile(reopened.profile, context: reopened.editContext)
            try check(removed && !reopened.profile.resumeRemoved && !reopened.profileNeedsSync
                      && reopened.profile.resumeName.isEmpty && reopened.revision == 5,
                      "An explicit null confirms removal and clears the pending change")

            revision = 6
            let reused = await reopened.saveProfile(reopened.profile, context: reopened.editContext)
            try check(reused && service.calls.last?.body?["profile"]?.object["resume"] == nil,
                      "A profile edit without any CV change keeps the existing omission contract")
            scenarios += 1
        }
        // Existing drafts without the new revision field are preserved, never assumed to be revision zero.
        do {
            var state = try initial(4); state.profileNeedsSync = true; state.profile.firstName = "Legacy draft"
            let service = TestService(); service.handle = { _ in self.workspace(6) }
            let (_, folder, tokens) = try fixture(state, service: service)
            var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as! [String: Any]
            for key in ["profileRevision", "latestServerRevision", "latestServerProfile", "connectionEnabled", "credentialAccount", "opportunityDraft", "applicationRecordSchema", "applicationRecords"] { old.removeValue(forKey: key) }
            try JSONSerialization.data(withJSONObject: old).write(to: folder.appendingPathComponent("phone-draft.json"))
            tokens.values[state.serviceAddress] = "legacy-synthetic-token"
            let store = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            await store.refresh()
            try check(store.profile.firstName == "Legacy draft" && store.revision == nil, "Legacy dirty draft migrates with an unknown base")
            try check(store.profileHasConflict, "Legacy draft requires a deliberate conflict choice")
            try check(!store.opportunityDraft.hasContent, "Older files receive an empty opportunity draft without seeded identity")
            scenarios += 1
        }
        // An older GET or its 401 error must not roll back a completed PUT or newer receipts.
        for returnError in [false, true] {
            let service = TestService(); let gate = DelayedResponse(); var first = true
            var selectedPDF = PhoneApplicationProfile(); try selectedPDF.selectResume(pdf, filename: "Current.pdf")
            let receipt: [String: ApplicationValue] = ["id": .string("receipt-attempt"), "state": .string("confirmed"), "applicationId": .string("synthetic-receipt"), "provider": .string("lever"), "evidenceMode": .string("test")]
            service.handle = { call in
                if call.route == "profile" { return ["ok": .bool(true), "profile": .object(self.server(4, name: "Saved", resume: self.metadata(selectedPDF)))] }
                if first { first = false; return try await gate.wait() }
                return self.workspace(4, name: "Saved", attempts: [receipt], resume: self.metadata(selectedPDF))
            }
            let (store, _, _) = try fixture(initial(), service: service)
            let oldGET = Task { await store.refresh() }; try await waitUntil { gate.started }
            var draft = store.profile; draft.firstName = "Saved"; try draft.selectResume(pdf, filename: "Current.pdf")
            let saved = await store.saveProfile(draft, context: store.editContext); try check(saved, "PUT completes while an obsolete GET is suspended")
            await store.refresh()
            if returnError { gate.fail(MobileApplicationError(message: "Old connection expired", statusCode: 401)) }
            else { gate.finish(workspace(3, name: "Old", attempts: [["state": .string("dispatching")]])) }
            _ = await oldGET.value
            try check(store.connected && store.revision == 4 && store.profile.firstName == "Saved", "Obsolete GET response/error cannot change acknowledged profile or authentication")
            try check(store.profile.resumeName == "Current.pdf" && store.profile.resumeData == nil, "Obsolete GET cannot restore stale PDF metadata or bytes")
            try check(store.attempts.first?["state"]?.string == "confirmed", "Confirmed receipt cannot regress to in-flight from an older GET")
            scenarios += 1
        }
        // Switching connections rejects old data and old authorization errors, and cannot reuse another workspace's PDF.
        for returnError in [false, true] {
            var state = try initial(9)
            var oldPDF = state.profile; try oldPDF.selectResume(pdf, filename: "Old-workspace.pdf")
            state.acknowledge(try ApplicationServerProfile(server(9, resume: metadata(oldPDF))))
            let oldService = TestService(); let newService = TestService("https://second.example"); let gate = DelayedResponse()
            oldService.handle = { call in
                if call.route == "session/revoke" { return ["ok": .bool(true)] }; return try await gate.wait()
            }
            newService.handle = { call in
                if call.route == "session" { return ["ok": .bool(true), "sessionToken": .string("new-synthetic-token"), "workspaceId": .string("workspace-b"), "profile": .object(self.server(0, name: "Different person", resume: self.metadata(oldPDF)))] }
                return self.workspace(0, name: "Different person", jobs: [["id": .string("new-job"), "url": .string("https://jobs.example/new"), "title": .string("New role"), "company": .string("New company")]],
                    attempts: [["id": .string("shared-attempt-id"), "state": .string("ready"), "resumeName": .string("Workspace-B.pdf"), "profileRevision": .number(0)]], workspace: "workspace-b")
            }
            let (store, folder, _) = try fixture(state, service: oldService, factory: { url, token in
                let service = url.host == "second.example" ? newService : oldService; service.token = token; return service
            })
            let oldGET = Task { await store.refresh() }; try await waitUntil { gate.started }
            let connected = await store.connect(address: "https://SECOND.example:443/", code: "SYNTHETIC")
            try check(connected && store.serviceAddress == "https://second.example", "New connection uses a canonical service origin")
            if returnError { gate.fail(MobileApplicationError(message: "Old token expired", statusCode: 401)) }
            else { gate.finish(workspace(99, name: "Old reply", jobs: [["id": .string("old-job")]],
                attempts: [["id": .string("shared-attempt-id"), "state": .string("ready"), "resumeName": .string("Workspace-A.pdf"), "profileRevision": .number(99)]])) }
            _ = await oldGET.value
            try check(store.connected && store.jobs.first?["id"]?.string == "new-job", "Obsolete connection response/error cannot repopulate or disconnect the new workspace")
            try check(store.attempts.count == 1 && ApplicationCVDetails(attempt: store.attempts[0]).resumeName == "Workspace-B.pdf"
                      && ApplicationCVDetails(attempt: store.attempts[0]).profileRevision == 0,
                      "A delayed old-owner attempt cannot replace the new workspace's filename even when its attempt ID matches")
            try check(!store.profileNeedsSync && store.revision == 0 && store.profile.firstName == "Different person", "A different workspace displays only its own profile without adopting the previous person's draft")
            try check(store.profile.resumeName.isEmpty && store.profile.resumeData == nil
                      && store.profile.resumeSize == nil && store.profile.resumeSHA256 == nil,
                      "The new workspace's no-CV acknowledgement contains none of the previous workspace's CV metadata or bytes")
            try check(!store.profile.resumeChanged && !store.profile.resumeRemoved && store.profile.payload()["resume"] == nil,
                      "Acknowledging the new workspace does not fabricate a CV upload or an explicit deletion")
            let persisted = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
            try check(persisted.workspaceDrafts.first(where: { $0.scope == state.recordScope })?.profile == state.profile,
                      "The original workspace's profile and CV metadata remain intact in their own archive")
            scenarios += 1
        }
        // Local disconnect remains usable offline, and an expired session cannot remain visually connected.
        do {
            var state = try initial(); var draft = state.profile; try draft.selectResume(pdf, filename: "Kept.pdf"); state.retainDraft(draft, basedOn: 3)
            let service = TestService(); service.handle = { _ in throw URLError(.notConnectedToInternet) }
            let (store, folder, tokens) = try fixture(state, service: service)
            await store.disconnect()
            try check(!store.connected && tokens.values.isEmpty, "Offline disconnect removes the local token immediately")
            let stored = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
            try check(!stored.connectionEnabled && stored.profile.resumeData == pdf, "Offline disconnect persists disabled connection and keeps the draft")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(!reopened.connected, "Relaunch does not resurrect an offline-disconnected session")
            let expired = TestService(); expired.handle = { _ in throw MobileApplicationError(message: "Expired", statusCode: 401) }
            let (expiredStore, _, expiredTokens) = try fixture(state, service: expired)
            await expiredStore.refresh()
            try check(!expiredStore.connected && expiredTokens.values.isEmpty, "401 expires the active session and removes its token")
            try check(expiredStore.profile.resumeData == pdf && expiredStore.revision == 3, "401 retains draft bytes and conflict base for recovery")
            scenarios += 1
        }
        // Public links survive failed network saves, and canonical remapping retains explicit choices.
        do {
            let service = TestService(); service.handle = { _ in throw URLError(.notConnectedToInternet) }
            let (store, folder, _) = try fixture(initial(), service: service)
            let saved = await store.addJob(url: "https://jobs.example/one", title: "Engineer", company: "Fixture", location: "Remote", country: "NZ")
            try check(saved && store.jobs.count == 1 && store.jobs[0]["localOnly"]?.bool == true, "Connected network failure still keeps the explicit saved job locally")
            let persisted = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
            try check(persisted.jobs.count == 1, "Saved link survives relaunch after network failure")
            let local: [String: ApplicationValue] = ["id": .string("local-a"), "url": .string("https://jobs.lever.co/fixture/posting/apply?utm_source=phone"), "localOnly": .bool(true)]
            let remote: [String: ApplicationValue] = ["id": .string("remote-a"), "url": .string("https://jobs.lever.co/fixture/posting")]
            let merged = ApplicationJobMerge(remote: [remote], local: [local], selected: ["local-a"], answers: ["local-a": ["consentMarketing": .bool(false)]])
            try check(merged.jobs.count == 1 && merged.selected == ["remote-a"], "Canonical local-to-server merge preserves selection without duplicate cards")
            try check(merged.answers["remote-a"]?["consentMarketing"] == .bool(false), "Explicit negative marketing choice survives identity remapping")
            scenarios += 1
        }
        // All reviews remain reachable. Replacement stops only an unapproved plan, atomically at the server.
        do {
            let service = TestService(); var plans = [review("first"), review("second")]
            let job: [String: ApplicationValue] = ["id": .string("job-1"), "url": .string("https://jobs.example/one"), "title": .string("Role"), "company": .string("Fixture")]
            service.handle = { call in
                if call.route == "stop" { plans.removeAll { $0["id"] == call.body?["planId"] }; return ["ok": .bool(true)] }
                if call.route == "prepare" { let new = self.review("replacement"); plans.append(new); return ["ok": .bool(true), "plan": .object(new)] }
                return self.workspace(3, jobs: [job], plans: plans)
            }
            let (store, _, _) = try fixture(initial(), service: service); await store.refresh()
            try check(store.availableReviews.count == 2, "Every recoverable plan is exposed to the view")
            try check(store.resumeReview(plans[1]) && store.plan?["id"]?.string == "second", "A review other than the first can be resumed")
            await store.prepare(replacingUnapprovedReview: true)
            let mutations = service.calls.filter { $0.method == "POST" }
            try check(mutations.map(\.route) == ["stop", "prepare"], "Explicit replacement stops old review before preparing new one")
            try check(mutations.first?.body?["onlyIfUnapproved"] == .bool(true), "Replacement uses the atomic unapproved guard")
            try check(store.plan?["id"]?.string == "replacement" && !store.availableReviews.contains(where: { $0.id == "second" }), "Obsolete review is removed and replacement is current")
            let preparedCount = service.calls.filter { $0.route == "prepare" }.count
            service.handle = { call in
                if call.route == "stop" { plans = [self.review("replacement", approved: true, itemState: "rate_limited")]; throw MobileApplicationError(message: "Already approved", statusCode: 409, code: "review_already_approved") }
                return self.workspace(3, jobs: [job], plans: plans)
            }
            await store.prepare(replacingUnapprovedReview: true)
            try check(service.calls.filter { $0.route == "prepare" }.count == preparedCount, "Approval race prevents replacement prepare")
            try check(store.plan?["approvedAt"]?.string != nil && store.plan?["items"]?.array.first?.object["state"]?.string == "rate_limited", "Conflict refresh retains the approved cooldown review")
            let stoppedCount = service.calls.filter { $0.route == "stop" }.count
            await store.prepare(replacingUnapprovedReview: true)
            try check(service.calls.filter { $0.route == "stop" }.count == stoppedCount, "Known approved review is never implicitly stopped")
            let stale = store.plan!
            service.handle = { _ in self.workspace(3, jobs: [job]) }; await store.refresh()
            try check(store.plan == nil && !store.resumeReview(stale), "Expired or completed review cannot remain open or be resumed from stale UI data")
            scenarios += 1
        }
        // Changing any preparation inputs while awaiting the service cannot install an approvable old snapshot.
        for changeSelection in [false, true] {
            let service = TestService(), gate = DelayedResponse()
            let job: [String: ApplicationValue] = ["id": .string("job-1"), "url": .string("https://jobs.example/one"), "title": .string("Role"), "company": .string("Fixture")]
            service.handle = { call in
                if call.route == "prepare" { return try await gate.wait() }
                if call.route == "stop" { return ["ok": .bool(true)] }
                return self.workspace(3, jobs: [job])
            }
            let (store, _, _) = try fixture(initial(), service: service); await store.refresh()
            store.selected = ["job-1"]; store.answers["job-1"] = ["consentMarketing": .bool(false)]
            let preparing = Task { await store.prepare() }; try await waitUntil { gate.started }
            if changeSelection { store.selected = [] }
            else { store.answers["job-1"]?["comments"] = .string("A newer explicit choice") }
            gate.finish(["ok": .bool(true), "plan": .object(review("obsolete"))]); await preparing.value
            try check(store.plan == nil, "Obsolete selection or answer response cannot become the current review")
            try check(service.calls.contains(where: { $0.route == "stop" && $0.body?["planId"]?.string == "obsolete" && $0.body?["onlyIfUnapproved"] == .bool(true) }), "Obsolete unapproved review is retired with the atomic guard")
            try check(!service.calls.contains(where: { $0.route == "submit" }), "Input changes never cause a submission")
            scenarios += 1
        }
        // A response from a Search-owned prepare must not mount after its destination closes.
        for (newerManualSelection, sameFilterSearch) in [(false, false), (true, false), (false, true)] {
            let service = TestService(), gate = DelayedResponse()
            let job: [String: ApplicationValue] = ["id": .string("job-1"), "url": .string("https://jobs.example/one"),
                "title": .string("Role"), "company": .string("Fixture")]
            let otherJob: [String: ApplicationValue] = ["id": .string("job-2"), "url": .string("https://jobs.example/two"),
                "title": .string("Other role"), "company": .string("Fixture")]
            let priorReceipt: [String: ApplicationValue] = ["id": .string("prior-receipt"),
                "planId": .string("prior-approved-plan"), "state": .string("confirmed")]
            let returned = review("closed-search-review")
            var plans: [[String: ApplicationValue]] = []
            service.handle = { call in
                if call.route == "prepare" { return try await gate.wait() }
                if call.route == "stop" {
                    plans.removeAll { $0["id"]?.string == call.body?["planId"]?.string }
                    return ["ok": .bool(true)]
                }
                return self.workspace(3, jobs: [job, otherJob], attempts: [priorReceipt], plans: plans)
            }
            let (store, _, _) = try fixture(initial(), service: service)
            let loaded = await store.refresh()
            try check(loaded, "A current-search fixture starts with the connected workspace")
            store.selected = ["job-1"]
            var searchDestinationOpen = true
            var searchRevision = UUID()
            let capturedRevision = searchRevision
            let preparing = Task { await store.prepare(searchStillCurrent: {
                searchDestinationOpen && searchRevision == capturedRevision
            }) }
            try await waitUntil { gate.started }
            if sameFilterSearch { searchRevision = UUID() }
            else { searchDestinationOpen = false }
            if newerManualSelection { store.selected = ["job-2"] }
            plans = [returned]
            gate.finish(["ok": .bool(true), "plan": .object(returned)])
            await preparing.value
            try check((!searchDestinationOpen || searchRevision != capturedRevision) && store.plan == nil,
                      "A late response after dismissal or a same-filter search cannot install an approvable review")
            try check(service.calls.filter { $0.route == "stop" }.count == 1
                && service.calls.contains { $0.route == "stop" && $0.body?["planId"]?.string == "closed-search-review"
                    && $0.body?["onlyIfUnapproved"] == .bool(true) },
                "Only the returned unapproved Search plan receives the guarded Stop")
            try check(!service.calls.contains { $0.route == "submit" || $0.route == "advance" },
                "Dismissed Search never dispatches an application")
            try check(store.selected == (newerManualSelection ? Set(["job-2"]) : Set(["job-1"]))
                && store.attempts == [priorReceipt],
                "Late Search cleanup keeps a newer Apply selection and the earlier confirmed receipt")
            scenarios += 1
        }
        for sameIDManualReselection in [false, true] {
            let service = TestService(), refreshGate = DelayedResponse()
            let jobs: [[String: ApplicationValue]] = [
                ["id": .string("job-1"), "url": .string("https://jobs.example/one"), "title": .string("Role"), "company": .string("Fixture")],
                ["id": .string("job-2"), "url": .string("https://jobs.example/two"), "title": .string("Other"), "company": .string("Fixture")]
            ]
            let returned = review("late-refresh-review")
            var plans: [[String: ApplicationValue]] = []
            var readyAttempts: [[String: ApplicationValue]] = []
            var workspaceReads = 0
            service.handle = { call in
                if call.route == "prepare" {
                    plans = [returned]
                    readyAttempts = [["id": .string("ready-attempt"), "planId": .string("late-refresh-review"),
                                      "state": .string("ready"), "dispatchCount": .number(0)]]
                    return ["ok": .bool(true), "plan": .object(returned)]
                }
                if call.route == "stop" {
                    plans.removeAll { $0["id"]?.string == call.body?["planId"]?.string }
                    readyAttempts.removeAll { $0["planId"]?.string == call.body?["planId"]?.string }
                    return ["ok": .bool(true)]
                }
                workspaceReads += 1
                if workspaceReads == 2 { return try await refreshGate.wait() }
                return self.workspace(3, jobs: jobs, attempts: readyAttempts, plans: plans)
            }
            let (store, _, _) = try fixture(initial(), service: service)
            let loaded = await store.refresh()
            try check(loaded, "The late-refresh fixture starts with the connected workspace")
            store.selected = ["job-1"]
            let originalSelectionRevision = store.selectionRevision
            var searchDestinationOpen = true
            let preparing = Task { await store.prepare(searchStillCurrent: { searchDestinationOpen }) }
            try await waitUntil { refreshGate.started }
            searchDestinationOpen = false
            let approval = ApplicationReviewPolicy.approval(for: returned, revision: store.revision)
            let submittedWhileUnowned = await store.submitReviewed(approval: approval)
            let earlyPosts = service.calls.filter { $0.route == "submit" }.count
            try check(!submittedWhileUnowned && earlyPosts == 0,
                      "A Search plan awaiting its final owner check must reject explicit Submit (observed \(earlyPosts) POSTs)")
            store.selected = sameIDManualReselection ? [] : ["job-2"]
            if sameIDManualReselection { store.selected = ["job-1"] }
            refreshGate.finish(workspace(3, jobs: jobs, attempts: readyAttempts, plans: plans))
            await preparing.value
            store.clearCurrentSearchSelection(["job-1"], revision: originalSelectionRevision)
            try check(store.plan == nil && store.selected == (sameIDManualReselection ? Set(["job-1"]) : Set(["job-2"])),
                      "Search closing during the post-prepare refresh cannot retain a review or erase newer Apply choices")
            try check(service.calls.filter { $0.route == "stop" }.count == 1
                && service.calls.contains { $0.route == "stop" && $0.body?["planId"]?.string == "late-refresh-review"
                    && $0.body?["onlyIfUnapproved"] == .bool(true) }
                && !service.calls.contains { $0.route == "submit" || $0.route == "advance" },
                "Post-refresh cleanup stops only its exact unapproved plan and sends nothing")
            scenarios += 1
        }
        for action in ["dismiss", "approve", "update choices", "interrupted update"] {
            let service = TestService()
            let job: [String: ApplicationValue] = ["id": .string("job-1"), "url": .string("https://jobs.example/one"),
                "title": .string("Role"), "company": .string("Fixture")]
            var nextReviewID = "current-search-review"
            var plans: [[String: ApplicationValue]] = []
            var readyAttempts: [[String: ApplicationValue]] = []
            var interruptPrepare = false
            service.handle = { call in
                if call.route == "prepare" {
                    if interruptPrepare { throw URLError(.networkConnectionLost) }
                    let returned = self.review(nextReviewID)
                    plans = [returned]
                    readyAttempts = [["id": .string("ready-attempt"), "planId": .string(nextReviewID),
                                      "state": .string("ready"), "dispatchCount": .number(0)]]
                    return ["ok": .bool(true), "plan": .object(returned)]
                }
                if call.route == "stop" {
                    plans.removeAll { $0["id"]?.string == call.body?["planId"]?.string }
                    readyAttempts.removeAll { $0["planId"]?.string == call.body?["planId"]?.string }
                    return ["ok": .bool(true)]
                }
                return self.workspace(3, jobs: [job], attempts: readyAttempts, plans: plans)
            }
            let (store, _, _) = try fixture(initial(), service: service)
            let loaded = await store.refresh()
            try check(loaded, "A valid Search fixture starts with the connected workspace")
            store.selected = ["job-1"]
            var searchDestinationOpen = true
            await store.prepare(searchStillCurrent: { searchDestinationOpen })
            try check(store.plan?["id"]?.string == "current-search-review" && store.selected == ["job-1"]
                && store.attempts.contains { $0["planId"]?.string == "current-search-review" && $0["state"]?.string == "ready" },
                "A current Search review opens after its workspace read confirms an unsubmitted ready attempt")
            try check(!service.calls.contains { $0.route == "stop" || $0.route == "submit" },
                      "Preparing a valid Search review does not stop it or submit an application")
            if action == "interrupted update" {
                interruptPrepare = true
                let answer: [String: ApplicationValue] = ["consentMarketing": .bool(false)]
                store.answers["job-1"] = answer
                var stoppedID: String?
                await store.prepare(replacingUnapprovedReview: true, onInterruptedReplacement: { stoppedID = $0 })
                try check(stoppedID == "current-search-review" && store.plan == nil && store.selected == ["job-1"]
                          && store.answers["job-1"] == answer,
                          "An interrupted replacement reports the acknowledged Stop to the current Search owner and keeps its answer")
                try check(service.calls.filter { $0.method == "POST" }.map(\.route) == ["prepare", "stop", "prepare"],
                          "An interrupted replacement makes no automatic retries or submission requests")
                scenarios += 1
                continue
            }
            if action == "update choices" {
                nextReviewID = "updated-search-review"
                store.answers["job-1"] = ["consentMarketing": .bool(false)]
                await store.prepare(replacingUnapprovedReview: true)
                try check(store.plan?["id"]?.string == nextReviewID,
                          "Answer edits can replace the still-current Search review")
            }
            searchDestinationOpen = false
            if action != "dismiss" {
                let approval = store.plan.flatMap { ApplicationReviewPolicy.approval(for: $0, revision: store.revision) }
                let submitted = await store.submitReviewed(approval: approval)
                try check(!submitted, "A Search review cannot be approved after its owner closes")
            } else {
                let retired = await store.retireLostSearchReview()
                try check(retired, "Search dismissal retires only its own unapproved review")
            }
            let stops = service.calls.filter { $0.route == "stop" }
            let expectedStops = action == "update choices" ? ["current-search-review", nextReviewID] : [nextReviewID]
            try check(store.plan == nil && stops.compactMap { $0.body?["planId"]?.string } == expectedStops
                && stops.allSatisfy { $0.body?["onlyIfUnapproved"] == .bool(true) }
                && !service.calls.contains { $0.route == "submit" || $0.route == "advance" },
                "A once-current Search review is held and stopped after dismissal without an approval POST")
            scenarios += 1
        }
        do {
            let service = TestService(), gate = DelayedResponse()
            let job: [String: ApplicationValue] = ["id": .string("job-1"), "url": .string("https://jobs.example/one"),
                "title": .string("Role"), "company": .string("Fixture")]
            let accepted: [String: ApplicationValue] = ["id": .string("accepted-receipt"),
                "planId": .string("accepted-plan"), "state": .string("confirmed")]
            service.handle = { call in
                if call.route == "prepare" { return try await gate.wait() }
                return self.workspace(3, jobs: [job], attempts: [accepted])
            }
            let (store, _, _) = try fixture(initial(), service: service)
            let loaded = await store.refresh()
            try check(loaded, "The accepted-plan fixture loads before the late response")
            store.selected = ["job-1"]
            var searchDestinationOpen = true
            let preparing = Task { await store.prepare(searchStillCurrent: { searchDestinationOpen }) }
            try await waitUntil { gate.started }
            searchDestinationOpen = false
            gate.finish(["ok": .bool(true), "plan": .object(review("accepted-plan"))])
            await preparing.value
            try check(store.plan == nil && store.attempts == [accepted]
                && !service.calls.contains { $0.route == "stop" || $0.route == "submit" || $0.route == "advance" },
                "A returned ID with a confirmed receipt is never stopped or dispatched by stale Search cleanup")
            scenarios += 1
        }
        // Malformed success envelopes cannot erase current jobs, receipts, reviews, or persisted profile data.
        do {
            let service = TestService()
            let job: [String: ApplicationValue] = ["id": .string("job-1"), "url": .string("https://jobs.example/one"), "title": .string("Role"), "company": .string("Fixture")]
            let attempt: [String: ApplicationValue] = ["id": .string("known-receipt"), "state": .string("confirmed")]
            let good = workspace(3, jobs: [job], attempts: [attempt], plans: [review("known-review")])
            service.handle = { _ in good }
            let (store, folder, _) = try fixture(initial(), service: service); await store.refresh()
            let before = try Data(contentsOf: folder.appendingPathComponent("phone-draft.json"))
            var cases: [[String: ApplicationValue]] = []
            for key in ["workspaceId", "jobs", "attempts", "activePlanIds", "recoverablePlans"] {
                var bad = good; bad.removeValue(forKey: key); bad["profile"] = .object(server(8, name: "Invalid snapshot")); cases.append(bad)
            }
            var wrongWorkspace = good; wrongWorkspace["workspaceId"] = .string("another-workspace"); cases.append(wrongWorkspace)
            var wrongArray = good; wrongArray["attempts"] = .array([.string("not an attempt")]); cases.append(wrongArray)
            var badCV = good; badCV["profile"] = .object(server(8, resume: .object(["name": .string("Unknown.pdf")]))); cases.append(badCV)
            for bad in cases {
                service.handle = { _ in bad }; await store.refresh()
                let after = try Data(contentsOf: folder.appendingPathComponent("phone-draft.json"))
                try check(store.jobs == [job] && store.attempts == [attempt] && store.availableReviews.count == 1,
                          "Malformed workspace preserves the prior visible evidence")
                try check(store.revision == 3 && after == before, "Malformed profile/workspace never reaches persistence")
            }
            scenarios += 1
        }
        // Background checkpointing preserves edits; an explicit discard adopts the latest server version.
        do {
            let service = TestService(); service.handle = { _ in self.workspace(4, name: "Latest service") }
            var state = try initial()
            let originalSections = [CVProfileSection(title: "Education", text: "Original synthetic history")]
            state.profile.linkedInSections = originalSections
            let (store, _, _) = try fixture(state, service: service)
            let context = store.editContext, original = store.profile
            var changed = original; changed.firstName = "Unsaved editor"; try changed.selectResume(pdf, filename: "Background.pdf")
            changed.linkedInSections += [CVProfileSection(title: "Experience", text: "Checkpointed synthetic import")]
            try check(store.keepProfileDraft(changed, context: context), "Background checkpoint saves exact editor state locally")
            await store.refresh()
            try check(store.profile.firstName == "Unsaved editor" && store.profile.resumeData == pdf && store.revision == 3, "Background refresh preserves checkpointed fields, CV, and base")
            let approved = await store.submitReviewed(approval: nil)
            try check(!approved && !service.calls.contains(where: { $0.route == "submit" }), "Pending draft cannot approve an old review")
            try check(store.discardCheckpoint(restoring: original, wasDirty: false, context: context), "Explicit discard can resolve a checkpoint")
            try check(store.profile.firstName == "Latest service" && store.revision == 4 && !store.profileNeedsSync, "Discard uses current service profile instead of reverting its newer revision")
            try check(store.profile.linkedInSections == originalSections, "Discard restores local LinkedIn history from the original draft")
            scenarios += 1
        }
        // An interrupted invalid replacement checkpoints the pending PDF, then relaunch restores its exact file.
        do {
            let service = TestService()
            service.handle = { _ in throw MobileApplicationError(message: "Interrupted PDF replacement must not contact the service") }
            var state = try initial()
            var pending = state.profile
            let pdfA = pdf
            try pending.selectResume(pdfA, filename: "Pending-A.pdf")
            var rejectedB = pdfA
            rejectedB.replaceSubrange(0..<8, with: Data("REJECTED".utf8))
            try check(pdfA != rejectedB && pdfA.starts(with: Data("%PDF-".utf8)) && !rejectedB.starts(with: Data("%PDF-".utf8)),
                      "Synthetic replacement B is a different file from pending PDF A")
            state.retainDraft(pending, basedOn: state.profileRevision)
            let (store, folder, tokens) = try fixture(state, service: service)
            try check(store.profileNeedsSync && store.profile.resumeName == "Pending-A.pdf" && store.profile.resumeData == pdfA,
                      "Pending PDF A is stored with its exact name and bytes before the interrupted replacement")
            var interrupted = store.profile
            var rejected = false
            do { try interrupted.selectResume(rejectedB, filename: "Rejected-B.pdf") } catch { rejected = true }
            try check(rejected && interrupted.resumeName == "Pending-A.pdf" && interrupted.resumeData == pdfA,
                      "Rejected B leaves the pending editor on A's original name and bytes")
            try check(store.keepProfileDraft(interrupted, context: store.editContext),
                      "The interrupted replacement checkpoints the unchanged pending draft")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(reopened.profileNeedsSync
                      && reopened.profile.resumeName == "Pending-A.pdf"
                      && reopened.profile.resumeData == pdfA
                      && reopened.profile.resumeData != rejectedB
                      && service.calls.isEmpty,
                      "Relaunch restores pending PDF A's exact name and bytes without contacting a service")
            scenarios += 1
        }
        // Two different valid PDFs: an offline pending draft replaces A with B and relaunch keeps B.
        do {
            let service = TestService()
            service.handle = { _ in throw MobileApplicationError(message: "Offline PDF replacement must not contact the service") }
            let (store, folder, tokens) = try fixture(PhoneApplicationState(), service: service)
            let pdfA = pdf
            let pdfB = Data(String(decoding: pdfA, as: UTF8.self)
                .replacingOccurrences(of: "/MediaBox [0 0 612 792]", with: "/MediaBox [0 0 600 800]").utf8)
            try check(pdfA != pdfB && pdfA.starts(with: Data("%PDF-".utf8)) && pdfB.starts(with: Data("%PDF-".utf8)),
                      "Synthetic PDF B is a different valid file from pending PDF A")
            var draft = store.profile
            try draft.selectResume(pdfA, filename: "Pending-A.pdf")
            let savedA = await store.saveProfile(draft, context: store.editContext)
            try check(savedA
                      && store.profileNeedsSync
                      && store.profile.resumeName == "Pending-A.pdf"
                      && store.profile.resumeData == pdfA
                      && service.calls.isEmpty,
                      "An offline phone save keeps pending PDF A's exact name and bytes")
            try draft.selectResume(pdfB, filename: "Replacement-B.pdf")
            try check(draft.resumeSHA256 != store.profile.resumeSHA256, "PDF B has its own fingerprint")
            let savedReplacement = await store.saveProfile(draft, context: store.editContext)
            try check(savedReplacement
                      && store.profile.resumeName == "Replacement-B.pdf"
                      && store.profile.resumeData == pdfB
                      && store.profile.resumeData != pdfA,
                      "In-place replacement stores PDF B's name and bytes in the same phone draft")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(reopened.profileNeedsSync
                      && reopened.profile.resumeName == "Replacement-B.pdf"
                      && reopened.profile.resumeData == pdfB
                      && reopened.profile.resumeData != pdfA
                      && reopened.profile.resumeSHA256 == draft.resumeSHA256
                      && service.calls.isEmpty,
                      "Relaunch restores the replaced pending PDF's exact name, bytes and fingerprint")
            scenarios += 1
        }
        // One rejected save of local PDF B, then close and one successful retry. Service PDF A stays until that retry.
        do {
            let pdfA = pdf
            let pdfB = Data(String(decoding: pdfA, as: UTF8.self)
                .replacingOccurrences(of: "/MediaBox [0 0 612 792]", with: "/MediaBox [0 0 595 842]").utf8)
            var fileA = PhoneApplicationProfile(); try fileA.selectResume(pdfA, filename: "Uploaded-A.pdf")
            var fileB = PhoneApplicationProfile(); try fileB.selectResume(pdfB, filename: "Local-B.pdf")
            try check(pdfA != pdfB && fileA.resumeSHA256 != fileB.resumeSHA256,
                      "Uploaded PDF A and local PDF B are different valid files")
            var state = try initial()
            state.acknowledge(try ApplicationServerProfile(server(3, resume: metadata(fileA))))
            let service = TestService()
            var persistedRevision = 3
            var persistedResume = metadata(fileA)
            var rejectedSaves = 0
            var acceptedUploads = 0
            service.handle = { call in
                switch call.route {
                case "profile":
                    guard call.method == "PUT", call.body?["expectedRevision"]?.integer == persistedRevision else {
                        throw MobileApplicationError(message: "The replacement upload did not match the saved profile version")
                    }
                    if let upload = call.body?["profile"]?.object["resume"]?.object {
                        let offered = try self.acceptedPublicResume(upload)
                        guard offered["name"]?.string == "Local-B.pdf", offered["sha256"]?.string == fileB.resumeSHA256 else {
                            throw MobileApplicationError(message: "The replacement upload did not match the saved profile version")
                        }
                        if rejectedSaves == 0 {
                            rejectedSaves += 1
                            throw MobileApplicationError(message: "The service could not save this profile. Your phone draft is kept.")
                        }
                        acceptedUploads += 1
                        persistedRevision += 1
                        persistedResume = .object(offered)
                    } else if call.body?["profile"]?.object["resume"] == nil {
                        persistedRevision += 1
                    } else {
                        throw MobileApplicationError(message: "The replacement upload did not match the saved profile version")
                    }
                    return ["ok": .bool(true), "profile": .object(self.server(persistedRevision, resume: persistedResume))]
                case "workspace":
                    return self.workspace(persistedRevision, resume: persistedResume)
                default:
                    throw MobileApplicationError(message: "An interrupted CV save must not submit")
                }
            }
            func profileLabel(_ store: NativeApplicationsStore) -> String {
                store.profileHasConflict ? "Phone draft · resolve profile changes"
                    : store.profileNeedsSync ? "Phone draft · save before applying"
                    : ApplicationProfileReadiness(profile: store.profile).nextAction
            }
            func cvLabel(_ profile: PhoneApplicationProfile) -> String {
                profile.resumeData == nil ? "CV stored in this application workspace." : "Exact file bytes saved with your phone draft."
            }
            let (store, folder, tokens) = try fixture(state, service: service)
            try check(store.profile.resumeName == "Uploaded-A.pdf" && store.profile.resumeData == nil
                      && store.profile.resumeSHA256 == fileA.resumeSHA256 && !store.profileNeedsSync
                      && profileLabel(store) == "Review your application profile"
                      && cvLabel(store.profile) == "CV stored in this application workspace.",
                      "The service CV A is the current profile before a local replacement")
            var draft = store.profile
            try draft.selectResume(pdfB, filename: "Local-B.pdf")
            let rejected = await store.saveProfile(draft, context: store.editContext)
            try check(!rejected && rejectedSaves == 1 && acceptedUploads == 0 && persistedRevision == 3
                      && persistedResume == metadata(fileA)
                      && store.profileNeedsSync && store.revision == 3
                      && store.profile.resumeName == "Local-B.pdf" && store.profile.resumeData == pdfB
                      && store.profile.resumeSHA256 == fileB.resumeSHA256
                      && store.message == "The service could not save this profile. Your phone draft is kept."
                      && profileLabel(store) == "Phone draft · save before applying"
                      && cvLabel(store.profile) == "Exact file bytes saved with your phone draft.",
                      "A rejected save keeps local PDF B pending and leaves uploaded PDF A on the service")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            let refreshed = await reopened.refresh()
            try check(refreshed && reopened.profileNeedsSync && reopened.revision == 3
                      && reopened.profile.resumeName == "Local-B.pdf" && reopened.profile.resumeData == pdfB
                      && reopened.profile.resumeSHA256 == fileB.resumeSHA256
                      && persistedResume == metadata(fileA)
                      && profileLabel(reopened) == "Phone draft · save before applying"
                      && cvLabel(reopened.profile) == "Exact file bytes saved with your phone draft.",
                      "Reopening and refreshing restores local PDF B while the service still has PDF A")
            let retried = await reopened.saveProfile(reopened.profile, context: reopened.editContext)
            try check(retried && acceptedUploads == 1 && persistedRevision == 4
                      && reopened.revision == 4 && !reopened.profileNeedsSync
                      && reopened.profile.resumeName == "Local-B.pdf" && reopened.profile.resumeData == nil
                      && reopened.profile.resumeSHA256 == fileB.resumeSHA256
                      && reopened.message == "Application details saved. Review each application before sending."
                      && profileLabel(reopened) == "Review your application profile"
                      && cvLabel(reopened.profile) == "CV stored in this application workspace.",
                      "The retry confirms PDF B once and the profile card shows the saved service CV")
            let repeated = await reopened.saveProfile(reopened.profile, context: reopened.editContext)
            let uploads = service.calls.filter { $0.route == "profile" && $0.body?["profile"]?.object["resume"] != nil }
            try check(repeated && acceptedUploads == 1 && uploads.count == 2
                      && service.calls.filter({ $0.route == "profile" }).count == 3
                      && service.calls.last?.body?["profile"]?.object["resume"] == nil
                      && !service.calls.contains { $0.route == "submit" || $0.route == "advance" },
                      "A later save sends no CV bytes, so PDF B is uploaded only on the rejected attempt and the one retry")
            scenarios += 1
        }
        // A reviewed CV keeps A's filename and fingerprint after the current profile is replaced with a different valid PDF B.
        do {
            let pdfA = pdf
            let pdfB = Data(String(decoding: pdfA, as: UTF8.self)
                .replacingOccurrences(of: "/MediaBox [0 0 612 792]", with: "/MediaBox [0 0 600 800]").utf8)
            var cvA = PhoneApplicationProfile(); try cvA.selectResume(pdfA, filename: "Reviewed-A.pdf")
            var cvB = PhoneApplicationProfile(); try cvB.selectResume(pdfB, filename: "Current-B.pdf")
            try check(cvA.resumeData == pdfA && cvB.resumeData == pdfB && cvA.resumeSHA256 != cvB.resumeSHA256,
                      "Reviewed PDF A and replacement PDF B are different valid files")
            let service = TestService(); var savedB = false
            service.handle = { call in
                switch call.route {
                case "workspace":
                    let current = savedB ? cvB : cvA
                    return self.workspace(savedB ? 4 : 3, attempts: [[
                        "id": .string("reviewed-a"), "state": .string("ready"), "resumeName": .string("Reviewed-A.pdf"),
                        "resumeSHA256": .string(cvA.resumeSHA256!), "profileRevision": .number(3), "evidenceMode": .string("test")
                    ]], resume: self.metadata(current))
                case "profile":
                    let resume = call.body?["profile"]?.object["resume"]?.object
                    guard call.method == "PUT", call.body?["expectedRevision"] == .number(3),
                          resume?["name"]?.string == "Current-B.pdf",
                          resume?["dataBase64"]?.string == pdfB.base64EncodedString(),
                          resume?["dataBase64"]?.string != pdfA.base64EncodedString() else {
                        throw MobileApplicationError(message: "The replacement upload did not carry PDF B's own bytes")
                    }
                    savedB = true
                    return ["ok": .bool(true), "profile": .object(self.server(4, resume: self.metadata(cvB)))]
                default: throw MobileApplicationError(message: "Reviewed CV replacement must not use another route")
                }
            }
            let (store, folder, tokens) = try fixture(initial(), service: service)
            let loaded = await store.refresh()
            try check(loaded && store.profile.resumeName == "Reviewed-A.pdf" && store.profile.resumeSHA256 == cvA.resumeSHA256,
                      "The reviewed workspace loads PDF A's filename and fingerprint")
            var replacement = store.profile
            try replacement.selectResume(pdfB, filename: "Current-B.pdf")
            let saved = await store.saveProfile(replacement, context: store.editContext)
            try check(saved && savedB,
                      "Saving the different PDF uploads B's bytes and confirms B's filename")
            let reread = await store.refresh()
            try check(reread, "The workspace can be read again after the CV replacement")
            let attempt = store.attempts.first { $0["id"]?.string == "reviewed-a" }
            try check(attempt.map(ApplicationCVDetails.init(attempt:))?.resumeName == "Reviewed-A.pdf"
                      && attempt?["resumeSHA256"]?.string == cvA.resumeSHA256
                      && attempt?["profileRevision"]?.integer == 3
                      && store.profile.resumeName == "Current-B.pdf"
                      && store.profile.resumeSHA256 == cvB.resumeSHA256
                      && store.profile.resumeData == nil,
                      "The reviewed attempt keeps A's name, fingerprint and revision while the current profile is B")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            let reloaded = await reopened.refresh()
            try check(reloaded, "Relaunch can read the same workspace")
            let restored = reopened.attempts.first { $0["id"]?.string == "reviewed-a" }
            try check(restored.map(ApplicationCVDetails.init(attempt:))?.resumeName == "Reviewed-A.pdf"
                      && restored?["resumeSHA256"]?.string == cvA.resumeSHA256
                      && restored?["resumeSHA256"]?.string != cvB.resumeSHA256
                      && reopened.profile.resumeName == "Current-B.pdf"
                      && reopened.profile.resumeSHA256 == cvB.resumeSHA256
                      && !service.calls.contains { $0.route == "submit" || $0.route == "advance" },
                      "Relaunch still shows reviewed PDF A and current PDF B, and sends no application")
            scenarios += 1
        }
        // A meaningful Arabic filename is stored with its own PDF bytes and survives an offline relaunch.
        do {
            let service = TestService()
            service.handle = { _ in throw MobileApplicationError(message: "An offline Arabic filename must not contact the service") }
            let (store, folder, tokens) = try fixture(PhoneApplicationState(), service: service)
            let filename = "سيرة-تجريبية.pdf"
            let pdfA = pdf
            var draft = store.profile
            try draft.selectResume(pdfA, filename: filename)
            try check(draft.resumeName == filename && draft.resumeData == pdfA, "The selected Arabic filename is kept with PDF A's bytes")
            let saved = await store.saveProfile(draft, context: store.editContext)
            try check(saved && service.calls.isEmpty,
                      "The phone saves the Arabic filename without contacting a service")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(reopened.profile.resumeName == filename
                      && reopened.profile.resumeData == pdfA
                      && reopened.profile.resumeSHA256 == draft.resumeSHA256
                      && service.calls.isEmpty,
                      "Relaunch restores the Arabic filename and the exact PDF bytes")
            scenarios += 1
        }
        // Failed disk writes must never report a durable profile confirmation; corrupted drafts remain untouched.
        do {
            let service = TestService(); let (store, folder, _) = try fixture(initial(), service: service)
            let path = folder.appendingPathComponent("phone-draft.json")
            service.handle = { _ in
                try FileManager.default.removeItem(at: path); try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false)
                return ["ok": .bool(true), "profile": .object(self.server(4, name: "Saved remotely"))]
            }
            var draft = store.profile; draft.firstName = "Saved remotely"
            let saved = await store.saveProfile(draft, context: store.editContext)
            try check(!saved && store.profileNeedsSync && store.revision == 3, "Failed acknowledgement persistence keeps the draft pending")
            try check(store.message?.contains("service saved") == true, "Write failure distinguishes remote save from missing phone confirmation")
            try FileManager.default.removeItem(at: path); let corrupted = Data("not valid JSON".utf8); try corrupted.write(to: path)
            let reopened = NativeApplicationsStore(folder: folder, credentials: TestTokens(), clientFactory: { _, _ in service })
            let refused = await reopened.saveProfile(PhoneApplicationProfile(), context: reopened.editContext)
            let after = try Data(contentsOf: path)
            try check(!refused && after == corrupted, "Unreadable existing draft is never overwritten")
            scenarios += 1
        }
        // A temporary Keychain lock is not corruption of an otherwise writable draft file.
        do {
            let service = TestService(); let tokens = TestTokens(); tokens.failLoad = true
            let (store, _, _) = try fixture(initial(), service: service, tokens: tokens)
            var draft = store.profile; draft.firstName = "Kept while locked"
            try check(!store.connected && store.keepProfileDraft(draft, context: store.editContext), "Locked credentials do not block local draft persistence")
            tokens.failLoad = false; service.handle = { _ in self.workspace(3) }; await store.refresh()
            try check(store.connected && store.profile.firstName == "Kept while locked", "Foreground refresh can restore unlocked credentials without losing the draft")
            scenarios += 1
        }
        try await runLiveSubmissionCapability()
        try await runHostedContinuation()
        try await runReviewedCVHistory()
        try await runSameJobCVRereview()
        try await runPrivateRecords()
    }

    func runReviewedCVHistory() async throws {
        var cvA = PhoneApplicationProfile(); try cvA.selectResume(pdf, filename: "CV-A.pdf")
        var cvB = PhoneApplicationProfile(); try cvB.selectResume(pdf, filename: "CV-B.pdf")
        try check(cvA.resumeSHA256 == cvB.resumeSHA256, "The fixture deliberately uses identical PDF bytes under different display filenames")
        let jobA: [String: ApplicationValue] = ["id": .string("cv-job-a"), "url": .string("https://jobs.example/cv-a"), "title": .string("Designer A"), "company": .string("Synthetic Studio")]
        let jobB: [String: ApplicationValue] = ["id": .string("cv-job-b"), "url": .string("https://jobs.example/cv-b"), "title": .string("Designer B"), "company": .string("Synthetic Studio")]
        func cvReview(_ id: String, profile: PhoneApplicationProfile, revision: Int, job: [String: ApplicationValue]) -> [String: ApplicationValue] {
            var plan = review(id, revision: revision), item = review(id, revision: revision)["items"]!.array[0].object
            item["jobId"] = job["id"]; item["job"] = .object(job); item["resume"] = metadata(profile)
            plan["items"] = .array([.object(item)]); return plan
        }
        let planA = cvReview("cv-plan-a", profile: cvA, revision: 3, job: jobA)
        let planB = cvReview("cv-plan-b", profile: cvB, revision: 4, job: jobB)
        let attemptA: [String: ApplicationValue] = ["id": .string("cv-attempt-a"), "planId": .string("cv-plan-a"), "state": .string("ready"),
            "jobId": jobA["id"]!, "resumeName": .string("CV-A.pdf"), "profileRevision": .number(3), "evidenceMode": .string("test")]
        let attemptB: [String: ApplicationValue] = ["id": .string("cv-attempt-b"), "planId": .string("cv-plan-b"), "state": .string("ready"),
            "jobId": jobB["id"]!, "resumeName": .string("CV-B.pdf"), "profileRevision": .number(4), "evidenceMode": .string("test")]
        let legacy: [String: ApplicationValue] = ["id": .string("legacy-attempt"), "state": .string("uncertain")]
        let service = TestService(); var savedB = false, preparedA = false, preparedB = false
        service.handle = { call in
            switch call.route {
            case "profile":
                guard call.method == "PUT", call.body?["expectedRevision"] == .number(3),
                      call.body?["profile"]?.object["resume"]?.object["name"]?.string == "CV-B.pdf" else {
                    throw MobileApplicationError(message: "Unexpected synthetic CV profile update")
                }
                savedB = true; return ["ok": .bool(true), "profile": .object(self.server(4, resume: self.metadata(cvB)))]
            case "prepare":
                if savedB { preparedB = true } else { preparedA = true }
                return ["ok": .bool(true), "plan": .object(savedB ? planB : planA)]
            case "workspace":
                return self.workspace(savedB ? 4 : 3, jobs: [jobA, jobB],
                    attempts: (preparedA ? [attemptA] : []) + (preparedB ? [attemptB] : []) + [legacy],
                    plans: (preparedA ? [planA] : []) + (preparedB ? [planB] : []), resume: self.metadata(savedB ? cvB : cvA))
            default: throw MobileApplicationError(message: "Unexpected synthetic CV history request")
            }
        }
        let (store, folder, tokens) = try fixture(initial(), service: service)
        let loaded = await store.refresh(); try check(loaded, "The scoped CV-A fixture loads through the real workspace parser")
        store.selected = ["cv-job-a"]; await store.prepare()
        try check(store.plan == planA && ApplicationCVDetails(reviewItem: store.plan!["items"]!.array[0].object, plan: store.plan!).resumeName == "CV-A.pdf",
                  "The native prepare path retains the CV-A name from its actual review item")
        var selectedB = store.profile; try selectedB.selectResume(pdf, filename: "CV-B.pdf")
        let saved = await store.saveProfile(selectedB, context: store.editContext)
        try check(saved && store.profile.resumeName == "CV-B.pdf" && store.revision == 4, "Changing the selected filename records the new profile revision")
        await store.refresh()
        try check(ApplicationCVDetails(attempt: store.attempts.first { $0["id"] == attemptA["id"] }!).resumeName == "CV-A.pdf"
                  && ApplicationCVDetails(attempt: attemptA).profileRevision == 3,
                  "The earlier attempt keeps CV-A and its reviewed revision after the current profile becomes CV-B")
        try check(!store.resumeReview(planA), "Historical filename visibility does not make a stale review approvable")
        let staleApproval = ApplicationReviewPolicy.approval(for: planA, revision: 3)
        let staleSubmit = await store.submitReviewed(approval: staleApproval)
        try check(!staleSubmit && !service.calls.contains { $0.route == "submit" }, "The stale review sends no approval request")
        store.selected = ["cv-job-b"]; await store.prepare()
        try check(store.plan == planB && ApplicationCVDetails(reviewItem: store.plan!["items"]!.array[0].object, plan: store.plan!).resumeName == "CV-B.pdf",
                  "A new review uses CV-B without rewriting CV-A's attempt")
        let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
        try check(reopened.attempts.isEmpty, "Restart does not invent an unscoped local attempt cache")
        let reloaded = await reopened.refresh()
        let details = reopened.attempts.map { ApplicationCVDetails(attempt: $0) }
        try check(reloaded && details.map(\.resumeName) == ["CV-A.pdf", "CV-B.pdf", nil]
                  && details.map(\.profileRevision) == [3, 4, nil] && reopened.profile.resumeName == "CV-B.pdf",
                  "An authenticated reload restores both immutable filenames and leaves missing historical metadata absent")
        try check(service.calls.filter { $0.route == "prepare" }.count == 2
                  && service.calls.allSatisfy { ["workspace", "profile", "prepare"].contains($0.route) }
                  && reopened.attempts.allSatisfy { !MobileApplicationPolicy.isVerified($0) },
                  "Filename display and reload add no submission, upload, approval or verified receipt")
        // The filename case above uses one PDF twice. This prepare copies the saved CV's own fingerprint, then a different valid PDF generates the next snapshot.
        let pdfA = pdf
        let pdfB = Data(String(decoding: pdfA, as: UTF8.self)
            .replacingOccurrences(of: "/MediaBox [0 0 612 792]", with: "/MediaBox [0 0 600 800]").utf8)
        var fileA = PhoneApplicationProfile(); try fileA.selectResume(pdfA, filename: "Prepared-A.pdf")
        var fileB = PhoneApplicationProfile(); try fileB.selectResume(pdfB, filename: "Prepared-B.pdf")
        try check(pdfA != pdfB && pdfA.starts(with: Data("%PDF-".utf8)) && pdfB.starts(with: Data("%PDF-".utf8))
                  && fileA.resumeSHA256 != fileB.resumeSHA256,
                  "The replacement PDF is a different valid file from the CV that prepare will snapshot")
        let bytesService = TestService()
        var persistedRevision = 3
        var persistedResume = try acceptedPublicResume([
            "name": .string("Prepared-A.pdf"), "mime": .string("application/pdf"),
            "dataBase64": .string(pdfA.base64EncodedString())
        ])
        var generatedPlans: [[String: ApplicationValue]] = []
        var generatedAttempts: [[String: ApplicationValue]] = []
        bytesService.handle = { call in
            switch call.route {
            case "profile":
                guard call.method == "PUT", call.body?["expectedRevision"]?.integer == persistedRevision,
                      let upload = call.body?["profile"]?.object["resume"]?.object else {
                    throw MobileApplicationError(message: "The replacement upload did not match the saved profile version")
                }
                let accepted = try self.acceptedPublicResume(upload)
                persistedRevision += 1
                persistedResume = accepted
                return ["ok": .bool(true), "profile": .object(self.server(persistedRevision, resume: .object(accepted)))]
            case "prepare":
                let ids = call.body?["jobIds"]?.array.compactMap(\.string) ?? []
                guard call.method == "POST", ids.count == 1,
                      let job = [jobA, jobB].first(where: { $0["id"]?.string == ids[0] }) else {
                    throw MobileApplicationError(message: "Prepare did not start from the selected opportunity")
                }
                let label = ids[0] == "cv-job-b" ? "b" : "a"
                let planID = "prepared-plan-" + label
                var plan = self.review(planID, revision: persistedRevision)
                var item = self.review(planID, revision: persistedRevision)["items"]!.array[0].object
                item["jobId"] = job["id"]; item["job"] = .object(job); item["resume"] = .object(persistedResume)
                plan["items"] = .array([.object(item)])
                generatedPlans.append(plan)
                generatedAttempts.append([
                    "id": .string("prepared-attempt-" + label),
                    "planId": .string(planID), "state": .string("ready"), "jobId": job["id"]!,
                    "resumeName": persistedResume["name"]!, "resumeSHA256": persistedResume["sha256"]!,
                    "profileRevision": .number(Double(persistedRevision)), "evidenceMode": .string("test")
                ])
                return ["ok": .bool(true), "plan": .object(plan)]
            case "workspace":
                return self.workspace(persistedRevision, jobs: [jobA, jobB], attempts: generatedAttempts,
                                      plans: generatedPlans, resume: .object(persistedResume))
            default:
                throw MobileApplicationError(message: "A CV replacement review must not submit or advance")
            }
        }
        let (byteStore, _, _) = try fixture(initial(), service: bytesService)
        let opened = await byteStore.refresh()
        try check(opened && byteStore.profile.resumeName == "Prepared-A.pdf"
                  && byteStore.profile.resumeSHA256 == fileA.resumeSHA256
                  && byteStore.profile.resumeData == nil,
                  "The saved workspace loads PDF A's name and fingerprint before prepare")
        byteStore.selected = ["cv-job-a"]; await byteStore.prepare()
        let firstItem = byteStore.plan?["items"]?.array.first?.object["resume"]?.object
        let firstAttempt = byteStore.attempts.first { $0["id"]?.string == "prepared-attempt-a" }
        try check(byteStore.plan?["id"]?.string == "prepared-plan-a"
                  && firstItem?["name"]?.string == "Prepared-A.pdf"
                  && firstItem?["sha256"]?.string == fileA.resumeSHA256
                  && firstAttempt?["resumeName"]?.string == "Prepared-A.pdf"
                  && firstAttempt?["resumeSHA256"]?.string == fileA.resumeSHA256
                  && firstAttempt?["profileRevision"]?.integer == 3,
                  "Prepare copies PDF A's name and fingerprint into the generated review and attempt")
        var replacement = byteStore.profile
        try replacement.selectResume(pdfB, filename: "Prepared-B.pdf")
        let savedReplacement = await byteStore.saveProfile(replacement, context: byteStore.editContext)
        try check(savedReplacement && byteStore.profile.resumeName == "Prepared-B.pdf"
                  && byteStore.profile.resumeSHA256 == fileB.resumeSHA256
                  && byteStore.profile.resumeSHA256 != fileA.resumeSHA256,
                  "The different PDF replaces the current profile")
        let reread = await byteStore.refresh()
        let kept = byteStore.attempts.first { $0["id"]?.string == "prepared-attempt-a" }
        try check(reread && kept?["resumeName"]?.string == "Prepared-A.pdf"
                  && kept?["resumeSHA256"]?.string == fileA.resumeSHA256
                  && kept?["resumeSHA256"]?.string != fileB.resumeSHA256,
                  "The generated snapshot of PDF A stays intact after the profile becomes PDF B")
        byteStore.selected = ["cv-job-b"]; await byteStore.prepare()
        let secondItem = byteStore.plan?["items"]?.array.first?.object["resume"]?.object
        let oldAttempt = byteStore.attempts.first { $0["id"]?.string == "prepared-attempt-a" }
        let newAttempt = byteStore.attempts.first { $0["id"]?.string == "prepared-attempt-b" }
        try check(byteStore.plan?["id"]?.string == "prepared-plan-b"
                  && secondItem?["name"]?.string == "Prepared-B.pdf"
                  && secondItem?["sha256"]?.string == fileB.resumeSHA256
                  && secondItem?["sha256"]?.string != fileA.resumeSHA256
                  && oldAttempt?["resumeSHA256"]?.string == fileA.resumeSHA256
                  && newAttempt?["resumeName"]?.string == "Prepared-B.pdf"
                  && newAttempt?["resumeSHA256"]?.string == fileB.resumeSHA256
                  && newAttempt?["profileRevision"]?.integer == 4
                  && !bytesService.calls.contains { $0.route == "submit" || $0.route == "advance" },
                  "The next prepare snapshots PDF B, leaves PDF A's snapshot unchanged, and sends no application")
        scenarios += 1
        // A failed read keeps PDF A. A later file with the same name and different bytes is the next explicit review.
        let sameName = "Same.pdf"
        let sameA = pdf
        let sameB = Data(String(decoding: sameA, as: UTF8.self)
            .replacingOccurrences(of: "/MediaBox [0 0 612 792]", with: "/MediaBox [0 0 612 1008]").utf8)
        var sameFileA = PhoneApplicationProfile(); try sameFileA.selectResume(sameA, filename: sameName)
        var sameFileB = PhoneApplicationProfile(); try sameFileB.selectResume(sameB, filename: sameName)
        try check(sameA != sameB && sameA.starts(with: Data("%PDF-".utf8)) && sameB.starts(with: Data("%PDF-".utf8))
                  && sameFileA.resumeName == sameFileB.resumeName
                  && sameFileA.resumeSHA256 != sameFileB.resumeSHA256,
                  "The same-name replacement is a different valid PDF from the file already prepared")
        let sameService = TestService()
        var sameRevision = 3
        var sameResume = try acceptedPublicResume([
            "name": .string(sameName), "mime": .string("application/pdf"),
            "dataBase64": .string(sameA.base64EncodedString())
        ])
        var samePlans: [[String: ApplicationValue]] = []
        var sameAttempts: [[String: ApplicationValue]] = []
        var sameUploads = 0
        sameService.handle = { call in
            switch call.route {
            case "profile":
                guard call.method == "PUT", call.body?["expectedRevision"]?.integer == sameRevision,
                      let upload = call.body?["profile"]?.object["resume"]?.object,
                      upload["name"]?.string == sameName,
                      let encoded = upload["dataBase64"]?.string,
                      ApplicationReadWire.canonicalBase64(encoded) == sameB else {
                    throw MobileApplicationError(message: "The same-name replacement did not upload PDF B")
                }
                sameUploads += 1
                let accepted = try self.acceptedPublicResume(upload)
                sameRevision += 1
                sameResume = accepted
                return ["ok": .bool(true), "profile": .object(self.server(sameRevision, resume: .object(accepted)))]
            case "prepare":
                let ids = call.body?["jobIds"]?.array.compactMap(\.string) ?? []
                guard call.method == "POST", ids.count == 1,
                      let job = [jobA, jobB].first(where: { $0["id"]?.string == ids[0] }) else {
                    throw MobileApplicationError(message: "Prepare did not start from the selected opportunity")
                }
                let label = ids[0] == "cv-job-b" ? "b" : "a"
                let planID = "same-plan-" + label
                var plan = self.review(planID, revision: sameRevision)
                var item = self.review(planID, revision: sameRevision)["items"]!.array[0].object
                item["jobId"] = job["id"]; item["job"] = .object(job); item["resume"] = .object(sameResume)
                plan["items"] = .array([.object(item)])
                samePlans.append(plan)
                sameAttempts.append([
                    "id": .string("same-attempt-" + label),
                    "planId": .string(planID), "state": .string("ready"), "jobId": job["id"]!,
                    "resumeName": sameResume["name"]!, "resumeSHA256": sameResume["sha256"]!,
                    "profileRevision": .number(Double(sameRevision)), "evidenceMode": .string("test")
                ])
                return ["ok": .bool(true), "plan": .object(plan)]
            case "workspace":
                return self.workspace(sameRevision, jobs: [jobA, jobB], attempts: sameAttempts,
                                      plans: samePlans, resume: .object(sameResume))
            default:
                throw MobileApplicationError(message: "A same-name CV replacement must not submit or advance")
            }
        }
        let (sameStore, sameFolder, _) = try fixture(initial(), service: sameService)
        let sameOpened = await sameStore.refresh()
        try check(sameOpened && sameStore.profile.resumeName == sameName
                  && sameStore.profile.resumeSHA256 == sameFileA.resumeSHA256
                  && sameStore.profile.resumeData == nil,
                  "The saved workspace loads the same filename with PDF A's fingerprint")
        sameStore.selected = ["cv-job-a"]; await sameStore.prepare()
        let sameFirst = sameStore.plan?["items"]?.array.first?.object["resume"]?.object
        try check(sameStore.plan?["id"]?.string == "same-plan-a"
                  && sameFirst?["name"]?.string == sameName
                  && sameFirst?["sha256"]?.string == sameFileA.resumeSHA256,
                  "The first explicit review records PDF A's fingerprint under the shared filename")
        let missingReplacement = sameFolder.appendingPathComponent(sameName)
        var failedRead: Error?
        do { _ = try MobileApplicationPolicy.readResume(at: missingReplacement) } catch { failedRead = error }
        try check((failedRead as? MobileApplicationError)?.message == MobileApplicationPolicy.unavailableResumeMessage
                  && sameStore.profile.resumeName == sameName
                  && sameStore.profile.resumeSHA256 == sameFileA.resumeSHA256
                  && sameUploads == 0
                  && sameService.calls.filter { $0.route == "profile" }.isEmpty,
                  "A failed read of the replacement file leaves PDF A unsaved and unuploaded")
        try sameB.write(to: missingReplacement)
        let readReplacement = try MobileApplicationPolicy.readResume(at: missingReplacement)
        var sameDraft = sameStore.profile
        try sameDraft.selectResume(readReplacement, filename: missingReplacement.lastPathComponent)
        let sameSaved = await sameStore.saveProfile(sameDraft, context: sameStore.editContext)
        try check(sameSaved && sameUploads == 1
                  && sameStore.profile.resumeName == sameName
                  && sameStore.profile.resumeSHA256 == sameFileB.resumeSHA256
                  && sameStore.profile.resumeSHA256 != sameFileA.resumeSHA256,
                  "The same filename now identifies PDF B after one upload")
        let sameReread = await sameStore.refresh()
        let sameKept = sameStore.attempts.first { $0["id"]?.string == "same-attempt-a" }
        try check(sameReread && sameKept?["resumeName"]?.string == sameName
                  && sameKept?["resumeSHA256"]?.string == sameFileA.resumeSHA256,
                  "The earlier review still records PDF A's fingerprint under the shared filename")
        sameStore.selected = ["cv-job-b"]; await sameStore.prepare()
        let sameNext = sameStore.plan?["items"]?.array.first?.object["resume"]?.object
        let sameOld = sameStore.attempts.first { $0["id"]?.string == "same-attempt-a" }
        let sameNew = sameStore.attempts.first { $0["id"]?.string == "same-attempt-b" }
        try check(sameStore.plan?["id"]?.string == "same-plan-b"
                  && sameNext?["name"]?.string == sameName
                  && sameNext?["sha256"]?.string == sameFileB.resumeSHA256
                  && sameNext?["sha256"]?.string != sameFileA.resumeSHA256
                  && sameOld?["resumeSHA256"]?.string == sameFileA.resumeSHA256
                  && sameNew?["resumeName"]?.string == sameName
                  && sameNew?["resumeSHA256"]?.string == sameFileB.resumeSHA256
                  && sameNew?["profileRevision"]?.integer == 4
                  && sameUploads == 1
                  && !sameService.calls.contains { $0.route == "submit" || $0.route == "advance" },
                  "The next explicit review records PDF B under the same filename and leaves PDF A's review unchanged")
        scenarios += 1
    }

    func runSameJobCVRereview() async throws {
        var cvA = PhoneApplicationProfile(); try cvA.selectResume(pdf, filename: "CV-A.pdf")
        var cvB = PhoneApplicationProfile(); try cvB.selectResume(pdf, filename: "CV-B.pdf")
        let jobA: [String: ApplicationValue] = ["id": .string("cv-job-a"), "url": .string("https://jobs.example/cv-a"),
            "title": .string("Designer A"), "company": .string("Synthetic Studio")]
        func cvReview(_ id: String, profile: PhoneApplicationProfile, revision: Int,
                      comment: String, marketing: Bool) -> [String: ApplicationValue] {
            var plan = review(id, revision: revision), item = review(id, revision: revision)["items"]!.array[0].object
            item["jobId"] = jobA["id"]; item["job"] = .object(jobA); item["resume"] = metadata(profile)
            item["payloadSummary"] = .object(["comments": .string(comment), "consentStore": .bool(true),
                                               "consentMarketing": .bool(marketing)])
            plan["items"] = .array([.object(item)]); return plan
        }
        let planA = cvReview("cv-plan-a", profile: cvA, revision: 3, comment: "CV-A note", marketing: true)
        let planAgain = cvReview("cv-plan-a-again", profile: cvB, revision: 4, comment: "CV-B note", marketing: false)
        let service = TestService(); var savedB = false, preparedA = false, stopped = false, preparedAgain = false
        service.handle = { call in
            switch call.route {
            case "profile":
                guard call.method == "PUT", call.body?["expectedRevision"] == .number(3),
                      call.body?["profile"]?.object["resume"]?.object["name"]?.string == "CV-B.pdf" else {
                    throw MobileApplicationError(message: "Unexpected synthetic CV profile update")
                }
                savedB = true
                return ["ok": .bool(true), "profile": .object(self.server(4, resume: self.metadata(cvB)))]
            case "prepare":
                guard call.body?["jobIds"] == .array([.string("cv-job-a")]),
                      let answers = call.body?["answers"]?.object["cv-job-a"]?.object,
                      answers["comments"]?.string == (savedB ? "CV-B note" : "CV-A note"),
                      answers["consentStore"] == .bool(true),
                      answers["consentMarketing"] == .bool(!savedB) else {
                    throw MobileApplicationError(message: "The replacement review did not use the current choices")
                }
                if savedB { preparedAgain = true } else { preparedA = true }
                return ["ok": .bool(true), "plan": .object(savedB ? planAgain : planA)]
            case "stop":
                guard call.body?["planId"]?.string == "cv-plan-a",
                      call.body?["onlyIfUnapproved"] == .bool(true) else {
                    throw MobileApplicationError(message: "Unexpected synthetic stop")
                }
                stopped = true
                return ["ok": .bool(true)]
            case "workspace":
                var attempts: [[String: ApplicationValue]] = []
                if preparedA {
                    attempts.append(["id": .string("cv-attempt-a"), "planId": .string("cv-plan-a"),
                        "state": .string(stopped || preparedAgain ? "cancelled" : "ready"),
                        "url": jobA["url"]!, "jobId": jobA["id"]!, "resumeName": .string("CV-A.pdf"),
                        "profileRevision": .number(3), "dispatchCount": .number(0), "evidenceMode": .string("test")])
                }
                var plans: [[String: ApplicationValue]] = preparedA && !savedB ? [planA] : []
                if preparedAgain {
                    attempts.append(["id": .string("cv-attempt-again"), "planId": .string("cv-plan-a-again"),
                        "state": .string("ready"), "url": jobA["url"]!, "jobId": jobA["id"]!,
                        "resumeName": .string("CV-B.pdf"), "profileRevision": .number(4),
                        "dispatchCount": .number(0), "evidenceMode": .string("test")])
                    plans = [planAgain]
                }
                return self.workspace(savedB ? 4 : 3, jobs: [jobA], attempts: attempts, plans: plans,
                    resume: self.metadata(savedB ? cvB : cvA))
            default: throw MobileApplicationError(message: "Unexpected synthetic re-review request")
            }
        }
        let (store, _, _) = try fixture(initial(), service: service)
        let loaded = await store.refresh()
        try check(loaded, "The same-job CV fixture loads through the real workspace parser")
        store.answers["cv-job-a"] = ["comments": .string("CV-A note"), "consentStore": .bool(true),
                                      "consentMarketing": .bool(true)]
        store.selected = ["cv-job-a"]; await store.prepare()
        let prepared = store.plan.flatMap { plan in
            plan["items"]?.array.first.map { ApplicationCVDetails(reviewItem: $0.object, plan: plan) }
        }
        try check(store.plan?["id"]?.string == "cv-plan-a" && prepared?.resumeName == "CV-A.pdf",
                  "The prepared review shows CV-A before approval")
        var selectedB = store.profile; try selectedB.selectResume(pdf, filename: "CV-B.pdf")
        let savedReplacement = await store.saveProfile(selectedB, context: store.editContext)
        try check(savedReplacement && store.plan == nil && store.revision == 4,
                  "Saving CV-B closes the unapproved review")
        await store.refresh()
        try check(store.attempts.first { $0["id"]?.string == "cv-attempt-a" }.map(ApplicationCVDetails.init(attempt:))?.resumeName == "CV-A.pdf",
                  "The unsent attempt keeps the CV-A filename after the profile becomes CV-B")
        let staleResume = store.resumeReview(planA)
        let staleApproval = ApplicationReviewPolicy.approval(for: planA, revision: 3)
        let staleSubmit = await store.submitReviewed(approval: staleApproval)
        try check(!staleResume && !staleSubmit
                  && !service.calls.contains { $0.route == "submit" || $0.route == "advance" },
                  "The stale CV-A review cannot be approved or continued")
        store.answers["cv-job-a"] = ["comments": .string("CV-B note"), "consentStore": .bool(true),
                                      "consentMarketing": .bool(false)]
        let stopAccepted = await store.stopReview("cv-plan-a", onlyIfUnapproved: true)
        try check(stopAccepted,
                  "The old plan is stopped only while it remains unapproved")
        try check(stopped && store.plan == nil
                  && store.attempts.first { $0["id"]?.string == "cv-attempt-a" }?["state"]?.string == "cancelled"
                  && store.availableReviews.isEmpty,
                  "Stopping the unsent plan cancels CV-A without leaving it open for approval")
        store.selected = ["cv-job-a"]; await store.prepare()
        let replacement = store.plan.flatMap { plan in
            plan["items"]?.array.first.map { ApplicationCVDetails(reviewItem: $0.object, plan: plan) }
        }
        let original = store.attempts.first { $0["id"]?.string == "cv-attempt-a" }
        try check(store.plan?["id"]?.string == "cv-plan-a-again" && replacement?.resumeName == "CV-B.pdf"
                  && replacement?.profileRevision == 4
                  && store.plan?["items"]?.array.first?.object["payloadSummary"]?.object["comments"] == .string("CV-B note")
                  && store.plan?["items"]?.array.first?.object["payloadSummary"]?.object["consentMarketing"] == .bool(false)
                  && store.plan?["approvedAt"]?.string == nil
                  && original.map(ApplicationCVDetails.init(attempt:))?.resumeName == "CV-A.pdf"
                  && original?["state"]?.string == "cancelled"
                  && service.calls.filter { $0.route == "prepare" }.count == 2
                  && !service.calls.contains { ["jobs", "submit", "advance"].contains($0.route) },
                  "The same saved job uses CV-B and current answers in a new unapproved review without a job add or submission")
        scenarios += 1
    }

    func runPrivateRecords() async throws {
        let publicURL = "https://careers.example.com/roles/designer"
        let localJob: [String: ApplicationValue] = ["id": .string("local-record-job"), "url": .string(publicURL),
            "title": .string("Product designer"), "company": .string("Example employer"), "localOnly": .bool(true)]
        let now = ISO8601DateFormatter().date(from: "2026-11-17T12:00:00Z")!
        // Readiness uses actual required field and selected-file rules; it never verifies a person or application.
        do {
            var profile = PhoneApplicationProfile()
            try check(!ApplicationProfileReadiness(profile: profile).ready && ApplicationProfileReadiness(profile: profile).nextAction == "Add your name", "A fresh applicant sees the first missing essential")
            try check(ApplicationProfileReadiness(profile: profile).emailEssentialLabel == "Email needed", "A fresh profile still needs an email")
            profile.firstName = "  نور  "; profile.email = "PERSON@EXAMPLE.COM"
            try check(ApplicationProfileReadiness(profile: profile).nameReady && ApplicationProfileReadiness(profile: profile).emailReady && ApplicationProfileReadiness(profile: profile).emailEssentialLabel == "Email added", "Single and Unicode names and a normalizable email are accepted")
            profile.email = ""
            try check(ApplicationProfileReadiness(profile: profile).emailEssentialLabel == "Email needed" && ApplicationProfileReadiness(profile: profile).nextAction == "Add your email", "An empty email asks for an address")
            profile.email = "invalid-email"
            try check(ApplicationProfileReadiness(profile: profile).emailEssentialLabel == "Check your email" && ApplicationProfileReadiness(profile: profile).nextAction == "Check your email" && ApplicationProfileReadiness(profile: profile).emailNeedsCorrection, "A typed invalid email asks for a check without blocking the draft")
            profile.email = " "
            try check(ApplicationProfileReadiness(profile: profile).emailEssentialLabel == "Check your email" && ApplicationProfileReadiness(profile: profile).emailNeedsCorrection, "Whitespace in the email field is not treated as empty")
            profile.email = "person+jobs@example.org"
            try check(ApplicationProfileReadiness(profile: profile).emailEssentialLabel == "Email added" && ApplicationProfileReadiness(profile: profile).emailReady && !ApplicationProfileReadiness(profile: profile).emailNeedsCorrection, "A reply address is marked added")
            for bad in ["person", "a@localhost", "a b@example.com", "a@example.com\n", String(repeating: "a", count: 65) + "@example.com"] {
                profile.email = bad
                let readiness = ApplicationProfileReadiness(profile: profile)
                try check(!readiness.emailReady && readiness.emailEssentialLabel == "Check your email" && readiness.emailNeedsCorrection, "Invalid email is visible before a server review fails")
            }
            profile.email = "person@example.com"; try profile.selectResume(pdf, filename: "Resume.pdf")
            try check(ApplicationProfileReadiness(profile: profile).ready, "A valid selected PDF completes the three essentials")
            profile.resumeData = nil
            try check(!ApplicationProfileReadiness(profile: profile).resumeReady, "Unresolved changed-CV state cannot pass the metadata-only readiness check")
            profile.resumeChanged = false
            try check(ApplicationProfileReadiness(profile: profile).resumeReady, "Validated service CV metadata is useful without reconstructing bytes")
            profile.resumeRemoved = true
            try check(!ApplicationProfileReadiness(profile: profile).resumeReady, "An explicitly removed CV is not ready")
            scenarios += 1
        }
        // Civil dates survive time zones and reject normalization of impossible days.
        do {
            for value in ["1500-02-29", "1900-02-29", "2026-02-29", "2026-02-30", "2026-13-01", "2026-01-00", "2026-1-01", "0000-01-01", "2026-11-17T00:00:00Z"] {
                try check(!PhoneRecordDay.valid(value), "Invalid civil date is not normalized into another day")
            }
            for zone in ["Pacific/Kiritimati", "America/Los_Angeles", "Asia/Riyadh", "America/New_York"] {
                let zone = TimeZone(identifier: zone)!
                for value in ["2024-02-29", "2026-03-08", "2026-11-01", "2026-11-17"] {
                    let date = PhoneRecordDay.date(value, zone: zone)!
                    try check(PhoneRecordDay.string(date, zone: zone) == value, "The chosen Gregorian day remains literal across DST and time zones")
                }
            }
            try check(MobileApplicationPolicy.jobIdentity("HTTPS://CAREERS.example.com:443/roles/designer/?utm_source=a#top") == MobileApplicationPolicy.jobIdentity(publicURL), "Existing URL identity unifies host/default-port/tracking variants for private records")
            let riyadh = TimeZone(identifier: "Asia/Riyadh")!
            var riyadhCalendar = Calendar(identifier: .gregorian)
            riyadhCalendar.timeZone = riyadh
            let beforeMidnight = riyadhCalendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 23, minute: 59, second: 59))!
            let afterMidnight = riyadhCalendar.date(from: DateComponents(year: 2026, month: 6, day: 16, hour: 0, minute: 0, second: 0))!
            let records = ["2026-06-14", "2026-06-15", "2026-06-17"]
            let todayBefore = PhoneRecordDay.string(beforeMidnight, zone: riyadh)
            let todayAfter = PhoneRecordDay.string(afterMidnight, zone: riyadh)
            try check(todayBefore == "2026-06-15" && todayAfter == "2026-06-16"
                && PhoneRecordDay.string(afterMidnight, zone: TimeZone(identifier: "America/New_York")!) == "2026-06-15",
                "Riyadh midnight advances the civil day and the same instant stays on the previous day in New York")
            try check(PhoneRecordDay.followUpCaption("2026-06-14", today: todayBefore) == "Overdue follow-up · {0}"
                && PhoneRecordDay.followUpCaption("2026-06-15", today: todayBefore) == "Follow up today · {0}"
                && PhoneRecordDay.followUpCaption("2026-06-17", today: todayBefore) == "Follow up · {0}",
                "Before midnight in Riyadh the stored days read overdue, today, and future")
            try check(PhoneRecordDay.followUpCaption("2026-06-15", today: todayAfter) == "Overdue follow-up · {0}"
                && PhoneRecordDay.followUpCaption("2026-06-16", today: todayAfter) == "Follow up today · {0}"
                && PhoneRecordDay.followUpCaption("2026-06-17", today: todayAfter) == "Follow up · {0}"
                && records == ["2026-06-14", "2026-06-15", "2026-06-17"],
                "After midnight the same stored days read overdue, today, and future without changing the records")
            let views = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("AhmadCareer/NativeCareerViews.swift")
            let source = try String(contentsOf: views, encoding: .utf8)
            guard let rootStart = source.range(of: "struct NativeCareerRoot: View {"),
                  let savedStart = source.range(of: "private struct NativeSavedScreen: View {") else {
                throw MobileApplicationError(message: "Saved follow-up refresh markers moved")
            }
            let root = String(source[rootStart.lowerBound..<savedStart.lowerBound])
            let saved = String(source[savedStart.lowerBound...])
            guard let activeStart = root.range(of: ".onChange(of: scenePhase) {"),
                  let significantStart = root.range(of: ".onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification))")
            else { throw MobileApplicationError(message: "Saved follow-up day hooks moved") }
            let activeHandler = String(root[activeStart.lowerBound..<significantStart.lowerBound])
            try check(activeHandler.contains("if $0 == .active")
                && activeHandler.contains("followUpToday = PhoneRecordDay.string(Date())")
                && activeHandler.contains("reminders.update(followUpSchedule)")
                && root.contains("UIApplication.significantTimeChangeNotification)) { _ in\n            followUpToday = PhoneRecordDay.string(Date()); reminders.update(followUpSchedule)"),
                "The existing active-scene and significant-time handlers refresh the Saved follow-up day")
            try check(saved.contains("PhoneRecordDay.followUpCaption(day, today: followUpToday)")
                && !saved.contains("significantTimeChangeNotification"),
                "Saved uses the refreshed day and does not add a second midnight subscription")
            try check(source.contains("settings.followUpNotificationSettings")
                && source.contains("Text(l10n(\"Allow notifications in iPhone Settings\"))\n                            .fixedSize(horizontal: false, vertical: true)\n                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)")
                && source.contains("Text(l10n(\"Some reminders could not be scheduled. Reopen the app to retry.\"))\n                        .fixedSize(horizontal: false, vertical: true)\n                        .accessibilityIdentifier(\"settings.followUpSchedulingFailed\")"),
                "Denied notification settings and a partial reminder failure stay readable at large text")
            try check(source.contains("Text(l10n.format(\"Application date · {0}\", [l10n.civilDate(record.appliedOn)]))\n                    .font(.subheadline).fixedSize(horizontal: false, vertical: true)")
                && source.contains("Text(l10n(title)).font(.headline).fixedSize(horizontal: false, vertical: true)")
                && source.contains("Text(l10n(message)).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)")
                && source.contains("Text(l10n(recovery.buttonTitle))\n                            .fixedSize(horizontal: false, vertical: true)\n                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)"),
                "Follow-up dates, empty follow-up copy, and the recovery action stay readable at large text")
            try check(saved.contains("record.useKeptDraft")
                && saved.contains("model.recoverableRecordDraft(for: job)")
                && saved.contains("Text(l10n(\"Use this unfinished edit\"))")
                && !saved.contains("Button(l10n(\"Use this unfinished edit\"))"),
                "The record editor can restore a follow-up kept from a refused save, and its action wraps")
            let phoneData = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("AhmadCareer/NativeApplicationsViews.swift")
            let phone = try String(contentsOf: phoneData, encoding: .utf8)
            try check(phone.components(separatedBy: "Text(l10n(\"Use this unfinished edit\"))").count == 3
                && !phone.contains("Button(l10n(\"Use this unfinished edit\"))")
                && phone.contains("Text(l10n(\"Other recovered edit versions\")).font(.subheadline.weight(.semibold))\n                            .fixedSize(horizontal: false, vertical: true)"),
                "Phone data wraps the kept follow-up action in English and Arabic")
            scenarios += 1
        }
        // Local stage/date/note data is durable, canceled edits do nothing, and clearing applied is deliberate.
        do {
            var state = PhoneApplicationState(); state.jobs = [localJob]
            state.opportunityDraft.title = "Unrelated draft"
            let service = TestService(); let (store, folder, tokens) = try fixture(state, service: service)
            let context = store.recordEditContext(for: localJob)!
            var draft = PhoneRecordDraft(); draft.stage = .applied; draft.appliedOn = "2026-11-16"; draft.followUpOn = "2026-11-20"; draft.note = "Private follow-up note"
            draft.manualResumeName = "Manual-CV-A.pdf"
            let before = try Data(contentsOf: folder.appendingPathComponent("phone-draft.json"))
            let canceled = draft; _ = canceled
            let unchanged = try Data(contentsOf: folder.appendingPathComponent("phone-draft.json"))
            try check(before == unchanged && store.currentRecord(for: localJob) == nil, "Editing and canceling a value draft leaves the persisted record unchanged")
            try check(store.saveRecord(draft, context: context, now: now), "A local application record saves without an account")
            try check(store.isMarkedApplied(localJob) && store.attempts.isEmpty && service.calls.isEmpty, "A self-reported application creates no receipt or external request")
            let restored = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(restored.currentRecord(for: localJob)?.note == draft.note && restored.followUpDay(for: localJob) == "2026-11-20", "Private note and civil follow-up date survive a real disk reload")
            try check(restored.activeFollowUpDays == ["2026-11-20"], "A restored saved follow-up feeds the reminder schedule")
            let current = store.recordEditContext(for: localJob)!
            var moved = draft; moved.followUpOn = "2026-12-01"
            try check(store.saveRecord(moved, context: current, now: now), "A later edit can replace the saved follow-up day")
            var stranded = moved; stranded.followUpOn = "2026-12-25"
            try check(!store.saveRecord(stranded, context: context, now: now)
                && store.followUpDay(for: localJob) == "2026-12-01"
                && store.activeFollowUpDays == ["2026-12-01"]
                && store.restoredRecordDraft(for: current) == nil
                && store.recoverableRecordDraft(for: localJob)?.draft.followUpOn == "2026-12-25",
                "A changed record keeps the newer follow-up and holds the refused date for review")
            let latest = store.recordEditContext(for: localJob)!
            try check(store.discardRecordDraft(context: latest)
                && store.recoverableRecordDraft(for: localJob)?.draft.followUpOn == "2026-12-25"
                && store.followUpDay(for: localJob) == "2026-12-01"
                && store.activeFollowUpDays == ["2026-12-01"],
                "Discarding the current editor leaves the refused follow-up available and the saved day unchanged")
            var beside = draft
            beside.note = "Note typed beside the refused follow-up"
            try check(store.keepRecordDraft(beside, context: latest)
                && store.recoverableRecordDraft(for: localJob)?.draft.followUpOn == "2026-12-25"
                && store.followUpDay(for: localJob) == "2026-12-01"
                && store.activeFollowUpDays == ["2026-12-01"],
                "A later checkpoint keeps the refused follow-up available in the editor")
            try check(store.saveRecord(moved, context: latest, now: now)
                && store.recoverableRecordDraft(for: localJob)?.draft.followUpOn == "2026-12-25"
                && store.followUpDay(for: localJob) == "2026-12-01"
                && store.activeFollowUpDays == ["2026-12-01"],
                "Saving the current record leaves the refused follow-up available and the saved day unchanged")
            let kept = store.recoverableRecordDraft(for: localJob)!
            try check(store.useRecoveredRecordDraft(kept)
                && store.restoredRecordDraft(for: store.recordEditContext(for: localJob)!)?.followUpOn == "2026-12-25"
                && store.followUpDay(for: localJob) == "2026-12-01",
                "Choosing the kept edit returns its follow-up to the editor without scheduling it yet")
            try check(store.saveRecord(draft, context: store.recordEditContext(for: localJob)!, now: now)
                && store.followUpDay(for: localJob) == "2026-11-20"
                && store.activeFollowUpDays == ["2026-11-20"],
                "Saving the reviewed record restores the earlier follow-up day")
            let deliveredIDs = ["career.followup.2026-11-20", "career.followup.2026-11-19", "career.followup.bad",
                                "career.search.2026-11-19", "another.app.2026-11-19"]
            try check(store.dueFollowUpCount(on: "2026-11-19") == 0
                && store.dueFollowUpCount(on: "2026-11-20") == 1
                && store.dueFollowUpCount(on: "2026-11-21") == 1,
                "Siri counts this saved job when due or overdue, and omits future follow-ups")
            let activeReminders = FollowUpSchedule(enabled: true, days: restored.activeFollowUpDays + restored.activeFollowUpDays,
                                                   locale: Locale(identifier: "ar_SA"))
            try check(FollowUpSchedule.obsoleteDelivered(deliveredIDs, schedule: activeReminders, allowed: true)
                == ["career.followup.2026-11-19", "career.followup.bad"],
                "An overdue or shared active follow-up stays delivered; stale and malformed days leave, without touching other prefixes")
            try check(FollowUpSchedule.obsoleteDelivered(deliveredIDs,
                schedule: FollowUpSchedule(enabled: false, days: activeReminders.days, locale: activeReminders.locale), allowed: true)
                == Array(deliveredIDs.prefix(3)), "Opt-out clears only this app's delivered follow-ups")
            try check(FollowUpSchedule.obsoleteDelivered(deliveredIDs, schedule: activeReminders, allowed: false)
                == Array(deliveredIDs.prefix(3)), "Denied permission clears only this app's delivered follow-ups")
            let warmWatchID = UUID(uuidString: "00000000-0000-4000-8000-0000000000AA")!
            let replacementWatchID = UUID(uuidString: "00000000-0000-4000-8000-0000000000BB")!
            let oldSearchNotification = "career.search." + warmWatchID.uuidString + ".1733184000000"
            let newSearchNotification = "career.search." + replacementWatchID.uuidString + ".1733184000001"
            try check(CareerNotificationRoute.destination(for: oldSearchNotification, activeWatchID: warmWatchID) == .watchedSearch,
                "A warm notification opens its own current watched search")
            try check(CareerNotificationRoute.destination(for: oldSearchNotification, activeWatchID: replacementWatchID) == .none
                && CareerNotificationRoute.destination(for: newSearchNotification, activeWatchID: replacementWatchID) == .watchedSearch,
                "An old notification cannot open a replacement watched search")
            let restoredWatchID = UUID(uuidString: warmWatchID.uuidString)!
            try check(CareerNotificationRoute.destination(for: oldSearchNotification, activeWatchID: nil,
                    watchFileCanRestore: true) == .waitingForWatch
                && CareerNotificationRoute.destination(for: oldSearchNotification, activeWatchID: restoredWatchID) == .watchedSearch,
                "A cold tap stays pending until its matching watch restores, then routes normally")
            try check(CareerNotificationRoute.destination(for: oldSearchNotification, activeWatchID: nil) == .none
                && CareerNotificationRoute.destination(for: oldSearchNotification, activeWatchID: nil,
                    watchFileCanRestore: false) == .none
                && CareerNotificationRoute.destination(for: oldSearchNotification, activeWatchID: replacementWatchID,
                    watchFileCanRestore: true) == .none,
                "A deleted watch or a replacement ID cannot open the old notification")
            try check(CareerNotificationRoute.destination(for: oldSearchNotification + "extra", activeWatchID: restoredWatchID) == .none
                && CareerNotificationRoute.destination(for: "career.search." + warmWatchID.uuidString + ".", activeWatchID: restoredWatchID) == .none
                && CareerNotificationRoute.destination(for: "career.search." + warmWatchID.uuidString + ".", activeWatchID: nil,
                    watchFileCanRestore: true) == .none
                && CareerNotificationRoute.destination(for: "career.search.not-a-uuid.1733184000000", activeWatchID: nil,
                    watchFileCanRestore: true) == .none,
                "Only a complete numeric notification identifier can wait for or open its watch")
            try check(CareerNotificationRoute.destination(for: "career.followup.2026-11-20", activeWatchID: nil) == .savedFollowUp
                && CareerNotificationRoute.destination(for: "career.followup.2026-11-20", activeWatchID: replacementWatchID) == .savedFollowUp,
                "Follow-up routing is independent of the watched search on warm and cold launches")
            let zone = TimeZone(identifier: "America/New_York")!
            let beforeReminder = PhoneRecordDay.calendar(zone: zone).date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 8))!
            let dates = ["2026-03-07", "2026-03-08", "bad", "2026-03-08", "2026-03-09", "2026-03-10"]
            let plan = FollowUpSchedule.upcoming(dates, now: beforeReminder, zone: zone, limit: 2)
            try check(plan.map(\.id) == ["career.followup.2026-03-08", "career.followup.2026-03-09"]
                && plan.allSatisfy { $0.time.hour == 9 && $0.time.minute == 0 },
                "One 9 AM local reminder per due day, nearest first, across daylight saving")
            let riyadh = TimeZone(identifier: "Asia/Riyadh")!
            let saudiMorning = ISO8601DateFormatter().date(from: "2026-06-15T05:00:00Z")!
            let saudiReminders = FollowUpSchedule.upcoming(["2026-06-15", "2026-06-15"], now: saudiMorning, zone: riyadh, limit: 2)
            let time = saudiReminders.first?.time
            try check(saudiReminders.count == 1 && time?.calendar?.identifier == .gregorian
                && time?.year == 2026 && time?.month == 6 && time?.day == 15
                && time?.hour == 9 && time?.minute == 0 && time?.timeZone == nil
                && time?.calendar?.timeZone.identifier == TimeZone.autoupdatingCurrent.identifier,
                "The stored Saudi follow-up remains a Gregorian civil day at 9 AM in the current time zone")
            let cutoff = ISO8601DateFormatter().date(from: "2026-06-15T06:00:00Z")! // 9 AM in Riyadh
            let dueDate = ["2026-06-15"]
            try check(FollowUpSchedule.upcoming(dueDate, now: cutoff.addingTimeInterval(-1), zone: riyadh, limit: 50).count == 1
                && FollowUpSchedule.upcoming(dueDate, now: cutoff, zone: riyadh, limit: 50).isEmpty
                && FollowUpSchedule.upcoming(dueDate, now: cutoff.addingTimeInterval(1), zone: riyadh, limit: 50).isEmpty,
                "A Saudi follow-up is schedulable until its local 9 AM deadline")
            let later = FollowUpSchedule.upcoming(dates, now: beforeReminder.addingTimeInterval(3600), zone: zone, limit: 50)
            try check(later.map(\.id) == ["career.followup.2026-03-09", "career.followup.2026-03-10"]
                && FollowUpSchedule.upcoming(dates, now: beforeReminder, zone: zone, limit: -1).isEmpty,
                "Past due times and exhausted notification capacity never schedule")
            let openCenter = FollowUpSchedule.notificationCapacity(otherCount: 0, searchCount: 0)
            let reservedSearch = FollowUpSchedule.notificationCapacity(otherCount: 0, searchCount: 20)
            let fullCenter = FollowUpSchedule.notificationCapacity(otherCount: 60, searchCount: 0)
            try check(openCenter == 50 && reservedSearch == 44 && fullCenter == -6
                && FollowUpSchedule.reportsCapacityFailure(capacity: fullCenter, futureCount: later.count)
                && FollowUpSchedule.reportsCapacityFailure(capacity: reservedSearch, futureCount: 50)
                && !FollowUpSchedule.reportsCapacityFailure(capacity: fullCenter, futureCount: 0)
                && !FollowUpSchedule.reportsCapacityFailure(capacity: openCenter, futureCount: 50),
                "A notification center with less room than the future follow-ups reports that they could not be scheduled")
            try check(restored.currentRecord(for: localJob)?.manualResumeName == "Manual-CV-A.pdf", "An applied record retains its self-entered filename on reload")
            try check(restored.opportunityDraft.title == "Unrelated draft", "Saving an application record preserves an unrelated opportunity draft")
            var closed = draft; closed.stage = .closed
            try check(store.saveRecord(closed, context: store.recordEditContext(for: localJob)!, now: now) && store.isMarkedApplied(localJob)
                && store.hasPriorApplicationOrMarked(url: localJob["url"]!.string!),
                "Current-search batching excludes an opportunity already marked applied, including after it closes")
            try check(store.followUpDay(for: localJob) == nil && store.activeFollowUpDays.isEmpty && store.dueFollowUpCount(on: "2026-12-04") == 0, "Closed records do not appear as active follow-ups")
            try check(FollowUpSchedule.obsoleteDelivered(deliveredIDs,
                schedule: FollowUpSchedule(enabled: true, days: store.activeFollowUpDays, locale: activeReminders.locale), allowed: true)
                == Array(deliveredIDs.prefix(3)), "A closed last owner removes its delivered day on reconciliation")
            var saved = closed; saved.stage = .saved
            let correctionContext = store.recordEditContext(for: localJob)!
            let beforeCorrection = try Data(contentsOf: folder.appendingPathComponent("phone-draft.json"))
            try check(!store.saveRecord(saved, context: correctionContext, now: now), "Saved cannot clear an applied mark without explicit confirmation")
            let afterCanceledCorrection = try Data(contentsOf: folder.appendingPathComponent("phone-draft.json"))
            try check(beforeCorrection == afterCanceledCorrection, "Canceling the not-applied correction keeps every persisted field unchanged")
            try check(store.saveRecord(saved, context: correctionContext, confirmNotApplied: true, now: now) && !store.isMarkedApplied(localJob)
                && !store.hasPriorApplicationOrMarked(url: localJob["url"]!.string!),
                "An explicit not-applied correction clears the current-search local duplicate mark")
            try check(!store.saveRecord(draft, context: context, now: now), "An earlier editor revision cannot overwrite a newer saved record")
            scenarios += 1
        }
        // Current-search selection uses the same identity as review and receipts.
        do {
            func job(_ id: String, _ url: String) -> [String: ApplicationValue] {
                ["id": .string(id), "url": .string(url), "title": .string("Synthetic role"), "company": .string("Fixture")]
            }
            let rejectedURL = "https://jobs.example/rejected"
            let sentURL = "https://jobs.example/sent"
            let omittedCountURL = "https://jobs.example/omitted-count"
            let linkedURL = "https://jobs.example/linked-only"
            let nestedURL = "https://jobs.example/nested"
            let swappedURL = "https://jobs.example/swapped-link"
            let swappedSavedURL = "https://jobs.example/swapped-saved"
            let conflictingTop = "https://jobs.example/conflicting-top"
            let conflictingNested = "https://jobs.example/conflicting-nested"
            let otherURL = "https://jobs.example/other"
            let jobs = [job("job-rejected", rejectedURL), job("job-sent", sentURL), job("job-omitted", omittedCountURL),
                        job("job-linked", linkedURL), job("job-nested", nestedURL), job("job-swapped", swappedSavedURL)]
            let attempts: [[String: ApplicationValue]] = [
                ["id": .string("attempt-rejected"), "state": .string("rejected"), "url": .string(rejectedURL), "jobId": .string("job-rejected")],
                ["id": .string("attempt-sent"), "state": .string("cancelled"), "url": .string(sentURL), "jobId": .string("job-sent"),
                 "dispatchCount": .number(1), "dispatchedAt": .string("2026-12-01T00:00:00Z")],
                ["id": .string("attempt-omitted-count"), "state": .string("cancelled"), "url": .string(omittedCountURL), "jobId": .string("job-omitted")],
                ["id": .string("attempt-linked"), "state": .string("rejected"), "jobId": .string("job-linked")],
                ["id": .string("attempt-nested"), "state": .string("cancelled"), "job": .object(["url": .string(nestedURL)]), "dispatchCount": .number(1)],
                ["id": .string("attempt-crossed"), "state": .string("rejected"), "url": .string(conflictingTop),
                 "job": .object(["url": .string(conflictingNested)])],
                ["id": .string("attempt-swapped"), "state": .string("rejected"), "url": .string(swappedURL), "jobId": .string("job-swapped")],
                ["id": .string("attempt-unknown"), "state": .string("rejected"), "jobId": .string("missing-job")]
            ]
            let service = TestService()
            service.handle = { _ in self.workspace(3, jobs: jobs, attempts: attempts) }
            let (store, _, _) = try fixture(try initial(), service: service)
            let loaded = await store.refresh()
            try check(loaded, "The prior-attempt fixture loads through the workspace parser")
            try check(store.hasPriorApplicationOrMarked(url: rejectedURL), "A rejected receipt keeps that posting out of the next batch")
            try check(store.hasPriorApplicationOrMarked(url: sentURL), "A cancellation that already sent keeps that posting out of the next batch")
            try check(store.hasPriorApplicationOrMarked(url: omittedCountURL), "A cancellation with no dispatch count still keeps that posting out of the next batch")
            try check(store.hasPriorApplicationOrMarked(url: linkedURL), "A receipt that names the saved job still blocks that posting when its own URL is absent")
            try check(store.hasPriorApplicationOrMarked(url: nestedURL), "A receipt URL nested on the job still blocks that posting")
            try check(store.hasPriorApplicationOrMarked(url: swappedURL) && store.hasPriorApplicationOrMarked(url: swappedSavedURL),
                      "A receipt whose link contradicts its saved job blocks both postings")
            try check(store.hasPriorApplicationOrMarked(url: conflictingTop) && store.hasPriorApplicationOrMarked(url: conflictingNested),
                      "Both posting links in an ambiguous service record are excluded from the next automatic batch")
            try check(store.applicationHistoryIdentities == Set([rejectedURL, sentURL, omittedCountURL, linkedURL, nestedURL].map(MobileApplicationPolicy.jobIdentity)),
                      "Search review attributes only matching receipts to a result, including supported and employer-site jobs")
            try check(!store.hasPriorApplicationOrMarked(url: otherURL), "An unrelated posting is not blocked by another job's receipt")
            try check(!service.calls.contains { ["prepare", "submit", "advance", "stop"].contains($0.route) },
                      "Recognizing a prior attempt does not prepare or send an application")
            scenarios += 1
        }
        // Parse malformed historical evidence through the same typed workspace boundary as a service read.
        do {
            let fields = ["dispatchedAt", "confirmedAt", "applicationId"]
            let jobs = (0..<fields.count + 2).map { index -> [String: ApplicationValue] in
                ["id": .string("job-\(index)"), "url": .string("https://jobs.example/receipt-\(index)"),
                 "title": .string("Synthetic role"), "company": .string("Fixture")]
            }
            var attempts = fields.enumerated().map { index, field -> [String: ApplicationValue] in
                ["id": .string("attempt-\(index)"), "jobId": .string("job-\(index)"),
                 "url": jobs[index]["url"]!, "planId": .string("plan-\(index)"),
                 "state": .string("cancelled"), "dispatchCount": .number(0),
                 "error": .object(["message": .string(MobileApplicationPolicy.stoppedBeforeSendMessage)]),
                 field: .object(["unexpected": .string("value")])]
            }
            attempts.append(["id": .string("attempt-3"), "jobId": .string("job-3"), "url": jobs[3]["url"]!,
                             "planId": .string("plan-3"), "state": .string("cancelled"),
                             "dispatchCount": .number(0), "dispatchedAt": .null,
                             "error": .object(["message": .string(MobileApplicationPolicy.stoppedBeforeSendMessage)])])
            attempts.append(["id": .string("attempt-4"), "jobId": .string("job-4"), "url": jobs[4]["url"]!,
                             "planId": .string("plan-4"), "state": .string("cancelled"),
                             "dispatchCount": .number(0), "applicationId": .string("projected-legacy-id"),
                             "_careerHistoricalApplicationId": .bool(true)])
            let wire = try JSONEncoder().encode(workspace(3, jobs: jobs, attempts: attempts))
            let parsed = try JSONDecoder().decode([String: ApplicationValue].self, from: wire)
            let parsedRows = parsed["attempts"]?.array.map(\.object) ?? []
            try check(parsedRows.count == attempts.count && fields.enumerated().allSatisfy { index, field in
                parsedRows[index][field] == .object(["unexpected": .string("value")])
            }, "The actual JSON decoder preserves malformed receipt fields as objects")
            let service = TestService(); service.handle = { _ in parsed }
            let (store, _, _) = try fixture(initial(), service: service)
            let loaded = await store.refresh()
            try check(loaded && store.displayAttempts.count == attempts.count,
                      "The synthetic service workspace reaches the normal phone receipt projection")
            try check(store.displayUncertainApplicationCount == fields.count
                      && store.displayConfirmedApplicationCount == 0,
                      "Malformed receipt evidence appears as uncertain and never inflates confirmed activity")
            for index in jobs.indices {
                let url = jobs[index]["url"]!.string!
                let row = store.displayAttempts.first { $0["id"]?.string == "attempt-\(index)" }!
                let settled = ApplicationPostingIdentity.everyAcceptedPostingSettled(
                    accepted: [MobileApplicationPolicy.jobIdentity(url)], receipts: store.attempts,
                    jobs: store.jobs, planIDs: ["plan-\(index)"])
                try check(store.hasPriorApplicationOrMarked(url: url)
                          && (index < fields.count
                              ? MobileApplicationPolicy.displayState(row) == "uncertain"
                                && !MobileApplicationPolicy.stoppedBeforeSend(row)
                                && !MobileApplicationPolicy.showsRenderedReason(row, renderedReason: MobileApplicationPolicy.stoppedBeforeSendMessage)
                                && !settled
                              : MobileApplicationPolicy.displayState(row) == "cancelled"
                                && MobileApplicationPolicy.stoppedBeforeSend(row)
                                && (index != fields.count || MobileApplicationPolicy.showsRenderedReason(row, renderedReason: MobileApplicationPolicy.stoppedBeforeSendMessage))
                                && settled),
                          "Malformed evidence holds the posting; valid zero-dispatch and historical stops retain their rule")
            }
            try check(service.calls.allSatisfy { $0.route == "workspace" && $0.method == "GET" },
                      "Reading malformed receipt evidence never prepares, stops, advances or sends")
            scenarios += 1
        }
        // Putting the follow-up editor back on the saved day drops that revision's checkpoint.
        do {
            var state = PhoneApplicationState(); state.jobs = [localJob]
            let service = TestService(); let (store, folder, tokens) = try fixture(state, service: service)
            let created = store.recordEditContext(for: localJob)!
            var saved = PhoneRecordDraft(); saved.followUpOn = "2026-12-20"; saved.note = "Synthetic follow-up"
            try check(store.saveRecord(saved, context: created, now: now), "A dated follow-up exists before an editor revert")
            let current = store.recordEditContext(for: localJob)!
            var moved = saved; moved.followUpOn = "2026-12-25"
            var movedAgain = saved; movedAgain.followUpOn = "2026-12-26"
            try check(store.keepRecordDraft(moved, context: current) && store.keepRecordDraft(movedAgain, context: current), "Two unfinished follow-up edits checkpoint before the editor returns to the saved day")
            try check(store.unfinishedRecordDrafts.map(\.draft.followUpOn) == ["2026-12-26"]
                      && store.recoveredRecordDrafts.map(\.draft.followUpOn) == ["2026-12-25"],
                      "The newer unfinished follow-up is current and the previous one is retained")
            try check(store.releaseUnchangedRecordDraft(context: current)
                      && store.unfinishedRecordDrafts.isEmpty && store.recoveredRecordDrafts.isEmpty
                      && store.followUpDay(for: localJob) == "2026-12-20",
                      "Returning to the saved day drops both checkpoints for that revision without changing the schedule")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(reopened.restoredRecordDraft(for: reopened.recordEditContext(for: localJob)!) == nil
                      && reopened.activeFollowUpDays == ["2026-12-20"],
                      "The reverted follow-up stays unsaved after relaunch")
            let latest = store.recordEditContext(for: localJob)!
            var refused = saved; refused.followUpOn = "2026-12-30"
            try check(!store.saveRecord(refused, context: created, now: now)
                      && store.releaseUnchangedRecordDraft(context: latest)
                      && store.restoredRecordDraft(for: created)?.followUpOn == "2026-12-30"
                      && store.restoredRecordDraft(for: latest) == nil
                      && store.followUpDay(for: localJob) == "2026-12-20",
                      "Clearing the current editor revision leaves a refused follow-up from the older revision")
            let views = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("AhmadCareer/NativeCareerViews.swift")
            let source = try String(contentsOf: views, encoding: .utf8)
            try check(source.contains("model.releaseUnchangedRecordDraft(context: context)")
                      && source.contains(".onChange(of: changed)") && source.contains("else if needsRevertCleanup"),
                      "The record editor drops a follow-up checkpoint when the open draft matches the saved record")
            scenarios += 1
        }
        // Bad dates/notes and unreadable future record formats never overwrite existing phone data.
        do {
            var state = PhoneApplicationState(); state.jobs = [localJob]
            let service = TestService(); let (store, folder, tokens) = try fixture(state, service: service)
            let context = store.recordEditContext(for: localJob)!
            for bad in ["2026-02-30", "2026-11-19"] {
                var draft = PhoneRecordDraft(); draft.appliedOn = bad
                try check(!store.saveRecord(draft, context: context, now: now), "Impossible and newly future application dates cannot save")
            }
            var badNote = PhoneRecordDraft(); badNote.note = String(repeating: "x", count: 2_001)
            try check(!store.saveRecord(badNote, context: context, now: now), "An oversized private note is kept in the editor, not written to storage")
            var data = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("phone-draft.json"))) as! [String: Any]
            data["applicationRecordSchema"] = 2
            let future = try JSONSerialization.data(withJSONObject: data)
            try future.write(to: folder.appendingPathComponent("phone-draft.json"))
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(!reopened.keepOpportunityDraft(PhoneOpportunityDraft(url: publicURL)), "A future private-record schema blocks overwrite rather than resetting the workspace")
            let kept = try Data(contentsOf: folder.appendingPathComponent("phone-draft.json"))
            try check(kept == future, "Future-format phone data remains byte-for-byte intact")
            scenarios += 1
        }
        // Removing a bookmark is distinct from deleting useful private application history.
        do {
            var state = PhoneApplicationState(); state.jobs = [localJob]
            let service = TestService(); let (store, folder, _) = try fixture(state, service: service)
            let path = folder.appendingPathComponent("phone-draft.json"), context = store.recordEditContext(for: localJob)!
            let originalBytes = try Data(contentsOf: path)
            try FileManager.default.removeItem(at: path); try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false)
            var draft = PhoneRecordDraft(); draft.note = "Do not lose this value draft"
            try check(!store.saveRecord(draft, context: context, now: now) && store.currentRecord(for: localJob) == nil,
                      "A real atomic-file write failure leaves the live saved record unchanged")
            try FileManager.default.removeItem(at: path); try originalBytes.write(to: path)
            try check(store.saveRecord(draft, context: context, now: now) && store.currentRecord(for: localJob)?.note == draft.note,
                      "The same editor value remains saveable after a recoverable storage failure")
            scenarios += 1
        }
        do {
            var state = PhoneApplicationState(); state.jobs = [localJob]
            state.opportunityDraft.title = "Keep this separate draft"
            let service = TestService(); let (store, folder, _) = try fixture(state, service: service)
            var draft = PhoneRecordDraft(); draft.stage = .interview; draft.note = "Interview preparation"
            try check(store.saveRecord(draft, context: store.recordEditContext(for: localJob)!, now: now), "A meaningful private record exists before bookmark removal")
            store.selected = ["local-record-job"]; store.answers["local-record-job"] = ["comments": .string("Unsent answer")]
            let captured = store.removalContext("local-record-job")!
            let before = try Data(contentsOf: folder.appendingPathComponent("phone-draft.json"))
            try check(captured.keepsRecord && store.jobs.count == 1 && store.selected.count == 1, "Removal confirmation captures the role while leaving selection and storage untouched")
            let afterCancel = try Data(contentsOf: folder.appendingPathComponent("phone-draft.json"))
            try check(before == afterCancel, "Canceling removal changes no file")
            try check(store.removeLocalJob(captured) && store.jobs.isEmpty && store.selected.isEmpty && store.answers.isEmpty, "Confirm removes only the captured local bookmark and its unsent selection")
            let retained = store.savedOpportunities.first!
            try check(retained["recordOnly"] == .bool(true) && store.currentRecord(for: retained)?.note == "Interview preparation", "A meaningful private record remains visible after the bookmark is removed")
            try check(store.opportunityDraft.title == "Keep this separate draft" && service.calls.isEmpty, "Bookmark removal does not touch other drafts or a service")
            scenarios += 1
        }
        // A removed bookmark is not needed to associate an unpaired record with a connected workspace.
        do {
            var state = PhoneApplicationState(); state.jobs = [localJob]
            var local = PhoneOpportunityRecord(scope: PhoneRecordScope(), job: PhoneRecordJob(localJob))
            local.stage = .applied; local.appliedElsewhere = true; local.note = "Orphan phone note"; local.followUpOn = "2026-11-20"
            var earlier = local; earlier.id = UUID().uuidString; earlier.archived = true; earlier.note = "Earlier orphan note"
            let destinationScope = try initial().recordScope
            var existing = PhoneOpportunityRecord(scope: destinationScope, job: PhoneRecordJob(localJob)); existing.note = "Existing account note"
            state.applicationRecords = [local, earlier, existing]
            var remoteJob = localJob; remoteJob["id"] = .string("existing-remote-role"); remoteJob.removeValue(forKey: "localOnly")
            let first = TestService(), second = TestService(); var destination = first
            first.handle = { call in
                if call.route == "session" { return ["ok": .bool(true), "sessionToken": .string("first-token"), "workspaceId": .string("workspace-a"), "profile": .object(self.server(3))] }
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                return self.workspace(3, jobs: [remoteJob])
            }
            second.handle = { call in
                if call.route == "session" { return ["ok": .bool(true), "sessionToken": .string("second-token"), "workspaceId": .string("workspace-b"), "profile": .object(self.server(3))] }
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                return self.workspace(3, jobs: [remoteJob], workspace: "workspace-b")
            }
            let (store, folder, _) = try fixture(state, service: first, factory: { _, token in destination.token = token; return destination })
            try check(store.removeLocalJob(store.removalContext("local-record-job")!), "The original local bookmark can be deliberately removed while keeping its record")
            let orphanID = "record-" + local.id
            try check(store.recordAdoptionContext(for: store.savedOpportunity(orphanID)!) == nil, "An unpaired record cannot be associated before a workspace is connected")
            let paired = await store.connect(address: first.origin.absoluteString, code: "PAIR")
            let orphan = store.savedOpportunity(orphanID)!
            let captured = store.recordAdoptionContext(for: orphan)!
            let path = folder.appendingPathComponent("phone-draft.json"), beforeCancel = try Data(contentsOf: path)
            try check(paired && store.currentRecord(for: orphan)?.note == local.note && !store.isMarkedApplied(remoteJob),
                      "Pairing preserves the separate orphan record even when the service already has its job")
            let afterCancel = try Data(contentsOf: path)
            try check(beforeCancel == afterCancel, "Keeping a private record separate cancels association without changing any saved data")
            var edited = PhoneRecordDraft(store.currentRecord(for: orphan)); edited.note = "Updated orphan phone note"
            try check(store.saveRecord(edited, context: store.recordEditContext(for: orphan)!, now: now), "An orphan record remains editable before association")
            try check(!store.adoptUnpairedRecord(captured), "A confirmation captured before a record edit cannot associate stale versions")
            let current = store.recordAdoptionContext(for: orphan)!, calls = first.calls.count
            try check(store.adoptUnpairedRecord(current), "Explicit confirmation associates an orphan record without importing or recreating its bookmark")
            let stored = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: path))
            try check(stored.jobs.isEmpty && stored.applicationRecords.count == 3
                && stored.applicationRecords.allSatisfy({ $0.scope == destinationScope }),
                      "The removed bookmark stays removed and every active/archived record belongs to the exact chosen workspace")
            try check(store.recordVersions(for: remoteJob).count == 3 && store.recordEditContext(for: remoteJob) == nil
                && store.isMarkedApplied(remoteJob) && Set(store.recordVersions(for: remoteJob).map(\.note)) == Set([edited.note, earlier.note, existing.note]),
                      "Colliding notes and historical versions are retained for explicit comparison while their applied marks remain protected")
            try check(first.calls.count == calls, "Private record association uploads no note, job, profile, approval or application request")
            destination = second; let switched = await store.connect(address: second.origin.absoluteString, code: "PAIR-B")
            try check(switched && store.recordVersions(for: remoteJob).isEmpty && !store.adoptUnpairedRecord(current),
                      "A different account at the same origin cannot inherit the orphan notes or reuse the previous confirmation")
            destination = first; let returned = await store.connect(address: first.origin.absoluteString, code: "PAIR-A")
            try check(returned && store.recordVersions(for: remoteJob).count == 3 && store.isMarkedApplied(remoteJob),
                      "Returning to the chosen workspace restores all associated orphan record versions")
            scenarios += 1
        }
        // Association and job import cannot change an applied mark under an already approved queue.
        do {
            var state = try initial()
            var record = PhoneOpportunityRecord(scope: PhoneRecordScope(), job: PhoneRecordJob(localJob))
            record.stage = .applied; record.appliedElsewhere = true; record.note = "Keep this removed-link note"
            state.applicationRecords = [record]; state.opportunityDraft.title = "Keep this other pending job draft"
            var approved = review("orphan-approved", approved: true, itemState: "ready")
            var item = approved["items"]!.array[0].object; item["jobId"] = .string("approved-job"); item["job"] = .object(localJob)
            approved["items"] = .array([.object(item)])
            let service = TestService(); var active = true
            service.handle = { call in
                if call.route == "stop" { active = false; return ["ok": .bool(true)] }
                return self.workspace(3, plans: active ? [approved] : [], active: active ? ["orphan-approved"] : [])
            }
            let (store, folder, tokens) = try fixture(state, service: service)
            await store.refresh(); let orphan = store.savedOpportunity("record-" + record.id)!
            let captured = store.recordAdoptionContext(for: orphan)!, path = folder.appendingPathComponent("phone-draft.json")
            let before = try Data(contentsOf: path)
            try check(!store.adoptUnpairedRecord(captured), "A matching approved queue must be stopped before an orphan applied mark can join the account")
            let blockedAdd = await store.addJob(url: publicURL, title: "Product designer", company: "Example employer", location: "", country: "")
            let after = try Data(contentsOf: path)
            try check(!blockedAdd && before == after && service.calls.allSatisfy({ $0.method == "GET" }),
                      "The normal job-import path is also blocked before network or bookmark changes; all orphan data stays intact")
            var note = PhoneRecordDraft(store.currentRecord(for: orphan)); note.note = "Updated private preparation"
            try check(store.saveRecord(note, context: store.recordEditContext(for: orphan)!, now: now),
                      "Editing notes without changing the applied flag remains available during the approved queue")
            await store.stop()
            let calls = service.calls.count
            try check(store.activePlanIDs.isEmpty && store.adoptUnpairedRecord(store.recordAdoptionContext(for: orphan)!),
                      "After explicit Stop is confirmed, the record can join the connected workspace")
            let stored = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: path))
            try check(stored.jobs.isEmpty && stored.applicationRecords.first?.note == note.note
                && stored.applicationRecords.first?.scope == stored.recordScope && service.calls.count == calls,
                      "Association after Stop preserves a record-only role and never recreates the removed bookmark")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            let retained = reopened.savedOpportunity("record-" + record.id)!
            try check(retained["recordOnly"]?.bool == true && reopened.isMarkedApplied(retained)
                && reopened.currentRecord(for: retained)?.note == note.note, "Associated record-only history and duplicate protection survive relaunch")
            scenarios += 1
        }
        // Restored manual evidence must also guard continuation without requiring a new record edit.
        do {
            var state = try initial(); state.jobs = [localJob]
            var record = PhoneOpportunityRecord(scope: state.recordScope, job: PhoneRecordJob(localJob))
            record.stage = .applied; record.appliedElsewhere = true; record.note = "Already applied before restoring this phone"
            state.applicationRecords = [record]
            var approved = review("restored-record-queue", approved: true)
            var item = approved["items"]!.array[0].object; item["jobId"] = localJob["id"]; item["job"] = .object(localJob)
            approved["items"] = .array([.object(item)])
            let service = TestService(); var target = approved
            service.handle = { call in
                if call.route == "advance" { return ["ok": .bool(true)] }
                return self.workspace(3, plans: [target], active: ["restored-record-queue"], continuation: .string("client"))
            }
            let (store, _, _) = try fixture(state, service: service)
            await store.pollApprovedApplications()
            try check(!service.calls.contains(where: { $0.route == "advance" || $0.route == "stop" })
                && store.activePlanIDs == ["restored-record-queue"], "Restored applied evidence blocks continuation without pretending the server queue was stopped")
            item["jobId"] = .string("unknown-job"); item["job"] = .object(["title": .string("Unknown target"), "company": .string("Fixture")])
            target["items"] = .array([.object(item)]); await store.pollApprovedApplications()
            try check(!service.calls.contains(where: { $0.route == "advance" }), "Unknown active targets fail closed when the phone has manual applied evidence")
            var other = localJob; other["id"] = .string("another-job"); other["url"] = .string("https://careers.example.com/roles/another-role")
            item["jobId"] = other["id"]; item["job"] = .object(other); target["items"] = .array([.object(item)])
            await store.pollApprovedApplications()
            try check(service.calls.filter { $0.route == "advance" }.count == 1
                && !service.calls.contains(where: { $0.route == "stop" || $0.route == "submit" }), "A known unrelated approved plan remains eligible without a false stop or new approval")
            scenarios += 1
        }
        // A first pairing alone does not move records; explicit import does, and other accounts do not inherit them.
        do {
            let localID = "local-record-job", remoteID = "service-record-job"
            var state = PhoneApplicationState(); state.jobs = [localJob]
            var record = PhoneOpportunityRecord(scope: PhoneRecordScope(), job: PhoneRecordJob(localJob)); record.stage = .applied; record.appliedElsewhere = true; record.note = "Private local applicant note"
            record.manualResumeName = "Private-CV-A.pdf"
            state.applicationRecords = [record]
            var remoteJob = localJob; remoteJob["id"] = .string(remoteID); remoteJob.removeValue(forKey: "localOnly")
            let first = TestService(), second = TestService(); var destination = first, imported = false
            var blocked = review("manual-record-review", itemState: "blocked")
            var item = blocked["items"]!.array[0].object; item["jobId"] = .string(remoteID); item["job"] = .object(remoteJob); blocked["items"] = .array([.object(item)])
            first.handle = { call in
                if call.route == "session" { return ["ok": .bool(true), "sessionToken": .string("first-token"), "workspaceId": .string("workspace-a"), "profile": .object(self.server(3))] }
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                if call.route == "jobs" { imported = true; return ["ok": .bool(true), "job": .object(remoteJob)] }
                if call.route == "prepare" { return ["ok": .bool(true), "plan": .object(blocked)] }
                return self.workspace(3, jobs: imported ? [remoteJob] : [], plans: imported ? [blocked] : [])
            }
            second.handle = { call in
                if call.route == "session" { return ["ok": .bool(true), "sessionToken": .string("second-token"), "workspaceId": .string("workspace-b"), "profile": .object(self.server(3))] }
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                return self.workspace(3, jobs: [remoteJob], workspace: "workspace-b")
            }
            let (store, folder, _) = try fixture(state, service: first, factory: { _, token in destination.token = token; return destination })
            let beforePairRemoval = store.removalContext(localID)!
            let paired = await store.connect(address: first.origin.absoluteString, code: "PAIR")
            let afterPair = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
            try check(paired && afterPair.applicationRecords[0].scope.isLocal, "Pairing never silently assigns an unpaired private record to an account")
            try check(!store.removeLocalJob(beforePairRemoval) && store.jobs.isEmpty, "A removal captured before a connection change cannot touch the separately archived unpaired link")
            try check(store.importUnpairedDraft(context: store.workspaceActionContext), "A separate explicit choice copies the unpaired link and record into this workspace")
            store.selected = Set(store.jobs.compactMap { $0["id"]?.string }); await store.prepare()
            let request = first.calls.first(where: { $0.route == "prepare" })!
            try check(request.body?["manualAppliedJobIds"]?.array == [.string(remoteID)], "Explicit local-to-service import maps the durable manual mark to the actual service job ID")
            let serializedBody = String(data: try JSONEncoder().encode(request.body), encoding: .utf8)!
            try check(!serializedBody.contains(record.note) && !serializedBody.contains("followUp") && !serializedBody.contains("appliedOn"), "Only duplicate-prevention IDs leave the phone; private record contents stay local")
            try check(!serializedBody.contains("manualResumeName") && !serializedBody.contains(record.manualResumeName!), "The self-entered filename never becomes employer payload or an attachment")
            let afterImport = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
            try check(afterImport.applicationRecords.contains(where: { $0.scope.workspaceID == "workspace-a" && $0.note == record.note })
                && afterImport.applicationRecords.contains(where: { $0.scope.isLocal && $0.note == record.note }) && store.isMarkedApplied(remoteJob),
                      "Explicit import keeps a protected account copy and preserves the separate unpaired original")
            let oldEditor = store.recordEditContext(for: remoteJob)!
            destination = second; let switched = await store.connect(address: second.origin.absoluteString, code: "PAIR-B")
            try check(switched && !store.isMarkedApplied(remoteJob) && store.currentRecord(for: remoteJob) == nil, "Another workspace at the same origin cannot see or use the first account's record")
            try check(!store.saveRecord(PhoneRecordDraft(record), context: oldEditor, now: now), "An editor from the previous workspace cannot write after an account switch")
            destination = first; let returned = await store.connect(address: first.origin.absoluteString, code: "PAIR-A")
            try check(returned && store.currentRecord(for: remoteJob)?.note == record.note && store.isMarkedApplied(remoteJob), "Returning to the original workspace restores its private record without re-creating it")
            try check(store.currentRecord(for: remoteJob)?.manualResumeName == "Private-CV-A.pdf", "The private filename returns only with its original record scope")
            scenarios += 1
        }
        // The same posting can already have a workspace note. Linking must not replace either saved note.
        do {
            let tracked = publicURL + "?utm_source=phone&b=2&a=1"
            let ordered = publicURL + "?a=1&b=2&lever-source=board"
            let serviceURL = publicURL + "?fbclid=synthetic&b=2&a=1"
            try check(MobileApplicationPolicy.savedPresentationIdentity(tracked) == MobileApplicationPolicy.savedPresentationIdentity(ordered)
                && MobileApplicationPolicy.savedPresentationIdentity(ordered) == MobileApplicationPolicy.savedPresentationIdentity(serviceURL),
                "Tracking parameters and query order are the same posting")
            var phoneJob = localJob; phoneJob["url"] = .string(tracked)
            var workspaceJob = localJob; workspaceJob["id"] = .string("workspace-copy"); workspaceJob["url"] = .string(ordered); workspaceJob.removeValue(forKey: "localOnly")
            var otherJob = localJob; otherJob["id"] = .string("other-posting"); otherJob["url"] = .string("https://careers.example.com/roles/another-role")
            var state = PhoneApplicationState(); state.jobs = [phoneJob]
            var local = PhoneOpportunityRecord(scope: PhoneRecordScope(), job: PhoneRecordJob(phoneJob))
            local.stage = .interview; local.appliedElsewhere = true; local.note = "Local interview note"; local.followUpOn = "2026-12-20"
            let destinationScope = PhoneRecordScope(origin: "https://first.example", workspaceID: "workspace-a")
            var existing = PhoneOpportunityRecord(scope: destinationScope, job: PhoneRecordJob(workspaceJob))
            existing.stage = .offer; existing.appliedElsewhere = true; existing.note = "Workspace offer note"; existing.followUpOn = "2026-12-01"
            var unrelated = PhoneOpportunityRecord(scope: PhoneRecordScope(), job: PhoneRecordJob(otherJob)); unrelated.note = "Other posting note"
            state.applicationRecords = [local, existing, unrelated]
            var unfinished = PhoneRecordDraft(); unfinished.note = "Unfinished local edit"; unfinished.stage = .interview
            var unrelatedDraft = PhoneRecordDraft(); unrelatedDraft.note = "Different posting draft"
            state.recordDrafts = [
                PhoneRecordDraftCheckpoint(scope: PhoneRecordScope(), identity: local.identity, job: local.job, recordID: local.id, revision: local.revision, draft: unfinished),
                PhoneRecordDraftCheckpoint(scope: PhoneRecordScope(), identity: unrelated.identity, job: unrelated.job, recordID: unrelated.id, revision: unrelated.revision, draft: unrelatedDraft)
            ]
            var serviceJob = workspaceJob; serviceJob["id"] = .string("service-designer"); serviceJob["url"] = .string(serviceURL)
            let service = TestService()
            service.handle = { call in
                if call.route == "session" { return ["ok": .bool(true), "sessionToken": .string("linked-token"), "workspaceId": .string("workspace-a"), "profile": .object(self.server(3))] }
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                return self.workspace(3, jobs: [serviceJob])
            }
            let (store, folder, _) = try fixture(state, service: service)
            let linked = await store.connect(address: service.origin.absoluteString, code: "PAIR")
            let serviceRow = store.savedOpportunities.first { $0["id"]?.string == "service-designer" }!
            let localRow = store.savedOpportunities.first { $0["id"]?.string == "record-" + local.id }!
            try check(linked && store.currentRecord(for: serviceRow)?.note == existing.note && store.currentRecord(for: serviceRow)?.stage == .offer
                && store.currentRecord(for: localRow)?.note == local.note && store.currentRecord(for: localRow)?.stage == .interview,
                "Connecting and its refresh keep both saved notes and stages for one posting")
            try check(store.savedDetailOpportunity(id: "local-record-job", rememberedIdentity: local.identity) == nil,
                "An open phone bookmark does not switch to the workspace note while both records remain")
            let bookmark = store.savedBookmark(for: serviceURL)
            guard let bookmark, let key = store.savedComparisonKey(for: bookmark),
                  let localRowID = localRow["id"]?.string else {
                throw MobileApplicationError(message: "The scoped saved bookmark fixtures need both row identities")
            }
            try check(key.rowID == "service-designer" && key.recordScope == destinationScope
                && store.savedDetailOpportunity(id: localRowID, rememberedIdentity: key.identity, rememberedOwner: key.owner,
                                                rememberedRecordScope: key.recordScope)?["id"]?.string == key.rowID,
                "A stale row identifier binds to the exact posting in the captured workspace rather than the other person's same-link record")
            try check(store.savedDetailOpportunity(id: key.rowID, rememberedIdentity: unrelated.identity, rememberedOwner: key.owner,
                                                   rememberedRecordScope: key.recordScope) == nil,
                "A reused row identifier never opens another posting")
            try check(store.savedDetailOpportunity(id: key.rowID, rememberedIdentity: unrelated.identity,
                                                   rememberedOwner: key.owner)?["id"]?.string == key.rowID,
                "A list-opened detail still follows its selected row when a refresh changes that row's link")
            var edited = PhoneRecordDraft(store.currentRecord(for: serviceRow)); edited.note = "Saved only on the workspace row"
            try check(store.saveRecord(edited, context: store.recordEditContext(for: serviceRow)!, now: now)
                && store.currentRecord(for: serviceRow)?.note == edited.note
                && store.currentRecord(for: localRow)?.note == local.note && store.currentRecord(for: localRow)?.stage == .interview,
                "Saving the workspace record does not replace the separate phone note")
            let refreshed = await store.refresh()
            try check(refreshed && store.currentRecord(for: serviceRow)?.note == edited.note && store.currentRecord(for: localRow)?.note == local.note,
                "A later refresh still leaves both saved notes in place")
            let phoneEditor = store.recordEditContext(for: localRow)!
            try check(store.unfinishedRecordDrafts.isEmpty && store.restoredRecordDraft(for: phoneEditor)?.note == unfinished.note,
                "Before association, the unfinished phone edit is recovered from its own row rather than the workspace note")
            let adopted = store.adoptUnpairedRecord(store.recordAdoptionContext(for: localRow)!)
            let shared = store.savedOpportunities.first { $0["id"]?.string == "service-designer" }!
            let notes = Set(store.recordVersions(for: shared).map { "\($0.archived):\($0.stage.rawValue):\($0.note)" })
            try check(adopted && store.recordEditContext(for: shared) == nil && notes == ["false:offer:\(edited.note)", "false:interview:\(local.note)"],
                "Associating the phone record keeps both saved notes and blocks a silent replacement")
            let sameOwner = store.savedComparisonOwner
            try check(store.savedDetailOpportunity(id: "local-record-job", rememberedIdentity: local.identity, rememberedOwner: sameOwner)?["id"]?.string == "service-designer",
                "Once both records share one row, the open bookmark shows that comparison")
            try check(!store.saveRecord(PhoneRecordDraft(), context: phoneEditor, now: now),
                "An editor captured before association cannot write over either saved note")
            try check(store.recoveredRecordDrafts.map(\.draft.note) == [unfinished.note] && store.unfinishedRecordDrafts.isEmpty,
                "The unfinished phone edit is offered for recovery beside the two saved notes")
            try check(store.useRecordVersion(local.id, context: store.recordChoiceContext(for: shared))
                && store.currentRecord(for: shared)?.note == local.note
                && store.recordVersions(for: shared).contains { $0.archived && $0.note == edited.note },
                "Choosing the phone note archives the workspace note instead of deleting it")
            let recovered = store.recoveredRecordDrafts.first { $0.draft.note == unfinished.note }!
            try check(store.useRecoveredRecordDraft(recovered) && store.unfinishedRecordDrafts.map(\.draft.note) == [unfinished.note]
                && store.currentRecord(for: shared)?.note == local.note,
                "Using the unfinished edit restores it for review without replacing the saved note")
            let stored = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
            try check(stored.recordDrafts.contains { $0.scope.isLocal && $0.draft.note == unrelatedDraft.note }
                && stored.applicationRecords.contains { $0.scope.isLocal && $0.note == unrelated.note },
                "A different posting's note and unfinished edit stay on the phone")
            scenarios += 1
        }
        // Choosing either shown version, or canceling that choice, must not delete the other note. Another account cannot see it.
        do {
            let tracked = publicURL + "?utm_source=phone&b=2&a=1"
            let ordered = publicURL + "?a=1&b=2&lever-source=board"
            var phoneJob = localJob; phoneJob["url"] = .string(tracked)
            var workspaceJob = localJob; workspaceJob["id"] = .string("workspace-copy"); workspaceJob["url"] = .string(ordered); workspaceJob.removeValue(forKey: "localOnly")
            var state = PhoneApplicationState(); state.jobs = [phoneJob]
            var local = PhoneOpportunityRecord(scope: PhoneRecordScope(), job: PhoneRecordJob(phoneJob))
            local.stage = .interview; local.appliedElsewhere = true; local.note = "Phone copy note"; local.followUpOn = "2026-12-20"
            let workspaceScope = PhoneRecordScope(origin: "https://first.example", workspaceID: "workspace-a")
            var workspace = PhoneOpportunityRecord(scope: workspaceScope, job: PhoneRecordJob(workspaceJob))
            workspace.stage = .offer; workspace.appliedElsewhere = true; workspace.note = "Workspace copy note"; workspace.followUpOn = "2026-12-01"
            state.applicationRecords = [local, workspace]
            var serviceJob = workspaceJob; serviceJob["id"] = .string("service-designer"); serviceJob["url"] = .string(publicURL + "?fbclid=synthetic&b=2&a=1")
            let first = TestService(), second = TestService(); var destination = first
            first.handle = { call in
                if call.route == "session" { return ["ok": .bool(true), "sessionToken": .string("workspace-a-token"), "workspaceId": .string("workspace-a"), "profile": .object(self.server(3))] }
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                return self.workspace(3, jobs: [serviceJob])
            }
            second.handle = { call in
                if call.route == "session" { return ["ok": .bool(true), "sessionToken": .string("workspace-b-token"), "workspaceId": .string("workspace-b"), "profile": .object(self.server(3))] }
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                return self.workspace(3, jobs: [serviceJob], workspace: "workspace-b")
            }
            let (store, folder, tokens) = try fixture(state, service: first, factory: { _, token in destination.token = token; return destination })
            let path = folder.appendingPathComponent("phone-draft.json")
            let linked = await store.connect(address: first.origin.absoluteString, code: "PAIR")
            try check(linked, "The first workspace connects")
            let localRow = store.savedOpportunities.first { $0["id"]?.string == "record-" + local.id }!
            try check(store.adoptUnpairedRecord(store.recordAdoptionContext(for: localRow)!), "Both versions are shown on one posting")
            let shared = store.savedOpportunities.first { $0["id"]?.string == "service-designer" }!
            let shown = store.recordVersions(for: shared).filter { !$0.archived }
            try check(Set(shown.map(\.note)) == ["Phone copy note", "Workspace copy note"], "Both the phone and workspace copies are the versions offered")
            let captured = store.recordChoiceContext(for: shared)
            let beforeCancel = try Data(contentsOf: path)
            // The confirmation's Keep current records action dismisses without calling useRecordVersion.
            let afterCancel = try Data(contentsOf: path)
            try check(beforeCancel == afterCancel && store.recordVersions(for: shared).filter { !$0.archived }.count == 2,
                "Canceling the workspace choice leaves both notes and the saved file unchanged")
            try check(store.useRecordVersion(workspace.id, context: captured)
                && store.currentRecord(for: shared)?.note == "Workspace copy note"
                && store.recordVersions(for: shared).contains { $0.id == local.id && $0.archived && $0.note == "Phone copy note" },
                "The confirmed workspace choice keeps the phone note as an earlier version")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, token in destination.token = token; return destination })
            let revived = await reopened.refresh()
            let reopenedRow = reopened.savedOpportunities.first { $0["id"]?.string == "service-designer" }!
            try check(revived && reopened.currentRecord(for: reopenedRow)?.note == "Workspace copy note"
                && reopened.recordVersions(for: reopenedRow).contains { $0.id == local.id && $0.note == "Phone copy note" },
                "Relaunch keeps the unchosen phone note")
            let phoneHistory = reopened.recordVersions(for: reopenedRow).first { $0.id == local.id }!
            try check(reopened.useRecordVersion(local.id, context: reopened.recordChoiceContext(for: reopenedRow))
                && reopened.currentRecord(for: reopenedRow)?.note == "Phone copy note"
                && reopened.recordVersions(for: reopenedRow).contains { $0.id == workspace.id && $0.archived && $0.note == "Workspace copy note" }
                && reopened.recordVersions(for: reopenedRow).contains { $0.id == phoneHistory.id && $0.note == phoneHistory.note && $0.archived }
                && reopened.activeFollowUpDays == ["2026-12-20"],
                "Choosing the phone copy afterward keeps the workspace note and the original phone version")
            destination = second
            let switched = await reopened.connect(address: second.origin.absoluteString, code: "PAIR-B")
            let visibleNotes = reopened.savedOpportunities.flatMap { reopened.recordVersions(for: $0).map(\.note) }
            let comparisonNotes = reopened.savedOpportunities.compactMap { job -> String? in
                guard let key = reopened.savedComparisonKey(for: job), let item = reopened.savedComparisonItem(for: key) else { return nil }
                return item.stage?.title
            }
            let stored = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: path))
            try check(switched && !visibleNotes.contains("Phone copy note") && !visibleNotes.contains("Workspace copy note")
                && reopened.currentRecord(for: serviceJob) == nil
                && reopened.recordVersions(for: serviceJob).isEmpty
                && reopened.followUpDay(for: serviceJob) == nil
                && !reopened.activeFollowUpDays.contains("2026-12-20") && !reopened.activeFollowUpDays.contains("2026-12-01")
                && !comparisonNotes.contains("Interview") && !comparisonNotes.contains("Offer")
                && reopened.unfinishedRecordDrafts.isEmpty && reopened.recoveredRecordDrafts.isEmpty
                && stored.applicationRecords.contains { $0.scope.workspaceID == "workspace-a" && $0.note == "Phone copy note" }
                && stored.applicationRecords.contains { $0.scope.workspaceID == "workspace-a" && $0.note == "Workspace copy note" },
                "A different workspace cannot see the previous account's record versions, and both notes remain stored with that account")
            scenarios += 1
        }
        // A refusal that says the note was kept must actually store it.
        do {
            var state = PhoneApplicationState(); state.jobs = [localJob]
            let service = TestService()
            let (store, _, _) = try fixture(state, service: service)
            let context = store.recordEditContext(for: localJob)!
            let removal = store.removalContext("local-record-job")!
            try check(store.removeLocalJob(removal), "The saved link can be removed before the open note is saved")
            var kept = PhoneRecordDraft(); kept.note = "Note kept after the saved link was removed"
            try check(!store.saveRecord(kept, context: context, now: now)
                && store.restoredRecordDraft(for: context)?.note == kept.note
                && store.message == "This opportunity changed or was removed. Your record draft is kept; reopen its current details before saving."
                && store.currentRecord(for: localJob) == nil && service.calls.isEmpty,
                "Removing the saved link still checkpoints the open private note")
            var fresh = PhoneApplicationState(); fresh.jobs = [localJob]
            let (editor, _, _) = try fixture(fresh, service: TestService())
            let stale = editor.recordEditContext(for: localJob)!
            var saved = PhoneRecordDraft(); saved.note = "Saved note"; saved.stage = .interview
            try check(editor.saveRecord(saved, context: stale, now: now) && editor.currentRecord(for: localJob)?.note == saved.note,
                "The first save stores the private note")
            var newer = PhoneRecordDraft(); newer.note = "Newer unsaved note"; newer.stage = .interview
            try check(!editor.saveRecord(newer, context: stale, now: now)
                && editor.restoredRecordDraft(for: stale)?.note == newer.note
                && editor.currentRecord(for: localJob)?.note == saved.note
                && editor.message == "This record changed. Your draft is kept; compare the saved version before replacing it.",
                "A stale editor checkpoints the newer note without replacing the saved one")
            scenarios += 1
        }
        // An open detail keeps the same owner. Switching workspaces must not show the other account's note.
        do {
            let posting = publicURL + "?a=1&b=2"
            var jobA = localJob; jobA["id"] = .string("row-a"); jobA["url"] = .string(posting); jobA.removeValue(forKey: "localOnly")
            var jobB = jobA; jobB["id"] = .string("row-b")
            let scopeA = PhoneRecordScope(origin: "https://first.example", workspaceID: "workspace-a")
            let scopeB = PhoneRecordScope(origin: "https://first.example", workspaceID: "workspace-b")
            var recordA = PhoneOpportunityRecord(scope: scopeA, job: PhoneRecordJob(jobA))
            recordA.stage = .interview; recordA.appliedElsewhere = true; recordA.note = "Note A"
            var recordB = PhoneOpportunityRecord(scope: scopeB, job: PhoneRecordJob(jobB))
            recordB.stage = .offer; recordB.appliedElsewhere = true; recordB.note = "Note B"
            var state = PhoneApplicationState(); state.applicationRecords = [recordA, recordB]
            let first = TestService(), second = TestService(); var destination = first
            first.handle = { call in
                if call.route == "session" { return ["ok": .bool(true), "sessionToken": .string("workspace-a-token"), "workspaceId": .string("workspace-a"), "profile": .object(self.server(3))] }
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                return self.workspace(3, jobs: [jobA])
            }
            second.handle = { call in
                if call.route == "session" { return ["ok": .bool(true), "sessionToken": .string("workspace-b-token"), "workspaceId": .string("workspace-b"), "profile": .object(self.server(3))] }
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                return self.workspace(3, jobs: [jobB], workspace: "workspace-b")
            }
            let (store, _, _) = try fixture(state, service: first, factory: { _, token in destination.token = token; return destination })
            let opened = await store.connect(address: first.origin.absoluteString, code: "PAIR")
            let rowA = store.savedOpportunities.first { $0["id"]?.string == "row-a" }!
            let ownerA = store.savedComparisonOwner
            let identity = MobileApplicationPolicy.savedPresentationIdentity(posting)
            let comparisonKey = store.savedComparisonKey(for: rowA)
            try check(opened && store.currentRecord(for: rowA)?.note == "Note A"
                && store.savedDetailOpportunity(id: "row-a", rememberedIdentity: identity, rememberedOwner: ownerA)?["id"]?.string == "row-a",
                "Workspace A opens its own saved note")
            destination = second
            let switched = await store.connect(address: second.origin.absoluteString, code: "PAIR-B")
            let rowB = store.savedOpportunities.first { $0["id"]?.string == "row-b" }
            try check(switched && rowB != nil && store.currentRecord(for: rowB!)?.note == "Note B",
                "Workspace B shows its own note after the switch")
            try check(store.savedDetailOpportunity(id: "row-a", rememberedIdentity: identity, rememberedOwner: ownerA) == nil,
                "The open detail from workspace A does not retarget to B's row")
            try check(comparisonKey != nil && comparisonKey.flatMap { store.savedComparisonItem(for: $0) } == nil,
                "The comparison key captured in workspace A does not resolve in workspace B")
            scenarios += 1
        }
        // Two historical links that differ only by query order survive relaunch and stay separate choices.
        do {
            let reversed = publicURL + "?b=2&a=1"
            let forward = publicURL + "?a=1&b=2"
            let serviceURL = forward + "&lever-source=board"
            var jobA = localJob; jobA["id"] = .string("local-a"); jobA["url"] = .string(reversed)
            jobA["sourceName"] = .string("Board A"); jobA["checkedAt"] = .string("2026-11-21T18:00:00Z")
            var jobB = localJob; jobB["id"] = .string("local-b"); jobB["url"] = .string(forward)
            jobB["sourceName"] = .string("Board B"); jobB["checkedAt"] = .string("2026-11-21T19:00:00Z")
            var state = PhoneApplicationState(); state.jobs = [jobA, jobB]
            let service = TestService()
            let (store, folder, tokens) = try fixture(state, service: service)
            try check(store.jobs.count == 2, "Both historical links are present before relaunch")
            let reopened = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            let keptA = reopened.jobs.first { $0["id"]?.string == "local-a" }
            let keptB = reopened.jobs.first { $0["id"]?.string == "local-b" }
            try check(reopened.jobs.count == 2 && keptA?["sourceName"]?.string == "Board A" && keptA?["checkedAt"]?.string == "2026-11-21T18:00:00Z"
                && keptB?["sourceName"]?.string == "Board B" && keptB?["checkedAt"]?.string == "2026-11-21T19:00:00Z",
                "Relaunch keeps both links and their source and check annotations")
            try check(MobileApplicationPolicy.savedPresentationIdentity(reversed) == MobileApplicationPolicy.savedPresentationIdentity(serviceURL)
                && MobileApplicationPolicy.jobIdentity(reversed) != MobileApplicationPolicy.jobIdentity(forward)
                && MobileApplicationPolicy.jobIdentity(forward) != MobileApplicationPolicy.jobIdentity(serviceURL),
                "Saved presentation matches the posting while application identity does not")
            let remote: [String: ApplicationValue] = ["id": .string("service"), "url": .string(serviceURL), "title": .string("Product designer"), "company": .string("Example employer")]
            let answers: [String: [String: ApplicationValue]] = [
                "local-a": ["comments": .string("A private answer")],
                "local-b": ["comments": .string("B private answer")]
            ]
            let merged = ApplicationJobMerge(remote: [remote], local: reopened.jobs, selected: ["local-b"], answers: answers)
            let mergedA = merged.jobs.first { $0["id"]?.string == "local-a" }
            let mergedB = merged.jobs.first { $0["id"]?.string == "local-b" }
            try check(merged.jobs.count == 3 && merged.selected == ["local-b"]
                && merged.answers["service"] == nil
                && merged.answers["local-a"]?["comments"]?.string == "A private answer"
                && merged.answers["local-b"]?["comments"]?.string == "B private answer"
                && mergedA?["sourceName"]?.string == "Board A" && mergedB?["sourceName"]?.string == "Board B"
                && merged.jobs.first { $0["id"]?.string == "service" }?["sourceName"] == nil,
                "Associating a service job does not prefill A's answer or drop either source annotation")
            let exactRemote: [String: ApplicationValue] = ["id": .string("service"), "url": .string(forward), "title": .string("Product designer"), "company": .string("Example employer")]
            let exact = ApplicationJobMerge(remote: [exactRemote], local: reopened.jobs, selected: ["local-b"], answers: answers)
            try check(exact.selected == ["service"] && exact.answers["service"]?["comments"]?.string == "B private answer"
                && exact.answers["local-a"]?["comments"]?.string == "A private answer"
                && exact.jobs.contains { $0["id"]?.string == "local-a" && $0["sourceName"]?.string == "Board A" }
                && exact.jobs.contains { $0["id"]?.string == "service" && $0["sourceName"]?.string == "Board B" },
                "When the service link matches only B, B's answer and source follow that selection")
            let compared = reopened.savedComparisonKey(for: keptA ?? [:]).flatMap { keyA in
                reopened.savedComparisonKey(for: keptB ?? [:]).flatMap { keyB in reopened.savedComparisonItems([keyA, keyB]) }
            }
            try check(compared?.map { $0.job.sourceName ?? "" } == ["Board A", "Board B"]
                && compared?.map(\.job.url) == [reversed, forward]
                && reopened.answers.isEmpty,
                "Two historical links can be compared while their application identities stay distinct")
            scenarios += 1
        }
        // The Saved Applied filter uses the record shown on each row. Application duplicate protection does not.
        do {
            let reversed = publicURL + "?b=2&a=1"
            let forward = publicURL + "?a=1&b=2"
            var jobA = localJob; jobA["id"] = .string("local-a"); jobA["url"] = .string(reversed)
            var jobB = localJob; jobB["id"] = .string("local-b"); jobB["url"] = .string(forward)
            var state = PhoneApplicationState(); state.jobs = [jobA, jobB]
            let service = TestService()
            let (store, _, _) = try fixture(state, service: service)
            guard let context = store.recordEditContext(for: jobA) else { throw MobileApplicationError(message: "Missing historical applied-record context") }
            var draft = PhoneRecordDraft(); draft.stage = .applied; draft.appliedOn = "2026-11-16"; draft.note = "Applied from link A"
            try check(store.saveRecord(draft, context: context, now: now)
                && store.currentRecord(for: jobA)?.note == draft.note
                && store.currentRecord(for: jobB)?.note == draft.note
                && store.hasVisibleAppliedRecord(jobA) && store.hasVisibleAppliedRecord(jobB)
                && store.isMarkedApplied(jobA) && !store.isMarkedApplied(jobB)
                && store.answers.isEmpty && service.calls.isEmpty,
                "Both Saved rows keep the applied record visible while only the marked link blocks a duplicate application")
            scenarios += 1
        }
        // Conflicting copies retain both versions and conservatively keep the applied mark until explicit correction.
        do {
            var state = try initial(); state.jobs = [localJob]
            var current = PhoneOpportunityRecord(scope: state.recordScope, job: PhoneRecordJob(localJob)); current.note = "Current note"
            var copied = PhoneOpportunityRecord(scope: state.recordScope, job: PhoneRecordJob(localJob)); copied.stage = .applied; copied.appliedElsewhere = true; copied.note = "Copied note"; copied.followUpOn = "2026-11-20"
            state.applicationRecords = [current, copied]
            let service = TestService(); let (store, folder, tokens) = try fixture(state, service: service)
            try check(store.recordEditContext(for: localJob) == nil && store.isMarkedApplied(localJob), "Ambiguous active records must be compared and keep duplicate protection")
            let choice = store.recordChoiceContext(for: localJob)
            try check(store.useRecordVersion(current.id, context: choice), "Choosing a current note/date version is explicit")
            try check(store.recordVersions(for: localJob).count == 2 && store.currentRecord(for: localJob)?.note == "Current note" && store.isMarkedApplied(localJob), "Selecting Saved-stage details cannot silently erase another version's applied mark or note")
            try check(!store.useRecordVersion(copied.id, context: choice), "An old conflict-choice revision cannot replace a newer decision")
            var edit = PhoneRecordDraft(store.currentRecord(for: localJob)); edit.note = "Edited current note"
            try check(store.saveRecord(edit, context: store.recordEditContext(for: localJob)!, now: now) && store.isMarkedApplied(localJob), "An ordinary note edit does not clear a conservatively retained applied mark")
            try check(store.saveRecord(edit, context: store.recordEditContext(for: localJob)!, confirmNotApplied: true, now: now) && !store.isMarkedApplied(localJob), "A deliberate not-applied correction can clear the retained mark")
            let restored = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(!restored.isMarkedApplied(localJob) && restored.recordVersions(for: localJob).contains(where: { $0.archived && $0.note == "Copied note" }), "Archived applied history remains available but does not reassert an explicitly cleared current mark after restart")
            let originalHistory = restored.recordVersions(for: localJob).first { $0.id == copied.id }!
            let selected = restored.useRecordVersion(copied.id, context: restored.recordChoiceContext(for: localJob))
            try check(selected && !restored.isMarkedApplied(localJob) && restored.currentRecord(for: localJob)?.stage == .saved,
                      "Restoring older details cannot reverse an explicit not-applied correction")
            try check(restored.currentRecord(for: localJob)?.note == copied.note && restored.currentRecord(for: localJob)?.followUpOn == copied.followUpOn
                && restored.currentRecord(for: localJob)?.id != copied.id
                && restored.recordVersions(for: localJob).first(where: { $0.id == copied.id }) == originalHistory,
                      "Restored notes and dates use a new current record while the original archived version remains byte-for-byte equivalent")
            let afterRestore = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(!afterRestore.isMarkedApplied(localJob), "The explicit correction survives another restart after restoring history")
            var fresh = PhoneRecordDraft(afterRestore.currentRecord(for: localJob)); fresh.stage = .interview
            try check(afterRestore.saveRecord(fresh, context: afterRestore.recordEditContext(for: localJob)!, now: now)
                && afterRestore.isMarkedApplied(localJob), "A new explicit Interview stage save may mark the opportunity applied again")
            scenarios += 1
        }
        // Stale removal and manual-record changes cannot approve a recovered ready plan.
        do {
            var state = try initial(); state.jobs = [localJob]
            let service = TestService(); service.handle = { _ in self.workspace(3, active: ["already-approved"]) }
            let (store, _, _) = try fixture(state, service: service)
            await store.refresh(); let context = store.recordEditContext(for: localJob)!
            var draft = PhoneRecordDraft(); draft.stage = .applied; draft.note = "Keep this private note"
            try check(!store.saveRecord(draft, context: context, now: now) && !store.isMarkedApplied(localJob),
                      "An applied-mark change cannot pretend to cancel an already approved queue")
            draft.stage = .saved
            try check(store.saveRecord(draft, context: context, now: now) && store.currentRecord(for: localJob)?.note == draft.note,
                      "Notes and dates remain usable while an unrelated service queue is active")
            try check(service.calls.allSatisfy { $0.method == "GET" }, "Editing private records never stops, prepares, approves or sends an application")
            scenarios += 1
        }
        do {
            var state = try initial(); state.jobs = [localJob]
            var ready = review("private-ready"); var item = ready["items"]!.array[0].object
            item["jobId"] = localJob["id"]; item["job"] = .object(localJob); ready["items"] = .array([.object(item)])
            let service = TestService(); var showReview = false
            service.handle = { _ in self.workspace(3, plans: showReview ? [ready] : []) }
            let (store, _, _) = try fixture(state, service: service)
            await store.refresh(); let captured = store.removalContext("local-record-job")!
            showReview = true; await store.refresh()
            try check(!store.removeLocalJob(captured) && store.jobs.count == 1, "A newly linked review prevents a stale removal confirmation")
            try check(store.resumeReview(ready), "An untouched review is initially resumable")
            let approval = ApplicationReviewPolicy.approval(for: ready, revision: store.revision)
            var draft = PhoneRecordDraft(); draft.stage = .applied
            try check(store.saveRecord(draft, context: store.recordEditContext(for: localJob)!, now: now) && store.plan == nil, "Marking an external application invalidates its current unapproved review")
            try check(!store.resumeReview(ready), "The same recovered review cannot be approved after a private applied mark")
            let submitted = await store.submitReviewed(approval: approval)
            try check(!submitted && !service.calls.contains(where: { $0.route == "submit" }), "A new manual applied mark produces no approval or submission request")
            scenarios += 1
        }
    }

    func runLiveSubmissionCapability() async throws {
        // Only a typed workspace declaration determines availability; it is never restored as cached authority.
        do {
            let service = TestService()
            let (store, folder, tokens) = try fixture(initial(), service: service)
            try check(store.connected && store.liveSubmissionEnabled == nil, "Restored credentials do not imply verified live submission availability")
            let declarations: [(ApplicationValue?, Bool?)] = [(.bool(true), true), (.bool(false), false), (.bool(true), true), (nil, nil)]
            for (declared, expected) in declarations {
                var response = workspace(3, continuation: .string("client"), liveEnabled: declared)
                response["mode"] = .string("live")
                let snapshot = try ApplicationWorkspaceSnapshot(response, workspaceID: "workspace-a")
                try check(snapshot.liveSubmissionEnabled == expected && snapshot.requiresClientContinuation,
                          "Boolean or missing live availability remains independent of client continuation and mode")
                service.handle = { _ in response }
                let refreshed = await store.refresh()
                try check(refreshed && store.liveSubmissionEnabled == expected && store.requiresClientContinuation,
                          "Each valid refresh replaces the prior live availability, including true-to-false and true-to-unknown")
            }
            let absentCapabilities: [ApplicationValue?] = [nil, .object([:])]
            for absent in absentCapabilities {
                service.handle = { _ in self.workspace(3, liveEnabled: .bool(true)) }
                let enabled = await store.refresh()
                try check(enabled && store.liveSubmissionEnabled == true, "A confirmed enabled value precedes the missing-capabilities check")
                var response = workspace(3)
                if let absent { response["capabilities"] = absent }
                let snapshot = try ApplicationWorkspaceSnapshot(response, workspaceID: "workspace-a")
                try check(snapshot.liveSubmissionEnabled == nil && !snapshot.requiresClientContinuation,
                          "Absent and empty capability envelopes remain unknown without inventing continuation authority")
                service.handle = { _ in response }
                let refreshed = await store.refresh()
                try check(refreshed && store.liveSubmissionEnabled == nil, "A valid missing capability clears a previously enabled value")
            }
            service.handle = { _ in self.workspace(3, liveEnabled: .bool(true)) }
            let refreshed = await store.refresh()
            try check(refreshed && store.liveSubmissionEnabled == true, "Live availability can be confirmed again by this workspace")
            let saved = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("phone-draft.json"))) as! [String: Any]
            try check(saved["capabilities"] == nil && saved["liveSubmissionEnabled"] == nil, "Live capability is not persisted as authority in the phone draft")
            let restored = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(restored.connected && restored.liveSubmissionEnabled == nil, "Relaunch requires a fresh capability read despite a previously enabled session")
            try check(service.calls.allSatisfy { $0.route == "workspace" && $0.method == "GET" }, "Capability checks perform workspace reads only")
            scenarios += 1
        }
        // Bulk-only usage is an optional, fresh workspace projection. Old or
        // malformed services remain usable for the ordinary reviewed 1–20 flow.
        do {
            let service = TestService(); let (store, _, _) = try fixture(initial(), service: service)
            service.handle = { _ in self.workspace(3) }
            let missing = await store.refresh()
            try check(missing && store.currentSearchWorkspaceUsage == nil && store.submissionAvailable,
                      "Missing bulk usage stays unknown without disabling an ordinary test-mode review")
            service.handle = { _ in
                var value = self.workspace(3)
                value["workspaceUsage"] = .object(["jobs": .number(175), "plans": .number(98),
                    "attempts": .number(475), "remainingServiceAttempts": .number(25)])
                return value
            }
            let present = await store.refresh()
            try check(present && store.currentSearchWorkspaceUsage?.fits(newJobs: 25, candidates: 25) == true,
                      "A fresh authenticated usage view can authorize a complete two-plan batch run")
            service.handle = { _ in
                var value = self.workspace(3); value["workspaceUsage"] = .object(["jobs": .string("unknown")])
                return value
            }
            let malformed = await store.refresh()
            try check(malformed && store.currentSearchWorkspaceUsage == nil && store.submissionAvailable,
                      "Malformed usage clears old bulk authority but preserves ordinary review availability")
            scenarios += 1
        }
        // A current ready plan is insufficient when live submission is false or unknown outside explicit test mode.
        let submissionCases: [(String, ApplicationValue?, Bool)] = [
            ("local", .bool(false), false), ("local", nil, false),
            ("live", .bool(false), false), ("live", nil, false),
            ("local", .bool(true), true), ("live", .bool(true), true),
            ("test", nil, true), ("test", .bool(false), true), ("test", .bool(true), true)
        ]
        for (mode, capability, permitted) in submissionCases {
            let ready = review("capability-review")
            let service = TestService(); var submitted = false
            service.handle = { call in
                if call.route == "submit" { submitted = true; return ["ok": .bool(true)] }
                var response = self.workspace(3, plans: submitted ? [] : [ready], liveEnabled: capability)
                response["mode"] = .string(mode); return response
            }
            let (store, folder, _) = try fixture(initial(), service: service)
            let refreshed = await store.refresh()
            try check(refreshed && store.submissionAvailable == permitted && store.resumeReview(ready),
                      "The capability gate is exercised with a valid current ready review and synchronized profile")
            let before = try Data(contentsOf: folder.appendingPathComponent("phone-draft.json"))
            let withoutApproval = await store.submitReviewed(approval: nil)
            try check(!withoutApproval && store.plan == ready && service.calls.map(\.route) == ["workspace"],
                      "A legacy connection must receive the approval captured from its current review")
            let approval = ApplicationReviewPolicy.approval(for: ready, revision: store.revision)
            let approved = await store.submitReviewed(approval: approval)
            try check(approved == permitted && !store.busy, "Review approval obeys verified live capability or explicit test mode")
            let posts = service.calls.filter { $0.method == "POST" }
            if permitted {
                try check(posts.count == 1 && posts[0].route == "submit"
                          && posts[0].body == ["planId": .string("capability-review"), "digest": ready["digest"]!, "approved": .bool(true)],
                          "Permitted approval sends exactly the reviewed plan, digest, and explicit approval once")
                try check(store.plan == nil && service.calls.map(\.route) == ["workspace", "submit", "workspace"],
                          "Permitted approval retains the existing result reconciliation behavior")
            } else {
                try check(!submitted && posts.isEmpty && store.plan == ready && service.calls.count == 1,
                          "Unavailable approval keeps the exact ready review and performs no POST or other request")
                let after = try Data(contentsOf: folder.appendingPathComponent("phone-draft.json"))
                try check(after == before, "Unavailable approval does not change the persisted draft")
            }
            scenarios += 1
        }
        // A lost submit response leaves a durable intent, closes the review, and never retries the POST.
        do {
            let ready = review("lost-approval-response")
            let workspaceID = "123e4567-e89b-12d3-a456-426614174000"
            let service = TestService(); service.journalMutations = true
            var approvalAttempted = false
            service.handle = { call in
                if call.route == "submit" {
                    approvalAttempted = true
                    throw URLError(.timedOut)
                }
                if approvalAttempted { throw URLError(.notConnectedToInternet) }
                return self.workspace(3, plans: [ready], workspace: workspaceID, liveEnabled: .bool(true))
            }
            var state = try initial(); state.workspaceID = workspaceID
            let (store, folder, tokens) = try fixture(state, service: service)
            let refreshed = await store.refresh()
            try check(refreshed && store.resumeReview(ready), "The test provider supplies a current review before its lost approval response")
            let approval = ApplicationReviewPolicy.approval(for: ready, revision: store.revision)
            let approved = await store.submitReviewed(approval: approval)
            try check(!approved, "A lost approval response never reports success")
            try check(store.approvalResultUnconfirmed && store.plan == nil,
                      "A lost approval response leaves a visible uncertain outcome and no pending phone review")
            try check(store.reconciliationRequired, "A lost approval response retains its durable journal hold")
            let pending = PhoneOperationJournal(folder: folder, origin: service.origin.absoluteString, workspace: workspaceID)
            let pendingIDs = try pending.pendingIDs()
            try check(!pendingIDs.isEmpty, "The failed follow-up read preserves the original mutation intent")
            let repeated = await store.submitReviewed(approval: approval)
            try check(!repeated && service.calls.filter { $0.route == "submit" }.count == 1,
                      "Repeated approval cannot send a second POST after a lost response")
            let reopened = store.resumeReview(ready)
            let reopenedApproval = await store.submitReviewed(approval: approval)
            try check(reopened && !reopenedApproval && service.calls.filter { $0.route == "submit" }.count == 1,
                      "Even reopening the cached plan cannot bypass the unresolved journal")
            store.acknowledgeUnconfirmedApproval()
            try check(!store.approvalResultUnconfirmed && store.plan == nil && store.reconciliationRequired,
                      "Acknowledging the visible warning closes the reopened review without clearing the provider result")
            let restored = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(restored.reconciliationRequired && restored.plan == nil,
                      "Relaunch retains the unresolved approval journal without restoring send authority")
            let scopeService = TestService()
            scopeService.handle = { call in
                if call.route == "submit" { throw URLError(.timedOut) }
                return self.workspace(3, plans: [ready], liveEnabled: .bool(true))
            }
            let (scopeStore, _, _) = try fixture(initial(), service: scopeService)
            let scopeRefreshed = await scopeStore.refresh()
            try check(scopeRefreshed && scopeStore.resumeReview(ready), "The separate session opens a test review")
            let scopeApproval = ApplicationReviewPolicy.approval(for: ready, revision: scopeStore.revision)
            _ = await scopeStore.submitReviewed(approval: scopeApproval)
            try check(scopeStore.approvalResultUnconfirmed, "The separate session displays its lost-response warning")
            await scopeStore.disconnect()
            try check(!scopeStore.approvalResultUnconfirmed && scopeStore.plan == nil,
                      "Leaving the session clears its transient warning and review")
            scenarios += 1
        }
        // A lost approval response followed by an expired read must keep the warning until
        // acknowledgement or an explicit account change, without granting a second send.
        for recovery in ["acknowledge", "switch"] {
            let ready = review("expired-approval-response")
            let workspaceID = "123e4567-e89b-12d3-a456-426614174001"
            let secondWorkspaceID = "123e4567-e89b-12d3-a456-426614174002"
            let first = TestService(); first.journalMutations = true
            var approvalAttempted = false
            first.handle = { call in
                if call.route == "submit" { approvalAttempted = true; throw URLError(.timedOut) }
                if approvalAttempted { throw MobileApplicationError(message: "Synthetic session expired", statusCode: 401) }
                return self.workspace(3, plans: [ready], workspace: workspaceID, liveEnabled: .bool(true))
            }
            let second = TestService("https://second.example")
            second.handle = { call in
                if call.route == "session" {
                    return ["ok": .bool(true), "sessionToken": .string("synthetic-second-token"),
                            "workspaceId": .string(secondWorkspaceID), "profile": .object(self.server(0, name: "Synthetic B"))]
                }
                return self.workspace(0, name: "Synthetic B", workspace: secondWorkspaceID)
            }
            var state = try initial(); state.workspaceID = workspaceID
            let (store, folder, _) = try fixture(state, service: first,
                factory: { origin, token in
                    let chosen = origin.host == "second.example" ? second : first
                    chosen.token = token
                    return chosen
                })
            let refreshed = await store.refresh()
            try check(refreshed && store.resumeReview(ready),
                      "The expiring provider supplies a current ready review before approval")
            let approval = ApplicationReviewPolicy.approval(for: ready, revision: store.revision)
            let approved = await store.submitReviewed(approval: approval)
            try check(!approved && !store.connected && store.plan == nil && store.approvalResultUnconfirmed,
                      "An expired follow-up read leaves the uncertain approval warning visible on the closed review")
            try check(store.message == "Synthetic session expired" && first.calls.map(\.route) == ["workspace", "submit", "workspace"],
                      "The warning explains the expired read after exactly one approval POST")
            let pending = PhoneOperationJournal(folder: folder, origin: first.origin.absoluteString, workspace: workspaceID)
            let pendingIDs = try pending.pendingIDs()
            try check(store.reconciliationRequired && !pendingIDs.isEmpty,
                      "An expired read preserves the original scoped mutation intent")
            let repeated = await store.submitReviewed(approval: approval)
            try check(!repeated && first.calls.filter { $0.route == "submit" }.count == 1,
                      "A disconnected uncertain approval cannot send a second POST")
            if recovery == "acknowledge" {
                store.acknowledgeUnconfirmedApproval()
                try check(!store.approvalResultUnconfirmed && store.reconciliationRequired,
                          "The user can acknowledge the warning without erasing the unresolved provider result")
            } else {
                let switched = await store.connect(address: second.origin.absoluteString, code: "SYNTHETIC")
                try check(switched && store.connected && store.workspaceScope.workspaceID == secondWorkspaceID
                          && !store.approvalResultUnconfirmed && store.plan == nil,
                          "Explicit account switching clears the old session's transient warning")
                let preservedIDs = try pending.pendingIDs()
                try check(first.calls.filter { $0.route == "submit" }.count == 1 && !preservedIDs.isEmpty,
                          "Switching accounts neither resends nor erases the previous account's approval intent")
            }
            scenarios += 1
        }
        // Malformed truthy values must reject the entire snapshot before any draft, evidence, or known capability changes.
        for known in [false, true] {
            var state = try initial(); var draft = state.profile; draft.firstName = "Kept capability draft"
            try draft.selectResume(pdf, filename: "Capability.pdf"); state.retainDraft(draft, basedOn: 3)
            let job: [String: ApplicationValue] = ["id": .string("job-1"), "url": .string("https://jobs.example/one"), "title": .string("Role"), "company": .string("Fixture")]
            let receipt: [String: ApplicationValue] = ["id": .string("kept-receipt"), "state": .string("confirmed")]
            var good = workspace(3, jobs: [job], attempts: [receipt], plans: [review("kept-review")],
                                 continuation: .string("client"), liveEnabled: .bool(known))
            good["mode"] = .string("local")
            let service = TestService(); service.handle = { _ in good }
            let (store, folder, _) = try fixture(state, service: service)
            let refreshed = await store.refresh()
            try check(refreshed && store.liveSubmissionEnabled == known, "A valid workspace establishes the capability that malformed data must preserve")
            let before = try Data(contentsOf: folder.appendingPathComponent("phone-draft.json"))
            let invalidValues: [ApplicationValue] = [.string("true"), .string("false"), .number(1), .number(0), .null,
                                                      .array([.bool(true)]), .object(["enabled": .bool(true)])]
            var cases: [[String: ApplicationValue]] = invalidValues.map { invalid in
                self.workspace(8, name: "Untrusted reply", continuation: .string("client"), liveEnabled: invalid)
            }
            let invalidEnvelopes: [ApplicationValue] = [.bool(true), .null, .string("enabled"), .array([.bool(true)])]
            for invalid in invalidEnvelopes {
                var response = workspace(8, name: "Untrusted reply"); response["capabilities"] = invalid; cases.append(response)
            }
            for response in cases {
                var rejected = false
                do { _ = try ApplicationWorkspaceSnapshot(response, workspaceID: "workspace-a") }
                catch { rejected = true }
                try check(rejected, "A non-Boolean liveEnabled or non-object capabilities envelope is not an accepted workspace")
                service.handle = { _ in response }
                let accepted = await store.refresh()
                try check(!accepted && store.connected && store.mode == "local" && store.liveSubmissionEnabled == known && store.requiresClientContinuation,
                          "Malformed availability cannot establish new authority or replace the last verified capability")
                try check(store.profile.firstName == "Kept capability draft" && store.profile.resumeData == pdf
                          && store.profileNeedsSync && store.revision == 3 && store.latestServerRevision == 3,
                          "Malformed capability preserves unsaved profile fields, exact CV bytes, and the acknowledged revision")
                try check(store.jobs == [job] && store.attempts == [receipt] && store.availableReviews.count == 1,
                          "Malformed capability cannot erase existing application evidence")
                let after = try Data(contentsOf: folder.appendingPathComponent("phone-draft.json"))
                try check(after == before, "Rejected capability leaves the persisted phone draft byte-for-byte unchanged")
            }
            scenarios += 1
        }
        // A connection change clears true before the new workspace reply; a delayed old reply cannot restore it.
        do {
            var state = try initial(); var draft = state.profile; try draft.selectResume(pdf, filename: "Account-switch.pdf")
            state.retainDraft(draft, basedOn: 3)
            let old = TestService(); let newer = TestService("https://second.example")
            let oldGate = DelayedResponse(), newGate = DelayedResponse(); var delayOld = false
            old.handle = { call in
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                if delayOld { return try await oldGate.wait() }
                var response = self.workspace(3, liveEnabled: .bool(true)); response["mode"] = .string("local"); return response
            }
            newer.handle = { call in
                if call.route == "session" {
                    return ["ok": .bool(true), "sessionToken": .string("new-capability-token"), "workspaceId": .string("workspace-b"),
                            "profile": .object(self.server(0)), "capabilities": .object(["liveEnabled": .bool(true)])]
                }
                return try await newGate.wait()
            }
            let (store, folder, tokens) = try fixture(state, service: old, factory: { url, token in
                let service = url.host == "second.example" ? newer : old; service.token = token; return service
            })
            let enabled = await store.refresh()
            try check(enabled && store.liveSubmissionEnabled == true, "The original account has confirmed live availability")
            delayOld = true
            let oldRefresh = Task { await store.refresh() }; try await waitUntil { oldGate.started }
            let changing = Task { await store.connect(address: "https://second.example", code: "SYNTHETIC") }
            try await waitUntil { newGate.started }
            try check(store.connected && store.serviceAddress == "https://second.example" && store.liveSubmissionEnabled == nil && !store.submissionAvailable,
                      "New connection has unknown availability until its workspace is validated, even if its session response advertises true")
            oldGate.finish(workspace(99, name: "Old account reply", liveEnabled: .bool(true)))
            let oldAccepted = await oldRefresh.value
            try check(!oldAccepted && store.connected && store.liveSubmissionEnabled == nil && !store.submissionAvailable,
                      "Delayed enabled capability from the old account cannot repopulate the new account")
            var unknown = workspace(0, workspace: "workspace-b"); unknown["mode"] = .string("local")
            newGate.finish(unknown)
            let changed = await changing.value
            try check(changed && store.liveSubmissionEnabled == nil && !store.submissionAvailable && store.profile.resumeData == nil,
                      "A new workspace without live capability stays unknown and never adopts the previous person's CV")
            newer.handle = { call in
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                var response = self.workspace(0, workspace: "workspace-b", liveEnabled: .bool(true)); response["mode"] = .string("local"); return response
            }
            let newEnabled = await store.refresh()
            try check(newEnabled && store.liveSubmissionEnabled == true && store.submissionAvailable, "Only the new workspace can establish its own enabled capability")
            await store.disconnect()
            try check(!store.connected && store.liveSubmissionEnabled == nil && !store.submissionAvailable && store.profile.resumeData == nil,
                      "Disconnect clears verified capability without showing a previous workspace's CV")
            let restored = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in newer })
            let scopedSaved = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
            try check(!restored.connected && restored.liveSubmissionEnabled == nil && !restored.submissionAvailable && restored.profile.resumeData == nil
                && scopedSaved.workspaceDrafts.contains(where: { $0.scope.workspaceID == "workspace-a" && $0.profile.resumeData == pdf }),
                      "Disconnected relaunch keeps the old CV in its own archived scope and cannot resurrect its capability")
            scenarios += 1
        }
        // Revocation and the account-deletion barrier reset availability without destroying a local draft.
        for (status, code) in [(401, "revoked"), (409, "account_deleting")] {
            var state = try initial(); var draft = state.profile; try draft.selectResume(pdf, filename: "Reset.pdf")
            state.retainDraft(draft, basedOn: 3)
            let service = TestService(); service.handle = { _ in
                var response = self.workspace(3, liveEnabled: .bool(true)); response["mode"] = .string("local"); return response
            }
            let (store, folder, _) = try fixture(state, service: service)
            let enabled = await store.refresh()
            try check(enabled && store.liveSubmissionEnabled == true, "Reset regression begins with confirmed live availability")
            service.handle = { _ in throw MobileApplicationError(message: "Synthetic workspace reset", statusCode: status, code: code) }
            let refreshed = await store.refresh()
            try check(!refreshed && store.liveSubmissionEnabled == nil && !store.submissionAvailable && store.connected == (status != 401),
                      "Revocation or account deletion clears stale enabled availability under the existing connection rules")
            let saved = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
            try check(saved.profile.resumeData == pdf && saved.profileNeedsSync && saved.profileRevision == 3,
                      "Availability reset preserves the persisted CV draft and its revision")
            scenarios += 1
        }
    }

    func runHostedContinuation() async throws {
        // Offering the hosted address must not create an account, mutate an existing connection, or send a draft.
        do {
            let service = TestService()
            let (fresh, folder, _) = try fixture(PhoneApplicationState(), service: service)
            try check(fresh.connectionSetupAddress == MobileApplicationPolicy.hostedServiceOrigin && fresh.serviceAddress.isEmpty
                      && fresh.offersHostedLinkedInSignIn,
                      "The new-service preset is presentation only and can start hosted LinkedIn sign-in")
            try check(!fresh.connected && service.calls.isEmpty, "Opening a new phone workspace makes no hosted request")
            let stored = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
            try check(stored.serviceAddress.isEmpty && !stored.connectionEnabled, "The preset does not persist a connection without pairing")
            let (existing, _, _) = try fixture(initial(), service: service)
            try check(existing.connectionSetupAddress == "https://first.example" && existing.serviceAddress == "https://first.example"
                      && !existing.offersHostedLinkedInSignIn,
                      "An existing companion origin is preserved exactly and does not offer hosted LinkedIn sign-in")
            scenarios += 1
        }
        // Node companions and unknown future capabilities keep their existing GET-only polling behavior.
        do {
            let capabilities: [ApplicationValue?] = [nil, .string("server"), .string("future-version")]
            for capability in capabilities {
                let service = TestService()
                service.handle = { _ in self.workspace(3, active: ["server-owned-plan"], continuation: capability) }
                let (store, _, _) = try fixture(initial(), service: service)
                await store.pollApprovedApplications()
                try check(!store.requiresClientContinuation && service.calls.map(\.route) == ["workspace"],
                          "Only the exact client capability can request advance")
            }
            scenarios += 1
        }
        // Each advance uses fresh server authority, carries no approval, and trusts only the subsequent workspace receipt.
        do {
            let service = TestService(); var now: TimeInterval = 100; var advances = 0
            service.handle = { call in
                if call.route == "advance" {
                    advances += 1
                    return ["ok": .bool(true), "attempts": .array([.object(["id": .string("ignored"), "state": .string("confirmed"),
                            "provider": .string("lever"), "applicationId": .string("not-a-workspace-receipt"), "evidenceMode": .string("live")])])]
                }
                var attempt: [String: ApplicationValue] = ["id": .string("attempt-1"), "state": .string(advances == 0 ? "ready" : advances == 1 ? "dispatching" : "confirmed"),
                                                            "provider": .string("lever"), "evidenceMode": .string("test")]
                if advances >= 2 { attempt["applicationId"] = .string("workspace-receipt") }
                var value = self.workspace(3, attempts: [attempt], plans: [self.review("unapproved-review")],
                                           active: advances < 2 ? ["server-approved-plan"] : [], continuation: .string("client"))
                value["mode"] = .string("local")
                return value
            }
            let (store, folder, tokens) = try fixture(initial(), service: service, clock: { now })
            store.selected = ["a-different-local-choice"]
            await store.pollApprovedApplications()
            try check(service.calls.map(\.route) == ["workspace", "advance", "workspace"], "Advance is bracketed by authenticated workspace reads")
            try check(service.calls[1].method == "POST" && service.calls[1].body == ["planId": .string("server-approved-plan")],
                      "Continuation contains only the server's active plan ID, never approval or local choices")
            try check(service.token == "synthetic-token" && store.mode == "local" && store.requiresClientContinuation,
                      "Hosted continuation uses the paired client even when the service mode remains local")
            try check(store.attempts.first?["state"]?.string == "dispatching" && !MobileApplicationPolicy.isVerified(store.attempts.first ?? [:]),
                      "An advance response cannot fabricate a receipt before the workspace confirms it")
            await store.pollApprovedApplications(); now = 103.999; await store.pollApprovedApplications()
            try check(advances == 1, "A four-second completion gap prevents a tight continuation loop")
            now = 104; await store.pollApprovedApplications()
            try check(advances == 2 && store.activePlanIDs.isEmpty && store.attempts.first?["applicationId"]?.string == "workspace-receipt",
                      "The next eligible poll adopts only the service's durable receipt")
            now = 200; await store.pollApprovedApplications()
            try check(advances == 2 && !service.calls.contains(where: { ["prepare", "submit"].contains($0.route) }),
                      "Polling never prepares or approves another application")
            let saved = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("phone-draft.json"))) as! [String: Any]
            try check(["approvedAt", "activePlanIds", "recoverablePlans", "capabilities"].allSatisfy { saved[$0] == nil },
                      "Approval and dispatch authority are never persisted as local phone state")
            let restored = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(restored.activePlanIDs.isEmpty && !restored.requiresClientContinuation,
                      "Relaunch requires a fresh server workspace before any continuation")
            scenarios += 1
        }
        // The user can stop while a request is running; another poll cannot overlap it.
        do {
            let service = TestService(); let gate = DelayedResponse(); var stopped = false
            service.handle = { call in
                if call.route == "advance" { return try await gate.wait() }
                if call.route == "stop" { stopped = true; return ["ok": .bool(true)] }
                return self.workspace(3, active: stopped ? [] : ["approved"], continuation: .string("client"))
            }
            let (store, _, _) = try fixture(initial(), service: service)
            let sending = Task { await store.pollApprovedApplications() }; try await waitUntil { gate.started }
            try check(store.advancingApprovedApplication && !store.busy, "Approved progress is visible while Stop remains usable")
            let count = service.calls.count
            await store.pollApprovedApplications(); let refreshed = await store.refresh()
            try check(service.calls.count == count && !refreshed, "Concurrent polling cannot overlap an advance or install an older GET")
            await store.stop()
            try check(stopped && service.calls.filter { $0.route == "advance" }.count == 1, "Explicit Stop reaches the server during continuation")
            gate.finish(["ok": .bool(true)]); await sending.value
            try check(store.activePlanIDs.isEmpty && !store.advancingApprovedApplication, "Completion refresh respects the server's stopped queue")
            scenarios += 1
        }
        // A cached active plan is insufficient if its fresh workspace read fails or is malformed.
        do {
            let service = TestService(); var outcome = "valid"
            service.handle = { _ in
                if outcome == "offline" { throw URLError(.notConnectedToInternet) }
                return self.workspace(3, active: ["approved"], continuation: outcome == "malformed" ? .bool(true) : .string("client"))
            }
            let (store, _, _) = try fixture(initial(), service: service)
            await store.refresh()
            try check(store.activePlanIDs == ["approved"] && store.requiresClientContinuation, "A valid workspace initially exposes the approved queue")
            outcome = "offline"; await store.pollApprovedApplications()
            outcome = "malformed"; await store.pollApprovedApplications()
            try check(!service.calls.contains(where: { $0.route == "advance" }), "Neither an offline GET nor malformed capability permits use of cached authority")
            try check(store.activePlanIDs == ["approved"] && store.profile.firstName == "Example", "Rejected envelopes preserve existing visible evidence")
            scenarios += 1
        }
        // A timeout is reconciled by GET; an uncertain outcome never enters a client retry path.
        do {
            let service = TestService(); var attempted = false; var now: TimeInterval = 100
            service.handle = { call in
                if call.route == "advance" { attempted = true; throw URLError(.timedOut) }
                return self.workspace(3, attempts: attempted ? [["id": .string("uncertain-attempt"), "state": .string("uncertain")]] : [],
                                      active: attempted ? [] : ["approved"], continuation: .string("client"))
            }
            let (store, _, _) = try fixture(initial(), service: service, clock: { now })
            await store.pollApprovedApplications(); now = 200; await store.pollApprovedApplications()
            try check(store.attempts.first?["state"]?.string == "uncertain" && store.activePlanIDs.isEmpty,
                      "Timeout recovery displays uncertainty from the service")
            try check(service.calls.filter { $0.route == "advance" }.count == 1 && !service.calls.contains(where: { $0.route == "submit" }),
                      "Uncertain attempts are never automatically retried or reapproved")
            scenarios += 1
        }
        // Unapproved and rate-limited reviews require the visible approval path, even after a cooldown ends.
        do {
            let service = TestService(); var explicitlyApproved = false; var advances = 0
            var held = review("cooldown", approved: true, itemState: "rate_limited")
            var item = held["items"]!.array[0].object
            item["retryAt"] = .string("2026-01-01T00:00:00Z"); held["items"] = .array([.object(item)])
            service.handle = { call in
                if call.route == "submit" { explicitlyApproved = call.body?["approved"] == .bool(true); return ["ok": .bool(true)] }
                if call.route == "advance" { advances += 1; return ["ok": .bool(true)] }
                return self.workspace(3, plans: [self.review("not-approved"), held],
                                      active: explicitlyApproved && advances == 0 ? ["cooldown"] : [], continuation: .string("client"))
            }
            let (store, _, _) = try fixture(initial(), service: service)
            await store.pollApprovedApplications()
            try check(advances == 0 && !service.calls.contains(where: { $0.route == "submit" }),
                      "Neither an unapproved review nor an elapsed 429 cooldown starts automatically")
            try check(store.resumeReview(held), "A cooldown review remains available for deliberate review")
            let approval = ApplicationReviewPolicy.approval(for: held, revision: store.revision)
            let approved = await store.submitReviewed(approval: approval)
            try check(approved && explicitlyApproved && advances == 0, "Visible submit records a fresh server approval before continuation")
            await store.pollApprovedApplications()
            try check(advances == 1 && service.calls.filter { $0.route == "submit" }.count == 1,
                      "Only the server's newly active cooldown plan is continued")
            scenarios += 1
        }
        // Old connection completions and 401 errors cannot disturb a newer connection's running request.
        for oldFails in [false, true] {
            let old = TestService(); let newer = TestService("https://second.example")
            let oldGate = DelayedResponse(), newGate = DelayedResponse(); var newFinished = false
            old.handle = { call in
                if call.route == "session/revoke" { return ["ok": .bool(true)] }
                if call.route == "advance" { return try await oldGate.wait() }
                return self.workspace(3, active: ["old-approved"], continuation: .string("client"))
            }
            newer.handle = { call in
                if call.route == "session" { return ["ok": .bool(true), "sessionToken": .string("new-token"), "workspaceId": .string("workspace-b"), "profile": .object(self.server(0))] }
                if call.route == "advance" { return try await newGate.wait() }
                return self.workspace(0, workspace: "workspace-b", active: newFinished ? [] : ["new-approved"], continuation: .string("client"))
            }
            let (store, _, _) = try fixture(initial(), service: old, factory: { url, token in
                let service = url.host == "second.example" ? newer : old; service.token = token; return service
            })
            let oldTask = Task { await store.pollApprovedApplications() }; try await waitUntil { oldGate.started }
            let changed = await store.connect(address: "https://second.example", code: "SYNTHETIC")
            try check(changed && store.connected && store.activePlanIDs == ["new-approved"], "Changing connection retires the old continuation authority")
            let newTask = Task { await store.pollApprovedApplications() }; try await waitUntil { newGate.started }
            if oldFails { oldGate.fail(MobileApplicationError(message: "Old token expired", statusCode: 401)) }
            else { oldGate.finish(["ok": .bool(true), "activePlanIds": .array([.string("old-approved")])]) }
            await oldTask.value
            try check(store.connected && store.advancingApprovedApplication && store.activePlanIDs == ["new-approved"],
                      "Old continuation results/errors cannot disconnect or clear newer in-flight state")
            newFinished = true; newGate.finish(["ok": .bool(true)]); await newTask.value
            try check(!store.advancingApprovedApplication && store.activePlanIDs.isEmpty && newer.calls.filter { $0.route == "advance" }.count == 1,
                      "The new connection independently reconciles its own continuation")
            scenarios += 1
        }
        // Partly entered job links survive dismissal and relaunch without contacting a service.
        do {
            let service = TestService(); let (store, folder, tokens) = try fixture(PhoneApplicationState(), service: service)
            let draft = PhoneOpportunityDraft(url: "https://careers.example.com/jobs/one", title: "Designer", company: "", location: "Toronto", country: "CA")
            try check(store.keepOpportunityDraft(draft), "Incomplete add-link details can be saved as a local draft")
            let restored = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(restored.opportunityDraft == draft && restored.jobs.isEmpty && service.calls.isEmpty, "Draft survives reload without a job import or submission")
            var boundary = draft; boundary.title = String(repeating: "x", count: 500)
            try check(restored.keepOpportunityDraft(boundary) && restored.opportunityDraft == boundary, "The shared 500-character opportunity detail limit is accepted")
            var tooLong = boundary; tooLong.title = String(repeating: "x", count: 501)
            try check(!restored.keepOpportunityDraft(tooLong) && restored.opportunityDraft == boundary, "Oversized edit cannot overwrite the last durable draft")
            try check(restored.keepOpportunityDraft(PhoneOpportunityDraft()), "Explicit discard clears the draft")
            let discarded = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(!discarded.opportunityDraft.hasContent && discarded.jobs.isEmpty, "Deliberate discard persists without creating a job")
            scenarios += 1
        }
        // Adding the edited job consumes that exact draft in the same durable write as the new local link.
        do {
            let service = TestService(); let (store, folder, tokens) = try fixture(PhoneApplicationState(), service: service)
            let draft = PhoneOpportunityDraft(url: "https://careers.example.com/jobs/one", title: "Designer", company: "Example", location: "Toronto", country: "CA")
            try check(store.keepOpportunityDraft(draft), "Submitted draft is retained before attempting the add")
            let added = await store.addJob(url: draft.url, title: draft.title, company: draft.company, location: draft.location, country: draft.country)
            try check(added && store.jobs.count == 1 && !store.opportunityDraft.hasContent, "Successful local add consumes its matching draft")
            let restored = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            try check(restored.jobs.count == 1 && !restored.opportunityDraft.hasContent && service.calls.isEmpty, "Job and consumed draft survive restart atomically without network use")
            try check(restored.containsOpportunity(url: draft.url + "?utm_source=search"), "Discovery and earlier records use canonical opportunity identity for handoff")
            let other = PhoneOpportunityDraft(url: "https://careers.example.com/jobs/later", title: "Later draft")
            try check(restored.keepOpportunityDraft(other), "Another unfinished draft can be retained")
            let second = await restored.addJob(url: "https://careers.example.com/jobs/two", title: "Analyst", company: "Example", location: "", country: "")
            try check(second && restored.opportunityDraft == other, "Saving a discovered opportunity cannot erase a different unfinished manual draft")
            scenarios += 1
        }
        // Saved and Apply open one unsubmitted draft. A repeated Add keeps one canonical job and each workspace's notes.
        do {
            let savedURL = "https://careers.example.com/jobs/relaunch?utm_source=saved"
            let draftURL = "https://careers.example.com/jobs/relaunch"
            var state = PhoneApplicationState()
            var savedNote = PhoneOpportunityRecord(scope: PhoneRecordScope(), job: PhoneRecordJob([
                "url": .string(savedURL), "title": .string("Designer"), "company": .string("Old employer"),
                "location": .string("Riyadh"), "country": .string("SA")
            ]))
            savedNote.note = "Saved workspace note"
            var applyScope = PhoneRecordScope(); applyScope.origin = "https://apply.example"; applyScope.workspaceID = "workspace-apply"
            var applyNote = PhoneOpportunityRecord(scope: applyScope, job: PhoneRecordJob([
                "url": .string(draftURL), "title": .string("Designer"), "company": .string("Old employer"),
                "location": .string("Riyadh"), "country": .string("SA")
            ]))
            applyNote.note = "Apply workspace note"
            let parkedDraft = PhoneOpportunityDraft(url: "https://careers.example.com/jobs/parked", title: "Parked role", company: "Other employer", location: "", country: "")
            let parked = PhoneWorkspaceDraft(scope: applyScope, profile: PhoneApplicationProfile(), profileNeedsSync: false,
                profileRevision: nil, latestServerRevision: nil, latestServerProfile: nil, jobs: [], opportunityDraft: parkedDraft)
            state.applicationRecords = [savedNote, applyNote]
            state.workspaceDrafts = [parked]
            state.opportunityDraft = PhoneOpportunityDraft(url: draftURL, title: "Designer", company: "Old employer", location: "Riyadh", country: "SA")
            let service = TestService(); let (store, folder, tokens) = try fixture(state, service: service)
            let savedSeed = PhoneOpportunityDraft(url: savedURL, title: "Designer", company: "Old employer", location: "Riyadh", country: "SA")
            let openedFromSaved = store.opportunityDraft.hasContent ? store.opportunityDraft : savedSeed
            let openedFromApply = store.opportunityDraft.hasContent ? store.opportunityDraft : PhoneOpportunityDraft()
            try check(openedFromSaved == openedFromApply && openedFromSaved.url == draftURL,
                      "Saved and Apply both reopen the unsubmitted draft, not the tracking link on the saved record")
            var edited = openedFromApply; edited.company = "New employer"
            try check(store.keepOpportunityDraft(edited), "The employer edit is kept before Add")
            async let firstAdd = store.addJob(url: edited.url, title: edited.title, company: edited.company, location: edited.location, country: edited.country)
            async let secondAdd = store.addJob(url: edited.url, title: edited.title, company: edited.company, location: edited.location, country: edited.country)
            let (first, second) = await (firstAdd, secondAdd)
            let canonical = MobileApplicationPolicy.newJobURL(edited.url)?.absoluteString
            try check(first != second && store.jobs.count == 1 && canonical != nil && store.jobs[0]["url"]?.string == canonical && canonical != savedURL,
                      "One Add wins, and the stored link is the draft's canonical URL rather than the Saved tracking link")
            try check(store.jobs[0]["company"]?.string == "New employer" && !store.opportunityDraft.hasContent,
                      "The added job keeps the edited employer and the consumed draft stays clear")
            try check(store.keepOpportunityDraft(edited) && !store.opportunityDraft.hasContent,
                      "The repeated Add cannot write the consumed draft back")
            let replay = await store.addJob(url: edited.url, title: edited.title, company: edited.company, location: edited.location, country: edited.country)
            try check(!replay && store.jobs.count == 1 && store.message == MobileApplicationPolicy.duplicateOpportunityMessage,
                      "A repeated Add is rejected as a duplicate and does not create a second record")
            let other = PhoneOpportunityDraft(url: "https://careers.example.com/jobs/after", title: "After", company: "After Co", location: "", country: "")
            try check(store.keepOpportunityDraft(other) && store.opportunityDraft == other,
                      "A different unfinished draft can still be saved after the consumed one")
            try check(store.keepOpportunityDraft(PhoneOpportunityDraft()) && !store.opportunityDraft.hasContent,
                      "Discard still clears that later draft")
            let reloaded = NativeApplicationsStore(folder: folder, credentials: tokens, clientFactory: { _, _ in service })
            let stored = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: folder.appendingPathComponent("phone-draft.json")))
            try check(reloaded.jobs.count == 1 && !reloaded.opportunityDraft.hasContent && reloaded.jobs[0]["url"]?.string == canonical
                      && reloaded.jobs[0]["company"]?.string == "New employer" && service.calls.isEmpty,
                      "Cold relaunch keeps one local job from the draft URL and does not contact a service")
            try check(stored.applicationRecords == [savedNote, applyNote] && stored.workspaceDrafts == [parked],
                      "Saved and Apply notes, and the other workspace's parked draft, stay isolated")
            let later = PhoneOpportunityDraft(url: "https://careers.example.com/jobs/after-relaunch", title: "Later role", company: "Later employer", location: "", country: "")
            try check(reloaded.keepOpportunityDraft(later) && reloaded.opportunityDraft == later,
                      "Cold relaunch can save a different unfinished draft")
            scenarios += 1
        }
        // Pending account deletion stops continuation immediately; later token revocation retains the phone draft.
        do {
            let service = TestService(); var deleting = false; var revoked = false
            service.handle = { call in
                if revoked { throw MobileApplicationError(message: "Revoked", statusCode: 401) }
                if call.route == "advance" { deleting = true }
                if deleting { throw MobileApplicationError(message: "Workspace is being deleted", statusCode: 409, code: "account_deleting") }
                return self.workspace(3, active: ["approved"], continuation: .string("client"))
            }
            let (store, _, tokens) = try fixture(initial(), service: service)
            await store.pollApprovedApplications()
            try check(store.connected && store.activePlanIDs.isEmpty && !store.requiresClientContinuation && store.plan == nil,
                      "Pending account deletion clears dispatch/review authority without discarding the phone draft")
            revoked = true; await store.refresh()
            try check(!store.connected && tokens.values.isEmpty && store.profile.firstName == "Example", "Completed deletion revokes the phone token and preserves its draft")
            await store.pollApprovedApplications()
            try check(service.calls.filter { $0.route == "advance" }.count == 1, "A deleted account cannot continue from cached authority")
            scenarios += 1
        }
        // Gesture classification keeps the exact request id; the current watch policy chooses its destination.
        do {
            let activeWatchID = UUID(uuidString: "00000000-0000-4000-8000-0000000000AA")!
            let watched = "career.search." + activeWatchID.uuidString + ".1733184000000"
            let card = CareerNotificationDiagnostics.response(actionIdentifier: CareerNotificationActions.defaultTap, requestIdentifier: watched)
            let opened = CareerNotificationDiagnostics.response(actionIdentifier: CareerNotificationActions.open, requestIdentifier: watched)
            let shown = CareerNotificationDiagnostics.foreground(identifier: watched)
            try check(card.signal == .cardTap && opened.signal == .openAction && shown.signal == .foreground
                && card.identifier == watched && opened.identifier == watched && shown.identifier == watched,
                "Card tap, Open action and foreground stay distinct while keeping the exact request id")
            try check(card.routeIdentifier == watched && opened.routeIdentifier == watched
                && shown.routeIdentifier == nil
                && CareerNotificationRoute.destination(for: watched, activeWatchID: activeWatchID) == .watchedSearch,
                "Card tap and Open pass the exact id to the active-watch router; foreground delivery does not navigate")
            guard let fixtureURL = notificationFixture else {
                throw MobileApplicationError(message: "Notification diagnostic fixture path was not set")
            }
            let fixture = try JSONDecoder().decode(NotificationTapFixture.self, from: Data(contentsOf: fixtureURL))
            let names = Set(fixture.events.map(\.name))
            try check(fixture.events.count == names.count && names == Set([
                "saved search card tap", "saved search open action", "saved search foreground",
                "follow-up card tap", "follow-up open action", "dismiss", "unknown action", "empty id", "unrelated card tap"
            ]), "The notification diagnostic fixture names each gesture once")
            for event in fixture.events {
                let decision: CareerNotificationDiagnostic
                switch event.event {
                case "response":
                    guard let action = event.action else { throw MobileApplicationError(message: "A response fixture needs an action identifier") }
                    decision = CareerNotificationDiagnostics.response(actionIdentifier: action, requestIdentifier: event.id)
                case "foreground":
                    try check(event.action == nil, "Foreground delivery has no action identifier")
                    decision = CareerNotificationDiagnostics.foreground(identifier: event.id)
                default:
                    throw MobileApplicationError(message: "Unknown notification diagnostic event")
                }
                let destination = decision.routeIdentifier.map {
                    CareerNotificationRoute.destination(for: $0, activeWatchID: activeWatchID)
                } ?? .none
                try check(decision.signal.rawValue == event.signal && decision.identifier == event.id
                    && decision.routeIdentifier == event.routeIdentifier && String(describing: destination) == event.destination,
                    "Notification diagnostic fixture case: " + event.name)
            }
            let english = CareerNotificationPresentation.category(openTitle: "Open")
            let arabic = CareerNotificationPresentation.category(openTitle: "فتح")
            try check(english.identifier == CareerNotificationActions.category
                && english.actions.count == 1 && english.actions[0].identifier == CareerNotificationActions.open
                && english.actions[0].title == "Open" && english.actions[0].options.contains(.foreground)
                && arabic.actions.count == 1 && arabic.actions[0].title == "فتح",
                "The system notification category exposes one foreground Open action in both languages")
            let searchContent = CareerNotificationPresentation.content(title: "New matching jobs", body: "Synthetic role")
            let searchRequest = UNNotificationRequest(identifier: watched, content: searchContent, trigger: nil)
            let followUpID = "career.followup.2026-12-25"
            let followUpContent = CareerNotificationPresentation.content(title: "Job follow-up", body: "Synthetic follow-up")
            let calendar = UNCalendarNotificationTrigger(dateMatching:
                DateComponents(year: 2026, month: 12, day: 25, hour: 9), repeats: false)
            let followUpRequest = UNNotificationRequest(identifier: followUpID, content: followUpContent, trigger: calendar)
            try check(searchRequest.identifier == watched
                && searchRequest.content.categoryIdentifier == english.identifier
                && searchRequest.trigger == nil
                && followUpRequest.identifier == followUpID
                && followUpRequest.content.categoryIdentifier == english.identifier
                && followUpRequest.trigger is UNCalendarNotificationTrigger,
                "System-composed immediate search and calendar follow-up requests retain their exact ids and Open category")
            scenarios += 1
        }
    }
}

private struct NotificationTapFixture: Decodable {
    struct Event: Decodable {
        var name: String
        var event: String
        var action: String?
        var id: String
        var signal: String
        var routeIdentifier: String?
        var destination: String
    }
    var events: [Event]
}

@main
struct MobileLifecycleCheck {
    @MainActor static func main() async {
        let suite = LifecycleSuite(); defer { suite.cleanup() }
        do {
            guard CommandLine.arguments.count == 2 else {
                throw MobileApplicationError(message: "Pass the shared phone-workspace-v1.json fixture path to the lifecycle check.")
            }
            let workspace = URL(fileURLWithPath: CommandLine.arguments[1])
            try suite.sharedPortableFixture(workspace)
            var root = workspace
            for _ in 0..<6 { root.deleteLastPathComponent() }
            suite.notificationFixture = root.appendingPathComponent("apple/Checks/Fixtures/notification-tap-diagnostic.json")
            try await suite.run()
            print("PASS \(suite.checks) application lifecycle assertions across \(suite.scenarios) scenarios")
        } catch {
            fputs(error.localizedDescription + "\n", stderr)
            exit(1)
        }
    }
}
