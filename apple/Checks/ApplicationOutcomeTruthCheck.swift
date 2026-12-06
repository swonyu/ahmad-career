import Foundation
import Darwin

/// Fictional, local-only outcome evidence. This service has no HTTP implementation.
@MainActor
private final class OutcomeTokens: ApplicationTokenStore {
    func load(account: String) throws -> String? { account == "offline-area10" ? "synthetic-area10-token" : nil }
    func save(_ token: String, account: String) throws {}
    func remove(account: String) throws {}
}

@MainActor
private final class OutcomeService: MobileApplicationServing {
    let origin = URL(string: "https://career-ui.example")!
    var token: String?
    let snapshot: [String: ApplicationValue]
    let offline: Bool
    var reads = 0
    var rejected = 0
    init(snapshot: [String: ApplicationValue], offline: Bool = false) {
        self.snapshot = snapshot; self.offline = offline
    }
    func request(_ route: String, method: String, body: [String: ApplicationValue]?) async throws -> [String: ApplicationValue] {
        guard route == "workspace", method == "GET", body == nil else {
            rejected += 1
            throw MobileApplicationError(message: "The Area 10 fixture permits one workspace read only.")
        }
        reads += 1
        if offline { throw URLError(.notConnectedToInternet) }
        return snapshot
    }
    func invalidate() {}
}

@main
struct ApplicationOutcomeTruthCheck {
    @MainActor
    static func main() async {
        do {
            guard CommandLine.arguments.count == 3 else { throw CocoaError(.fileReadInvalidFileName) }
            let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
            let report = URL(fileURLWithPath: CommandLine.arguments[2])
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            var assertions = 0
            var failures: [String] = []
            var observations: [[String: Any]] = []
            func check(_ condition: Bool, _ name: String) {
                assertions += 1
                if !condition { failures.append(name); print("FAIL " + name) }
            }
            var candidate = PhoneApplicationProfile()
            candidate.firstName = "Fictional"; candidate.lastName = "Candidate"
            candidate.email = "fictional@example.invalid"
            var profile = candidate.payload()
            profile["revision"] = .number(8)
            profile["resume"] = .object(["name": .string("CV-B.pdf"), "mime": .string("application/pdf"),
                "size": .number(512), "sha256": .string(String(repeating: "a", count: 64))])
            let job: [String: ApplicationValue] = ["id": .string("manual"),
                "url": .string("https://example.com/synthetic/area10/manual"),
                "title": .string("Fictional Riyadh analyst"), "company": .string("Synthetic Saudi Studio"),
                "location": .string("Riyadh"), "country": .string("SA")]
            func attempt(_ id: String, state: String) -> [String: ApplicationValue] {
                var value: [String: ApplicationValue] = ["id": .string(id), "attemptId": .string(id),
                    "state": .string(state), "title": .string("Synthetic " + id), "company": .string("Synthetic Saudi Studio"),
                    "provider": .string("lever"), "evidenceMode": .string("live"),
                    "createdAt": .string("2026-11-21T18:00:00Z"), "dispatchedAt": .string("2026-11-21T18:00:01Z"),
                    "resumeName": .string("CV-A.pdf"), "profileRevision": .number(7)]
                if state == "confirmed" {
                    value["applicationId"] = .string("synthetic-example-" + id)
                    value["confirmedAt"] = .string("2026-11-21T18:00:02Z")
                }
                return value
            }
            func labels(_ rows: [[String: ApplicationValue]]) -> [String: String] {
                Dictionary(uniqueKeysWithValues: rows.map {
                    ($0["id"]?.string ?? "", MobileApplicationPolicy.stateTitle(MobileApplicationPolicy.displayState($0),
                        test: $0["evidenceMode"]?.string == "test"))
                })
            }
            let corruptions: [(String, String, String, ApplicationValue)] = [
                ("bad-confirmed-date", "confirmed", "confirmedAt", .string("not-a-date")),
                ("bad-dispatched-date", "confirmed", "dispatchedAt", .string("not-a-date")),
                ("numeric-provider-id", "confirmed", "applicationId", .number(42)),
                ("blank-provider-id", "confirmed", "applicationId", .string("   ")),
                ("nul-provider-id", "confirmed", "applicationId", .string("\u{0000}")),
                ("control-in-provider-id", "confirmed", "applicationId", .string("older-\u{0007}receipt")),
                ("invisible-provider-id", "confirmed", "applicationId", .string("\u{200B}\u{FE0F}\u{2066}\u{2069}")),
                ("malformed-rejection", "rejected", "confirmedAt", .string("not-a-date")),
                ("malformed-stop", "cancelled", "dispatchedAt", .string("not-a-date"))
            ]
            for (name, rawState, field, invalid) in corruptions {
                let folder = root.appendingPathComponent(name + "-" + UUID().uuidString)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                var initial = PhoneApplicationState()
                initial.connect(address: "https://career-ui.example", workspace: "offline-area10-workspace",
                    account: "offline-area10", server: try ApplicationServerProfile(profile))
                let file = folder.appendingPathComponent("phone-draft.json")
                try JSONEncoder().encode(initial).write(to: file)
                var malformed = attempt("malformed", state: rawState); malformed[field] = invalid
                if rawState == "cancelled" { malformed["dispatchCount"] = .number(0) }
                let rows = [attempt("confirmed", state: "confirmed"), attempt("rejected", state: "rejected"), malformed]
                let snapshot: [String: ApplicationValue] = ["ok": .bool(true), "workspaceId": .string("offline-area10-workspace"),
                    "profile": .object(profile), "jobs": .array([.object(job)]),
                    "attempts": .array(rows.map(ApplicationValue.object)), "recoverablePlans": .array([]),
                    "activePlanIds": .array([]), "mode": .string("test"),
                    "capabilities": .object(["liveEnabled": .bool(false)])]
                let service = OutcomeService(snapshot: snapshot)
                let tokens = OutcomeTokens()
                let store = NativeApplicationsStore(folder: folder, credentials: tokens,
                    clientFactory: { _, token in service.token = token; return service })
                let refreshed = await store.refresh()
                check(refreshed, name + ": authenticated fictional snapshot accepted")
                let expected = ["confirmed": "Confirmed", "rejected": "Not accepted", "malformed": "Needs verification"]
                check(labels(store.displayAttempts) == expected, name + ": fresh outcome labels stay distinct")
                check(store.attempts == rows, name + ": raw fresh receipt evidence is unchanged")
                check(store.displayConfirmedApplicationCount == 1 && store.displayUncertainApplicationCount == 1,
                    name + ": only the valid provider fixture contributes to confirmed count")
                check(!MobileApplicationPolicy.receiptIsSettled(malformed)
                    && !MobileApplicationPolicy.stoppedBeforeSend(malformed),
                    name + ": malformed fresh evidence cannot settle or prove an unsent stop")
                guard let context = store.recordEditContext(for: job) else { throw CocoaError(.coderInvalidValue) }
                var draft = PhoneRecordDraft()
                draft.stage = .applied; draft.manualResumeName = "Self-entered-CV-A.pdf"
                check(store.saveRecord(draft, context: context), name + ": private Applied mark saves")
                check(store.hasVisibleAppliedRecord(job) && labels(store.displayAttempts) == expected,
                    name + ": manual mark never creates a receipt")
                let saved = try Data(contentsOf: file)
                let offlineService = OutcomeService(snapshot: snapshot, offline: true)
                let reopened = NativeApplicationsStore(folder: folder, credentials: tokens,
                    clientFactory: { _, token in offlineService.token = token; return offlineService })
                let offlineRefresh = await reopened.refresh()
                check(!offlineRefresh && reopened.showingSavedApplicationHistory,
                    name + ": cold offline reopen identifies saved history")
                check(labels(reopened.displayAttempts) == expected, name + ": cold reopen preserves all three outcome labels")
                check(reopened.displayConfirmedApplicationCount == 1 && reopened.displayUncertainApplicationCount == 1,
                    name + ": cold counts do not erase or promote malformed evidence")
                if let uncertain = reopened.displayAttempts.first(where: { $0["id"]?.string == "malformed" }) {
                    check(!MobileApplicationPolicy.isVerified(uncertain) && !MobileApplicationPolicy.receiptIsSettled(uncertain)
                        && !MobileApplicationPolicy.stoppedBeforeSend(uncertain)
                        && uncertain["applicationId"] == nil && uncertain["dispatchedAt"] == nil && uncertain["confirmedAt"] == nil,
                        name + ": cached uncertainty cannot become proof of submission or a safe stop")
                } else { check(false, name + ": cached uncertainty remains available for verification") }
                check(reopened.hasVisibleAppliedRecord(job) && reopened.currentRecord(for: job)?.manualResumeName == "Self-entered-CV-A.pdf",
                    name + ": manual mark survives separately")
                check(reopened.attempts.isEmpty && reopened.plan == nil && reopened.recoverablePlans.isEmpty
                    && reopened.activePlanIDs.isEmpty && !reopened.submissionAvailable && !reopened.canExportApplicationReceipts,
                    name + ": cached display has no submission or export authority")
                check(reopened.profile.resumeName == "CV-B.pdf" && reopened.revision == 8
                    && reopened.displayAttempts.allSatisfy { ApplicationCVDetails(attempt: $0).resumeName == "CV-A.pdf"
                        && ApplicationCVDetails(attempt: $0).profileRevision == 7 },
                    name + ": current B and historical A remain separate")
                check(service.reads == 1 && offlineService.reads == 1 && service.rejected == 0 && offlineService.rejected == 0,
                    name + ": no mutation or employer request was attempted")
                check(try Data(contentsOf: file) == saved, name + ": offline refresh preserves saved bytes")
                observations.append(["case": name, "freshLabels": labels(store.displayAttempts),
                    "coldLabels": labels(reopened.displayAttempts), "savedHistory": reopened.showingSavedApplicationHistory,
                    "manualApplied": reopened.hasVisibleAppliedRecord(job),
                    "rawFreshUnchanged": store.attempts == rows, "networkImplementation": false])
            }
            let invalidMetadata: [(String, String, ApplicationValue)] = [
                ("invalid-cv", "resumeName", .string("../bad.pdf")),
                ("empty-state", "state", .string("")),
                ("oversized-state", "state", .string(String(repeating: "x", count: 41))),
                ("invalid-created-date", "createdAt", .string("not-a-date")),
                ("test-request-live-evidence", "mode", .string("test")),
                ("live-request-test-evidence", "evidenceMode", .string("test")),
                ("invalid-mode-type", "mode", .bool(true)),
                ("invalid-recovery-proof", "_careerHistoricalText", .bool(true))
            ]
            for (name, field, invalid) in invalidMetadata {
                let folder = root.appendingPathComponent(name + "-" + UUID().uuidString)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                var initial = PhoneApplicationState()
                initial.connect(address: "https://career-ui.example", workspace: "offline-area10-workspace",
                    account: "offline-area10", server: try ApplicationServerProfile(profile))
                let file = folder.appendingPathComponent("phone-draft.json")
                try JSONEncoder().encode(initial).write(to: file)
                var malformed = attempt("malformed", state: "confirmed")
                let modeField = field == "mode" || field == "evidenceMode"
                if modeField {
                    malformed["mode"] = .string("live")
                } else {
                    malformed["confirmedAt"] = .string("not-a-date")
                }
                malformed[field] = invalid
                let snapshot: [String: ApplicationValue] = ["ok": .bool(true), "workspaceId": .string("offline-area10-workspace"),
                    "profile": .object(profile), "jobs": .array([.object(job)]), "attempts": .array([.object(malformed)]),
                    "recoverablePlans": .array([]), "activePlanIds": .array([]), "mode": .string("test"),
                    "capabilities": .object(["liveEnabled": .bool(false)])]
                let service = OutcomeService(snapshot: snapshot)
                let tokens = OutcomeTokens()
                let store = NativeApplicationsStore(folder: folder, credentials: tokens,
                    clientFactory: { _, token in service.token = token; return service })
                let read = await store.refresh()
                check(read && store.attempts == [malformed], name + ": fresh source remains unchanged")
                if modeField {
                    check(labels(store.displayAttempts) == ["malformed": "Needs verification"]
                        && store.displayConfirmedApplicationCount == 0 && store.displayUncertainApplicationCount == 1,
                        name + ": contradictory or invalid mode remains unverified and uncounted")
                    check(!MobileApplicationPolicy.receiptIsSettled(malformed),
                        name + ": contradictory or invalid mode cannot settle an application batch")
                }
                let saved = try JSONDecoder().decode(PhoneApplicationState.self, from: Data(contentsOf: file))
                check(saved.savedApplicationHistory == nil, name + ": unrelated invalid metadata is not repaired by receipt fallback")
                let reopened = NativeApplicationsStore(folder: folder, credentials: tokens,
                    clientFactory: { _, _ in OutcomeService(snapshot: snapshot, offline: true) })
                check(reopened.displayAttempts.isEmpty && !reopened.showingSavedApplicationHistory && !reopened.canExportApplicationReceipts,
                    name + ": invalid cache gains no display or export authority")
            }
            let compatibleIDs = ["receipt/legacy:73", "طلب-٢٤٦-ت\u{200D}ي"]
            for id in compatibleIDs {
                var legacy = attempt("legacy", state: "confirmed")
                legacy["applicationId"] = .string(id)
                legacy["mode"] = .null
                legacy.removeValue(forKey: "dispatchedAt")
                legacy.removeValue(forKey: "confirmedAt")
                check(MobileApplicationPolicy.isVerified(legacy) && MobileApplicationPolicy.receiptIsSettled(legacy),
                    "An opaque legacy ID still supports a receipt without explicit mode or timestamps")
                check(PhoneApplicationHistoryEntry(projecting: legacy)?.value["applicationId"] == .string(id),
                    "The offline cache preserves opaque legacy ID bytes")
            }
            let value: [String: Any] = ["result": failures.isEmpty ? "PASS" : "FAIL", "assertions": assertions,
                "scenarios": corruptions.count + invalidMetadata.count + compatibleIDs.count, "failures": failures, "observations": observations,
                "scope": "Fictional provider-classification fixtures only. No real receipt, CV upload or application submission."]
            try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]).write(to: report)
            print("\(failures.isEmpty ? "PASS" : "FAIL") \(assertions) application-outcome assertions across \(corruptions.count + invalidMetadata.count + compatibleIDs.count) outcome and validation scenarios; failures=\(failures.count)")
            if !failures.isEmpty { exit(1) }
        } catch {
            fputs("FAIL \(error)\n", stderr); exit(1)
        }
    }
}
