import Foundation
import Darwin

// Area 21: English CV roles -> Arabic job titles. All fixtures are fictional.
// Runs the actual CVJobSearch, never a replacement matching implementation.
private struct TitleCase {
    let id: String
    let role: String
    let title: String
    // direct, related, excluded, or notDirect (a related specialization is allowed).
    let expected: String
    let cohort: String
    var expectedBasis: String? = nil
}
private struct RolePair {
    let role: String
    let positives: [String]
    let negatives: [(String, String)]
}
@MainActor
private final class BilingualFixtureService: CareerDiscoveryServing {
    let jobs: [DiscoveryJob]
    var requests: [String] = []
    init(_ jobs: [DiscoveryJob]) { self.jobs = jobs }
    func catalog() async throws -> DiscoveryCatalog {
        DiscoveryCatalog(ok: true, version: 1, defaultSources: [],
            sources: [], limits: DiscoveryLimits(maxSources: 4, pageSize: 50, maxJobsPerSource: 500),
            notice: "Fictional offline Arabic title corpus")
    }
    func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
        requests.append(query.keywords)
        return DiscoveryPage(ok: true, version: 1, generatedAt: ISO8601DateFormatter().string(from: Date()),
            status: "complete", jobs: [], sources: [], nextCursor: nil, totalMatches: 0,
            limited: false, notice: "Fictional empty hosted source")
    }
    func saudiCVFeed(titles: [String]) async throws -> SaudiCVFeedPage? {
        requests += titles
        return SaudiCVFeedPage(ok: true, version: 1, status: "complete", jobs: jobs, limited: false)
    }
}
@main
private struct BilingualTitleMatchCheck {
    static let pairs = [
        RolePair(role: "Software Engineer", positives: ["مهندس برمجيات", "مهندسة البرمجيات"],
            negatives: [("مهندس مدني", "excluded"), ("مسؤول توظيف مهندسي برمجيات", "excluded")]),
        RolePair(role: "Software Developer", positives: ["مطور برمجيات", "مطورة البرمجيات"],
            negatives: [("مطور أعمال", "excluded"), ("مطور محتوى", "excluded")]),
        RolePair(role: "Business Developer", positives: ["مطور أعمال", "مطورة الأعمال"],
            negatives: [("مطور برمجيات", "excluded"), ("مدير تطوير أعمال", "notDirect")]),
        RolePair(role: "Business Development Specialist", positives: ["أخصائي تطوير أعمال", "أخصائية تطوير الأعمال"],
            negatives: [("أخصائي تطوير برمجيات", "excluded"), ("مساعد أخصائي تطوير أعمال", "notDirect")]),
        RolePair(role: "Data Analyst", positives: ["محلل بيانات", "محللة البيانات"],
            negatives: [("محلل مالي", "excluded"), ("مسؤول توظيف محلل بيانات", "excluded")]),
        RolePair(role: "Accountant", positives: ["محاسب", "المُحاسِبة"],
            negatives: [("محلل مالي", "excluded"), ("مدرس محاسبة", "excluded")]),
        RolePair(role: "Financial Analyst", positives: ["محلل مالي", "المحللة المالية"],
            negatives: [("محلل بيانات", "excluded"), ("مساعد محلل مالي", "notDirect")]),
        RolePair(role: "Cybersecurity Analyst", positives: ["محلل أمن سيبراني", "محللة الأمن السيبراني"],
            negatives: [("محلل بيانات", "excluded"), ("مسؤول توظيف محلل أمن سيبراني", "excluded")]),
        RolePair(role: "Civil Engineer", positives: ["مهندس مدني", "المهندسة المدنية"],
            negatives: [("مهندس ميكانيكي", "excluded"), ("مساعد مهندس مدني", "notDirect")]),
        RolePair(role: "Mechanical Engineer", positives: ["مهندس ميكانيكي", "المهندسة الميكانيكية"],
            negatives: [("مهندس كهربائي", "excluded"), ("مساعد مهندس ميكانيكي", "notDirect")]),
        RolePair(role: "Electrical Engineer", positives: ["مهندس كهربائي", "المهندسة الكهربائية"],
            negatives: [("مهندس مدني", "excluded"), ("مساعد مهندس كهربائي", "notDirect")]),
        RolePair(role: "Registered Nurse", positives: ["ممرض مسجل", "الممرضة المسجلة"],
            negatives: [("طبيب عام", "excluded"), ("مساعد ممرض مسجل", "notDirect")]),
        RolePair(role: "Human Resources Specialist", positives: ["أخصائي موارد بشرية", "أخصائية الموارد البشرية"],
            negatives: [("أخصائي مشتريات", "excluded"), ("مساعد أخصائي موارد بشرية", "notDirect")]),
        RolePair(role: "Customer Service Representative", positives: ["ممثل خدمة عملاء", "ممثلة خدمة العملاء"],
            negatives: [("مندوب مبيعات", "excluded"), ("مشرف خدمة عملاء", "notDirect")]),
        RolePair(role: "Procurement Specialist", positives: ["أخصائي مشتريات", "أخصائية المشتريات"],
            negatives: [("أخصائي موارد بشرية", "excluded"), ("مساعد أخصائي مشتريات", "notDirect")]),
        RolePair(role: "Project Manager", positives: ["مدير مشروع", "مديرة المشاريع"],
            negatives: [("مهندس مشاريع", "notDirect"), ("مساعد مدير مشروع", "notDirect")]),
        RolePair(role: "Pharmacist", positives: ["صيدلي", "الصيدلانية"],
            negatives: [("مساعد صيدلي", "notDirect"), ("مدير صيدلية", "excluded")]),
        RolePair(role: "Dentist", positives: ["طبيب أسنان", "طبيبة الأسنان"],
            negatives: [("مساعد طبيب أسنان", "notDirect"), ("فني مختبر أسنان", "excluded")]),
        RolePair(role: "Receptionist", positives: ["موظف استقبال", "موظفة الاستقبال"],
            negatives: [("مشرف الاستقبال", "notDirect"), ("موظف مبيعات", "excluded")]),
        RolePair(role: "Systems Analyst", positives: ["محلل نظم", "محللة الأنظمة"],
            negatives: [("محلل بيانات", "excluded"), ("مدير نظم المعلومات", "notDirect")])
    ]
    static var cases: [TitleCase] {
        var result: [TitleCase] = []
        for (r, pair) in pairs.enumerated() {
            for (n, title) in pair.positives.enumerated() {
                result.append(TitleCase(id: "role\(r).positive\(n)", role: pair.role,
                    title: title, expected: "direct", cohort: "balanced"))
            }
            for (n, item) in pair.negatives.enumerated() {
                result.append(TitleCase(id: "role\(r).negative\(n)", role: pair.role,
                    title: item.0, expected: item.1, cohort: "balanced"))
            }
        }
        let contextPositives = ["محاسب قسم المشاريع", "محاسبة في مدرسة النخيل", "محاسب مركز التدريب", "محاسبة أولى"]
        let contextNegatives = ["مدرب محاسبة", "سكرتير قسم المحاسبة", "منسق قسم المحاسبة", "مسؤول توظيف محاسب"]
        for (index, title) in contextPositives.enumerated() {
            result.append(TitleCase(id: "context.positive\(index)", role: "Accountant",
                title: title, expected: "direct", cohort: "balanced"))
        }
        for (index, title) in contextNegatives.enumerated() {
            result.append(TitleCase(id: "context.negative\(index)", role: "Accountant",
                title: title, expected: "excluded", cohort: "balanced"))
        }
        let guards = [
            ("Human Resources Specialist", "أخصائي موارد بشرية – التوظيف", "direct"),
            ("Software Engineer", "مهندس برمجيات – قسم تقنية المعلومات", "direct"),
            ("Software Developer", "مطورة تطبيقات", "related"),
            ("Software Developer", "مطور برمجيات في شركة توظيف", "direct"),
            ("Software Developer", "مطور مناهج", "excluded"),
            ("Software Developer", "مطورة المحتوى", "excluded"),
            ("Software Developer", "مطورة المناهج", "excluded"),
            ("Software Developer", "مطور عقاري", "excluded"),
            ("Software Engineer, Accountant", "مسؤول توظيف مهندسي برمجيات", "excluded"),
            ("Accountant, Software Engineer", "مسؤول توظيف مهندسي برمجيات", "excluded"),
            ("Software Engineer, Accountant", "محاسب", "direct"),
            ("Accountant, مدرس محاسبة", "مدرس محاسبة", "direct"),
            ("Accountant", "مدرسة النخيل – محاسبة", "direct"),
            ("Accountant", "مدرسة محاسبة", "excluded")
        ]
        for (index, item) in guards.enumerated() {
            result.append(TitleCase(id: "context-guard.\(index)", role: item.0,
                title: item.1, expected: item.2, cohort: "context-guard"))
        }
        result.append(TitleCase(id: "lead.school-delimiter", role: "Accountant",
            title: "مدرسة – محاسبة", expected: "direct", cohort: "lead-regression"))
        result.append(TitleCase(id: "lead.independent-healthcare-target", role: "Accountant, Healthcare Operations",
            title: "منسق عمليات الرعاية الصحية في قسم المحاسبة", expected: "direct", cohort: "lead-regression",
            expectedBasis: "healthcareOperations"))
        let adjacent: [(String, String, String, String, String?)] = [
            ("late-delimiter", "Accountant", "مدرسة محاسبة – دوام كامل", "excluded", nil),
            ("hyphen-delimiter", "Accountant", "مدرسة - محاسبة", "direct", nil),
            ("pipe-delimiter", "Accountant", "مدرسة | محاسبة", "direct", nil),
            ("training-delimiter", "Accountant", "تمهير مدرسة – محاسبة", "related", "relatedRole"),
            ("training-teacher", "Accountant", "تمهير مدرسة محاسبة – دوام كامل", "excluded", nil),
            ("program-prefix-teacher", "Accountant", "تمهير – مدرسة محاسبة", "excluded", nil),
            ("program-prefix-school", "Accountant", "تمهير – مدرسة – محاسبة", "related", "relatedRole"),
            ("healthcare-reversed", "Healthcare Operations, Accountant",
                "منسق عمليات الرعاية الصحية في قسم المحاسبة", "direct", "healthcareOperations"),
            ("department-only", "Accountant", "منسق عمليات الرعاية الصحية في قسم المحاسبة", "excluded", nil),
            ("healthcare-only", "Healthcare Operations", "منسق عمليات الرعاية الصحية في قسم المحاسبة",
                "direct", "healthcareOperations"),
            ("healthcare-related", "Accountant, Healthcare Operations",
                "منسق خدمات المرضى في الرعاية الصحية في قسم المحاسبة", "related", "relatedRole")
        ]
        for item in adjacent {
            result.append(TitleCase(id: "lead." + item.0, role: item.1, title: item.2,
                expected: item.3, cohort: "lead-regression", expectedBasis: item.4))
        }
        let precision = [
            ("accountant-recruiter", "Accountant", "Accountant Recruiter", "excluded"),
            ("nurse-recruiter", "Nurse", "Nurse Recruiter", "excluded"),
            ("data-recruiter", "Data Engineer", "Data Engineering Recruiter", "excluded"),
            ("software-recruiter", "Software Engineer", "Backend Developer Recruiter", "excluded"),
            ("recruiter-target", "Software Engineer, Recruiter", "Software Engineer Recruiter", "direct"),
            ("recruiter-fallback", "Software Engineer Recruiter", "Backend Developer", "excluded"),
            ("curriculum-developer", "Software Engineer", "Curriculum Developer", "excluded"),
            ("content-developer", "Software Engineer", "Training Content Developer", "excluded"),
            ("content-platform", "Software Engineer", "Software Developer – Content Platform", "related"),
            ("software-specialty", "Software Engineer", "Business Intelligence Developer", "related"),
            ("nursery-prefix", "Nurse", "Nursery Teacher", "excluded"),
            ("nursing-specialty", "Nurse", "Nurse – Emergency Department", "direct"),
            ("unlisted-head", "Nurse", "Head Nurse", "excluded"),
            ("unlisted-manager", "Data Engineer", "Data Engineer Manager", "excluded"),
            ("unlisted-manager-target", "Data Engineer Manager", "Data Engineer Manager", "direct"),
            ("unlisted-specialty", "Data Engineer", "Senior Data Engineer – Analytics Platform", "direct"),
            ("accounting-prefix", "Account Manager", "Accounting Manager", "excluded")
        ]
        for (id, role, title, expectation) in precision {
            result.append(TitleCase(id: "precision." + id, role: role, title: title,
                expected: expectation, cohort: "role-precision"))
        }
        return result
    }
    static let iso = ISO8601DateFormatter()
    static func job(id: String, title: String, now: Date, country: String? = "SA",
                    location: String = "Riyadh, Saudi Arabia", ageDays: Double = 3,
                    stale: Bool = false, missingDate: Bool = false) -> DiscoveryJob {
        DiscoveryJob(id: id, sourceId: "headcount:sa", sourceName: "Fictional Cedar Board", provider: "headcount",
            title: title, company: "Fictional Cedar Employer", url: "https://jobs.example.invalid/area21/" + id,
            location: location, country: country, remote: nil, summary: "Fictional benchmark posting",
            publishedAt: missingDate ? nil : iso.string(from: now.addingTimeInterval(-ageDays * 86_400)),
            updatedAt: iso.string(from: now), checkedAt: iso.string(from: now), stale: stale, autoApplySupported: false)
    }
    @MainActor
    static func run(role: String, jobs: [DiscoveryJob]) async -> (CVJobSearch, BilingualFixtureService) {
        var profile = PhoneApplicationProfile()
        profile.firstName = "Fictional Candidate"
        profile.email = "fictional.candidate@example.invalid"
        profile.targetRoles = role
        profile.city = "الرياض"
        profile.country = "SA"
        let service = BilingualFixtureService(jobs)
        let search = CVJobSearch(profile: profile, service: service, includeSaudiBoards: false,
                                 directBoards: { fatalError("Direct network loader must not run") })
        await search.start()
        return (search, service)
    }
    static func expected(_ expectation: String, actual: String) -> Bool {
        expectation == "notDirect" ? actual != "direct" : expectation == actual
    }
    static func write(_ object: Any, _ path: URL) throws {
        try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            .write(to: path, options: .atomic)
    }
    @MainActor
    static func main() async throws {
        guard CommandLine.arguments.count == 2 else { exit(2) }
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let start = Date(), fixtures = cases
        let balanced = fixtures.filter { $0.cohort == "balanced" }
        precondition(balanced.filter { $0.expected == "direct" }.count == 44)
        precondition(balanced.filter { $0.expected != "direct" }.count == 44)
        precondition(Set(fixtures.map { $0.role + "|" + $0.title }).count == fixtures.count)
        var rows: [[String: Any]] = [], controls: [[String: Any]] = []
        var tp = 0, fp = 0, fn = 0, tn = 0, balancedFailures = 0, strictLeaks = 0
        var executions = 0
        let grouped = Dictionary(grouping: fixtures, by: \.role)
        for role in grouped.keys.sorted() {
            let group = grouped[role]!
            let jobs = group.map { job(id: $0.id, title: $0.title, now: start) }
            let (search, service) = await run(role: role, jobs: jobs)
            executions += 1
            let indexed = Dictionary(uniqueKeysWithValues: search.results.map { ($0.id, $0) })
            controls.append(["id": role + ".completed", "pass": !search.incomplete && !search.isLoading && !search.canLoadMore])
            controls.append(["id": role + ".request-privacy", "pass": service.requests.allSatisfy {
                !$0.contains("Fictional Candidate") && !$0.contains("fictional.candidate@example.invalid")
            }])
            for f in group {
                let result = indexed[f.id]
                let actual = result.map { $0.basis.direct ? "direct" : "related" } ?? "excluded"
                let actualBasis = result.map { String(describing: $0.basis) }
                let pass = expected(f.expected, actual: actual)
                    && (f.expectedBasis == nil || f.expectedBasis == actualBasis)
                if f.cohort == "balanced" {
                    if f.expected == "direct" { if actual == "direct" { tp += 1 } else { fn += 1 } }
                    else { if actual == "direct" { fp += 1 } else { tn += 1 } }
                    if !pass { balancedFailures += 1 }
                    if f.expected == "excluded", actual != "excluded" { strictLeaks += 1 }
                }
                rows.append(["id": f.id, "role": role, "arabicTitle": f.title, "expected": f.expected,
                    "actual": actual, "pass": pass, "cohort": f.cohort,
                    "basis": actualBasis as Any? ?? NSNull(), "expectedBasis": f.expectedBasis as Any? ?? NSNull()])
            }
        }
        // Country/date checks use an existing reviewed role to remain independent of alias additions.
        let guarded: [(String, String?, String, Double, Bool, Bool, Bool, Bool)] = [
            ("sa-recent", "SA", "Riyadh, Saudi Arabia", 3, false, false, true, true),
            ("sa-other-city", "SA", "Jeddah, Saudi Arabia", 3, false, false, true, false),
            ("foreign-country", "AE", "Dubai, United Arab Emirates", 3, false, false, false, false),
            ("foreign-code-city", "AE", "Riyadh, United Arab Emirates", 3, false, false, false, false),
            ("no-sa-evidence", nil, "Remote", 3, false, false, false, false),
            ("outside-country", "SA", "Outside Saudi Arabia", 3, false, false, false, false),
            ("old-posting", "SA", "Riyadh, Saudi Arabia", 31, false, false, false, false),
            ("future-posting", "SA", "Riyadh, Saudi Arabia", -2, false, false, false, false),
            ("stale-posting", "SA", "Riyadh, Saudi Arabia", 3, true, false, false, false),
            ("unknown-posting", "SA", "Riyadh, Saudi Arabia", 3, false, true, false, false)
        ]
        let safetyJobs = guarded.map { job(id: "guard." + $0.0, title: "مهندس برمجيات", now: start,
            country: $0.1, location: $0.2, ageDays: $0.3, stale: $0.4, missingDate: $0.5) }
        let (safety, _) = await run(role: "Software Engineer", jobs: safetyJobs)
        executions += 1
        for item in guarded {
            let found = safety.results.first { $0.id == "guard." + item.0 }
            let pass = (found != nil) == item.6 && (found == nil || found!.inCVCity == item.7)
            controls.append(["id": "country-date." + item.0, "pass": pass,
                "expectedIncluded": item.6, "actualIncluded": found != nil,
                "expectedCity": item.7, "actualCity": found?.inCVCity as Any? ?? NSNull()])
        }
        let fixedNow = iso.date(from: "2026-12-06T09:00:00Z")!
        for (key, stamp, want) in [
            ("window-start", "2026-11-06T21:00:00Z", true),
            ("before-window", "2026-11-06T20:59:59Z", false),
            ("at-now", "2026-12-06T09:00:00Z", true),
            ("future-second", "2026-12-06T09:00:01Z", false)
        ] {
            let boundary = DiscoveryJob(id: key, sourceId: "headcount:sa", sourceName: "Fictional Board",
                provider: "headcount", title: "مهندس برمجيات", company: "Fictional Employer",
                url: "https://jobs.example.invalid/area21/" + key, location: "Riyadh", country: "SA",
                remote: nil, summary: "", publishedAt: stamp, updatedAt: iso.string(from: fixedNow),
                checkedAt: iso.string(from: fixedNow), stale: false)
            let actual = CVJobSearch.recentlyPosted(boundary, now: fixedNow)
            controls.append(["id": "fixed-clock." + key, "pass": actual == want, "expected": want, "actual": actual])
        }
        let guardRows = rows.filter { $0["cohort"] as? String == "context-guard" }
        let leadRows = rows.filter { $0["cohort"] as? String == "lead-regression" }
        let precisionRows = rows.filter { $0["cohort"] as? String == "role-precision" }
        let failedControls = controls.filter { $0["pass"] as? Bool == false }
        let summary: [String: Any] = [
            "scope": "Area 21: synthetic English-CV to Arabic-job title matching, not parsing or live coverage",
            "fixtureClock": iso.string(from: start), "cvRoles": pairs.count, "searchExecutions": executions,
            "balancedPairs": balanced.count, "positivePairs": 44, "negativePairs": 44,
            "truePositive": tp, "falsePositive": fp, "falseNegative": fn, "trueNegative": tn,
            "directEquivalentPrecision": Double(tp) / Double(max(1, tp + fp)),
            "directEquivalentRecall": Double(tp) / Double(max(1, tp + fn)),
            "balancedPassed": balanced.count - balancedFailures, "balancedFailed": balancedFailures,
            "strictUnrelatedLeaks": strictLeaks, "contextGuards": guardRows.count,
            "contextGuardFailures": guardRows.filter { $0["pass"] as? Bool == false }.count,
            "leadRegressionCases": leadRows.count,
            "leadRegressionFailures": leadRows.filter { $0["pass"] as? Bool == false }.count,
            "rolePrecisionCases": precisionRows.count,
            "rolePrecisionFailures": precisionRows.filter { $0["pass"] as? Bool == false }.count,
            "auxiliaryChecks": controls.count, "auxiliaryFailures": failedControls.count,
            "seconds": Date().timeIntervalSince(start)
        ]
        try write(summary, output.appendingPathComponent("summary.json"))
        try write(rows.sorted { ($0["id"] as! String) < ($1["id"] as! String) }, output.appendingPathComponent("pairs.json"))
        try write(controls, output.appendingPathComponent("controls.json"))
        print(String(data: try JSONSerialization.data(withJSONObject: summary, options: [.sortedKeys]), encoding: .utf8)!)
        for row in rows where row["pass"] as? Bool == false {
            print("FAIL \(row["id"]!) \(row["role"]!) -> \(row["arabicTitle"]!) expected \(row["expected"]!) got \(row["actual"]!)")
        }
        for control in failedControls { print("CONTROL FAIL \(control["id"]!)") }
        exit(rows.allSatisfy { $0["pass"] as? Bool == true } && failedControls.isEmpty ? 0 : 1)
    }
}
