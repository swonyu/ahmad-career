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

    struct Fixture {
        let id: String
        let text: String
        let role: String
        let city: String
        let country: String
        let scenario: Scenario
        let language: Language
    }

    static func fixture(familyIndex: Int, cityIndex: Int, scenario: Scenario, scenarioIndex: Int) -> Fixture {
        let family = families[familyIndex]
        let language = Language.allCases[(familyIndex + cityIndex + scenarioIndex) % Language.allCases.count]
        let arabicContent = language == .arabic || (language == .mixed && (cityIndex + scenarioIndex).isMultiple(of: 2))
        let arabicLabels = language == .arabic || (language == .mixed && !arabicContent)
        let id = String(format: "%02d-%02d-%02d", familyIndex + 1, cityIndex + 1, scenarioIndex + 1)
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
        let rows = ["\(candidate): \(name.inArabic(arabicContent))", "Email: cv-\(id)@example.test"]
        let contact = ["\(cityLabel): \(residence)", "\(countryLabel): \(country)"]
        let job = "\(role) | \(employer) | \(dates)"
        let study = [education, "\(bachelor) \(degree)", "\(start + 4)"]
        let workNotes = "\(work) (\(start + 2))"
        var body: [String]
        var expectedRole = role
        var expectedCity = residence
        var expectedCountry = "SA"

        switch scenario {
        case .headline:
            body = contact + ["\(headlineLabel): \(role)", experience, workNotes]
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
            body = contact + [references, "\(headlineLabel): \(priorRole)", "\(cityLabel): \(otherCity)"]
            expectedRole = ""
        case .projectOnly:
            body = contact + [projects, "• \(priorRole) | \(employer)", workNotes]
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

        return Fixture(id: id, text: (rows + body).joined(separator: "\n"), role: expectedRole,
                       city: expectedCity, country: expectedCountry, scenario: scenario, language: language)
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
                    let input = fixture(familyIndex: familyIndex, cityIndex: cityIndex,
                                        scenario: scenario, scenarioIndex: scenarioIndex)
                    precondition(ids.insert(input.id).inserted && texts.insert(input.text).inserted)
                    let content = input.text.components(separatedBy: "\n").filter { !$0.contains("@example.test") }
                    profilesWithoutContactIDs.insert(content.joined(separator: "\n"))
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
                                "role/\(input.role.isEmpty ? "decoy" : "expected")"] {
                        var count = groups[key, default: Counts()]
                        count.attempted += 1
                        count.failed += failed ? 1 : 0
                        count.role += roleMismatch ? 1 : 0
                        count.location += locationMismatch ? 1 : 0
                        groups[key] = count
                    }
                    if failed {
                        print("FAIL \(input.id) \(scenario.rawValue)/\(input.language.rawValue) "
                              + "role \(input.role.debugDescription) -> \(actual.headline.debugDescription) "
                              + "targetRoles=\(actual.targetRoles.debugDescription) "
                              + "location \(input.city.debugDescription)/\(input.country) -> \(actual.city.debugDescription)/\(actual.country)")
                    }
                }
            }
        }
        precondition(total.attempted == 1_000, "Expected exactly 1,000 synthetic fixtures")
        precondition(profilesWithoutContactIDs.count == total.attempted, "CV content must be distinct beyond contact IDs")
        print("Synthetic Saudi CV parser: \(total.attempted - total.failed)/\(total.attempted) passed, \(total.failed) failed (\(total.role) role, \(total.location) location)")
        for key in groups.keys.sorted() {
            let count = groups[key, default: Counts()]
            print("\(key): \(count.attempted - count.failed)/\(count.attempted) passed, \(count.failed) failed (\(count.role) role, \(count.location) location)")
        }
        if total.failed > 0 { exit(1) }
    }
}
