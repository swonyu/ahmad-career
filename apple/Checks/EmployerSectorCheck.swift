import Foundation
import Darwin

/// Fictional employer descriptions only; no live requests or personal CV data.
@main
struct EmployerSectorCheck {
    @MainActor
    static func main() throws {
        var results: [[String: Any]] = []
        func job(_ summary: String = "", company: String = "Fictional Employer",
                 source: String = "lever:global:fictional-sector",
                 url: String = "https://jobs.lever.co/fictional-sector/11111111-1111-4111-8111-111111111111",
                 published: String? = "2026-12-05T10:00:00Z", updated: String? = nil,
                 stale: Bool = false) -> DiscoveryJob {
            DiscoveryJob(id: "fictional-sector", sourceId: source, sourceName: "Fictional Board", provider: "fixture",
                title: "Software Engineer", company: company, url: url, location: "Riyadh, Saudi Arabia",
                country: "SA", remote: false, summary: summary, publishedAt: published,
                updatedAt: updated, checkedAt: "2026-12-06T05:00:00Z", stale: stale)
        }
        func name(_ value: DiscoveryEmployerType?) -> String {
            switch value {
            case .government: return "government"
            case .privateSector: return "private"
            case .startup: return "startup"
            case nil: return "unknown"
            }
        }
        func record(_ id: String, _ expected: String, _ actual: String) {
            let passed = expected == actual
            results.append(["id": id, "expected": expected, "actual": actual, "passed": passed])
            print("\(passed ? "PASS" : "FAIL") \(id): expected=\(expected) actual=\(actual)")
        }
        func check(_ id: String, _ job: DiscoveryJob, _ expected: String) {
            record(id, expected, name(DiscoveryPresentation.employerType(job)))
        }
        check("government-board-ignores-private-sounding-name",
              job(company: "Fictional Private Company", source: "sap:zatca",
                  url: "https://careers.zatca.gov.sa/job/Fictional/9001/"), "government")
        check("private-board-ignores-government-sounding-name",
              job(company: "Fictional Government Agency", source: "workable:foodics",
                  url: "https://apply.workable.com/foodics/j/FICTIONAL1/"), "private")
        check("government-spoof-host",
              job(source: "sap:zatca", url: "https://careers.zatca.gov.sa.example.invalid/job/Fictional/9001/"), "unknown")
        for company in ["Fictional Government Agency", "Fictional Private Employer", "Fictional Startup",
                        "Fictional National Institution", "جهة حكومية خيالية"] {
            check("name-only-" + company, job(company: company), "unknown")
        }
        let examples: [(String, String, String)] = [
            ("government-contractor-field", "Employer type: government contractor.", "unknown"),
            ("government-agency-contractor", "We are a government agency contractor providing IT services.", "unknown"),
            ("government-agency-partner", "We are a government agency's technology partner.", "unknown"),
            ("government-agency-subcontractor", "We are a government agency subcontractor providing IT services.", "unknown"),
            ("government-agency-service-provider", "We are a government agency service provider working with public clients.", "unknown"),
            ("arabic-specialization-not-sector", "نحن شركة خاصة بتطوير أدوات للجهات الحكومية.", "unknown"),
            ("arabic-vocalized-specialization-not-sector", "نَحْنُ شَرِكَةٌ خَاصَّةٌ بِتَطْوِيرِ أدوات للجهات الحكومية.", "unknown"),
            ("startup-incubator-field", "Company type: Startup incubator.", "unknown"),
            ("private-company-partner", "We are a private-sector company's technology partner.", "unknown"),
            ("private-company-contractor", "We are a private-sector company contractor.", "unknown"),
            ("government-en", "We are a government agency.", "government"),
            ("government-field", "Employer type: government.", "government"),
            ("government-agency-field", "Employer type: government agency.", "government"),
            ("government-independent-clause", "We are a government agency working on public services.", "government"),
            ("government-relative-clause", "We are a government agency partners rely on for public services.", "government"),
            ("private-relative-clause", "We are a privately held company customers trust.", "private"),
            ("government-with-service-clause", "We are a government agency providing public services.", "government"),
            ("government-ar", "نحن جهة حكومية", "government"),
            ("government-field-ar", "نوع جهة العمل: جهة حكومية", "government"),
            ("private-en", "We are a private-sector company.", "private"),
            ("privately-held-with-office", "We are a privately held company with a Riyadh office.", "private"),
            ("private-field", "Employer type: private.", "private"),
            ("private-company-field", "Employer type: private-sector company.", "private"),
            ("private-ar", "نحن شركة خاصة", "private"),
            ("private-ar-with-business-clause", "نحن شركة خاصة تعمل في تطوير البرمجيات.", "private"),
            ("private-ar-with-shadda-in-office-clause", "نحن شركة خاصة مقرّها الرياض.", "private"),
            ("private-ar-vocalized-office-clause", "نَحْنُ شَرِكَةٌ خَاصَّةٌ مَقَرُّهَا الرِّياض.", "private"),
            ("private-ar-field", "نوع جهة العمل: القطاع الخاص.", "private"),
            ("startup-en", "We are a startup serving government clients.", "startup"),
            ("startup-field", "Company type: Startup.", "startup"),
            ("startup-ar", "نحن شركة ناشئة", "startup"),
            ("startup-incubator-sentence", "We are a startup incubator.", "unknown"),
            ("government-denial", "We are not a government agency.", "unknown"),
            ("private-denial", "We are not a private-sector company.", "unknown"),
            ("client-attribution", "Our client says we are a government agency.", "unknown"),
            ("mixed-conflicting-claims", "We are a government agency. We are a private-sector company.", "unknown"),
            ("government-owned-commercial", "We are a government-owned commercial company.", "unknown"),
            ("recruiter-for-government", "Our client is a government agency. We recruit for that client.", "unknown")
        ]
        for (id, text, expected) in examples { check(id, job(text), expected) }
        // The final CV freshness gate uses thirty inclusive Riyadh calendar dates.
        let anchor = "2026-12-06T05:00:00Z"
        let now = ISO8601DateFormatter().date(from: anchor)!
        let dates: [(String, String?, String?, Bool, Bool)] = [
            ("recent", "2026-12-05T10:00:00Z", nil, false, true),
            ("now", anchor, nil, false, true),
            ("riyadh-cutoff", "2026-11-06T21:00:00Z", nil, false, true),
            ("before-cutoff", "2026-11-06T20:59:59Z", nil, false, false),
            ("cutoff-date-only", "2026-11-07", nil, false, true),
            ("old-date-only", "2026-11-06", nil, false, false),
            ("old-recently-updated", "2026-10-01T00:00:00Z", anchor, false, false),
            ("undated-recently-updated", nil, anchor, false, false),
            ("checked-only", nil, nil, false, false),
            ("future-second", "2026-12-06T05:00:01Z", nil, false, false),
            ("future-day", "2026-12-07T00:00:00Z", nil, false, false),
            ("stale-recent", "2026-12-05T10:00:00Z", nil, true, false),
            ("invalid-day", "2026-11-31T10:00:00Z", nil, false, false),
            ("relative-date", "2 days ago", nil, false, false),
            ("epoch-date", "1796464800", nil, false, false),
            ("missing-timezone", "2026-12-05T10:00:00", nil, false, false),
            ("fractional-offset", "2026-12-05T13:00:00.123+03:00", nil, false, true)
        ]
        for (id, published, updated, stale, expected) in dates {
            record("freshness-" + id, String(expected),
                   String(CVJobSearch.recentlyPosted(job(published: published, updated: updated, stale: stale), now: now)))
        }
        let passed = results.filter { $0["passed"] as? Bool == true }.count
        let receipt: [String: Any] = ["assertions": results.count, "passed": passed,
            "failed": results.count - passed, "fixtures": "fictional employer descriptions and posting dates; actual classifier and CV freshness gate",
            "results": results]
        if CommandLine.arguments.count > 1 {
            try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])
                .write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
        }
        print("TOTAL \(passed)/\(results.count) passed")
        exit(passed == results.count ? 0 : 1)
    }
}
