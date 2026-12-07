#!/bin/bash
set -euo pipefail
apple_root="$(cd "$(dirname "$0")/.." && pwd)"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/career-cv-recovery.XXXXXX")"
trap 'rm -r "$scratch"' EXIT

# Expose the iOS reader on the host without altering a production method body.
reader="$apple_root/AhmadCareer/CVProfileReader.swift"
test "$(grep -cE '^[[:space:]]*#if os\(iOS\)$' "$reader")" -eq 3
sed -E 's/^([[:space:]]*#if os\(iOS\))$/\1 || os(macOS)/' "$reader" > "$scratch/CVProfileReader.swift"
cat > "$scratch/Recovery.swift" <<'SWIFT'
import CoreGraphics
import CoreText
import Foundation

@main struct Recovery {
    static func main() async throws {
        let app = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let scratch = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        let broken = scratch.appendingPathComponent("Fictional CV.docx")
        try Data("This is not a Word archive.".utf8).write(to: broken)

        let pdf = scratch.appendingPathComponent("Fictional replacement.pdf")
        var page = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(pdf as CFURL, mediaBox: &page, nil)!
        context.beginPDFPage(nil)
        for (i, text) in ["Ada Example", "Software Engineer", "Riyadh, Saudi Arabia"].enumerated() {
            context.textPosition = CGPoint(x: 40, y: 740 - i * 24)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text)), context)
        }
        context.endPDFPage()
        context.closePDF()

        let english = "We couldn’t read this CV. Try a text-based PDF, a DOCX file, or a clearer photo."
        let arabic = "تعذّرت قراءة سيرتك الذاتية. جرّب ملف PDF نصيًا أو ملف DOCX أو صورة أوضح."
        let unavailable = "This document could not be opened. Choose it again from Files."
        let unavailableArabic = "تعذّر فتح هذا المستند. اختره مجددًا من «الملفات»."
        let missing = scratch.appendingPathComponent("Missing fictional CV.docx")
        for (language, expected) in [("en", english), ("ar", arabic)] {
            let locale = Locale(identifier: language)
            let strings = try Data(contentsOf: app.appendingPathComponent("\(language).lproj/Localizable.strings"))
            let copy = try PropertyListSerialization.propertyList(from: strings, format: nil) as? [String: String]
            for (file, source, translated) in [(broken, english, expected),
                                               (missing, unavailable, language == "ar" ? unavailableArabic : unavailable)] {
                do {
                    _ = try await CVProfileReader.importForJobSearch(at: file, locale: locale, useAppleIntelligence: false)
                    preconditionFailure("Unreadable file accepted")
                } catch {
                    precondition(error.localizedDescription == source, "Reader confused file access with parsing")
                    precondition(copy?[source] == translated, "Missing \(language) recovery copy")
                }
            }
            let replacement = try await CVProfileReader.importForJobSearch(at: pdf, locale: locale, useAppleIntelligence: false)
            precondition(replacement.isPDF && replacement.searchProfile.headline == "Software Engineer",
                         "Valid replacement did not yield the fictional role in \(language)")
        }
        print("Malformed and unavailable DOCX recovery plus valid PDF retry passed for English and Arabic")
    }
}
SWIFT
xcrun --sdk macosx swiftc -swift-version 5 -module-cache-path "$scratch/module-cache" \
    "$apple_root/AhmadCareer/MobileApplicationClient.swift" "$scratch/CVProfileReader.swift" \
    "$scratch/Recovery.swift" -o "$scratch/recovery"
"$scratch/recovery" "$apple_root/AhmadCareer" "$scratch"
