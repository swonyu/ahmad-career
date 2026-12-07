import Foundation

@MainActor @main
struct ManualAddFeedbackCheck {
    static func main() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("career-add-feedback-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = NativeApplicationsStore(folder: folder)
        for number in 1...2 {
            let draft = PhoneOpportunityDraft(url: "https://careers.example.com/jobs/feedback-\(number)",
                                              title: "Role \(number)", company: "Example employer")
            precondition(store.keepOpportunityDraft(draft))
            let added = await store.addJob(url: draft.url, title: draft.title, company: draft.company,
                                           location: draft.location, country: draft.country)
            precondition(added && store.message == "Opportunity saved on this phone.")
            precondition(store.containsOpportunity(url: draft.url))
        }

        let invalid = await store.addJob(url: "bad link", title: "Invalid", company: "Example employer",
                                         location: "", country: "")
        precondition(!invalid && store.message == MobileApplicationPolicy.invalidJobLinkMessage)
        precondition(store.jobs.count == 2)
        print("PASS manual Add feedback: two saved opportunities and an invalid link error")
    }
}
