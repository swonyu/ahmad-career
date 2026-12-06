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
        await checkPostingFactRegressions()
        print("PASS explicit posting facts: English, Arabic and unknown cases; source excerpts preserved verbatim")
        print("PASS job-posting fallback, bilingual source excerpts, model selection validation, empty input and byte bounds")
        print("PASS exact skill evidence, Arabic diacritics, distinct technical terms, duplicate suppression and clipped-word rejection")
    }

    private static func checkPostingFactRegressions() async {
        var failures: [String] = []
        var checks = 0
        func expect(_ condition: Bool, _ name: String) {
            checks += 1
            if !condition { failures.append(name) }
        }
        func analyze(_ description: String, locale: String = "en") async -> JobPostingAnalysis.Result {
            await JobPostingAnalysis.analyze(.init(title: "Remote hybrid analyst", employer: "Example Studio", description: description),
                                            locale: Locale(identifier: locale), useAppleIntelligence: false)
        }
        let positive: [(String, String)] = [
            ("en", "This role is hybrid."),
            ("en", "Work arrangement: remote."),
            ("en", "The position is on-site in Riyadh."),
            ("en", "You will work from home."),
            ("en", "This role is not remote."),
            ("en", "This role is remote only during onboarding."),
            ("en", "This role is remote\nonly during onboarding."),
            ("en", "Work arrangement: hybrid"),
            ("ar", "العمل عن بُعد."),
            ("ar", "نمط العمل: حضوري."),
            ("ar", "هذه الوظيفة هجينة."),
            ("ar", "العمل عن بعد خلال فترة التهيئة فقط."),
            ("ar", "العمل عن بُعد\nخلال فترة التهيئة فقط."),
            ("ar", "العمل ليس عن بعد.")
        ]
        for (locale, description) in positive {
            let result = await analyze(description, locale: locale)
            expect(result.postingFacts == [.init(kind: .workArrangement, excerpt: description)],
                   "explicit arrangement preserves full source: \(description)")
        }

        let unknown: [(String, String)] = [
            ("en", "Build hybrid cloud systems."),
            ("en", "Manage remote teams."),
            ("en", "Experience with remote sensing is required."),
            ("en", "We need hybrid cloud experience for this role."),
            ("en", "This role is hybrid cloud engineering."),
            ("en", "This job is remote sensing."),
            ("en", "Work with remote teams."),
            ("en", "Join our growing team."),
            ("en", ""),
            ("ar", "تطوير أنظمة سحابية هجينة."),
            ("ar", "إدارة فرق تعمل عن بعد."),
            ("ar", "خبرة في العمل عن بُعد مطلوبة."),
            ("ar", "انضم إلى فريقنا.")
        ]
        for (locale, description) in unknown {
            let result = await analyze(description, locale: locale)
            expect(result.postingFacts.isEmpty, "unknown arrangement: \(description)")
        }

        let earlier = "Requires 3+ years of experience."
        let expectedEarlier = [JobPostingAnalysis.PostingFact(kind: .experience, excerpt: earlier)]
        // Spaces place the literal cutoff inside this sentence without adding synthetic facts.
        for (visible, continuation) in [
            ("This role is remote ", "only during onboarding."),
            ("This role is remote only dur", "ing onboarding."),
            ("العمل عن بُعد ", "خلال فترة التهيئة فقط."),
            ("العمل عن بعد خلال فترة", " التهيئة فقط."),
            ("This role is remote\nonly dur", "ing onboarding."),
            ("العمل عن بعد\nخلال فترة", " التهيئة فقط.")
        ] {
            let prefix = earlier + "\n"
            let padding = String(repeating: " ", count: 2_400 - prefix.utf8.count - visible.utf8.count)
            let description = prefix + padding + visible + continuation
            expect((prefix + padding + visible).utf8.count == 2_400, "exact UTF-8 cutoff")
            let result = await analyze(description)
            expect(result.postingFacts == expectedEarlier, "omit clipped final sentence: \(visible)")
        }

        for visible in ["Requires 5 years of experience ", "Saudi nationals only "] {
            let description = earlier + " " +
                String(repeating: " ", count: 2_400 - earlier.utf8.count - 1 - visible.utf8.count) +
                visible + "for this training placement."
            let result = await analyze(description)
            expect(result.postingFacts == expectedEarlier, "omit clipped fact of any category: \(visible)")
        }

        let complete = "Work arrangement: hybrid"
        let exactLimit = String(repeating: " ", count: 2_400 - complete.utf8.count) + complete
        let exact = await analyze(exactLimit)
        expect(exact.postingFacts == [.init(kind: .workArrangement, excerpt: complete)],
               "untruncated 2400-byte input without punctuation remains valid")

        let repeated = "This role is remote."
        let duplicateTail = repeated + "\n" +
            String(repeating: " ", count: 2_400 - repeated.utf8.count * 2 - 2) +
            repeated + " " + "only during onboarding."
        let duplicate = await analyze(duplicateTail)
        expect(duplicate.postingFacts == [.init(kind: .workArrangement, excerpt: repeated)],
               "clipped duplicate must not remove earlier complete evidence")

        let partialWord = await analyze(earlier + "\n" + String(repeating: "x", count: 2_400))
        expect(partialWord.postingFacts == expectedEarlier, "partial final word must not remove preceding complete fact")

        let arabicPrefix = earlier + "\n"
        let arabicVisible = "العمل عن بعد "
        let insideScalar = arabicPrefix +
            String(repeating: " ", count: 2_399 - arabicPrefix.utf8.count - arabicVisible.utf8.count) +
            arabicVisible + "خلال فترة التهيئة فقط."
        let splitScalar = await analyze(insideScalar, locale: "ar")
        expect(splitScalar.postingFacts == expectedEarlier, "cut inside Arabic UTF-8 scalar omits the entire final sentence")

        let cappedEvidence = (1...13).map { "Detail \($0)." }.joined(separator: "\n") +
            "\nThis role is hybrid.\n" + String(repeating: "x", count: 2_400)
        let cappedComplete = await analyze(cappedEvidence)
        expect(cappedComplete.postingFacts == [.init(kind: .workArrangement, excerpt: "This role is hybrid.")],
               "clipping after the excerpt cap must not remove the complete fourteenth excerpt")

        let cappedPrefix = (1...14).map { "Detail \($0)." }.joined(separator: "\n") +
            "\nWork arrangement: hybrid\n"
        let capped = await analyze(cappedPrefix + String(repeating: " ", count: 2_400 - cappedPrefix.utf8.count) +
                                   "This role is remote only during onboarding.")
        expect(capped.postingFacts.isEmpty, "preserve the 14-excerpt bound")

        for failure in failures { print("FAIL posting facts: \(failure)") }
        guard failures.isEmpty else {
            print("FAIL posting-fact regressions: \(failures.count) of \(checks) checks")
            exit(1)
        }
        print("PASS posting-fact regressions: \(checks) checks; explicit EN/AR context, unknowns, full qualifiers and clipped tails")
    }
}
