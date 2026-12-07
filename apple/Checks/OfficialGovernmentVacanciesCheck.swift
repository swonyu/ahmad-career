import Foundation
import Darwin

/// Area 4 only. Real PDF import, discovery transport and CV result classification;
/// every employer response is fictional and intercepted before any connection.
private final class GovernmentFixtureProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var bodies: [String: Data] = [:]
    private static var observations: [String] = []
    private static var unexpected = 0

    static func install(_ values: [String: Data]) {
        lock.lock(); defer { lock.unlock() }
        bodies = values; observations = []; unexpected = 0
    }

    static func evidence() -> (paths: [String], unexpected: Int) {
        lock.lock(); defer { lock.unlock() }
        return (observations, unexpected)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock()
        let url = request.url
        let allowed = url?.absoluteString.hasPrefix(MobileApplicationPolicy.hostedServiceOrigin + "/api/discovery/") == true
            && request.httpMethod == "GET" && request.httpBody == nil && request.httpBodyStream == nil
        let body = allowed ? Self.bodies[url!.path] : nil
        if let url { Self.observations.append(url.path) }
        if body == nil { Self.unexpected += 1 }
        Self.lock.unlock()
        guard let url, let body else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private func fictionalCV() -> Data {
    let lines = [
        "Fictional Candidate",
        "Software Engineer",
        "Riyadh, Saudi Arabia",
        "fictional.candidate@example.invalid",
        "Professional Summary",
        "Software Engineer building reliable applications and public service tools.",
        "Skills",
        "Python, Swift, SQL, software testing and application development.",
        "Experience",
        "Software Engineer at Fictional Example Company",
        "Developed application features and maintained automated regression checks."
    ]
    let text = lines.map {
        $0.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "(", with: "\\(")
            .replacingOccurrences(of: ")", with: "\\)")
    }
    let stream = "BT /F1 12 Tf 72 730 Td\n" + text.enumerated().map {
        ($0.offset == 0 ? "" : "0 -20 Td\n") + "(" + $0.element + ") Tj"
    }.joined(separator: "\n") + "\nET"
    let objects = [
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 5 0 R >> >> /Contents 4 0 R >>",
        "<< /Length \(stream.utf8.count) >>\nstream\n\(stream)\nendstream",
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
    ]
    var data = Data("%PDF-1.4\n".utf8)
    var offsets = [0]
    for (index, object) in objects.enumerated() {
        offsets.append(data.count)
        data.append(Data("\(index + 1) 0 obj\n\(object)\nendobj\n".utf8))
    }
    let xref = data.count
    data.append(Data("xref\n0 6\n0000000000 65535 f \n".utf8))
    for offset in offsets.dropFirst() { data.append(Data(String(format: "%010d 00000 n \n", offset).utf8)) }
    data.append(Data("trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n".utf8))
    return data
}

@main
private struct OfficialGovernmentVacanciesCheck {
    @MainActor
    static func main() async {
        var cases: [[String: Any]] = []
        func check(_ passed: Bool, _ name: String) {
            cases.append(["name": name, "passed": passed])
            print("\(passed ? "PASS" : "FAIL") \(name)")
        }
        func kind(_ type: DiscoveryEmployerType?) -> String {
            switch type {
            case .government: return "government"
            case .privateSector: return "private"
            case .startup: return "startup"
            case nil: return "unknown"
            }
        }
        do {
            guard CommandLine.arguments.count == 2 else {
                throw DiscoveryFailure(message: "Supply a new evidence directory owned by this check.")
            }
            let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
            let file = folder.appendingPathComponent("Fictional-Government-Search-CV.pdf")
            let bytes = fictionalCV()
            try bytes.write(to: file, options: .atomic)
            let selected = try MobileApplicationPolicy.readResume(at: file)
            let imported = await CVProfileReader.importForJobSearch(pdfBytes: selected,
                locale: Locale(identifier: "en_US"), useAppleIntelligence: false)
            check(imported.isPDF && imported.sourceBytes == selected, "Actual selected PDF is preserved by the production import")
            check(imported.searchProfile.headline.localizedCaseInsensitiveContains("software engineer"),
                  "Production CV import derives the fictional Software Engineer role")
            check(imported.searchProfile.searchCity?.localizedCaseInsensitiveContains("riyadh") == true,
                  "Production CV import derives Riyadh")

            let now = Date()
            let stamp = ISO8601DateFormatter().string(from: now.addingTimeInterval(-3_600))
            let oldStamp = ISO8601DateFormatter().string(from: now.addingTimeInterval(-45 * 86_400))
            func job(_ id: String, _ url: String, source: String = "headcount:sa",
                     published: String? = nil, summary: String = "") -> DiscoveryJob {
                DiscoveryJob(id: source + ":" + id, sourceId: source, sourceName: "Fictional source fixture",
                    provider: source == "headcount:sa" ? "headcount" : "sap",
                    title: "Software Engineer", company: "Fictional Example Employer", url: url,
                    location: "Riyadh, Saudi Arabia", country: "SA", remote: false, summary: summary,
                    publishedAt: published ?? stamp, updatedAt: nil, checkedAt: stamp, stale: false,
                    autoApplySupported: false)
            }
            let directSAMA = job("900000000002", "https://careers.sama.gov.sa/job/Fictional-Engineer/900000000002/",
                                 source: "sap:sama")
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = "EEE MMM dd HH:mm:ss 'UTC' yyyy"
            let html = """
            <meta itemprop="streetAddress" content="Riyadh, SA">
            <meta itemprop="datePosted" content="\(formatter.string(from: now.addingTimeInterval(-3_600)))">
            <meta itemprop="validThrough" content="\(formatter.string(from: now.addingTimeInterval(86_400)))">
            """
            let directZATCA = SaudiCVEmployerBoards.sapTileResult(html: html, postingID: "900000000001",
                url: "https://careers.zatca.gov.sa/job/Fictional-Engineer/900000000001/",
                title: "Software Engineer", source: "zatca", employer: "Fictional Government Employer", now: now)
            check(directZATCA.jobs.count == 1 && !directZATCA.incomplete,
                  "Production official-posting metadata parser accepts the fictional current Saudi vacancy")

            // Encoded separators must never gain authority by collapsing next to a real slash.
            let separatorCases: [(id: String, path: String)] = [
                ("separator-trailing-upper", "/job/Fictional%2F/9001/"),
                ("separator-trailing-lower", "/job/Fictional%2f/9002/"),
                ("separator-leading", "/job/%2FFictional/9003/"),
                ("separator-repeated", "/job/Fictional%2F%2f/9004/"),
                ("separator-middle", "/job/Fictional%2FEngineer/9005/"),
                ("separator-only", "/job/%2F/9006/"),
                ("backslash-trailing", "/job/Fictional%5C/9007/"),
                ("backslash-leading-lower", "/job/%5cFictional/9008/"),
                ("separator-double-encoded", "/job/Fictional%252F/9009/"),
                ("backslash-double-encoded", "/job/Fictional%255c/9010/")
            ]
            for sample in separatorCases {
                for (source, host) in [("sap:zatca", "careers.zatca.gov.sa"),
                                       ("sap:sama", "careers.sama.gov.sa"),
                                       ("headcount:sa", "careers.zatca.gov.sa")] {
                    check(!SaudiCVEmployerBoards.isGovernmentPosting(
                        job(sample.id, "https://" + host + sample.path, source: source)),
                        "Official path rejects encoded separator: " + source + ":" + sample.id)
                }
            }
            let licensed = [
                job("official-sama", "https://careers.sama.gov.sa/job/Fictional-Engineer/900000000003/"),
                job("official-zatca", "https://careers.zatca.gov.sa/job/%D9%85%D9%87%D9%86%D8%AF%D8%B3/900000000004/?locale=en_GB"),
                job("private", "https://apply.workable.com/foodics/j/FICTAREA04/",
                    summary: "We serve government clients."),
                job("unknown", "https://careers.example.org/jobs/900000000005/",
                    summary: "Our team delivers software for government clients."),
                job("lookalike", "https://careers.zatca.gov.sa.example.org/job/Fictional-Engineer/900000000006/"),
                job("nonposting-root", "https://careers.zatca.gov.sa/job/"),
                job("nonposting-id", "https://careers.sama.gov.sa/job/Fictional-Engineer/not-a-posting-id/"),
                job("old-official", "https://careers.zatca.gov.sa/job/Fictional-Engineer/900000000007/", published: oldStamp)
            ] + separatorCases.map { job($0.id, "https://careers.zatca.gov.sa" + $0.path) }
            let sourceID = "greenhouse:area04-fictional"
            let boardURL = "https://job-boards.greenhouse.io/area04-fictional"
            let catalog: [String: Any] = [
                "ok": true, "version": 1, "defaultSources": [sourceID],
                "sources": [["id": sourceID, "name": "Fictional catalog", "provider": "greenhouse",
                             "region": "global", "board": "area04-fictional", "boardUrl": boardURL, "employerCountry": "SA"]],
                "limits": ["maxSources": 4, "pageSize": 50, "maxJobsPerSource": 500], "notice": "Offline fixture"
            ]
            let emptyPage: [String: Any] = [
                "ok": true, "version": 1, "generatedAt": stamp, "status": "complete", "jobs": [],
                "sources": [["id": sourceID, "name": "Fictional catalog", "provider": "greenhouse",
                             "boardUrl": boardURL, "status": "fresh", "checkedAt": stamp,
                             "availableCount": 0, "matchedCount": 0, "limited": false]],
                "nextCursor": NSNull(), "totalMatches": 0, "limited": false, "notice": "Offline fixture"
            ]
            let licensedRows = try licensed.map { try JSONSerialization.jsonObject(with: JSONEncoder().encode($0)) }
            let feed: [String: Any] = ["ok": true, "version": 1, "status": "complete",
                                      "jobs": licensedRows, "limited": false]
            GovernmentFixtureProtocol.install([
                "/api/discovery/sources": try JSONSerialization.data(withJSONObject: catalog),
                "/api/discovery/search": try JSONSerialization.data(withJSONObject: emptyPage),
                "/api/discovery/saudi-cv": try JSONSerialization.data(withJSONObject: feed)
            ])
            let service = CareerDiscoveryClient(protocolClasses: [GovernmentFixtureProtocol.self])
            var directLoads = 0
            let search = CVJobSearch(profile: imported.searchProfile, service: service, includeSaudiBoards: true) {
                directLoads += 1
                return SaudiCVEmployerBoards.Snapshot(jobs: directZATCA.jobs + [directSAMA], incomplete: true)
            }
            await search.start()
            check(search.hasCVRole && !search.isLoading, "CV-derived search finishes through the actual production model")
            check(directLoads == 1, "The direct government-board snapshot is loaded automatically once")
            check(search.incomplete, "Partial direct coverage stays explicit while accepted government jobs are retained")
            let results = Dictionary(uniqueKeysWithValues: search.results.map { ($0.id, $0) })
            let officialIDs = [
                "sap:zatca:900000000001", "sap:sama:900000000002",
                "headcount:sa:official-sama", "headcount:sa:official-zatca"
            ]
            for id in officialIDs {
                check(results[id]?.basis.direct == true && results[id]?.employerType == .government,
                      "Official fixture appears as a direct government result: " + id)
            }
            check(results["headcount:sa:private"]?.employerType == .privateSector,
                  "Recognized private employer stays private despite government-client wording")
            for suffix in ["unknown", "lookalike", "nonposting-root", "nonposting-id"] + separatorCases.map(\.id) {
                let value = results["headcount:sa:" + suffix]
                check(value != nil && value?.employerType == nil,
                      "Unverified fixture is surfaced without a government badge: " + suffix)
            }
            check(results["headcount:sa:old-official"] == nil, "Official provenance never bypasses the 30-day publication rule")
            let governmentIDs = Set(search.results.filter { $0.employerType == .government }.map(\.id))
            check(governmentIDs == Set(officialIDs), "Government result membership contains only the four official fixture postings")
            check(search.results.filter { $0.employerType == .government }
                    .allSatisfy { $0.employerType?.shortLabelKey == "Government role" },
                  "The real CV results carry the government label key consumed by the native row")
            let transport = GovernmentFixtureProtocol.evidence()
            check(transport.unexpected == 0 && transport.paths.contains("/api/discovery/saudi-cv"),
                  "Production discovery client uses only intercepted GET fixture responses")
            let failed = cases.filter { $0["passed"] as? Bool == false }.count
            let receipt: [String: Any] = [
                "area": 4, "mode": "offline_actual_cv_import_transport_and_result_model",
                "casesRun": cases.count, "passed": cases.count - failed, "failed": failed, "cases": cases,
                "resultCount": search.results.count, "directBoardLoads": directLoads,
                "encodedSeparatorFixtures": separatorCases.map { ["id": $0.id, "path": $0.path] },
                "results": search.results.map { ["id": $0.id, "sector": kind($0.employerType), "direct": $0.basis.direct] as [String: Any] },
                "interceptedRequestPaths": transport.paths, "unexpectedRequestsBlocked": transport.unexpected,
                "liveProviderRequests": 0, "appleIntelligenceUsed": false,
                "scope": "Actual local PDF import, actual hosted client with URLProtocol fixtures, actual ZATCA metadata parser and CV result model. SAMA snapshot is synthetic. No live downloader or rendered simulator acceptance."
            ]
            let data = try JSONSerialization.data(withJSONObject: receipt, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: folder.appendingPathComponent("result.json"), options: .atomic)
            print("AREA_4_RESULT cases=\(cases.count) passed=\(cases.count - failed) failed=\(failed) liveRequests=0")
            exit(failed == 0 ? 0 : 1)
        } catch {
            fputs("AREA_4_ERROR \(error)\n", stderr)
            exit(2)
        }
    }
}
