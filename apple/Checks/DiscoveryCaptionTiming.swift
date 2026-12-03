import Foundation

/// Release host comparison for result-row captions.
///
/// Builds the same shape measured on the Mac: three recurring employer names,
/// four supported Lever boards, and posting UUIDs. Each sample builds one
/// index, then reads the first eight captions. Compile and run with the
/// release flag, from the apple directory:
///
/// xcrun --sdk macosx swiftc -swift-version 5 -O -parse-as-library \
///   AhmadCareer/MobileApplicationClient.swift AhmadCareer/MobileApplicationState.swift \
///   AhmadCareer/CareerFeed.swift AhmadCareer/CareerDiscovery.swift Checks/DiscoveryCaptionTiming.swift \
///   -o /tmp/discovery-caption-timing && /tmp/discovery-caption-timing
@main
struct DiscoveryCaptionTiming {
    private static let names = ["North Studio", "East Studio", "Plain Studio"]
    private static let boards = [
        "https://jobs.lever.co/synthetic-alpha",
        "https://jobs.lever.co/synthetic-beta",
        "https://jobs.eu.lever.co/synthetic-alpha",
        "https://jobs.lever.co/synthetic-gamma"
    ]
    private static let expectedEight = [
        "synthetic-alpha", "synthetic-beta", "Lever EU", "synthetic-gamma",
        "synthetic-alpha", "synthetic-beta", "Lever EU", "synthetic-gamma"
    ]

    static func main() {
        var failures = 0
        var reports: [String] = []
        for rows in [20, 200, 2_000] {
            let (companies, urls) = workload(rows: rows)
            let start = ContinuousClock.now
            let captions = DiscoveryPresentation.ResultBoardCaptions(companies: companies, urls: urls)
            var sample: [String?] = []
            sample.reserveCapacity(8)
            for index in 0..<8 {
                sample.append(captions.caption(at: index))
            }
            let elapsed = start.duration(to: .now)
            let milliseconds = Double(elapsed.components.seconds) * 1_000
                + Double(elapsed.components.attoseconds) / 1_000_000_000_000_000
            if sample != expectedEight.map(Optional.some) {
                failures += 1
                fputs("FAIL \(rows) rows captions \(sample) expected \(expectedEight)\n", stderr)
            }
            let arabic = captions.caption(at: 2, isolate: true)
            if arabic != "\u{2068}Lever EU\u{2069}" {
                failures += 1
                fputs("FAIL \(rows) rows Arabic caption \(arabic ?? "nil")\n", stderr)
            }
            if captions.caption(company: "plain studio", url: urls[2]) != "Lever EU" {
                failures += 1
                fputs("FAIL \(rows) rows folded EU lookup\n", stderr)
            }
            reports.append(String(format: "%d rows %.2f ms", rows, milliseconds))
        }
        let singleBoard = companies(rows: 12).filter { $0.board == boards[0] }
        let unique = DiscoveryPresentation.ResultBoardCaptions(companies: singleBoard.map(\.name), urls: singleBoard.map(\.url))
        if unique.caption(at: 0) != nil || singleBoard.isEmpty {
            failures += 1
            fputs("FAIL a name left on one visible board must stay uncluttered\n", stderr)
        }
        print("Result board caption host timing (one index, eight lookups): " + reports.joined(separator: "; "))
        print("Eight captions: " + expectedEight.joined(separator: ", "))
        if failures > 0 { exit(1) }
    }

    private static func workload(rows: Int) -> (companies: [String], urls: [String]) {
        let pairs = companies(rows: rows)
        return (pairs.map(\.name), pairs.map(\.url))
    }

    private static func companies(rows: Int) -> [(name: String, url: String, board: String)] {
        (0..<rows).map { index in
            let board = boards[index % boards.count]
            let uuid = String(format: "00000000-0000-4000-8000-%012d", index + 1)
            return (names[index % names.count], board + "/" + uuid, board)
        }
    }
}
