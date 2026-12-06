import Foundation
import Darwin

// Fictional profiles and in-memory public-source fixtures only.
@MainActor
private final class CityService: CareerDiscoveryServing {
    static let source = DiscoverySource(id: "lever:global:fictional-city", name: "Fictional city employer",
        provider: "lever", region: "global", board: "fictional-city",
        boardUrl: "https://jobs.lever.co/fictional-city", employerCountry: "SA")
    var queries: [DiscoveryQuery] = []
    func catalog() async throws -> DiscoveryCatalog {
        DiscoveryCatalog(ok: true, version: 1, defaultSources: [Self.source.id], sources: [Self.source],
            limits: DiscoveryLimits(maxSources: 4, pageSize: 50, maxJobsPerSource: 500), notice: "Fictional city check")
    }
    func search(_ query: DiscoveryQuery, cursor: String?) async throws -> DiscoveryPage {
        queries.append(query)
        return DiscoveryPage(ok: true, version: 1, generatedAt: ISO8601DateFormatter().string(from: Date()),
            status: "complete", jobs: [], sources: [DiscoverySourceStatus(id: Self.source.id, name: Self.source.name,
                provider: Self.source.provider, boardUrl: Self.source.boardUrl, status: "fresh",
                checkedAt: ISO8601DateFormatter().string(from: Date()), availableCount: 0, matchedCount: 0,
                limited: false, error: nil)], nextCursor: nil, totalMatches: 0,
            limited: false, notice: "Fictional city check")
    }
}

@main
struct CVCityControlsCheck {
    @MainActor
    static func main() async {
        var assertions = 0, failures = 0
        func check(_ condition: @autoclosure () -> Bool, _ message: String) {
            assertions += 1
            if condition() { print("PASS " + message) }
            else { failures += 1; print("FAIL " + message) }
        }
        let now = Date(), formatter = ISO8601DateFormatter()
        func job(_ id: String, _ location: String, title: String = "Software Engineer",
                 country: String = "SA", age: TimeInterval = 3600, stale: Bool = false,
                 dated: Bool = true, summary: String = "Fictional original posting for local regression only") -> DiscoveryJob {
            DiscoveryJob(id: "fictional:" + id, sourceId: "workable:fictional-city", sourceName: "Fictional city employer",
                provider: "workable", title: title, company: "Fictional city employer",
                url: "https://apply.workable.com/fictional-city/j/" + id + "/", location: location,
                country: country, remote: false, summary: summary,
                publishedAt: dated ? formatter.string(from: now.addingTimeInterval(-age)) : nil,
                updatedAt: nil, checkedAt: formatter.string(from: now), stale: stale, autoApplySupported: false)
        }
        let jobs = [
            job("riyadh-en", "Riyadh, Saudi Arabia"), job("riyadh-ar", "الرياض، السعودية"),
            job("jeddah-en", "Jeddah, Saudi Arabia"), job("jeddah-ar", "جدة، السعودية"),
            job("dammam", "Dammam, Saudi Arabia"), job("multi", "Riyadh / Jiddah, Saudi Arabia"),
            job("nationwide", "Saudi Arabia"), job("region-en", "Riyadh Region, Saudi Arabia"),
            job("region-ar", "منطقة الرياض، السعودية"), job("except", "Saudi Arabia except Jeddah"),
            job("related", "Jeddah, Saudi Arabia", title: "Backend Developer"),
            job("foreign", "Jeddah", country: "AE"), job("old", "Riyadh", age: 60 * 86400),
            job("stale", "Jeddah", stale: true), job("undated", "Riyadh", dated: false),
            job("unrelated", "Jeddah", title: "Accountant")
        ]
        var profile = PhoneApplicationProfile()
        profile.headline = "Software Engineer"; profile.city = "Riyadh"; profile.country = "SA"
        let service = CityService()
        let search = CVJobSearch(profile: profile, service: service, includeSaudiBoards: true,
            directBoards: { SaudiCVEmployerBoards.Snapshot(jobs: jobs, incomplete: false) })
        await search.start()
        func ids(_ values: [CVJobSearch.Result]) -> Set<String> { Set(values.map { $0.job.id.replacingOccurrences(of: "fictional:", with: "") }) }
        func selected(_ filter: NativeCVResultCityFilter) -> [CVJobSearch.Result] {
            search.results.filter { filter.includes($0.job) }
        }
        let expectedAll: Set<String> = ["riyadh-en", "riyadh-ar", "jeddah-en", "jeddah-ar", "dammam", "multi",
                                       "nationwide", "region-en", "region-ar", "except", "related"]
        let original = search.results.map(\.id)
        let originalBasis = search.results.map(\.basis)
        var filter = NativeCVResultCityFilter()
        check(!filter.isActive && filter.selectedCities.isEmpty && ids(selected(filter)) == expectedAll,
              "Saudi-wide default retains 11 recent relevant accepted jobs across cities and region-only locations")
        check(Set(["riyadh-en", "jeddah-en", "dammam"]).isSubset(of: ids(search.results)),
              "a Riyadh CV does not discard other Saudi cities")
        check(ids(search.results).isDisjoint(with: ["foreign", "old", "stale", "undated", "unrelated"]),
              "foreign, old, stale, undated and unrelated fixtures stay rejected before city filtering")
        check(!service.queries.isEmpty && service.queries.allSatisfy { $0.location.isEmpty },
              "actual CV search queries remain Saudi-wide without transmitting a city restriction")
        let choices = NativeCVResultCityFilter.choices(jobs: search.results.map(\.job), cvCity: search.cvCity)
        check(choices == ["Riyadh", "Jeddah", "Dammam"],
              "city choices include Jeddah and Dammam beyond the CV city without bilingual duplicates")
        filter = NativeCVResultCityFilter(city: "Jeddah")
        check(ids(selected(filter)) == ["jeddah-en", "jeddah-ar", "multi", "related"],
              "choosing Jeddah retains English Arabic alias and multi-city matches plus its related role")
        check(selected(filter).filter(\.basis.direct).count == 3 && selected(filter).filter { !$0.basis.direct }.count == 1,
              "city selection preserves direct versus related classification")
        check(!filter.includes(job("edge", "Saudi Arabia except Jeddah")) && !filter.includes(job("edge", "outside Jeddah, Saudi Arabia")) &&
              !filter.includes(job("edge", "باستثناء جدة")) && !filter.includes(job("edge", "Jeddahville")),
              "city restriction rejects exclusions and partial word lookalikes")
        filter = NativeCVResultCityFilter(city: "Riyadh")
        check(ids(selected(filter)) == ["riyadh-en", "riyadh-ar", "multi"],
              "switching to Riyadh uses exact bilingual city evidence")
        check(!filter.includes(job("edge", "Riyadh Region")) && !filter.includes(job("edge", "منطقة الرياض")) && !filter.includes(job("edge", "محافظة الرياض")),
              "region or governorate text does not become an exact city match")
        check(search.cvCity == "Riyadh" && search.results.filter(\.inCVCity).count == 3,
              "optional city selection leaves CV city ranking evidence intact")
        filter = NativeCVResultCityFilter()
        check(selected(filter).map(\.id) == original && selected(filter).map(\.basis) == originalBasis,
              "reset restores the exact accepted ordered result identities and match explanations")
        check(NativeCVResultCityFilter.choices(jobs: ["منطقة الرياض", "Qassim", "NEOM", "Saudi Arabia"].map { job("region-choice", $0) }, cvCity: nil).isEmpty,
              "nationwide and region-only text do not invent selectable cities")
        profile.city = ""
        let citylessService = CityService()
        let cityless = CVJobSearch(profile: profile, service: citylessService, includeSaudiBoards: true,
            directBoards: { SaudiCVEmployerBoards.Snapshot(jobs: jobs, incomplete: false) })
        await cityless.start()
        check(cityless.cvCity == nil && ids(cityless.results) == expectedAll,
              "a cityless CV still finds the same Saudi-wide accepted jobs")
        check(NativeCVResultCityFilter.choices(jobs: cityless.results.map(\.job), cvCity: nil) == choices,
              "a cityless CV can choose every same loaded city")
        check(ids(cityless.results.filter { NativeCVResultCityFilter(city: "Jeddah").includes($0.job) })
              == ["jeddah-en", "jeddah-ar", "multi", "related"],
              "a cityless CV can restrict to Jeddah without manual search or account setup")
        check(NativeCVResultCityFilter.choices(jobs: [job("ar-jeddah", "جدة، السعودية"), job("alias-jeddah", "Jiddah, Saudi Arabia")], cvCity: "الرياض")
              == ["Riyadh", "Jeddah"], "Arabic CV city and Jeddah spelling variants share canonical choices")
        profile.city = "Arar"
        let arar = CVJobSearch(profile: profile, service: CityService(), includeSaudiBoards: true,
            directBoards: { SaudiCVEmployerBoards.Snapshot(jobs: [job("arar", "Arar, Saudi Arabia"),
                job("jeddah-en", "Jeddah, Saudi Arabia")], incomplete: false) })
        await arar.start()
        check(NativeCVResultCityFilter.choices(jobs: arar.results.map(\.job), cvCity: arar.cvCity)
              == ["Arar", "Jeddah"] && ids(arar.results.filter { NativeCVResultCityFilter(city: "Arar").includes($0.job) }) == ["arar"],
              "an existing Arar CV-city restriction survives outside the app-owned city label catalog")
        check(NativeCVResultCityFilter.choices(jobs: [job("ar-arar", "عرعر، السعودية"), job("other-city", "Jeddah, Saudi Arabia")], cvCity: "عرعر")
              == ["عرعر", "Jeddah"] && NativeCVResultCityFilter(city: "عرعر").includes(job("arar-ar", "عرعر، السعودية")),
              "an existing Arabic CV-city restriction also survives outside the label catalog")
        // These postings are accepted only through their eligible Saudi worksite.
        // A city mentioned in a foreign or excluded segment cannot narrow this list.
        profile.city = "Riyadh"
        let mixed = CVJobSearch(profile: profile, service: CityService(), includeSaudiBoards: true,
            directBoards: { SaudiCVEmployerBoards.Snapshot(jobs: [
                job("mixed-country", "Jeddah, UAE / Riyadh, Saudi Arabia"),
                job("excluded-cities", "Riyadh or Jeddah excluded; Dammam, Saudi Arabia"),
                job("country-veto", "Outside Saudi Arabia; Jeddah, Saudi Arabia")
            ], incomplete: false) })
        await mixed.start()
        check(ids(mixed.results) == ["mixed-country", "excluded-cities"],
              "actual CV acceptance retains the two eligible mixed-worksite fixtures and rejects a country veto")
        check(NativeCVResultCityFilter.choices(jobs: mixed.results.map(\.job), cvCity: nil) == ["Riyadh", "Dammam"],
              "foreign and excluded alternatives cannot introduce Jeddah into the city menu")
        check(mixed.results.filter { NativeCVResultCityFilter(city: "Jeddah").includes($0.job) }.isEmpty,
              "Jeddah selection cannot match a foreign or explicitly excluded segment of an accepted posting")
        check(ids(mixed.results.filter { NativeCVResultCityFilter(city: "Riyadh").includes($0.job) }) == ["mixed-country"] &&
              ids(mixed.results.filter { NativeCVResultCityFilter(city: "Dammam").includes($0.job) }) == ["excluded-cities"],
              "each mixed posting stays reachable under its actual eligible Saudi city")
        check(NativeCVResultCityFilter.choices(jobs: [], cvCity: "Riyadh Region") == ["Riyadh"] &&
              NativeCVResultCityFilter.choices(jobs: [], cvCity: "Riyadh / جدة") == ["Riyadh", "Jeddah"],
              "known and combined CV-city aliases use canonical choices without raw duplicate labels")
        check(NativeCVResultCityFilter.choices(jobs: [], cvCity: "Dubai").isEmpty &&
              NativeCVResultCityFilter.choices(jobs: [], cvCity: "Jeddah, UAE").isEmpty,
              "a foreign CV city does not become a Saudi city choice")
        check(ids(mixed.results.filter { NativeCVResultCityFilter().includes($0.job) }) == ids(mixed.results),
              "reset restores both accepted mixed-worksite results without changing eligibility")
        // Continue through the same optional menu state: any selected city may match.
        let queriesBefore = service.queries
        let sourceEvidence = search.results.map { [$0.job.id, $0.job.sourceId, $0.job.provider, $0.job.url] }
        let expectedPair: Set<String> = ["riyadh-en", "riyadh-ar", "jeddah-en", "jeddah-ar", "multi", "related"]
        let pairInOriginalOrder = search.results.filter {
            expectedPair.contains($0.job.id.replacingOccurrences(of: "fictional:", with: ""))
        }
        filter.toggle("Jeddah")
        check(filter.selectedCities == ["Jeddah"] &&
              ids(selected(filter)) == ["jeddah-en", "jeddah-ar", "multi", "related"],
              "toggling a first city keeps the existing optional single-city behavior")
        filter.toggle("Riyadh")
        let pair = selected(filter)
        check(filter.selectedCities == ["Jeddah", "Riyadh"] && ids(pair) == expectedPair &&
              pair.count == 6 && pair.filter { $0.job.id == "fictional:multi" }.count == 1 &&
              pair.map(\.id) == pairInOriginalOrder.map(\.id) &&
              pair.map(\.basis) == pairInOriginalOrder.map(\.basis),
              "adding Riyadh to Jeddah returns the ordered six-job union with the shared posting exactly once")
        check(pair.filter(\.basis.direct).count == 5 && pair.filter { !$0.basis.direct }.count == 1,
              "multi-city selection preserves the direct and related job explanations")
        let duplicateSelection = NativeCVResultCityFilter(cities: ["Riyadh", "Jeddah", "Riyadh"])
        check(duplicateSelection.selectedCities == ["Riyadh", "Jeddah"] &&
              selected(duplicateSelection).map(\.id) == pair.map(\.id),
              "canonical duplicate choices are counted once and selection order does not reorder jobs")
        filter.toggle("Dammam")
        check(ids(selected(filter)) == expectedPair.union(["dammam"]) && selected(filter).count == 7,
              "adding a third city broadens only to that city without admitting nationwide or region-only jobs")
        filter.toggle("Jeddah")
        check(filter.selectedCities == ["Riyadh", "Dammam"] &&
              ids(selected(filter)) == ["riyadh-en", "riyadh-ar", "multi", "dammam"],
              "removing one city leaves both other selected cities and their eligible matches")
        filter.toggle("Dammam")
        let keptRiyadh = filter.selectedCities == ["Riyadh"] &&
            ids(selected(filter)) == ["riyadh-en", "riyadh-ar", "multi"]
        filter.toggle("Riyadh")
        check(keptRiyadh && !filter.isActive && selected(filter).map(\.id) == original &&
              selected(filter).map(\.basis) == originalBasis,
              "removing the last selected city restores the exact Saudi-wide result order and explanations")
        filter = NativeCVResultCityFilter(cities: ["Jeddah", "Riyadh"])
        filter = NativeCVResultCityFilter()
        check(selected(filter).map(\.id) == original &&
              selected(filter).map { [$0.job.id, $0.job.sourceId, $0.job.provider, $0.job.url] } == sourceEvidence &&
              service.queries == queriesBefore && search.cvCity == "Riyadh" &&
              search.results.filter(\.inCVCity).count == 3,
              "explicit multi-city reset preserves source links CV ranking evidence and Saudi-wide provider queries")
        let twoCities = NativeCVResultCityFilter(cities: ["Riyadh", "Jeddah"])
        check(ids(cityless.results.filter { twoCities.includes($0.job) }) == expectedPair &&
              citylessService.queries.allSatisfy { $0.location.isEmpty },
              "a cityless CV can select multiple cities without changing automatic discovery")
        let arabicChoices = NativeCVResultCityFilter.choices(jobs: search.results.map(\.job), cvCity: "الرياض")
        let arabicSelection = NativeCVResultCityFilter(cities: Array(arabicChoices.prefix(2)))
        check(arabicSelection.selectedCities == ["Riyadh", "Jeddah"] &&
              ids(selected(arabicSelection)) == expectedPair,
              "Arabic CV and posting aliases keep canonical identities across multi-city selection")
        check(ids(arar.results.filter { NativeCVResultCityFilter(cities: ["Arar", "Jeddah"]).includes($0.job) })
              == ["arar", "jeddah-en"],
              "the existing raw CV-city fallback can be combined with a canonical loaded city")
        check(ids(mixed.results.filter { twoCities.includes($0.job) }) == ["mixed-country"] &&
              ids(mixed.results.filter { NativeCVResultCityFilter(cities: ["Jeddah", "Dammam"]).includes($0.job) })
              == ["excluded-cities"],
              "any-city matching still rejects foreign and excluded alternatives in mixed-worksite postings")

        let sectorSearch = CVJobSearch(profile: profile, service: CityService(), includeSaudiBoards: true,
            directBoards: { SaudiCVEmployerBoards.Snapshot(jobs: [
                job("gov-riyadh", "Riyadh", summary: "We are a government agency. Fictional regression only."),
                job("gov-jeddah", "جدة", summary: "We are a government agency. Fictional regression only."),
                job("gov-dammam", "Dammam", summary: "We are a government agency. Fictional regression only."),
                job("private-riyadh", "Riyadh", summary: "We are a private-sector company. Fictional regression only."),
                job("private-jeddah", "Jeddah", summary: "We are a private-sector company. Fictional regression only."),
                job("unknown-riyadh", "Riyadh")
            ], incomplete: false) })
        await sectorSearch.start()
        let government = sectorSearch.results.filter { $0.employerType == .government && twoCities.includes($0.job) }
        let privateSector = sectorSearch.results.filter { $0.employerType == .privateSector && twoCities.includes($0.job) }
        check(ids(government) == ["gov-riyadh", "gov-jeddah"] &&
              ids(privateSector) == ["private-riyadh", "private-jeddah"],
              "the existing sector predicate intersects selected cities without admitting unconfirmed employers")
        check(ids(sectorSearch.results.filter { $0.employerType == .government && NativeCVResultCityFilter().includes($0.job) })
              == ["gov-riyadh", "gov-jeddah", "gov-dammam"] &&
              ids(sectorSearch.results.filter { twoCities.includes($0.job) })
              == ["gov-riyadh", "gov-jeddah", "private-riyadh", "private-jeddah", "unknown-riyadh"] &&
              twoCities.selectedCities == ["Riyadh", "Jeddah"],
              "clearing either restriction preserves the other city or sector selection")
        let unionCount = selected(twoCities).count
        let jeddahCount = selected(NativeCVResultCityFilter(city: "Jeddah")).count
        let riyadhCount = selected(NativeCVResultCityFilter(city: "Riyadh")).count
        print("RESULT area20 assertions=\(assertions) passed=\(assertions - failures) failed=\(failures) accepted=\(search.results.count) jeddah=\(jeddahCount) riyadh=\(riyadhCount) riyadhOrJeddah=\(unionCount)")
        exit(failures == 0 ? 0 : 1)
    }
}
