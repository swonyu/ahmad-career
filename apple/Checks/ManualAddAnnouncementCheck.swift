import Foundation
import Combine

@MainActor @main
struct ManualAddAnnouncementCheck {
    static func main() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("career-add-announcement-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = NativeApplicationsStore(folder: folder)
        var messageChanges: [String] = []
        let sink = store.$message.removeDuplicates().sink { if let value = $0 { messageChanges.append(value) } }
        defer { sink.cancel() }
        var speech = NativeApplyAnnouncementState()

        for number in 1...2 {
            let draft = PhoneOpportunityDraft(url: "https://careers.example.com/jobs/speech-\(number)",
                                              title: "Role \(number)", company: "Example employer")
            precondition(store.keepOpportunityDraft(draft))
            let added = await store.addJob(url: draft.url, title: draft.title, company: draft.company,
                                           location: draft.location, country: draft.country)
            precondition(added && store.message == "Opportunity saved on this phone.")
            if number == 1 {
                precondition(speech.observe(store.message, addEditorPresented: true) == nil,
                             "The hidden Apply screen must not speak before the Add sheet closes")
            }
            speech.completedAdd(store.message)
            precondition(speech.dismissedAdd() == "Opportunity saved on this phone.",
                         "Each successful Add needs one completion announcement")
            precondition(speech.dismissedAdd() == nil, "Dismissal cannot replay a completion")
            precondition(speech.observe(store.message, addEditorPresented: false) == nil,
                         "Returning to Apply cannot replay the same completion")
        }
        precondition(store.jobs.count == 2 && messageChanges.count == 1,
                     "The actual store keeps identical text across distinct successful Adds")

        let invalid = await store.addJob(url: "bad link", title: "Invalid", company: "Example employer",
                                         location: "", country: "")
        precondition(!invalid)
        precondition(speech.observe(store.message, addEditorPresented: true) == nil)
        precondition(speech.dismissedAdd() == nil, "A failed Add must not create a success announcement")
        precondition(speech.observe(store.message, addEditorPresented: false) == nil,
                     "An editor error must not replay after Cancel")

        var reordered = NativeApplyAnnouncementState()
        reordered.completedAdd("Opportunity saved.")
        precondition(reordered.observe("Opportunity saved.", addEditorPresented: true) == nil)
        precondition(reordered.dismissedAdd() == "Opportunity saved.")
        precondition(reordered.observe("Opportunity saved.", addEditorPresented: false) == nil)
        precondition(reordered.dismissedAdd() == nil)
        var missingMessage = NativeApplyAnnouncementState()
        missingMessage.completedAdd(nil)
        precondition(missingMessage.dismissedAdd() == "Saved in your application workspace")
        precondition(missingMessage.dismissedAdd() == nil)
        var ordinary = NativeApplyAnnouncementState()
        precondition(ordinary.observe("Review up to 20 opportunities in one batch.", addEditorPresented: false)
                     == "Review up to 20 opportunities in one batch.")
        precondition(ordinary.observe("Review up to 20 opportunities in one batch.", addEditorPresented: false) == nil)
        precondition(ordinary.observe(nil, addEditorPresented: false) == nil)
        precondition(ordinary.observe("Review up to 20 opportunities in one batch.", addEditorPresented: false)
                     == "Review up to 20 opportunities in one batch.")
        print("PASS manual Add announcements: two real saves, one same-text store change, two completions, no failure or navigation replay")
    }
}
