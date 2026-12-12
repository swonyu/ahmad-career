import Darwin
import Foundation

@MainActor
private final class CapturedFeed: CareerDiscoveryServing {
    private(set) var requests: [[String]] = []
    func catalog() async throws -> DiscoveryCatalog { fatalError("Unexpected catalog request") }
    func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
        fatalError("Unexpected board request")
    }
    func saudiCVFeed(titles: [String]) async throws -> SaudiCVFeedPage? {
        requests.append(titles)
        return nil
    }
}

// Fictional parser-to-feed regression cases; run with check-cv-search-replacement.py.
enum CVQueryPrivacyCheck {
    private static func require(_ condition: Bool, _ message: String) {
        guard condition else { print("FAIL " + message); exit(1) }
    }

    private static func fixture(_ condition: Bool, _ message: String) {
        guard condition else { print("FIXTURE FAIL " + message); exit(2) }
    }

    private static func tokens(_ value: String) -> [String] {
        value.precomposedStringWithCompatibilityMapping
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "\u{0640}", with: "")
            .components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
    }

    @MainActor
    private static func probe(_ label: String, text: String, first: String, last: String, email: String,
                              phone: String? = nil,
                              rawField: CVProfileSuggestions.Field? = nil, rawNeedle: String? = nil,
                              workNeedle: String? = nil, roles: [String], headline: String,
                              title: String? = nil, broad: Bool = false) async {
        let details = CVProfileSuggestions(text: text, fingerprint: "fictional-" + label)
        require(details.values[.firstName] == first && details.values[.lastName] == last,
                "\(label): fixture identity was not parsed: \(details.values[.firstName] ?? "nil") / \(details.values[.lastName] ?? "nil")")
        require(details.values[.email] == email && (phone == nil || details.values[.phone] == phone),
                "\(label): original local contact facts were not retained")
        if let rawField, let rawNeedle {
            require(details.values[rawField]?.contains(rawNeedle) == true,
                    "\(label): original CV field was not retained")
        }
        if let workNeedle {
            require(details.sections.contains { $0.text.contains(workNeedle) },
                    "\(label): original work entry was not retained")
        }
        if broad { require(details.supportsBroadJobSearch, "\(label): roleless CV is not broad-search eligible") }

        let profile = CVProfileReader.jobSearchProfile(from: details)
        require(profile.firstName.isEmpty && profile.lastName.isEmpty && profile.email.isEmpty
                    && profile.phone.isEmpty && profile.website.isEmpty && profile.linkedin.isEmpty
                    && profile.resumeData == nil,
                "\(label): local identity or CV data entered the search profile")
        require(profile.targetRoleShortcuts == roles && profile.headline == headline,
                "\(label): wrong search projection roles=\(profile.targetRoleShortcuts), headline=\(profile.headline)")

        let feed = CapturedFeed()
        await CVJobSearch(profile: profile, service: feed).start()
        require(feed.requests.count == 1, "\(label): expected one captured licensed-feed call")
        let titles = feed.requests[0]
        if let title { require(titles.contains(title), "\(label): clean specialty missing from titles=\(titles)") }
        if broad { require(titles.isEmpty, "\(label): roleless search sent title terms=\(titles)") }
        let nameTokens = tokens(first) + tokens(last)
        require(titles.allSatisfy { candidate in
            let terms = tokens(candidate)
            return nameTokens.allSatisfy { !terms.contains($0) } && !candidate.contains("@")
        }, "\(label): identity entered captured title terms=\(titles)")
        print("PASS \(label): roles=\(roles), headline=\(headline), titles=\(titles)")
    }

    @MainActor
    private static func identityCounterexample(_ label: String, text: String, first: String,
                                               last: String?, email: String, linkedIn: String? = nil,
                                               website: String? = nil,
                                               identityToken: String, rawHeadline: String,
                                               rawTarget: String? = nil,
                                               fallbackTitle: String = "Software Engineer") async -> Bool {
        let details = CVProfileSuggestions(text: text, fingerprint: "fictional-" + label)
        fixture(details.values[.firstName] == first && details.values[.lastName] == last,
                "\(label): intended name was not parsed")
        fixture(details.values[.email] == email && details.values[.headline] == rawHeadline,
                "\(label): original contact/headline facts were not retained")
        if let linkedIn { fixture(details.values[.linkedin] == linkedIn, "\(label): LinkedIn handle was not parsed") }
        if let website { fixture(details.values[.website] == website, "\(label): GitHub account was not parsed") }
        if let rawTarget { fixture(details.values[.targetRoles] == rawTarget, "\(label): original target role was not retained") }
        fixture(details.sections.contains { $0.text.contains(fallbackTitle + " | Fictional Studio") },
                "\(label): clean fallback work title is absent")

        let profile = CVProfileReader.jobSearchProfile(from: details)
        fixture(profile.firstName.isEmpty && profile.lastName.isEmpty && profile.email.isEmpty
                    && profile.phone.isEmpty && profile.linkedin.isEmpty && profile.website.isEmpty && profile.resumeData == nil,
                "\(label): raw contact data entered the search profile")
        if rawTarget != nil { require(profile.targetRoleShortcuts.isEmpty, "\(label): identity-bearing target role survived") }
        let feed = CapturedFeed()
        await CVJobSearch(profile: profile, service: feed).start()
        fixture(feed.requests.count == 1, "\(label): no captured licensed-feed call")
        let titles = feed.requests[0]
        let rawIsOutgoing = profile.headline == rawHeadline && titles.contains(rawHeadline)
        if rawIsOutgoing {
            print("GUARD MISS \(label): parsed identity token \(identityToken) appears in outgoing title \(rawHeadline)")
            return true
        }
        require(profile.headline == fallbackTitle && titles.contains(fallbackTitle)
                    && titles.allSatisfy { !tokens($0).contains(identityToken) },
                "\(label): expected a clean fallback without identity, got headline=\(profile.headline), titles=\(titles)")
        print("PASS \(label): clean fallback retained, identity excluded")
        return false
    }

    @MainActor
    private static func reviewedOccupationCollision() async {
        let details = CVProfileSuggestions(text: """
            Full name: Devon Rust
            Email: engineer@example.test
            LinkedIn: https://www.linkedin.com/in/quillorbit
            Portfolio: github.com/engineer
            Professional headline: Software Engineer
            Target roles: Rust Developer
            """, fingerprint: "fictional-reviewed-occupation-collision")
        fixture(details.values[.firstName] == "Devon" && details.values[.lastName] == "Rust"
                    && details.values[.email] == "engineer@example.test"
                    && details.values[.linkedin] == "https://www.linkedin.com/in/quillorbit"
                    && details.values[.website] == "https://github.com/engineer"
                    && details.values[.headline] == "Software Engineer"
                    && details.values[.targetRoles] == "Rust Developer",
                "reviewed-occupation-collision: original identity and both occupations were not parsed")
        let profile = CVProfileReader.jobSearchProfile(from: details)
        require(profile.firstName.isEmpty && profile.lastName.isEmpty && profile.email.isEmpty
                    && profile.linkedin.isEmpty && profile.resumeData == nil,
                "reviewed-occupation-collision: raw contact data entered the search profile")
        require(profile.headline == "Software Engineer" && profile.targetRoleShortcuts == ["Rust Developer"],
                "reviewed-occupation-collision: an exact reviewed occupation was blocked or augmented")
        let feed = CapturedFeed()
        await CVJobSearch(profile: profile, service: feed).start()
        fixture(feed.requests.count == 1, "reviewed-occupation-collision: no captured licensed-feed call")
        let titles = feed.requests[0]
        require(titles.contains("Rust Developer") && titles.allSatisfy { title in
            let parts = tokens(title)
            return !parts.contains("devon") && !parts.contains("quillorbit")
                && (!parts.contains("rust") || title == "Rust Developer") && !title.contains("@")
        }, "reviewed-occupation-collision: a contact handle augmented a title or the clean target was lost: \(titles)")
        print("PASS reviewed-occupation-collision: exact headline and target retained, titles=\(titles)")
    }

    @MainActor static func run() async {
        await probe("malformed-headline", text: """
            Full name: Mira Quill
            Email: mira.quill@example.test
            Phone: +966 500000000
            Professional headline: Software Engineer Mira Quill
            City: Riyadh
            Work Experience
            Software Engineer | Fictional Studio | 2021–Present
            """, first: "Mira", last: "Quill", email: "mira.quill@example.test", phone: "+966 500000000", rawField: .headline,
            rawNeedle: "Software Engineer Mira Quill", roles: [], headline: "Software Engineer", title: "Software Engineer")

        await probe("one-bad-target", text: """
            Full name: Mira Quill
            Email: mira.quill@example.test
            Target roles: Software Engineer Mira Quill, Clinical Data Analyst
            """, first: "Mira", last: "Quill", email: "mira.quill@example.test", rawField: .targetRoles,
            rawNeedle: "Software Engineer Mira Quill", roles: ["Clinical Data Analyst"], headline: "",
            title: "Clinical Data Analyst")

        await probe("work-history-fallback", text: """
            Full name: Mira Quill
            Email: mira.quill@example.test
            Work Experience
            Mira Quill Software Engineer | Fictional Studio | 2023–Present
            Clinical Workflow Analyst | Fictional Studio | 2020–2022
            """, first: "Mira", last: "Quill", email: "mira.quill@example.test", workNeedle: "Mira Quill Software Engineer",
            roles: [], headline: "Clinical Workflow Analyst", title: "Clinical Workflow Analyst")

        await probe("arabic-marks-tatweel", text: """
            الاسم الكامل: مَــرْيَم العَامِرِي
            البريد الإلكتروني: maryam@example.test
            المسميات المستهدفة: محللة بيانات مريم العامري، محللة نظم
            """, first: "مَــرْيَم", last: "العَامِرِي", email: "maryam@example.test", rawField: .targetRoles,
            rawNeedle: "محللة بيانات مريم العامري", roles: ["محللة نظم"], headline: "", title: "محللة نظم")

        await probe("ali-token-boundary", text: """
            Full name: Ali Example
            Email: ali@example.test
            Target roles: Quality Engineer
            """, first: "Ali", last: "Example", email: "ali@example.test", rawField: .targetRoles,
            rawNeedle: "Quality Engineer", roles: ["Quality Engineer"], headline: "", title: "Quality Engineer")

        await probe("specialized-role", text: """
            Full name: Talia Vale
            Email: talia@example.test
            Target roles: Clinical Data Steward
            """, first: "Talia", last: "Vale", email: "talia@example.test", rawField: .targetRoles,
            rawNeedle: "Clinical Data Steward", roles: ["Clinical Data Steward"], headline: "", title: "Clinical Data Steward")

        await probe("roleless-broad", text: """
            Full name: Nora Example
            Email: nora@example.test
            Education
            Diploma in archival practice
            """, first: "Nora", last: "Example", email: "nora@example.test", roles: [], headline: "", broad: true)

        var misses = 0
        if await identityCounterexample("single-character-name", text: """
            Full name: 李
            Email: li@example.test
            Professional headline: Software Engineer 李
            Work Experience
            Software Engineer | Fictional Studio | 2021–Present
            """, first: "李", last: nil, email: "li@example.test", identityToken: "李",
            rawHeadline: "Software Engineer 李") { misses += 1 }
        if await identityCounterexample("linkedin-handle", text: """
            Full name: Nora Vale
            Email: nora.vale@example.test
            LinkedIn: https://www.linkedin.com/in/quillorbit
            Professional headline: Software Engineer quillorbit
            Work Experience
            Software Engineer | Fictional Studio | 2021–Present
            """, first: "Nora", last: "Vale", email: "nora.vale@example.test",
            linkedIn: "https://www.linkedin.com/in/quillorbit", identityToken: "quillorbit",
            rawHeadline: "Software Engineer quillorbit") { misses += 1 }
        // Only the distinctive local part is compared; provider and domain words are not identity.
        if await identityCounterexample("email-local-part", text: """
            Full name: Talia Vale
            Email: rarestarling@example.test
            Professional headline: Software Engineer rarestarling
            Work Experience
            Software Engineer | Fictional Studio | 2021–Present
            """, first: "Talia", last: "Vale", email: "rarestarling@example.test",
            identityToken: "rarestarling", rawHeadline: "Software Engineer rarestarling") { misses += 1 }
        require(misses == 0, "\(misses) parsed identity tokens reached captured title terms")

        await reviewedOccupationCollision()
        if await identityCounterexample("prefixed-linkedin-handle", text: """
            Full name: Nora Vale
            Email: nora.vale@example.test
            LinkedIn: https://www.linkedin.com/in/quillorbit
            Professional headline: quillorbit Software Engineer
            Target roles: quillorbit Software Engineer
            Work Experience
            Clinical Workflow Analyst | Fictional Studio | 2021–Present
            """, first: "Nora", last: "Vale", email: "nora.vale@example.test",
            linkedIn: "https://www.linkedin.com/in/quillorbit", identityToken: "quillorbit",
            rawHeadline: "quillorbit Software Engineer", rawTarget: "quillorbit Software Engineer",
            fallbackTitle: "Clinical Workflow Analyst") { misses += 1 }
        require(misses == 0, "\(misses) contact handles reached captured title terms")
        if await identityCounterexample("github-account", text: """
            Full name: Nora Vale
            Email: nora@example.test
            Portfolio: github.com/quietnebula
            Professional headline: Software Engineer quietnebula
            Work Experience
            Clinical Workflow Analyst | Fictional Studio | 2021–Present
            """, first: "Nora", last: "Vale", email: "nora@example.test",
            website: "https://github.com/quietnebula", identityToken: "quietnebula",
            rawHeadline: "Software Engineer quietnebula", fallbackTitle: "Clinical Workflow Analyst") { misses += 1 }
        require(misses == 0, "\(misses) parsed account handles reached captured title terms")
        if await identityCounterexample("compact-han-name", text: """
            Full name: 李
            Email: li@example.test
            Professional headline: Software Engineer李
            Work Experience
            Clinical Workflow Analyst | Fictional Studio | 2021–Present
            """, first: "李", last: nil, email: "li@example.test", identityToken: "李",
            rawHeadline: "Software Engineer李", fallbackTitle: "Clinical Workflow Analyst") { misses += 1 }
        require(misses == 0, "\(misses) known names crossed mixed-script title boundaries")
        print("PASS all fourteen fictional CV title privacy scenarios")
    }
}
