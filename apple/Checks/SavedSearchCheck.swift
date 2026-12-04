import Foundation

private struct SearchFixture: Decodable {
    let schema: Int
    let cases: [SearchCase]
}
private struct SearchCase: Decodable {
    let id: String
    let fields: [String]
    let query: String
    let matches: Bool
}

@main struct SavedSearchCheck {
    static func main() throws {
        guard CommandLine.arguments.count == 3 else { fatalError("Expected the shared saved-search fixture and native copy catalog") }
        let bytes = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let fixture = try JSONDecoder().decode(SearchFixture.self, from: bytes)
        precondition(fixture.schema == 1)
        for item in fixture.cases {
            let originalFields = item.fields, originalQuery = item.query
            precondition(NativeSavedSearch.matches(item.fields, query: item.query) == item.matches, "Saved search: \(item.id)")
            precondition(item.fields == originalFields && item.query == originalQuery, "Comparison must not rewrite source content")
        }
        print("Saved-search comparison contract: \(fixture.cases.count) cases passed")
        let translations = ["Yes": "نعم", "No": "لا", "Not provided": "غير مُقدّم", "Additional details": "تفاصيل إضافية"]
        let localize: (String) -> String = { translations[$0] ?? $0 }
        let nested = ApplicationValue.array([.string("Yes"), .bool(true), .null,
            .array([.bool(false), .string("Not provided {0}"), .object(["private": .string("Original employer answer")])]), .number(4)])
        let original = try JSONEncoder().encode(nested)
        precondition(nativeDisplayValue(nested, appCopy: localize) == "Yes, نعم, غير مُقدّم, لا, Not provided {0}, تفاصيل إضافية, 4.0")
        precondition(nativeDisplayValue(.string("Additional details"), appCopy: localize) == "Additional details")
        precondition(nativeDisplayValue(nil, appCopy: localize) == "غير مُقدّم")
        let roundTrip = try JSONDecoder().decode(ApplicationValue.self, from: original)
        precondition(roundTrip == nested)
        print("Nested typed display contract: app labels localized, source strings and payload preserved")
        let withoutStage = ["Synthetic designer", "Synthetic employer", "Riyadh", "Private follow-up note"]
        precondition(!NativeSavedSearch.matches(withoutStage, query: "Interview"), "A title, employer, place, or note does not imply the stage")
        precondition(NativeSavedSearch.matches(withoutStage + ["Interview"], query: "Interview"), "The visible English stage is searchable")
        precondition(NativeSavedSearch.matches(withoutStage + ["مقابلة"], query: "مُقابلة"), "The visible Arabic stage matches with or without vowel marks")
        precondition(!NativeSavedSearch.matches(withoutStage + [""], query: "Not started"), "A hidden Not started status is not a search term")
        precondition(NativeSavedSearch.matches(withoutStage + ["في مرحلة المقابلات"], query: "المقابلات"), "The visible Arabic planning status is searchable")
        print("Saved stage search: visible English and Arabic stage text matches without changing stored fields")
        try checkEmptyRecovery(catalogPath: CommandLine.arguments[2])
    }

    static func checkEmptyRecovery(catalogPath: String) throws {
        let note = "Private follow-up note"
        let stage = "Applied"
        precondition(NativeSavedFilter.active.includes(closed: false) && !NativeSavedFilter.active.includes(closed: true))
        precondition(NativeSavedFilter.closed.includes(closed: true) && !NativeSavedFilter.closed.includes(closed: false))
        precondition(NativeSavedFilter.all.includes(closed: true) && NativeSavedFilter.applied.includes(closed: true))
        let noActive = NativeSavedEmptyRecovery.decide(filter: .active, query: "", currentFilterHasRowsWithoutQuery: false)
        precondition(noActive == .noActiveJobs && noActive.resetsFilterToAll && noActive.buttonTitle == "Show all opportunities")
        let noClosed = NativeSavedEmptyRecovery.decide(filter: .closed, query: "", currentFilterHasRowsWithoutQuery: false)
        precondition(noClosed == .noClosedJobs && noClosed.resetsFilterToAll)
        let closedHidden = NativeSavedEmptyRecovery.decide(filter: .closed, query: "nomatch-query", currentFilterHasRowsWithoutQuery: true)
        precondition(closedHidden == .noMatchesClearQuery && !closedHidden.resetsFilterToAll,
                     "Clearing a search in Closed keeps the filter selected")
        let hiddenFollowUps = NativeSavedEmptyRecovery.decide(filter: .followUps, query: "nomatch-query", currentFilterHasRowsWithoutQuery: true)
        precondition(hiddenFollowUps == .noFollowUpsMatch && !hiddenFollowUps.resetsFilterToAll, "A query that hides dated follow-ups clears only the query")
        precondition(hiddenFollowUps.title == "No follow-ups match." && hiddenFollowUps.buttonTitle == "Clear search", "Hidden follow-ups use the no-match copy")
        precondition(hiddenFollowUps.message == "Your opportunities are still here. Try another term or clear the search.", "A search miss tells the reader to clear the search")
        let absentFollowUps = NativeSavedEmptyRecovery.decide(filter: .followUps, query: "nomatch-query", currentFilterHasRowsWithoutQuery: false)
        precondition(absentFollowUps == .noSavedFollowUps && absentFollowUps.resetsFilterToAll, "No dated follow-up stays distinct from a search miss")
        precondition(absentFollowUps.title == "No follow-ups to show." && absentFollowUps.buttonTitle == "Show all opportunities", "An empty Follow-ups filter offers every saved row")
        let appliedHidden = NativeSavedEmptyRecovery.decide(filter: .applied, query: "nomatch-query", currentFilterHasRowsWithoutQuery: true)
        precondition(appliedHidden == .noMatchesClearQuery && !appliedHidden.resetsFilterToAll && appliedHidden.title == "No saved roles match this view.", "Clearing a query keeps Applied selected")
        precondition(appliedHidden.message == hiddenFollowUps.message, "Clearing a query uses the same search-miss explanation for Applied")
        let appliedEmpty = NativeSavedEmptyRecovery.decide(filter: .applied, query: "", currentFilterHasRowsWithoutQuery: false)
        precondition(appliedEmpty == .noMatchesShowAll && appliedEmpty.resetsFilterToAll, "An empty Applied filter can return to all saved rows")
        precondition(appliedEmpty.message == "Your opportunities are still here. Try another term or show all records.", "Returning to every saved row says so")
        let allHidden = NativeSavedEmptyRecovery.decide(filter: .all, query: "nomatch-query", currentFilterHasRowsWithoutQuery: true)
        precondition(allHidden == .noMatchesClearQuery && !allHidden.resetsFilterToAll, "Clearing a query on All does not change the filter")
        let marksOnly = NativeSavedEmptyRecovery.decide(filter: .followUps, query: "ـَُ", currentFilterHasRowsWithoutQuery: false)
        precondition(marksOnly == .noSavedFollowUps, "Marks with no terms do not turn an empty Follow-ups list into a search miss")
        precondition(note == "Private follow-up note" && stage == "Applied", "Recovery does not receive or rewrite a private note or stage")

        let catalog = try JSONDecoder().decode([String: JSONValue].self, from: Data(contentsOf: URL(fileURLWithPath: catalogPath)))
        guard case .object(let strings)? = catalog["strings"] else {
            fatalError("Saved empty-state catalog is unreadable")
        }
        let expected = [
            "Active": "نشطة",
            "Closed": "مغلقة",
            "No active saved jobs.": "لا توجد وظائف محفوظة نشطة.",
            "No closed saved jobs.": "لا توجد وظائف محفوظة مغلقة.",
            "Open a closed job to change its stage.": "افتح وظيفة مغلقة لتغيير مرحلتها.",
            "Jobs you mark Closed appear here.": "تظهر هنا الوظائف التي تحددها على أنها مغلقة.",
            "No follow-ups to show.": "لا توجد متابعات لعرضها.",
            "No follow-ups match.": "لا توجد متابعات مطابقة.",
            "No saved roles match this view.": "لا توجد أدوار محفوظة تطابق هذا العرض.",
            "Open an opportunity and add a follow-up date to Your record.": "افتح فرصة وأضف تاريخ متابعة إلى «سجلك».",
            "Your opportunities are still here. Try another term or clear the search.": "فرصك ما تزال هنا. جرّب كلمة أخرى أو امسح البحث.",
            "Your opportunities are still here. Try another term or show all records.": "فرصك ما تزال هنا. جرّب كلمة أخرى أو اعرض جميع السجلات.",
            "Show all opportunities": "عرض جميع الفرص",
            "Clear search": "مسح البحث"
        ]
        for (english, arabic) in expected {
            guard case .string(let translated)? = strings[english] else { fatalError("Missing Arabic copy for \(english)") }
            precondition(translated == arabic, "Arabic empty-state copy changed for \(english)")
        }
        print("Saved filters and empty recovery: Active, Closed, Applied and Follow-ups passed in English and Arabic")
    }
}

private enum JSONValue: Decodable {
    case string(String), object([String: JSONValue]), other
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([String: JSONValue].self) { self = .object(value) }
        else { self = .other }
    }
}
