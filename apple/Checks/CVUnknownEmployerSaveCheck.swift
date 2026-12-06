import Foundation

@MainActor @main
struct CVUnknownEmployerSaveCheck {
    static func main() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("career-unknown-employer-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let stamp = ISO8601DateFormatter().string(from: Date())
        let job = DiscoveryJob(id: "headcount:sa:fixture", sourceId: "headcount:sa", sourceName: "Headcount Labs",
            provider: "headcount", title: "Clinical Supply Lead", company: "",
            url: "https://careers.example.com/jobs/fictional-headcount", location: "Riyadh, Saudi Arabia",
            country: "SA", remote: false, summary: "", publishedAt: stamp, updatedAt: nil,
            checkedAt: stamp, stale: false, autoApplySupported: false)
        let store = NativeApplicationsStore(folder: folder)
        let added = await store.saveDiscoveredOpportunity(job)
        precondition(added)
        precondition(store.message == "Opportunity saved on this phone only. The employer was not included; check the original posting before applying.")
        let first = store.jobs.first!
        precondition(first["company"]?.string == "" && first["localOnly"]?.bool == true)
        let reopened = NativeApplicationsStore(folder: folder)
        let saved = reopened.jobs.first!
        precondition(saved["company"]?.string == "" && saved["sourceName"]?.string == "Headcount Labs")
        precondition(reopened.savedOpportunities.contains { $0["url"]?.string == job.url })
        let bytes = try Data(contentsOf: folder.appendingPathComponent("phone-draft.json"))
        let record = String(decoding: bytes, as: UTF8.self)
        precondition(!record.contains("Employer shown on original posting") && !record.contains("Employer on original posting"))
        precondition(NativeApplicationsStore.needsEmployerBeforeReview(saved))
        reopened.selected = [saved["id"]!.string!]
        await reopened.prepare()
        precondition(reopened.plan == nil && reopened.selected.count == 1)
        precondition(reopened.message == "Opportunity saved on this phone only. The employer was not included; check the original posting before applying.")
        let afterAttempt = try Data(contentsOf: folder.appendingPathComponent("phone-draft.json"))
        precondition(afterAttempt == bytes)
        print("PASS unknown Headcount employer saves locally and reopens without invented company")

        let translations = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let arabic = try PropertyListSerialization.propertyList(from: translations, format: nil) as! [String: String]
        precondition(arabic["Employer shown on original posting"] == "اسم جهة العمل موجود في الإعلان الأصلي")
        precondition(arabic["Opportunity saved on this phone only. The employer was not included; check the original posting before applying."] ==
            "حُفظت الوظيفة على هذا الهاتف فقط. لم يُدرج اسم جهة العمل؛ تحقق من الإعلان الأصلي قبل التقديم.")
        print("PASS Arabic display hint and Save message are localized without entering stored employer data")
    }
}
