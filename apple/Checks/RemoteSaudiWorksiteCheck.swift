import Foundation
import Darwin

// Fictional, in-process responses exercise the production CVJobSearch boundary.
// No CV file, employer request, simulator, or network client is used.
private struct RemoteCase: Codable {
    let id: String
    let location: String
    let country: String?
    let expected: Bool
    var expectedRiyadh: Bool?
    var expectedJeddah: Bool?
    var remote: Bool? = true
    var summary = "Fictional posting for the Saudi remote worksite check."
}

private let remoteCases: [RemoteCase] = [
    .init(id: "sa-country", location: "Remote", country: "SA", expected: true),
    .init(id: "sa-explicit", location: "Remote within Saudi Arabia", country: nil, expected: true),
    .init(id: "sa-arabic", location: "عن بعد من السعودية", country: nil, expected: true),
    .init(id: "sa-only", location: "Remote (Saudi Arabia only)", country: nil, expected: true),
    .init(id: "sa-residents", location: "Remote (Saudi Arabia residents only)", country: nil, expected: true),
    .init(id: "sa-alternative", location: "Riyadh or Dubai, UAE", country: nil, expected: true),
    .init(id: "sa-outside-city", location: "Outside Riyadh, Saudi Arabia", country: "SA", expected: true, expectedRiyadh: false),
    .init(id: "sa-street", location: "Bahrain Causeway, Khobar", country: "SA", expected: true),
    .init(id: "sa-not-excluded", location: "Remote, Saudi Arabia not excluded", country: nil, expected: true),
    .init(id: "sa-foreign-headquarters", location: "Remote within Saudi Arabia", country: "SA", expected: true,
          summary: "Fictional employer headquarters in the United Kingdom. This job is remote within Saudi Arabia."),
    .init(id: "unknown-remote", location: "Remote", country: nil, expected: false),
    .init(id: "unknown-region", location: "Remote EMEA", country: nil, expected: false),
    .init(id: "unknown-worldwide", location: "Remote worldwide", country: nil, expected: false),
    .init(id: "foreign-country", location: "Remote, Riyadh, Saudi Arabia", country: "US", expected: false),
    .init(id: "foreign-address", location: "Remote, United States", country: "SA", expected: false),
    .init(id: "foreign-only", location: "Remote (United States only)", country: "SA", expected: false),
    .init(id: "foreign-residents", location: "Remote (UK residents only)", country: "SA", expected: false),
    .init(id: "foreign-code", location: "Remote (US only)", country: "SA", expected: false),
    .init(id: "foreign-code-inline", location: "Remote US only", country: "SA", expected: false),
    .init(id: "foreign-code-bare", location: "Remote US", country: "SA", expected: false),
    .init(id: "foreign-code-in", location: "Remote in US", country: "SA", expected: false),
    .init(id: "foreign-code-arabic", location: "عن بعد من US", country: "SA", expected: false),
    .init(id: "foreign-arabic", location: "عن بعد (الإمارات فقط)", country: "SA", expected: false),
    .init(id: "foreign-sa-conflict", location: "Remote, Saudi Arabia (United States only)", country: nil, expected: false),
    .init(id: "sa-not", location: "Remote, not Saudi Arabia", country: nil, expected: false),
    .init(id: "sa-not-in", location: "Remote, not in Saudi Arabia", country: "SA", expected: false),
    .init(id: "sa-unavailable", location: "Remote, unavailable in Saudi Arabia", country: "SA", expected: false),
    .init(id: "sa-not-available", location: "Remote, not available from Saudi Arabia", country: nil, expected: false),
    .init(id: "sa-excluded", location: "Remote, Saudi Arabia excluded", country: "SA", expected: false),
    .init(id: "sa-arabic-unavailable", location: "عن بعد، غير متاح في السعودية", country: nil, expected: false),
    .init(id: "sa-arabic-excluded", location: "عن بعد، لا يشمل السعودية", country: "SA", expected: false),
    .init(id: "sa-existing-exclusion", location: "Remote anywhere except Saudi Arabia", country: "SA", expected: false),
    .init(id: "sa-arabic-existing-exclusion", location: "عن بعد خارج المملكة العربية السعودية", country: "SA", expected: false)
]

private let alternativeAndNegationCases: [RemoteCase] = [
    .init(id: "alt-explicit-saudi-foreign-restriction", location: "Remote US only; remote from Saudi Arabia",
          country: nil, expected: true, expectedRiyadh: false),
    .init(id: "alt-wrong-city-en", location: "Riyadh, US residents only; Jeddah, Saudi Arabia",
          country: "SA", expected: true, expectedRiyadh: false),
    .init(id: "alt-wrong-city-ar", location: "الرياض، الإمارات فقط؛ جدة، السعودية",
          country: "SA", expected: true, expectedRiyadh: false),
    .init(id: "alt-valid-city-en", location: "Riyadh, Saudi Arabia or remote within AE only",
          country: "SA", expected: true, expectedRiyadh: true),
    .init(id: "alt-neutral-foreign-conflict", location: "Dubai UAE; Remote",
          country: "SA", expected: false),
    .init(id: "excluded-foreign-en", location: "Remote in Saudi Arabia, not the United States",
          country: nil, expected: true, expectedRiyadh: false),
    .init(id: "excluded-foreign-ar", location: "عن بُعد في السعودية، غير متاح في الإمارات",
          country: nil, expected: true, expectedRiyadh: false),
    .init(id: "foreign-code-period", location: "Remote in US.",
          country: "SA", expected: false),
    .init(id: "remote-department", location: "Remote in IT",
          country: "SA", expected: true, expectedRiyadh: false),
    .init(id: "country-suffix-en", location: "Remote, Saudi Arabia is excluded",
          country: "SA", expected: false),
    .init(id: "country-suffix-ar", location: "عن بعد، السعودية غير مشمولة",
          country: "SA", expected: false),
    .init(id: "city-suffix-en", location: "Riyadh excluded, Saudi Arabia",
          country: "SA", expected: true, expectedRiyadh: false),
    .init(id: "city-suffix-ar", location: "الرياض غير متاحة، السعودية",
          country: "SA", expected: true, expectedRiyadh: false),
    .init(id: "on-site-metadata", location: "Riyadh, Saudi Arabia",
          country: nil, expected: true, expectedRiyadh: true, remote: false),
    .init(id: "unknown-remote-metadata", location: "Riyadh, Saudi Arabia",
          country: nil, expected: true, expectedRiyadh: true, remote: nil),
    .init(id: "foreign-code-only", location: "US only",
          country: "SA", expected: false),
    .init(id: "foreign-dotted-country", location: "Remote (U.A.E. only)",
          country: "SA", expected: false)
]

private let coordinatedExclusionCases: [RemoteCase] = [
    .init(id: "coordinated-country-en", location: "Remote anywhere except Saudi Arabia or Riyadh",
          country: "SA", expected: false),
    .init(id: "coordinated-country-ar", location: "عن بعد باستثناء السعودية أو الرياض",
          country: "SA", expected: false),
    .init(id: "coordinated-country-attached-ar", location: "عن بعد باستثناء الإمارات والسعودية",
          country: "SA", expected: false),
    .init(id: "coordinated-country-after-foreign", location: "Remote except United Arab Emirates or Saudi Arabia",
          country: nil, expected: false),
    .init(id: "coordinated-country-suffix", location: "Saudi Arabia or UAE excluded",
          country: nil, expected: false),
    .init(id: "conflicting-country-place", location: "Remote, Saudi Arabia excluded; Riyadh, Saudi Arabia",
          country: "SA", expected: false),
    .init(id: "coordinated-city-en", location: "Riyadh and Jeddah excluded, Saudi Arabia",
          country: "SA", expected: true, expectedRiyadh: false, expectedJeddah: false),
    .init(id: "coordinated-city-ar", location: "الرياض وجدة غير متاحتين، السعودية",
          country: "SA", expected: true, expectedRiyadh: false, expectedJeddah: false),
    .init(id: "coordinated-city-prefix", location: "Remote outside the city of Riyadh or the city of Jeddah, Saudi Arabia",
          country: nil, expected: true, expectedRiyadh: false, expectedJeddah: false),
    .init(id: "independent-jeddah-en", location: "Outside Riyadh, Saudi Arabia or available in Jeddah, Saudi Arabia",
          country: nil, expected: true, expectedRiyadh: false, expectedJeddah: true),
    .init(id: "independent-jeddah-ar", location: "خارج الرياض، السعودية؛ متاح في جدة، السعودية",
          country: nil, expected: true, expectedRiyadh: false, expectedJeddah: true),
    .init(id: "independent-riyadh-ar", location: "خارج جدة، السعودية أو متاح في الرياض، السعودية",
          country: nil, expected: true, expectedRiyadh: true, expectedJeddah: false),
    .init(id: "not-only-positive", location: "Not only Riyadh or Jeddah, Saudi Arabia",
          country: nil, expected: true, expectedRiyadh: true, expectedJeddah: true),
    .init(id: "not-excluded-positive", location: "Riyadh and Jeddah not excluded, Saudi Arabia",
          country: "SA", expected: true, expectedRiyadh: true, expectedJeddah: true),
    .init(id: "foreign-kingdom-ar", location: "عن بعد خارج المملكة المتحدة أو الرياض، السعودية",
          country: "SA", expected: true, expectedRiyadh: false, expectedJeddah: false),
    .init(id: "positive-city-pair", location: "Riyadh or Jeddah, Saudi Arabia",
          country: nil, expected: true, expectedRiyadh: true, expectedJeddah: true)
]

@MainActor
private final class RemoteFixtureService: CareerDiscoveryServing {
    let jobs: [DiscoveryJob]
    let checked: String
    init(jobs: [DiscoveryJob], checked: String) { self.jobs = jobs; self.checked = checked }

    func catalog() async throws -> DiscoveryCatalog {
        DiscoveryCatalog(ok: true, version: 1, defaultSources: ["greenhouse:fictional-area23"],
            sources: [.init(id: "greenhouse:fictional-area23", name: "Fictional Employer", provider: "greenhouse",
                            region: "global", board: "fictional-area23",
                            boardUrl: "https://boards.greenhouse.io/fictional-area23", employerCountry: "US")],
            limits: .init(maxSources: 4, pageSize: 50, maxJobsPerSource: 500), notice: "Fictional directory")
    }

    func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
        DiscoveryPage(ok: true, version: 1, generatedAt: checked, status: "complete", jobs: jobs,
            sources: [.init(id: "greenhouse:fictional-area23", name: "Fictional Employer", provider: "greenhouse",
                            boardUrl: "https://boards.greenhouse.io/fictional-area23", status: "fresh",
                            checkedAt: checked, availableCount: jobs.count, matchedCount: jobs.count,
                            limited: false, error: nil)],
            nextCursor: nil, totalMatches: jobs.count, limited: false, notice: "Fictional in-process page")
    }
}

@main
private struct RemoteSaudiWorksiteCheck {
    @MainActor static func main() async throws {
        guard CommandLine.arguments.count == 2 else { exit(2) }
        let now = Date()
        let checked = ISO8601DateFormatter().string(from: now)
        let published = ISO8601DateFormatter().string(from: now.addingTimeInterval(-3_600))
        let batches = [remoteCases + alternativeAndNegationCases, coordinatedExclusionCases]
        let jeddah = SaudiJobLocation.preferredCityMatcher(for: "Jeddah")!
        var checks: [[String: Any]] = []
        var hostedIDs: [String] = [], directIDs: [String] = []
        var complete = true
        for cases in batches {
            let jobs = cases.enumerated().map { index, item in
                DiscoveryJob(id: item.id, sourceId: "greenhouse:fictional-area23", sourceName: "Fictional Employer",
                    provider: "greenhouse", title: "Software Engineer", company: "Fictional Employer",
                    url: "https://boards.greenhouse.io/fictional-area23/jobs/\(index + 1)",
                    location: item.location, country: item.country, remote: item.remote, summary: item.summary,
                    publishedAt: published, updatedAt: checked, checkedAt: checked, stale: false)
            }
            var profile = PhoneApplicationProfile()
            profile.targetRoles = "Software Engineer"; profile.city = "Riyadh"; profile.country = "SA"
            let hosted = CVJobSearch(profile: profile, service: RemoteFixtureService(jobs: jobs, checked: checked),
                                     directBoards: { .init() })
            let direct = CVJobSearch(profile: profile, service: RemoteFixtureService(jobs: [], checked: checked),
                                     includeSaudiBoards: true, directBoards: { .init(jobs: jobs, incomplete: false) })
            await hosted.start()
            await direct.start()
            let hostedByID = Dictionary(uniqueKeysWithValues: hosted.results.map { ($0.job.id, $0) })
            let directByID = Dictionary(uniqueKeysWithValues: direct.results.map { ($0.job.id, $0) })
            for item in cases {
                let hostedIncluded = hostedByID[item.id] != nil
                let directIncluded = directByID[item.id] != nil
                let retained = [hostedByID[item.id], directByID[item.id]].compactMap { $0 }
                let evidenceIntact = retained.allSatisfy {
                    $0.job.location == item.location && $0.job.country == item.country && $0.job.remote == item.remote
                        && $0.job.summary == item.summary && $0.job.title == "Software Engineer"
                        && $0.job.publishedAt == published && $0.basis.direct
                }
                let cityCorrect = item.expectedRiyadh.map { expected in
                    retained.count == 2 && retained.allSatisfy { $0.inCVCity == expected }
                } ?? true
                let jeddahCorrect = item.expectedJeddah.map { expected in
                    retained.count == 2 && retained.allSatisfy {
                        let sites = SaudiJobLocation.saudiWorksites($0.job.location, country: $0.job.country)
                        return SaudiJobLocation.matchesCity(sites, using: jeddah) == expected
                    }
                } ?? true
                let passed = hostedIncluded == item.expected && directIncluded == item.expected
                    && evidenceIntact && cityCorrect && jeddahCorrect
                checks.append(["id": item.id, "location": item.location, "country": item.country ?? "unknown",
                               "expected": item.expected, "hostedIncluded": hostedIncluded, "directIncluded": directIncluded,
                               "sourceEvidencePreserved": evidenceIntact, "riyadhCorrect": cityCorrect, "jeddahCorrect": jeddahCorrect, "passed": passed])
                print("\(passed ? "PASS" : "FAIL") \(item.id) expected=\(item.expected) hosted=\(hostedIncluded) direct=\(directIncluded) riyadh=\(cityCorrect) jeddah=\(jeddahCorrect)")
            }
            complete = complete && !hosted.isLoading && !direct.isLoading && !hosted.incomplete && !direct.incomplete
            hostedIDs += hostedByID.keys
            directIDs += directByID.keys
        }
        let outsideCityPreserved = checks.first { ($0["id"] as? String) == "sa-outside-city" }?["passed"] as? Bool == true
        let originalPassed = checks.prefix(remoteCases.count).filter { $0["passed"] as? Bool == true }.count
        let additional = checks.dropFirst(remoteCases.count)
        let additionalPassed = additional.prefix(alternativeAndNegationCases.count).filter { $0["passed"] as? Bool == true }.count
        let coordinatedPassed = additional.suffix(coordinatedExclusionCases.count).filter { $0["passed"] as? Bool == true }.count
        let failed = checks.filter { $0["passed"] as? Bool == false }.count
            + (outsideCityPreserved ? 0 : 1) + (complete ? 0 : 1)
        let result: [String: Any] = [
            "area": 23, "fixtures": checks, "caseCount": checks.count, "failed": failed,
            "originalPassed": originalPassed, "additionalPassed": additionalPassed, "coordinatedPassed": coordinatedPassed,
            "outsideCityPreserved": outsideCityPreserved, "completedNormally": complete,
            "hostedResultIDs": hostedIDs.sorted(), "directResultIDs": directIDs.sorted(),
            "scope": "Production CVJobSearch with injected fictional hosted and direct responses; no network, CV import, or simulator"
        ]
        try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
            .write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .atomic)
        print("RESULT cases=\(checks.count) originalPassed=\(originalPassed) additionalPassed=\(additionalPassed) coordinatedPassed=\(coordinatedPassed) failed=\(failed) outsideCityPreserved=\(outsideCityPreserved) completed=\(complete)")
        exit(failed == 0 ? 0 : 1)
    }
}
