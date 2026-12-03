import AppIntents
import Foundation

struct CareerAutomationResult: Equatable {
    let count: Int
    let message: String
}

enum CareerAutomationFailure: LocalizedError {
    case emptyRole, invalidQuery(String), incompleteSearch(Int), noSavedSearch, checkInProgress, unreadableWatch, incompleteWatch

    var errorDescription: String? {
        switch self {
        case .emptyRole: return "Enter a job title or skill to search."
        case .invalidQuery(let issue): return issue
        case .incompleteSearch(let count): return "Search incomplete. {0} jobs matched so far, but a complete total is unavailable."
        case .noSavedSearch: return "No watched search is saved for the current workspace."
        case .checkInProgress: return "A watched-search check is already running. Try again when it finishes."
        case .unreadableWatch: return "The saved watched search cannot be read. Its data was preserved."
        case .incompleteWatch: return "The watched search could not be checked completely. Its baseline was not changed."
        }
    }
}

@MainActor
enum CareerAutomationSearch {
    static func run(role: String, city: String?, service: any CareerDiscoveryServing) async throws -> CareerAutomationResult {
        let role = role.trimmingCharacters(in: .whitespacesAndNewlines)
        let city = city?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let query = DiscoveryQuery(keywords: role, location: city)
        guard !role.isEmpty else { throw CareerAutomationFailure.emptyRole }
        if let issue = query.validationError { throw CareerAutomationFailure.invalidQuery(issue) }
        let page = try await service.search(DiscoveryPolicy.serviceQuery(query), cursor: nil)
        try DiscoveryPolicy.validate(page)
        let copy = NativeCopy(locale: locale)
        let state: String
        guard page.status == "complete", !page.limited,
              page.sources.allSatisfy({ ["fresh", "cached"].contains($0.status) && !$0.limited && $0.error == nil }) else {
            throw CareerAutomationFailure.incompleteSearch(page.totalMatches)
        }
        let message = copy.format("Search complete. {0} jobs matched.", [String(page.totalMatches)])
        return CareerAutomationResult(count: page.totalMatches, message: message)
    }

    static var locale: Locale {
        NativeLanguage(rawValue: UserDefaults.standard.string(forKey: NativeLanguage.storageKey) ?? "system")?.locale
            ?? .current
    }
}

struct SearchJobsIntent: AppIntent {
    static let title: LocalizedStringResource = "Search jobs"
    static let description = IntentDescription("Search public employer postings for a job title and optional city.")
    static var parameterSummary: some ParameterSummary {
        Summary("Search jobs for \(.$role) near \(.$city)")
    }

    @Parameter(title: "Job title or skill") var role: String
    @Parameter(title: "City", requestValueDialog: "Which city should I search?") var city: String?

    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        do {
            let result = try await CareerAutomationSearch.run(role: role, city: city, service: CareerDiscoveryClient())
            return .result(value: result.count, dialog: IntentDialog(stringLiteral: result.message))
        } catch {
            let message = CareerAutomationSearch.localeCopy(error.localizedDescription)
            throw AppIntentError(description: LocalizedStringResource(stringLiteral: message))
        }
    }
}

struct CheckWatchedSearchIntent: AppIntent {
    static let title: LocalizedStringResource = "Check watched search now"
    static let description = IntentDescription("Check the saved watched search now and report newly found jobs.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        switch await CareerSearchAlerts.shared.checkNow() {
        case .noSavedSearch:
            throw AppIntentError(description: LocalizedStringResource(stringLiteral:
                CareerAutomationSearch.localeCopy(CareerAutomationFailure.noSavedSearch.localizedDescription)))
        case .busy:
            throw AppIntentError(description: LocalizedStringResource(stringLiteral:
                CareerAutomationSearch.localeCopy(CareerAutomationFailure.checkInProgress.localizedDescription)))
        case .unreadable:
            throw AppIntentError(description: LocalizedStringResource(stringLiteral:
                CareerAutomationSearch.localeCopy(CareerAutomationFailure.unreadableWatch.localizedDescription)))
        case .incomplete:
            throw AppIntentError(description: LocalizedStringResource(stringLiteral:
                CareerAutomationSearch.localeCopy(CareerAutomationFailure.incompleteWatch.localizedDescription)))
        case .complete(let count, let titles, let earlierPendingCount):
            let copy = NativeCopy(locale: CareerAutomationSearch.locale)
            let message: String
            if earlierPendingCount > 0 {
                message = copy.format("{0} new jobs found. {1} earlier jobs are still awaiting their scheduled notification.",
                                      [String(count), String(earlierPendingCount)])
            } else if count == 0 {
                message = copy("No new matches in the latest complete check.")
            } else {
                let names = titles.prefix(3).joined(separator: ", ")
                message = copy.format("{0} new jobs found: {1}", [String(count), names])
            }
            return .result(value: count, dialog: IntentDialog(stringLiteral: message))
        }
    }
}

struct AnalyzeJobPostingIntent: AppIntent {
    static let title: LocalizedStringResource = "Analyze job posting"
    static let description = IntentDescription("Use on-device AI when available to select useful verbatim excerpts from pasted job-posting text.")
    static var parameterSummary: some ParameterSummary {
        Summary("Analyze this job posting: \(.$postingText)")
    }
    @Parameter(title: "Job posting text") var postingText: String
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let copy = NativeCopy(locale: CareerAutomationSearch.locale)
        let analysis = await JobPostingAnalysis.analyze(
            .init(title: "", employer: "", description: postingText), locale: CareerAutomationSearch.locale)
        guard !analysis.excerpts.isEmpty else {
            throw AppIntentError(description: "Paste some job-posting text to analyze.")
        }
        let output = analysis.excerpts.joined(separator: "\n")
        let message = copy.format(analysis.usedModel ? "On-device AI selected these posting excerpts: {0}"
            : "Useful posting excerpts: {0}", [output])
        return .result(value: output, dialog: IntentDialog(stringLiteral: message))
    }
}

extension CareerAutomationSearch {
    static func localeCopy(_ text: String) -> String { NativeCopy(locale: locale)(text) }
}

struct CareerFinderShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SearchJobsIntent(),
            phrases: [
                "Search for jobs with \(.applicationName)",
                "Find jobs with \(.applicationName)"
            ],
            shortTitle: "Search jobs",
            systemImageName: "magnifyingglass"
        )
        AppShortcut(
            intent: CheckWatchedSearchIntent(),
            phrases: [
                "Check my watched search with \(.applicationName)",
                "Check for new jobs with \(.applicationName)"
            ],
            shortTitle: "Check new jobs",
            systemImageName: "bell.badge"
        ),
        AppShortcut(
            intent: AnalyzeJobPostingIntent(),
            phrases: ["Analyze a job posting with \(.applicationName)"],
            shortTitle: "Analyze posting",
            systemImageName: "text.magnifyingglass"
        )
    }
}
