import AppKit
import Foundation
import PDFKit

// Compile with MobileApplicationClient.swift and CVProfileReader.swift on macOS.
@main
struct CVProfileReaderCoverageCheck {
    static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        precondition(condition(), message)
    }

    static func textPDF(_ body: String, height: Int = 792) -> Data {
        var bytes = Data("%PDF-1.4\n".utf8), offsets = [0]
        let commands = body.components(separatedBy: "\n").enumerated().map { index, line in
            "1 0 0 1 40 \(height - 52 - index * 22) Tm (\(line)) Tj"
        }.joined(separator: "\n")
        let stream = "BT /F1 14 Tf\n\(commands)\nET"
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 \(height)] /Resources << /Font << /F1 5 0 R >> >> /Contents 4 0 R >>",
            "<< /Length \(stream.utf8.count) >>\nstream\n\(stream)\nendstream",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
        ]
        for (index, object) in objects.enumerated() {
            offsets.append(bytes.count)
            bytes.append(Data("\(index + 1) 0 obj\n\(object)\nendobj\n".utf8))
        }
        let xref = bytes.count
        bytes.append(Data("xref\n0 6\n0000000000 65535 f \n".utf8))
        for offset in offsets.dropFirst() { bytes.append(Data(String(format: "%010d 00000 n \n", offset).utf8)) }
        bytes.append(Data("trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n".utf8))
        return bytes
    }

    static func scanPDF(_ lines: [String]) -> Data {
        let image = NSImage(size: NSSize(width: 1200, height: 1600), flipped: false) { rect in
            NSColor.white.setFill(); rect.fill()
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 58), .foregroundColor: NSColor.black
            ]
            for (index, line) in lines.enumerated() {
                (line as NSString).draw(at: NSPoint(x: 80, y: 1360 - index * 90), withAttributes: attributes)
            }
            return true
        }
        let document = PDFDocument()
        document.insert(PDFPage(image: image)!, at: 0)
        return document.dataRepresentation()!
    }

    static func mixedPagePDF() -> Data {
        let scanImage = NSImage(size: NSSize(width: 900, height: 600), flipped: false) { rect in
            NSColor.white.setFill(); rect.fill()
            ("City: Jeddah" as NSString).draw(at: NSPoint(x: 80, y: 450), withAttributes: [
                .font: NSFont.systemFont(ofSize: 58), .foregroundColor: NSColor.black
            ])
            return true
        }
        var imageRect = NSRect(origin: .zero, size: scanImage.size)
        let image = scanImage.cgImage(forProposedRect: &imageRect, context: nil, hints: nil)!
        let bytes = NSMutableData()
        let consumer = CGDataConsumer(data: bytes)!
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)!
        context.beginPDFPage(nil)
        context.draw(image, in: CGRect(x: 40, y: 120, width: 530, height: 350))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        ("Full name: Ada Example" as NSString).draw(at: NSPoint(x: 40, y: 730), withAttributes: [
            .font: NSFont.systemFont(ofSize: 18), .foregroundColor: NSColor.black
        ])
        ("Email: ada@example.test" as NSString).draw(at: NSPoint(x: 40, y: 700), withAttributes: [
            .font: NSFont.systemFont(ofSize: 18), .foregroundColor: NSColor.black
        ])
        NSGraphicsContext.restoreGraphicsState()
        context.endPDFPage()
        context.closePDF()
        return bytes as Data
    }

    static func twoColumnPDF() -> Data {
        let bytes = NSMutableData()
        let consumer = CGDataConsumer(data: bytes)!
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)!
        context.beginPDFPage(nil)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        let style: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 16), .foregroundColor: NSColor.black]
        ("Left column describes patient safety." as NSString).draw(at: NSPoint(x: 40, y: 720), withAttributes: style)
        ("Right column describes care quality." as NSString).draw(at: NSPoint(x: 310, y: 720), withAttributes: style)
        ("Left column records community service." as NSString).draw(at: NSPoint(x: 40, y: 680), withAttributes: style)
        ("Right column records training activity." as NSString).draw(at: NSPoint(x: 310, y: 680), withAttributes: style)
        NSGraphicsContext.restoreGraphicsState()
        context.endPDFPage()
        context.closePDF()
        return bytes as Data
    }

    static func combine(_ sources: [Data]) -> Data {
        let combined = PDFDocument()
        for source in sources {
            let document = PDFDocument(data: source)!
            for index in 0..<document.pageCount { combined.insert(document.page(at: index)!, at: combined.pageCount) }
        }
        return combined.dataRepresentation()!
    }

    static func main() async {
        let ordinary = textPDF("Full name: Ada Example\nEmail: ada@example.test\nProfessional headline: Software Engineer")
        let started = Date()
        let regular = CVProfileReader.inspect(ordinary, fingerprint: "ordinary")
        let elapsed = Date().timeIntervalSince(started)
        check(regular.coverage.totalPages == 1 && regular.coverage.pagesInspected == 1,
              "ordinary text page inspected")
        check(regular.coverage.ocrPages == 0 && !regular.coverage.isPartial,
              "ordinary text page does not incur OCR or incomplete warning")
        if case .suggestions(let value, scanned: false) = regular.outcome {
            check(value.values[.email] == "ada@example.test", "ordinary document profile")
        } else { preconditionFailure("ordinary text PDF did not produce suggestions") }

        let columns = twoColumnPDF()
        let columnText = PDFDocument(data: columns)!.page(at: 0)!.string!
            .components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let columnRead = CVProfileReader.inspect(columns, fingerprint: "two-column")
        if case .suggestions(let value, scanned: false) = columnRead.outcome {
            check(value.values.isEmpty && value.sections == [CVProfileSection(title: "", text: columnText.joined(separator: "\n"))],
                  "multi-column PDFKit text remains in its observed order without invented fields")
            let flattened = columnText.joined(separator: "\n")
            check(["Left column describes patient safety.", "Right column describes care quality.",
                   "Left column records community service.", "Right column records training activity."].allSatisfy(flattened.contains),
                  "both columns contribute all readable lines")
        } else { preconditionFailure("unclassified two-column PDF must remain reviewable") }

        let mixed = combine([ordinary, scanPDF(["City: Jeddah"])])
        check((PDFDocument(data: mixed)?.page(at: 1)?.string ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              "mixed fixture second page has no text layer")
        let mixedRead = CVProfileReader.inspect(mixed, fingerprint: "mixed")
        check(mixedRead.coverage.totalPages == 2 && mixedRead.coverage.pagesInspected == 2,
              "mixed document visits both pages")
        check(mixedRead.coverage.ocrPages == 1 && !mixedRead.coverage.isPartial,
              "mixed document OCR is limited to scanned page")
        if case .suggestions(let value, scanned: true) = mixedRead.outcome {
            check(value.values[.email] == "ada@example.test" && value.values[.city] == "Jeddah",
                  "page-one text and page-two scan both contribute in order")
        } else { preconditionFailure("mixed document omitted scanned details") }

        let printPage = PDFDocument(data: textPDF("Technical planning and reporting"))!
        let page = printPage.page(at: 0)!
        let selected = printPage.findString("Technical planning and reporting", withOptions: [])[0]
        let canvas = CGRect(origin: .zero, size: CGSize(width: 800, height: 1000))
        let transform = page.pageRef!.getDrawingTransform(.mediaBox, rect: canvas, rotate: 0, preserveAspectRatio: true)
        let box = selected.bounds(for: page).applying(transform)
            .applying(CGAffineTransform(scaleX: 1 / canvas.width, y: 1 / canvas.height))
        let typo = "technicalplanmngandreporting"
        check(CVProfileReader.overlapsPrintedText(typo, box: box, on: page, imageSize: canvas.size),
              "a near-identical OCR reading of the same printed words is redundant")
        check(!CVProfileReader.overlapsPrintedText(typo, box: box.offsetBy(dx: 0, dy: -0.25),
                                                   on: page, imageSize: canvas.size),
              "similar wording in a separate raster region remains eligible for OCR")
        let mixedPage = mixedPagePDF()
        check(PDFDocument(data: mixedPage)?.page(at: 0)?.string?.contains("ada@example.test") == true,
              "same-page fixture contains selectable text")
        let mixedPageRead = CVProfileReader.inspect(mixedPage, fingerprint: "mixed-page")
        check(mixedPageRead.coverage.ocrPages == 1 && !mixedPageRead.coverage.isPartial,
              "large raster in a text page receives OCR")
        if case .suggestions(let value, scanned: true) = mixedPageRead.outcome {
            check(value.values[.email] == "ada@example.test" && value.values[.city] == "Jeddah",
                  "same-page text and scan both contribute")
        } else { preconditionFailure("same-page scan details were lost") }

        let later = combine([
            textPDF("Cover page with synthetic portfolio information"),
            textPDF("Experience page with synthetic engineering examples"),
            textPDF("Education page with synthetic training examples"),
            textPDF("City: Riyadh\nTarget roles: iOS Developer")
        ])
        let laterRead = CVProfileReader.inspect(later, fingerprint: "later")
        check(laterRead.coverage.totalPages == 4 && laterRead.coverage.pagesInspected == 4
            && laterRead.coverage.ocrPages == 0 && !laterRead.coverage.isPartial,
            "four-page text document completely read without OCR")
        if case .suggestions(let value, scanned: false) = laterRead.outcome {
            check(value.values[.city] == "Riyadh" && value.values[.targetRoles] == "iOS Developer",
                  "labeled fields on page four survive")
        } else { preconditionFailure("later-page details were lost") }

        let capped = CVProfileReader.inspect(combine((1...13).map {
            textPDF("Synthetic page \($0) with readable text and no profile claims")
        }), fingerprint: "capped")
        check(capped.coverage.totalPages == 13 && capped.coverage.pagesInspected == 12
            && capped.coverage.limitations.contains(.pageLimit) && capped.coverage.isPartial,
            "page cap exposes incomplete coverage")
        if case .suggestions(let value, scanned: false) = capped.outcome {
            check(value.sections.map(\.text).joined(separator: "\n").contains("Synthetic page 12")
                && !value.sections.map(\.text).joined(separator: "\n").contains("Synthetic page 13"),
                "only the first twelve inspected pages contribute saved sections")
        } else { preconditionFailure("bounded page content must remain reviewable") }

        let locale = Locale(identifier: "en_SA")
        let noRoleBytes = textPDF("Full name: Ada Example\nEmail: ada@example.test")
        let noRole = await CVProfileReader.importForJobSearch(pdfBytes: noRoleBytes, locale: locale, useAppleIntelligence: false)
        check(!noRole.isPartial && noRole.searchProfile.targetRoles.isEmpty && noRole.searchProfile.headline.isEmpty
            && noRole.suggestions?.values[.email] == "ada@example.test",
            "a readable CV can keep applicant details locally without inventing search terms")

        let filler = (1...12).map { textPDF("Synthetic page \($0) with readable text and no profile claims") }
        let role = textPDF("Full name: Ada Example\nEmail: ada@example.test\nTarget roles: Software Engineer")
        let laterRoleBytes = combine(filler + [role])
        let laterRole = await CVProfileReader.importForJobSearch(pdfBytes: laterRoleBytes, locale: locale, useAppleIntelligence: false)
        check(laterRole.isPartial && laterRole.searchProfile.targetRoles.isEmpty && laterRole.searchProfile.headline.isEmpty
            && laterRole.suggestions?.values[.targetRoles] == nil,
            "a role outside the twelve inspected pages stays unknown and the partial read reaches the caller")

        let firstRoleBytes = combine([role] + filler)
        let firstRole = await CVProfileReader.importForJobSearch(pdfBytes: firstRoleBytes, locale: locale, useAppleIntelligence: false)
        check(firstRole.isPartial && firstRole.isPDF && firstRole.sourceBytes == firstRoleBytes
            && firstRole.searchProfile.targetRoleShortcuts == ["Software Engineer"]
            && firstRole.searchProfile.firstName.isEmpty && firstRole.searchProfile.email.isEmpty
            && firstRole.suggestions?.values[.email] == "ada@example.test",
            "a role in the inspected pages remains usable with a partial warning, intact bytes and separate private suggestions")
        var saved = PhoneApplicationProfile()
        saved.email = " ADA@EXAMPLE.TEST "
        check(firstRole.suggestions?.matchesSavedIdentity(in: saved) == true, "case and outer spaces in the saved email are compatible")
        saved.email = "someone-else@example.test"
        check(firstRole.suggestions?.matchesSavedIdentity(in: saved) == false, "a different saved email blocks profile autofill")

        let clipped = CVProfileReader.inspect(textPDF(String(repeating: "Synthetic line\n", count: 121),
                                                       height: 4_000), fingerprint: "clipped")
        check(clipped.coverage.limitations.contains(.textLimit) && clipped.coverage.isPartial,
              "per-page text cap exposes incomplete coverage")
        if case .suggestions(let value, scanned: false) = clipped.outcome {
            check(value.sections.flatMap { $0.text.components(separatedBy: "\n") }.count == CVProfileReader.maximumTextLinesPerPage,
                  "per-page line cap also bounds retained sections")
        } else { preconditionFailure("bounded text content must remain reviewable") }
        let unreadable = CVProfileReader.inspect(Data("not a PDF".utf8), fingerprint: "unreadable")
        check(unreadable.coverage.totalPages == nil && unreadable.coverage.pagesInspected == 0
            && unreadable.coverage.limitations.contains(.unreadableDocument), "unreadable bytes are disclosed")
        let oversized = CVProfileReader.inspect(Data(count: CVProfileReader.maximumPDFBytes + 1), fingerprint: "large")
        check(oversized.coverage.totalPages == nil && oversized.coverage.pagesInspected == 0
            && oversized.coverage.limitations.contains(.tooLarge), "oversize bytes are rejected before parsing")
        print(String(format: "CV page coverage passed; ordinary text PDF %.3f s, no OCR", elapsed))
    }
}
