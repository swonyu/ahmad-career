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
        precondition(bounded.isEmpty, "A byte-truncated word without a safe sentence boundary is omitted")
        let technologies = ["We use JavaScript, Pythonista and NoSQL.", "The tools are C++, C#, and .NET."]
        let tech = JobPostingAnalysis.exactSkillEvidence(["Java", "Python", "SQL", "C", "C++", "C#", ".NET"], in: technologies)
        precondition(tech.map(\.skill) == ["C++", "C#", ".NET"])
        precondition(tech.allSatisfy { $0.excerpt == technologies[1] })
        let arabicRequirement = "يُفضّل وجود خبرة في إِدارة الجَوْدة."
        let hybrid = "Experience with Swift is required.\n\(arabicRequirement)\nConfirm weekend coverage with the employer."
        let fit = await JobPostingAnalysis.analyze(.init(title: "Quality engineer", employer: "Example Studio", description: hybrid),
                                                   locale: Locale(identifier: "ar"), comparing: ["Swift", "swíft", "إدارة الجودة", "Kubernetes"])
        precondition(!fit.usedModel && fit.skillEvidence.map(\.skill) == ["Swift", "إدارة الجودة"])
        precondition(fit.skillEvidence.map(\.excerpt) == ["Experience with Swift is required.", arabicRequirement])
        precondition(fit.excerpts == ["Confirm weekend coverage with the employer."])
        let clipped = String(repeating: "a", count: 2_395) + " JavaScript"
        let partial = await JobPostingAnalysis.analyze(.init(title: "Engineer", employer: "Example Studio", description: clipped),
                                                       locale: Locale(identifier: "en"), comparing: ["Java"])
        precondition(partial.skillEvidence.isEmpty, "A clipped longer word is not a match")

        // Ordinary posting analysis must also omit clipped qualification text, even without a CV comparison.
        let clippedRequirement = String(repeating: "Context ", count: 299) + "Bachelor's degree required"
        let ordinary = await JobPostingAnalysis.analyze(.init(title: "Analyst", employer: "Example Studio", description: clippedRequirement),
                                                        locale: Locale(identifier: "en"), useAppleIntelligence: false)
        precondition(!ordinary.excerpts.contains(where: { $0.contains("Bachelor") }), "An incomplete final qualification must not be presented as evidence")

        // Related evidence remains literal; absent requirements remain unknown rather than inferred.
        let related = await JobPostingAnalysis.analyze(.init(title: "Engineer", employer: "Example Studio", description: "Swift experience required. Other duties include testing."),
                                                       locale: Locale(identifier: "en"), comparing: ["Swift"], useAppleIntelligence: false)
        precondition(related.skillEvidence == [.init(skill: "Swift", excerpt: "Swift experience required.")])
        let missing = await JobPostingAnalysis.analyze(.init(title: "Engineer", employer: "Example Studio", description: "Work with the product team."),
                                                       locale: Locale(identifier: "en"), comparing: ["Swift", "Bachelor's degree"], useAppleIntelligence: false)
        precondition(missing.skillEvidence.isEmpty && missing.excerpts == ["Work with the product team."],
                     "Missing degree and skill requirements stay unknown")
        let englishFacts = JobPostingAnalysis.extractPostingFacts(from: JobPostingAnalysis.candidateExcerpts(from: "Requires 3+ years of experience. This role is hybrid. Saudi nationals only; valid work authorization required."))
        precondition(englishFacts.contains(.init(kind: .experience, excerpt: "Requires 3+ years of experience.")))
        precondition(englishFacts.contains(.init(kind: .workArrangement, excerpt: "This role is hybrid.")))
        precondition(englishFacts.contains(.init(kind: .eligibility, excerpt: "Saudi nationals only; valid work authorization required.")))

        let arabicFacts = JobPostingAnalysis.extractPostingFacts(from: JobPostingAnalysis.candidateExcerpts(from: "يشترط خبرة لا تقل عن ٥ سنوات. العمل عن بعد. للسعوديين فقط."))
        precondition(arabicFacts.contains(.init(kind: .experience, excerpt: "يشترط خبرة لا تقل عن ٥ سنوات.")))
        precondition(arabicFacts.contains(.init(kind: .workArrangement, excerpt: "العمل عن بعد.")))
        precondition(arabicFacts.contains(.init(kind: .eligibility, excerpt: "للسعوديين فقط.")))

        let unknownFacts = JobPostingAnalysis.extractPostingFacts(from: JobPostingAnalysis.candidateExcerpts(from: "Join our growing team. Competitive environment and exciting projects."))
        precondition(unknownFacts.isEmpty, "Unstated experience, arrangement and eligibility remain unknown")
        print("PASS explicit posting facts: English, Arabic and unknown cases; source excerpts preserved verbatim")
        print("PASS job-posting fallback, bilingual source excerpts, model selection validation, empty input and byte bounds")
        print("PASS exact skill evidence, Arabic diacritics, distinct technical terms, duplicate suppression and clipped-word rejection")
    }
}
