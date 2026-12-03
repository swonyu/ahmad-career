import Foundation

@main
enum JobPostingAnalysisCheck {
    static func main() async {
        let english = """
            Welcome to Example Studio. We build useful software.
            Responsibilities include quality checks and clear handovers.
            A degree is optional. Experience with CAD is required.
            Experience with CAD is required.
            """
        let excerpts = JobPostingAnalysis.candidateExcerpts(from: english)
        precondition(excerpts.count == 5)
        precondition(JobPostingAnalysis.fallback(from: excerpts) == [
            "Responsibilities include quality checks and clear handovers.",
            "A degree is optional.",
            "Experience with CAD is required."
        ])
        precondition(JobPostingAnalysis.validatedSelection([5, 3], from: excerpts) == [
            "Experience with CAD is required.", "Responsibilities include quality checks and clear handovers."
        ])
        for invalid in [[], [0], [Int.min], [6], [2, 2], [1, 2, 3, 4]] {
            precondition(JobPostingAnalysis.validatedSelection(invalid, from: excerpts) == nil)
        }
        precondition(JobPostingAnalysis.validatedSelection([1], from: []) == nil)

        let arabic = "نبذة عن الشركة.\nتشمل المهام مراجعة تقارير الجودة.\nيُفضّل وجود خبرة في التحليل."
        let arabicSource = JobPostingAnalysis.Source(title: "محلل", employer: "شركة تجريبية", description: arabic)
        let localized = await JobPostingAnalysis.analyze(arabicSource, locale: Locale(identifier: "ar"))
        precondition(!localized.usedModel && localized.excerpts.count == 3)
        precondition(localized.excerpts.first == "تشمل المهام مراجعة تقارير الجودة.")
        precondition(localized.excerpts.allSatisfy { arabic.contains($0) })

        let empty = JobPostingAnalysis.Source(title: "Analyst", employer: "Example Studio", description: " \n\t")
        let unavailable = await JobPostingAnalysis.analyze(empty, locale: Locale(identifier: "en"))
        precondition(unavailable.excerpts.isEmpty && !unavailable.usedModel)
        let long = String(repeating: "ن", count: 2_000) + "\nA misleading appended requirement."
        let bounded = JobPostingAnalysis.candidateExcerpts(from: long)
        precondition(bounded.count == 1 && bounded[0].utf8.count == 2_400 && long.hasPrefix(bounded[0]))
        print("PASS job-posting fallback, bilingual source excerpts, model selection validation, empty input and byte bounds")
    }
}
