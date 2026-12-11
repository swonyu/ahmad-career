import Foundation
import AppKit
import CoreText
import ImageIO
import UniformTypeIdentifiers

/// Runs actual production presentation functions on macOS CoreText.
/// This is a host glyph-order regression, not an iPhone or SwiftUI UI test.
private struct Span: Codable {
    let left: Double
    let right: Double
}
private struct Check: Codable {
    let name: String
    let passed: Bool
    let text: String
    let failures: [String]
    var spans: [String: Span] = [:]
}
private func plain(_ text: String) -> String {
    String(String.UnicodeScalarView(text.unicodeScalars.filter { !(0x2066...0x2069).contains($0.value) }))
}
private func attributed(_ text: String, direction: NSWritingDirection, size: CGFloat = 18) -> NSAttributedString {
    let paragraph = NSMutableParagraphStyle()
    paragraph.baseWritingDirection = direction
    paragraph.lineSpacing = 4
    return NSAttributedString(string: text, attributes: [
        .font: NSFont.systemFont(ofSize: size),
        .foregroundColor: NSColor(red: 0.09, green: 0.12, blue: 0.22, alpha: 1),
        .paragraphStyle: paragraph
    ])
}
private func span(_ line: CTLine, text: String, part: String) -> Span? {
    let range = (text as NSString).range(of: part)
    guard range.location != NSNotFound, range.length > 0 else { return nil }
    var left = Double.infinity, right = -Double.infinity
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let count = CTRunGetGlyphCount(run)
        var positions = [CGPoint](repeating: .zero, count: count)
        var advances = [CGSize](repeating: .zero, count: count)
        var indices = [CFIndex](repeating: 0, count: count)
        CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
        CTRunGetAdvances(run, CFRange(location: 0, length: 0), &advances)
        CTRunGetStringIndices(run, CFRange(location: 0, length: 0), &indices)
        for i in 0..<count where NSLocationInRange(indices[i], range) && advances[i].width > 0 {
            left = min(left, positions[i].x)
            right = max(right, positions[i].x + advances[i].width)
        }
    }
    guard left.isFinite, right.isFinite else { return nil }
    return Span(left: left, right: right)
}
private func disjoint(_ a: Span, _ b: Span) -> Bool {
    min(a.right, b.right) - max(a.left, b.left) <= 0.1
}
private func renderEvidence(_ text: String, to url: URL) throws {
    let width = 1000, height = 480
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(red: 0.97, green: 0.96, blue: 0.99, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    func draw(_ value: String, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat,
              direction: NSWritingDirection, size: CGFloat) {
        let setter = CTFramesetterCreateWithAttributedString(attributed(value, direction: direction, size: size))
        let path = CGPath(rect: CGRect(x: x, y: y, width: width, height: height), transform: nil)
        CTFrameDraw(CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), path, nil), context)
    }
    draw("Host CoreText evidence · fictional employer and board", x: 30, y: 410, width: 940, height: 40, direction: .leftToRight, size: 22)
    draw("Wide source label · Arabic paragraph", x: 30, y: 350, width: 940, height: 40, direction: .leftToRight, size: 17)
    draw(text, x: 30, y: 275, width: 940, height: 65, direction: .rightToLeft, size: 23)
    draw("Narrow label · 320 pt", x: 30, y: 210, width: 940, height: 40, direction: .leftToRight, size: 17)
    draw(text, x: 30, y: 60, width: 320, height: 150, direction: .rightToLeft, size: 18)
    draw("Not a simulator screenshot or native UI acceptance", x: 30, y: 10, width: 940, height: 35, direction: .leftToRight, size: 15)
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
}

@main struct SourceLabelBidiCheck {
    static func main() throws {
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let boardURL = "https://jobs.lever.co/fictional-madaar"
        let otherURL = "https://jobs.eu.lever.co/fictional-madaar"
        let identity = DiscoveryPolicy.canonicalBoard(boardURL)!
        let names = ["شركة مدار | Madaar Labs (KSA)", "Madaar Labs | شركة مدار", "شركة مدار", "Madaar Labs"]
        let configurations: [(String, String, NSWritingDirection)] = [
            ("en-ltr", "en", .leftToRight), ("ar-rtl", "ar", .rightToLeft), ("ar-natural", "ar", .natural)
        ]
        var checks: [Check] = []
        let arabic = NativeCopy(locale: Locale(identifier: "ar"))
        guard arabic("Saudi jobs") != "Saudi jobs" else { fatalError("Actual Arabic resources were not loaded") }

        for locale in ["en", "ar"] {
            let copy = NativeCopy(locale: Locale(identifier: locale))
            let credit = NativeJobSourceCredit.headcount { copy($0) }
            let text = String(credit.characters)
            let destinations = [
                ("Headcount Labs", "https://headcountlabs.com/"),
                ("https://headcountlabs.com", "https://headcountlabs.com/"),
                ("ODbL 1.0", "https://opendatacommons.org/licenses/odbl/1-0/"),
                ("OpenStreetMap", "https://www.openstreetmap.org/copyright"),
                ("Overture Maps", "https://overturemaps.org/")
            ]
            let links = destinations.allSatisfy { label, target in
                guard let range = credit.range(of: label) else { return false }
                return credit[range].link?.absoluteString == target
            }
            let line = CTLineCreateWithAttributedString(attributed(text, direction: locale == "ar" ? .rightToLeft : .leftToRight))
            let scheme = span(line, text: text, part: "https"), host = span(line, text: text, part: "headcountlabs.com")
            let ordered = scheme != nil && host != nil && scheme!.right <= host!.left
            let valid = links && ordered && plain(text) == plain(copy(NativeJobSourceCredit.key))
            checks.append(Check(name: "\(locale)/licensed-source-credit", passed: valid, text: text,
                failures: valid ? [] : ["Source URL order, exact credit text or one of five link destinations changed"]))
        }

        for (configuration, locale, direction) in configurations {
            let rtl = locale == "ar", copy = NativeCopy(locale: Locale(identifier: locale))
            for (index, name) in names.enumerated() {
                let directory = DiscoveryPresentation.directoryBoardLine(name: name, boardUrl: boardURL, isolate: rtl)
                let compact = DiscoveryPresentation.compactEmployerName(name: name, boardUrl: boardURL,
                    names: [name, name], boardURLs: [boardURL, otherURL], isolate: rtl)
                let direct = DiscoveryPresentation.directBoardLinkLabel(employer: name, identity: identity) { copy.format($0, $1) }
                let directPlain = plain(copy.format("Open employer board for {0}", [name + " · " + identity.id]))
                for (kind, text, metadata, expected) in [
                    ("directory", directory, boardURL, name + " · " + boardURL),
                    ("compact", compact, "Lever", name + " · Lever"),
                    ("direct", direct, identity.id, directPlain)
                ] {
                    let line = CTLineCreateWithAttributedString(attributed(text, direction: direction))
                    let employer = span(line, text: text, part: name), board = span(line, text: text, part: metadata)
                    var failures: [String] = [], spans: [String: Span] = [:]
                    if let employer, let board {
                        spans = ["employer": employer, "board": board]
                        if !disjoint(employer, board) { failures.append("Board glyphs interleave the employer value") }
                        let ordered = rtl ? employer.left >= board.right : employer.right <= board.left
                        if !ordered { failures.append("Employer and board fields are in the wrong reading order") }
                    } else { failures.append("Missing measured glyphs") }
                    if Array(plain(text).utf8) != Array(expected.utf8) { failures.append("Source values or visible copy changed") }
                    checks.append(Check(name: "\(configuration)/\(kind)/\(index)", passed: failures.isEmpty,
                                        text: text, failures: failures, spans: spans))
                }
            }
            // Actual outer NativeCopy interpolation must not reverse selected source order.
            let first = names[0], second = "North Labs"
            let summary = DiscoveryPresentation.compactEmployerSummary(names: [first, second],
                boardURLs: [boardURL, "https://jobs.lever.co/fictional-north"], separator: rtl ? "، " : ", ", isolate: rtl)
            let text = copy.format("{0}", [summary])
            let line = CTLineCreateWithAttributedString(attributed(text, direction: direction))
            let a = span(line, text: text, part: first)!, b = span(line, text: text, part: second)!
            let ordered = rtl ? a.left >= b.right : a.right <= b.left
            checks.append(Check(name: "\(configuration)/summary-order", passed: ordered, text: text,
                                failures: ordered ? [] : ["Selected employer order reversed"], spans: ["first": a, "second": b]))
        }
        for rtl in [false, true] {
            let copy = NativeCopy(locale: Locale(identifier: rtl ? "ar" : "en"))
            let empty = DiscoveryPresentation.directoryBoardLine(name: "", boardUrl: "not a board", isolate: rtl)
            let unnamed = DiscoveryPresentation.directoryBoardLine(name: " ", boardUrl: boardURL, isolate: rtl)
            let noCaption = DiscoveryPresentation.directoryBoardLine(name: names[0], boardUrl: "not a board", isolate: rtl)
            let direct = DiscoveryPresentation.directBoardLinkLabel(employer: nil, identity: identity) { copy.format($0, $1) }
            let duplicate = DiscoveryPresentation.directBoardLinkLabel(employer: identity.id, identity: identity) { copy.format($0, $1) }
            let summary = DiscoveryPresentation.compactEmployerSummary(names: [], boardURLs: [], separator: ", ", isolate: rtl)
            let valid = empty.isEmpty && summary.isEmpty && plain(unnamed) == boardURL && plain(noCaption) == names[0]
                && direct == duplicate && direct == copy.format("Open employer board for {0}", [identity.id])
            checks.append(Check(name: "\(rtl ? "ar" : "en")/empty-and-single-fields", passed: valid, text: direct,
                                failures: valid ? [] : ["Empty or single-field behavior changed"]))
        }
        let canonical = identity.id == "lever:global:fictional-madaar" && identity.boardUrl == boardURL
        checks.append(Check(name: "canonical-board-identity", passed: canonical, text: identity.id,
                            failures: canonical ? [] : ["Canonical source identity changed"]))
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(checks).write(to: output.appendingPathComponent("cases.json"))
        try renderEvidence(DiscoveryPresentation.directoryBoardLine(name: names[0], boardUrl: boardURL, isolate: true),
                           to: output.appendingPathComponent("host-source-label.png"))
        let failures = checks.filter { !$0.passed }
        for check in failures { print("FAIL \(check.name): \(check.failures.joined(separator: "; "))") }
        print("RESULT area42 cases=\(checks.count) passed=\(checks.count - failures.count) failed=\(failures.count)")
        exit(failures.isEmpty ? 0 : 1)
    }
}
