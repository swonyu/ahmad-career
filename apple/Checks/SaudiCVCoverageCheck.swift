import Foundation

// From the repository root on macOS:
// xcrun --sdk macosx swiftc -swift-version 5 -O apple/AhmadCareer/MobileApplicationClient.swift apple/AhmadCareer/CVProfileReader.swift apple/Checks/SaudiCVCoverageCheck.swift -o /tmp/saudi-cv-check
// /tmp/saudi-cv-check
//
// Fictional plain-text CVs exercise the reader's text-to-job-search path.
// PDF decoding, OCR, and live job search are outside this benchmark.
@main
struct SaudiCVCoverageCheck {
    struct Phrase {
        let en: String
        let ar: String

        init(_ en: String, _ ar: String) {
            self.en = en
            self.ar = ar
        }

        func inArabic(_ arabic: Bool) -> String { arabic ? ar : en }
    }

    struct Family {
        let roles: [Phrase]
        let major: Phrase
        let work: Phrase
    }

    static let families = [
        Family(roles: [.init("Software Engineer", "مهندس برمجيات"), .init("Mobile Developer", "مطورة تطبيقات")],
               major: .init("Computer Science", "علوم الحاسب"),
               work: .init("Released a scheduling app", "أطلقت تطبيقاً للجدولة")),
        Family(roles: [.init("Data Analyst", "محللة بيانات"), .init("Business Intelligence Developer", "مطور ذكاء أعمال")],
               major: .init("Statistics", "الإحصاء"),
               work: .init("Built a reporting dashboard", "أنشأت لوحة تقارير")),
        Family(roles: [.init("Civil Engineer", "مهندس مدني"), .init("Site Supervisor", "مشرفة موقع")],
               major: .init("Civil Engineering", "الهندسة المدنية"),
               work: .init("Reviewed concrete inspection records", "راجعت سجلات فحص الخرسانة")),
        Family(roles: [.init("Staff Nurse", "ممرضة"), .init("Clinical Research Coordinator", "منسق أبحاث سريرية")],
               major: .init("Nursing", "التمريض"),
               work: .init("Tracked patient safety indicators", "تابعت مؤشرات سلامة المرضى")),
        Family(roles: [.init("Financial Analyst", "محلل مالي"), .init("Accountant", "محاسبة")],
               major: .init("Accounting", "المحاسبة"),
               work: .init("Reconciled monthly expense records", "طابقت سجلات المصروفات الشهرية")),
        Family(roles: [.init("Recruitment Specialist", "أخصائية توظيف"), .init("Human Resources Officer", "مسؤول موارد بشرية")],
               major: .init("Human Resources Management", "إدارة الموارد البشرية"),
               work: .init("Simplified new employee orientation", "بسّطت إجراءات تهيئة الموظفين")),
        Family(roles: [.init("Logistics Coordinator", "منسقة لوجستيات"), .init("Inventory Supervisor", "مشرف مخزون")],
               major: .init("Supply Chain Management", "إدارة سلاسل الإمداد"),
               work: .init("Improved shipment handoffs", "حسّنت إجراءات تسليم الشحنات")),
        Family(roles: [.init("Electrical Technician", "فني كهرباء"), .init("Maintenance Engineer", "مهندسة صيانة")],
               major: .init("Electrical Engineering", "الهندسة الكهربائية"),
               work: .init("Recorded faults during equipment inspections", "سجلت الأعطال أثناء فحص المعدات")),
        Family(roles: [.init("Customer Service Representative", "ممثلة خدمة العملاء"), .init("Retail Supervisor", "مشرف مبيعات التجزئة")],
               major: .init("Marketing", "التسويق"),
               work: .init("Resolved customer return requests", "عالجت طلبات الإرجاع للعملاء")),
        Family(roles: [.init("Mathematics Teacher", "معلم رياضيات"), .init("Learning Designer", "مصممة تعليمية")],
               major: .init("Mathematics", "الرياضيات"),
               work: .init("Redesigned practice exercises", "أعدت تصميم تمارين التدريب"))
    ]

    static let cities: [Phrase] = [
        .init("Riyadh", "الرياض"), .init("Jeddah", "جدة"), .init("Dammam", "الدمام"),
        .init("Makkah", "مكة المكرمة"), .init("Madinah", "المدينة المنورة"),
        .init("Al Khobar", "الخبر"), .init("Abha", "أبها"), .init("Tabuk", "تبوك"),
        .init("Buraidah", "بريدة"), .init("Jazan", "جازان")
    ]

    enum Language: String, CaseIterable {
        case english, arabic, mixed
    }

    enum Scenario: String, CaseIterable {
        case headline, singleJob, bulletedJob, careerChange, degree
        case graduateTraining, referencesOnly, projectOnly, employerCityOnly, conflictingResidence
    }

    enum Layout: String, CaseIterable {
        case baseline, reorderedContact, markdownSections, compactContact, localizedDates
        case employerFirst, wrappedEntries, dateFirst, irrelevantEvidence, rolePriority
    }

    struct Fixture {
        let id: String
        let text: String
        let role: String
        let city: String
        let country: String
        let language: Language
        let layout: Layout
    }

    static func fixture(familyIndex: Int, cityIndex: Int, scenario: Scenario,
                        scenarioIndex: Int, layout: Layout) -> Fixture {
        let family = families[familyIndex]
        let language = Language.allCases[(familyIndex + cityIndex + scenarioIndex) % Language.allCases.count]
        let arabicContent = language == .arabic || (language == .mixed && (cityIndex + scenarioIndex).isMultiple(of: 2))
        let arabicLabels = language == .arabic || (language == .mixed && !arabicContent)
        let profileID = String(format: "%02d-%02d-%02d", familyIndex + 1, cityIndex + 1, scenarioIndex + 1)
        let id = layout == .baseline ? profileID : "\(profileID)-\(layout.rawValue)"
        let role = family.roles[(cityIndex + scenarioIndex) % family.roles.count].inArabic(arabicContent)
        let priorRole = families[(familyIndex + 1) % families.count].roles[0].inArabic(arabicContent)
        let degree = family.major.inArabic(arabicContent)
        let residence = cities[cityIndex].inArabic(arabicContent)
        let otherCity = cities[(cityIndex + 3) % cities.count].inArabic(arabicContent)
        let country = Phrase("Saudi Arabia", "السعودية").inArabic(arabicContent)
        let work = family.work.inArabic(arabicContent)
        let employer = Phrase("Fictional Gulf Studio", "مؤسسة الخليج الخيالية").inArabic(arabicContent)
        let start = 2017 + ((familyIndex + cityIndex) % 5)
        let dates = "\(start)–\(start + 3)"
        let name = Phrase("Fictional Applicant", "متقدم خيالي")
        let candidate = Phrase("Full name", "الاسم الكامل").inArabic(arabicLabels)
        let cityLabel = Phrase("City", "المدينة").inArabic(arabicLabels)
        let countryLabel = Phrase("Country", "الدولة").inArabic(arabicLabels)
        let headlineLabel = Phrase("Professional headline", "المسمى الوظيفي").inArabic(arabicLabels)
        let experience = Phrase("Work Experience", "الخبرة العملية").inArabic(arabicLabels)
        let education = Phrase("Education", "التعليم").inArabic(arabicLabels)
        let references = Phrase("References", "المراجع").inArabic(arabicLabels)
        let projects = Phrase("Projects", "المشاريع").inArabic(arabicLabels)
        let training = Phrase("Training", "التدريب").inArabic(arabicLabels)
        let bachelor = Phrase("Bachelor in", "بكالوريوس في").inArabic(arabicContent)
        let identity = "\(candidate): \(name.inArabic(arabicContent))"
        let email = "Email: cv-\(id)@example.test"
        let candidateCity = "\(cityLabel): \(residence)"
        let candidateCountry = "\(countryLabel): \(country)"
        var rows = [identity, email]
        var contact = [candidateCity, candidateCountry]
        if layout == .reorderedContact {
            rows = [email, identity]
            contact.reverse()
        } else if layout == .compactContact {
            rows = ["\(identity) | \(email)"]
            contact = ["\(candidateCity) | \(candidateCountry)"]
        }

        let localizedDates = Phrase("Sep \(start) – May \(start + 3)",
                                    "سبتمبر \(arabicDigits(start)) – مايو \(arabicDigits(start + 3))")
            .inArabic(arabicContent)
        var job = "\(role) | \(employer) | \(dates)"
        var study = [education, "\(bachelor) \(degree)", "\(start + 4)"]
        var title = "\(headlineLabel): \(role)"
        var workNotes = "\(work) (\(start + 2))"
        var referee = "\(headlineLabel): \(priorRole)"
        var projectEntry = "• \(priorRole) | \(employer)"

        switch layout {
        case .localizedDates:
            job = "\(role) | \(employer) | \(localizedDates)"
            study[2] = localizedDates
            workNotes = "\(work) (\(localizedDates))"
            referee += "\n\(localizedDates)"
        case .employerFirst:
            job = "\(employer) | \(role) | \(dates)"
            study.insert(employer, at: 1)
            workNotes = "\(employer)\n\(workNotes)"
            referee = "\(employer)\n\(referee)"
            projectEntry = "• \(employer) | \(priorRole)"
        case .wrappedEntries:
            job = "\(employer)\n\(role)\n\(dates)"
            title = "\(headlineLabel):\n\(role)"
            study[1] = "\(bachelor)\n\(degree)"
            referee = "\(headlineLabel):\n\(priorRole)"
            projectEntry = "• \(priorRole)\n    \(employer)"
        case .dateFirst:
            job = "\(dates) | \(role) | \(employer)"
            study.swapAt(1, 2)
            workNotes = "\(dates) | \(work)"
            referee = "\(dates) | \(referee)"
        default:
            break
        }
        var body: [String]
        var expectedRole = role
        var expectedCity = residence
        var expectedCountry = "SA"

        switch scenario {
        case .headline:
            body = contact + [title, experience, workNotes]
        case .singleJob:
            body = contact + [experience, job, workNotes]
        case .bulletedJob:
            let marker = ["• ", "- ", "– "][cityIndex % 3]
            body = contact + [experience, marker + job, workNotes]
        case .careerChange:
            body = contact + [experience, job, workNotes, "\(priorRole) | \(employer) | \(start - 3)–\(start - 1)"] + study
        case .degree:
            body = contact + study + [projects, workNotes]
            expectedRole = degree
        case .graduateTraining:
            body = contact + study + [training, Phrase("Tamheer", "تمهير").inArabic(arabicContent), workNotes]
            expectedRole = degree
        case .referencesOnly:
            body = contact + [references, referee, "\(cityLabel): \(otherCity)"]
            expectedRole = ""
        case .projectOnly:
            body = contact + [projects, projectEntry, workNotes]
            expectedRole = ""
        case .employerCityOnly:
            body = [experience, job, "\(cityLabel): \(otherCity)", "\(countryLabel): \(country)", workNotes]
            expectedCity = ""
            expectedCountry = ""
        case .conflictingResidence:
            body = contact + ["\(cityLabel): \(otherCity)", experience, job, workNotes]
            expectedCity = ""
            expectedCountry = ""
        }

        switch layout {
        case .markdownSections:
            let headings = [experience, education, references, projects, training]
            body = body.map { headings.contains($0) ? "## \($0) ##" : "**\($0)**" }
        case .irrelevantEvidence:
            let note = Phrase("This project served customers in \(otherCity)", "خدم المشروع عملاء في \(otherCity)")
                .inArabic(arabicContent)
            body += [projects, note, "• \(priorRole) | \(employer)", references, "\(headlineLabel): \(priorRole)"]
        case .rolePriority:
            let earlier = "\(priorRole) | \(employer) | \(start - 4)–\(start - 2)"
            switch scenario {
            case .headline, .singleJob, .bulletedJob, .employerCityOnly, .conflictingResidence:
                body += [experience, earlier]
            case .careerChange:
                // Oldest-first chronology still gives an explicit current role.
                body = contact + [experience, earlier, "\(role) | \(employer) | \(start)–"
                    + Phrase("Present", "الآن").inArabic(arabicContent), workNotes] + study
            case .degree, .graduateTraining:
                body += [references, "\(headlineLabel): \(priorRole)"]
            case .referencesOnly:
                body += [experience, earlier]
            case .projectOnly:
                body += [projects, earlier]
            }
        default:
            break
        }

        return Fixture(id: id, text: (rows + body).joined(separator: "\n"), role: expectedRole,
                       city: expectedCity, country: expectedCountry, language: language, layout: layout)
    }

    static func arabicDigits(_ number: Int) -> String {
        let digits = Array("٠١٢٣٤٥٦٧٨٩")
        return String(String(number).compactMap { $0.wholeNumberValue.map { digits[$0] } })
    }

    struct Counts {
        var attempted = 0
        var failed = 0
        var role = 0
        var location = 0
    }

    static func main() {
        var total = Counts()
        var groups: [String: Counts] = [:]
        var ids = Set<String>()
        var texts = Set<String>()
        var profilesWithoutContactIDs = Set<String>()
        for (familyIndex, _) in families.enumerated() {
            for (cityIndex, _) in cities.enumerated() {
                for (scenarioIndex, scenario) in Scenario.allCases.enumerated() {
                    for layout in Layout.allCases {
                        let input = fixture(familyIndex: familyIndex, cityIndex: cityIndex,
                                            scenario: scenario, scenarioIndex: scenarioIndex, layout: layout)
                        precondition(ids.insert(input.id).inserted && texts.insert(input.text).inserted)
                        let content = input.text.replacingOccurrences(of: #"cv-[^\s|]+@example\.test"#,
                                                                      with: "[email]", options: .regularExpression)
                        precondition(profilesWithoutContactIDs.insert(content).inserted,
                                     "Duplicate CV content beyond contact IDs: \(input.id)")
                        let details = CVProfileSuggestions(text: input.text, fingerprint: input.id)
                        let actual = CVProfileReader.jobSearchProfile(from: details)
                        let roleMismatch = actual.headline != input.role || !actual.targetRoles.isEmpty
                        let locationMismatch = actual.city != input.city || actual.country != input.country
                        let failed = roleMismatch || locationMismatch

                        total.attempted += 1
                        total.failed += failed ? 1 : 0
                        total.role += roleMismatch ? 1 : 0
                        total.location += locationMismatch ? 1 : 0
                        for key in ["scenario/\(scenario.rawValue)", "language/\(input.language.rawValue)",
                                    "layout/\(input.layout.rawValue)",
                                    "role/\(input.role.isEmpty ? "decoy" : "expected")"] {
                            var count = groups[key, default: Counts()]
                            count.attempted += 1
                            count.failed += failed ? 1 : 0
                            count.role += roleMismatch ? 1 : 0
                            count.location += locationMismatch ? 1 : 0
                            groups[key] = count
                        }
                        if failed {
                            print("FAIL \(input.id) \(scenario.rawValue)/\(input.language.rawValue)/\(input.layout.rawValue) "
                                  + "role \(input.role.debugDescription) -> \(actual.headline.debugDescription) "
                                  + "targetRoles=\(actual.targetRoles.debugDescription) "
                                  + "location \(input.city.debugDescription)/\(input.country) -> \(actual.city.debugDescription)/\(actual.country)")
                        }
                    }
                }
            }
        }
        precondition(total.attempted == 10_000, "Expected exactly 10,000 synthetic fixtures")
        precondition(profilesWithoutContactIDs.count == total.attempted, "CV content must be distinct beyond contact IDs")
        let summaryHeader = "الاسم الكامل: متقدم خيالي\nالبريد الإلكتروني: fictional@example.test\nالمدينة: الرياض\nالدولة: السعودية\nالملخص المهني\n"
        for (sentence, expectedRole) in [
            ("أبحث عن دور في هندسة البرمجيات في الرياض", "هندسة البرمجيات"),
            ("أبحث عن وظيفة مهندس برمجيات في الرياض", "مهندس برمجيات"),
            ("أبحث عن وظيفة في الرياض", ""),
            ("أبحث عن وظائف مناسبة في الرياض", "")
        ] {
            let details = CVProfileSuggestions(text: summaryHeader + sentence, fingerprint: sentence)
            let profile = CVProfileReader.jobSearchProfile(from: details)
            precondition(profile.targetRoles == expectedRole && profile.city == "الرياض", "Arabic summary role: \(sentence)")
        }
        print("Synthetic Saudi CV parser: \(total.attempted - total.failed)/\(total.attempted) passed, \(total.failed) failed (\(total.role) role, \(total.location) location)")
        print("Arabic named summary: 4 focused role and decoy checks passed")
        for key in groups.keys.sorted() {
            let count = groups[key, default: Counts()]
            print("\(key): \(count.attempted - count.failed)/\(count.attempted) passed, \(count.failed) failed (\(count.role) role, \(count.location) location)")
        }
        if total.failed > 0 { exit(1) }
    }
}
