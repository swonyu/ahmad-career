import Foundation

@MainActor private final class OrganizationTokens: ApplicationTokenStore {
    func load(account: String) throws -> String? { nil }
    func save(_ token: String, account: String) throws { preconditionFailure("Read-only check must not save a credential") }
    func remove(account: String) throws { preconditionFailure("Read-only check must not remove a credential") }
}

@main enum SavedOrganizationCheck {
    typealias Row = [String: ApplicationValue]
    @MainActor static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("saved-organization-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        var state = PhoneApplicationState()
        let employers = ["Synthetic Cedar", "Synthetic Beacon", "شركة تجريبية", "", "  Synthetic Cedar  ", "synthetic cedar"]
        for index in 0..<120 {
            let row: Row = ["id": .string(String(format: "local-organization-%03d", index)),
                "url": .string("https://example.com/synthetic/saved-organization/\(index)"),
                "title": .string(index == 119 ? "محاسب الرواتب" : [5, 11].contains(index) ? "Fictional equal title" : "Fictional role \(119 - index)"),
                "company": .string(employers[index % employers.count]), "location": .string(index % 2 == 0 ? "Riyadh" : "Jeddah"),
                "country": .string("SA"), "localOnly": .bool(true)]
            state.jobs.append(row)
            if index % 3 == 0 {
                var record = PhoneOpportunityRecord(scope: PhoneRecordScope(), job: PhoneRecordJob(row))
                record.id = String(format: "CF320000-0000-4000-8000-%012d", index)
                record.updatedAt = "2026-12-06T06:00:00Z"
                record.stage = [.saved, .applied, .interview, .offer, .closed][index % 5]
                record.appliedElsewhere = record.stage.marksApplied
                record.appliedOn = record.appliedElsewhere ? "2026-12-05" : ""
                record.note = "Fictional retained note \(index)"
                record.followUpOn = record.stage == .closed ? "" : "2030-01-10"
                state.applicationRecords.append(record)
            }
        }
        // A record-only row and an unresolved conflict must remain distinct and unchanged.
        var orphan = state.applicationRecords[0]
        orphan.id = "CF320000-0000-4000-8000-000000000999"
        orphan.job = PhoneRecordJob(["url": .string("https://example.com/synthetic/saved-organization/record-only"),
            "title": .string("Fictional retained record"), "company": .string("Synthetic Beacon"), "location": .string("Riyadh"), "country": .string("SA")])
        orphan.note = "Retained fictional record only"
        state.applicationRecords.append(orphan)
        var conflict = state.applicationRecords[1]
        conflict.id = "CF320000-0000-4000-8000-000000000998"
        conflict.stage = .closed; conflict.note = "Conflicting fictional version"; conflict.followUpOn = ""
        state.applicationRecords.append(conflict)
        let file = root.appendingPathComponent("phone-draft.json")
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(state).write(to: file)
        let initialBytes = try Data(contentsOf: file)
        func open() -> NativeApplicationsStore {
            NativeApplicationsStore(folder: root, credentials: OrganizationTokens()) { _, _ in
                preconditionFailure("Saved organization must not create a service")
            }
        }
        let store = open()
        precondition(store.message == nil, "The real store must accept the fictional existing workspace")
        let original = store.savedOpportunities
        precondition(original.count == 121 && original.contains { $0["recordOnly"]?.bool == true })
        let byID = Dictionary(uniqueKeysWithValues: original.map { ($0["id"]!.string!, $0) })
        func groups(_ rows: [Row], sort: NativeSavedSort, grouped: Bool, locale: String) -> [NativeSavedGroup<Row>] {
            NativeSavedOrganization.groups(rows, sort: sort, grouped: grouped, locale: Locale(identifier: locale),
                title: { $0["title"]?.string ?? "" }, employer: { $0["company"]?.string ?? "" }, identity: { $0["id"]?.string ?? "" },
                stageRank: { row in
                    let active = store.recordVersions(for: row).filter { !$0.archived }
                    if active.count > 1 { return PhoneApplicationStage.allCases.count }
                    return active.first.flatMap { PhoneApplicationStage.allCases.firstIndex(of: $0.stage) } ?? 0
                })
        }
        var combinations = 0
        for locale in ["en", "ar"] {
            for sort in NativeSavedSort.allCases {
                for grouped in [false, true] {
                    let result = groups(original, sort: sort, grouped: grouped, locale: locale)
                    let rows = result.flatMap(\.rows)
                    precondition(rows.count == original.count && Set(rows.map { $0["id"]!.string! }) == Set(byID.keys))
                    for row in rows { precondition(byID[row["id"]!.string!] == row, "Organization must preserve every original field") }
                    let repeated = groups(Array(original.reversed()), sort: sort, grouped: grouped, locale: locale).flatMap(\.rows)
                    precondition(rows == repeated, "Output must be deterministic for stable IDs, not input arrival order")
                    if grouped {
                        precondition(result.count == 4 && result.last?.employer == "", "Missing employer is explicit and ordered last")
                        let cedar = result.first { $0.id == "employer:synthetic cedar" }!
                        precondition(cedar.rows.count == 60, "Case and surrounding whitespace may group display labels without merging rows")
                    } else { precondition(result.count == 1 && result[0].employer == nil) }
                    combinations += 1
                }
            }
        }
        let titleRows = groups(original, sort: .title, grouped: false, locale: "en").flatMap(\.rows)
        let employerRows = groups(original, sort: .employer, grouped: false, locale: "en").flatMap(\.rows)
        let stageRows = groups(original, sort: .trackingStage, grouped: false, locale: "en").flatMap(\.rows)
        let stageIDs = stageRows.compactMap { $0["id"]?.string }
        precondition(stageIDs.firstIndex(of: "local-organization-000")! < stageIDs.firstIndex(of: "local-organization-006")!
            && stageIDs.firstIndex(of: "local-organization-006")! < stageIDs.firstIndex(of: "local-organization-012")!
            && stageIDs.last == "local-organization-003", "User-marked stages sort without treating conflicted records as a known stage")
        precondition(titleRows != employerRows && employerRows.first?["company"]?.string == "Synthetic Beacon")
        precondition(titleRows.filter { $0["title"]?.string == "Fictional equal title" }.map { $0["id"]!.string! }
            == ["local-organization-005", "local-organization-011"], "Equal title/employer keys use original row IDs as the tie breaker")
        let needle = original.filter { NativeSavedSearch.matches([ $0["title"]?.string ?? "", $0["company"]?.string ?? "", $0["location"]?.string ?? "" ], query: "مُحاسب الرواتب") }
        precondition(needle.count == 1 && needle[0]["id"]?.string == "local-organization-119")
        precondition(groups(needle, sort: .employer, grouped: true, locale: "ar").flatMap(\.rows) == needle)
        let noMatches = original.filter { NativeSavedSearch.matches([$0["title"]?.string ?? ""], query: "no-such-fictional-role") }
        precondition(groups(noMatches, sort: .title, grouped: true, locale: "en").isEmpty)
        precondition(groups(original, sort: .title, grouped: false, locale: "en").flatMap(\.rows).count == 121, "Reset restores every saved row")
        let reloaded = open()
        precondition(reloaded.savedOpportunities == original, "Cold reopen preserves all saved and record-only rows")
        let finalBytes = try Data(contentsOf: file)
        precondition(finalBytes == initialBytes, "Organization/search must not write statuses, notes, dates, records, or storage")
        precondition(store.attempts.isEmpty && reloaded.attempts.isEmpty, "No submission history may be manufactured")
        print("Saved organization: 121 fictional rows, 12 sort/group/locale combinations passed")
        print("Arabic search, empty search, reset, deterministic ties and missing employers passed")
        print("Existing store bytes unchanged; record-only row, conflicting records, statuses, notes, dates and cold reopen preserved; no service or application attempts")
    }
}
