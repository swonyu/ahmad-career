import AppKit
import Foundation
import PDFKit

// A visually readable, text-only Arabic PDF whose system-font Unicode map is broken.
// The fixture is synthetic and is also used by the opt-in Files-picker UI test.
@main
struct CVProfileReaderCorruptArabicCheck {
    static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        precondition(condition(), message)
    }

    static func systemFontPDF(_ lines: [String]) -> Data {
        let bytes = NSMutableData()
        let consumer = CGDataConsumer(data: bytes)!
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)!
        context.beginPDFPage(nil)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 20), .foregroundColor: NSColor.black
        ]
        for (index, line) in lines.enumerated() {
            (line as NSString).draw(at: NSPoint(x: 36, y: 720 - index * 40), withAttributes: style)
        }
        NSGraphicsContext.restoreGraphicsState()
        context.endPDFPage()
        context.closePDF()
        return bytes as Data
    }

    static func main() throws {
        let pdf = systemFontPDF([
            "منى مثال",
            "مهندسة برمجيات",
            "الموقع: الرياض، السعودية",
            "الجوال: ٠٥٠ ١٢٣ ٤٥٦٧ | البريد: testing@example.test"
        ])
        if CommandLine.arguments.count == 3, ["--emit-file", "--emit-only"].contains(CommandLine.arguments[1]) {
            try pdf.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
            if CommandLine.arguments[1] == "--emit-only" { return }
        }
        guard let page = PDFDocument(data: pdf)?.page(at: 0) else { preconditionFailure("valid synthetic PDF") }
        let text = page.string ?? ""
        check(CVProfileReader.hasCorruptArabicTextLayer(text), "visible Arabic has a damaged PDF text layer")
        check(text.contains("testing@example.test"), "ASCII email remains exact in the damaged text layer")
        let result = CVProfileReader.inspect(pdf, fingerprint: "synthetic-corrupt-arabic")
        check(result.coverage.ocrPages == 1 && result.coverage.isPartial
            && result.coverage.limitations.contains(.corruptTextLayer),
            "corrupt text-only page receives OCR and keeps the partial-read warning")
        guard case .suggestions(let suggestions, scanned: true) = result.outcome else {
            preconditionFailure("visually readable Arabic is recovered on this device")
        }
        check(suggestions.values[.firstName] == "منى" && suggestions.values[.lastName] == "مثال",
            "visible name recovered without using damaged Unicode")
        check(suggestions.values[.city] == "الرياض" && suggestions.values[.country] == "SA"
            && suggestions.values[.headline] == "مهندسة برمجيات", "visible city and role recovered")
        check(suggestions.values[.email] == "testing@example.test" && suggestions.values[.phone] == nil,
            "exact PDF email survives, but OCR-reordered phone digits are not suggested")
        check(!suggestions.sections.map(\.text).joined(separator: "\n").contains("ٮ#"),
            "damaged Arabic text does not shadow the recovered review sections")

        let prose = "الملخص: طورت أنظمة موثوقة."
        let dateRange = "الخبرة: ٢٠١٩–٢٠٢٤ في مشاريع/منتجات."
        check(CVProfileReader.trustedOCRTextOnCorruptArabicPage(prose) == prose
            && CVProfileReader.trustedOCRTextOnCorruptArabicPage(dateRange) == dateRange
            && CVProfileReader.trustedOCRTextOnCorruptArabicPage("الخبرة: ٢٠١٩/٢٠٢٤.") == "الخبرة: ٢٠١٩/٢٠٢٤.",
            "Arabic summary punctuation, slash and ordinary year range remain reviewable")
        let contact = "الموقع: الرياض | الجوال: ٤٥٦٧ ١٢٣٠٥٠ | البريد: invented@example.test"
        check(CVProfileReader.trustedOCRTextOnCorruptArabicPage(contact) == "الموقع: الرياض"
            && CVProfileReader.trustedOCRTextOnCorruptArabicPage("الجوال: ٠٥٠–١٢٣–٤٥٦٧").isEmpty
            && CVProfileReader.trustedOCRTextOnCorruptArabicPage("الجوال: ٠٥٠/١٢٣/٤٥٦٧").isEmpty
            && CVProfileReader.trustedOCRTextOnCorruptArabicPage("المعرض: https://example.test/profile").isEmpty,
            "reordered OCR phone, email and URL segments remain excluded")

        let mixed = systemFontPDF([
            "منى مثال", "مهندسة برمجيات", prose, dateRange,
            "Email: mixed@example.test", "Phone: +966 501234567"
        ])
        let mixedRead = CVProfileReader.inspect(mixed, fingerprint: "synthetic-mixed-corrupt-arabic")
        guard case .suggestions(let mixedSuggestions, scanned: true) = mixedRead.outcome else {
            preconditionFailure("mixed text page is reviewed")
        }
        let reviewedText = mixedSuggestions.sections.map(\.text).joined(separator: "\n")
        check(reviewedText.contains("طورت أنظمة موثوقة.")
            && (reviewedText.contains("٢٠١٩") || reviewedText.contains("2019"))
            && (reviewedText.contains("٢٠٢٤") || reviewedText.contains("2024")),
            "actual Arabic Vision review retains fictional summary punctuation and year range")
        check(mixedRead.coverage.ocrPages == 1 && mixedRead.coverage.isPartial,
            "mixed contact page retains the partial warning")
        check(mixedSuggestions.values[.email] == "mixed@example.test"
            && mixedSuggestions.values[.phone] == "+966 501234567",
            "readable English contact on the same damaged-Arabic page survives")
        print("CV corrupt Arabic text-only OCR, partial warning and mixed contact checks passed")
    }
}
