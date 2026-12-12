import AppKit
import Foundation
import ImageIO
import PDFKit
import Vision

@main
struct CVProfileReaderCheck {
    static let linkedInFixture = """
    Name: Ada Example
    Email: ada@example.test
    Top Skills
    Swift, SQL
    Experience
    Quality Engineer at Example Systems
    Education
    Example University
    """

    static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        precondition(condition(), message)
    }

    static func textPDF(_ body: String) -> Data {
        var bytes = Data("%PDF-1.4\n".utf8), offsets = [0]
        let commands = body.components(separatedBy: "\n").enumerated().map { index, line in
            "1 0 0 1 40 \(740 - index * 22) Tm (\(line)) Tj"
        }.joined(separator: "\n")
        let stream = "BT /F1 14 Tf\n\(commands)\nET"
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 5 0 R >> >> /Contents 4 0 R >>",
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

    private final class FailingOCRHandler: VNImageRequestHandler {
        var attempts = 0
        override func perform(_ requests: [VNRequest]) throws {
            attempts += 1
            if #available(macOS 14, *), attempts == 2 {
                let request = requests[0]
                let stages = try request.supportedComputeStageDevices
                precondition(!stages.isEmpty && stages.keys.allSatisfy { stage in
                    if case .cpu? = request.computeDevice(for: stage) { return true }
                    return false
                }, "A recovery attempt must use CPU on every stage")
            }
            throw NSError(domain: "FictionalOCRFailure", code: attempts)
        }
    }

    static func checkTerminalOCRFailure() {
        let image = scanImage(["Fictional"]).cgImage(forProposedRect: nil, context: nil, hints: nil)!
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        let handler = FailingOCRHandler(cgImage: image, options: [:])
        var expectedAttempts = 1
        if #available(macOS 14, *), let stages = try? request.supportedComputeStageDevices, !stages.isEmpty,
           stages.values.allSatisfy({ devices in devices.contains { if case .cpu = $0 { return true }; return false } }) {
            expectedAttempts = 2
        }
        do {
            try CVProfileReader.performTextRecognition(request, with: handler)
            preconditionFailure("A terminal OCR failure must reach the original coverage handler")
        } catch {
            let failure = error as NSError
            check(handler.attempts == expectedAttempts && failure.domain == "FictionalOCRFailure" && failure.code == expectedAttempts,
                  "Unsupported recovery keeps the original error; one supported CPU attempt surfaces its final error")
        }
    }

    static func checkLegacyDirectPDFReplacement() throws {
        let email = "fictional@example.test"
        let a = textPDF("Full name: Lina Noor\nEmail: \(email)\nTarget roles: Software Engineer")
        let b = textPDF("Full name: Lina Noor\nEmail: \(email)\nTarget roles: Accountant")
        let digestB = ApplicationReadWire.sha256(b)
        guard case .suggestions(let nextPDF, _) = CVProfileReader.read(b, fingerprint: digestB) else {
            preconditionFailure("The replacement PDF must provide the candidate's email")
        }

        var prior = PhoneApplicationProfile()
        prior.firstName = "Lina"
        prior.phone = " "
        try prior.selectResume(a, filename: "A.pdf")
        prior.completeCVAutofill(for: ApplicationReadWire.sha256(a))
        let encoded = try JSONEncoder().encode(prior)
        let currentUndo = try JSONDecoder().decode(PhoneApplicationProfile.self, from: encoded)
        var json = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        json.removeValue(forKey: "cvFieldOwnership")
        func decode(_ object: [String: Any]) throws -> PhoneApplicationProfile {
            try JSONDecoder().decode(PhoneApplicationProfile.self, from: JSONSerialization.data(withJSONObject: object))
        }
        let legacy = try decode(json)
        check(legacy.cvFieldOwnership.fields["email"] == .legacyBlank && legacy.cvFieldOwnership.fields["phone"] == .legacyBlank
              && legacy.cvFieldOwnership.fields["firstName"] == nil && legacy.cvFieldOwnership.sourceSHA256 == nil,
              "A completed legacy PDF protects fillable blanks without claiming ownership of saved facts")
        for (saved, expectedEmail) in [(legacy, ""), (currentUndo, email)] {
            let home = nextPDF.fillingApplicationProfile(saved, identityProfile: saved)
            var selected = saved
            try selected.selectResume(b, filename: "B.pdf")
            let editor = nextPDF.fillingApplicationProfile(selected, identityProfile: saved)
            check(home.email == expectedEmail && editor.email == expectedEmail,
                  "A direct replacement preserves the legacy clear and fills the current post-Undo unknown on both paths")
        }
        check(nextPDF.fillingApplicationProfile(legacy, identityProfile: legacy, explicitReview: true).email == email,
              "Explicit reread may adopt an ambiguous legacy blank")

        let incomplete: [[String: Any]] = [
            ["resumeData": NSNull()], ["cvAutofillMarker": NSNull()], ["resumeRemoved": true],
            ["cvAutofillMarker": "unknown:" + ApplicationReadWire.sha256(a)], ["resumeData": b.base64EncodedString()],
            ["resumeSHA256": digestB]
        ]
        for overrides in incomplete {
            let old = try decode(json.merging(overrides) { _, new in new })
            check(old.cvFieldOwnership.fields["email"] == nil && old.cvFieldOwnership.fields["experienceLevel"] == .legacyBlank
                  && nextPDF.fillingApplicationProfile(old, identityProfile: old).email == email,
                  "Without the matching saved PDF and completion marker, only older neutral preferences are protected")
        }
    }

    static func renderedTextPDF(_ body: String) -> Data {
        let bytes = NSMutableData()
        let consumer = CGDataConsumer(data: bytes)!
        var page = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: consumer, mediaBox: &page, nil)!
        context.beginPDFPage(nil)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 16), .foregroundColor: NSColor.black
        ]
        for (index, line) in body.components(separatedBy: .newlines).enumerated() {
            (line as NSString).draw(at: NSPoint(x: 40, y: 740 - index * 28), withAttributes: attributes)
        }
        NSGraphicsContext.restoreGraphicsState()
        context.endPDFPage()
        context.closePDF()
        return bytes as Data
    }

    static func scanImage(_ lines: [String]) -> NSImage {
        NSImage(size: NSSize(width: 1200, height: 1600), flipped: false) { rect in
            NSColor.white.setFill(); rect.fill()
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 44), .foregroundColor: NSColor.black]
            for (index, line) in lines.enumerated() {
                (line as NSString).draw(at: NSPoint(x: 80, y: 1400 - index * 80), withAttributes: attributes)
            }
            return true
        }
    }

    static func tiffPages(_ pages: [[String]]) -> Data {
        let output = CFDataCreateMutable(nil, 0)!
        let destination = CGImageDestinationCreateWithData(output, "public.tiff" as CFString, pages.count, nil)!
        for lines in pages {
            let source: NSImage
            if lines.isEmpty {
                source = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
                    NSColor.white.setFill(); rect.fill(); return true
                }
            } else {
                source = scanImage(lines)
            }
            let options = [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFCompression: 5]] as CFDictionary
            CGImageDestinationAddImage(destination, source.cgImage(forProposedRect: nil, context: nil, hints: nil)!, options)
        }
        check(CGImageDestinationFinalize(destination), "Synthetic multi-page TIFF is valid")
        return output as Data
    }

    static func scanPDF(_ lines: [String]) -> Data {
        let document = PDFDocument()
        document.insert(PDFPage(image: scanImage(lines))!, at: 0)
        return document.dataRepresentation()!
    }

    static func checkLinkedInAnnotation() throws {
        let text = "Name: Nora Example\nEmail: nora@example.test\nLinkedIn\nReferences\nLinkedIn"
        let document = PDFDocument(data: textPDF(text))!
        let page = document.page(at: 0)!
        let labels = document.findString("LinkedIn", withOptions: [])
        check(labels.count == 2, "both fictional labels are visible")
        func add(_ selection: PDFSelection, _ url: String) {
            let link = PDFAnnotation(bounds: selection.bounds(for: page), forType: .link, withProperties: nil)
            link.url = URL(string: url)
            page.addAnnotation(link)
        }
        func checkProfile(_ expected: String?) throws {
            guard let data = document.dataRepresentation() else { throw CocoaError(.fileWriteUnknown) }
            guard case let .suggestions(result, _) = CVProfileReader.read(data, fingerprint: "linked-label") else {
                preconditionFailure("the fictional contact header must be read")
            }
            check(result.values[.linkedin] == expected, "only one labeled candidate profile may fill LinkedIn")
            check(!result.sections.contains { $0.text.contains("https://") }, "PDF link targets stay out of source text")
        }
        add(labels[1], "https://www.linkedin.com/in/other-example")
        try checkProfile(nil)
        add(labels[0], "https://www.linkedin.com/company/example")
        try checkProfile(nil)
        let candidate = "https://www.linkedin.com/in/nora-example"
        add(labels[0], candidate)
        try checkProfile(candidate)
        add(labels[0], "https://www.linkedin.com/in/second-example")
        try checkProfile(nil)
    }

    static func checkGroundedAppleAutofill() throws {
        let source = CVProfileSuggestions(text: """
        Nora Example
        Email: nora.work@example.test
        Delivery toolkit
        I use Swift, SQL and VoiceOver every week.
        References
        Morgan Vendor knows Kotlin
        """, fingerprint: "grounded")
        let line = source.appleSourceLines.firstIndex { $0.contains("VoiceOver") }! + 1
        let merged = source.addingVerifiedAppleQuotes([
            ("skills", line, "VoiceOver"), ("skills", line, "Kotlin"),
            ("skills", line, "Voice"),
            ("city", 0, "Riyadh"), ("city", 1, "Nora Example"),
            ("skills", line, "I use Swift, SQL and VoiceOver every week."),
            ("fullName", 1, "Morgan Vendor")
        ])
        check(merged.values[.skills]?.contains("VoiceOver") == true && merged.values[.skills]?.contains("Kotlin") == false,
              "Apple skill suggestions must be complete words quoted from the numbered CV line")
        check(merged.values[.skills]?.contains("Voice") == true && merged.values[.skills] != "Voice" && merged.values[.city] == nil
              && merged.values[.email] == source.values[.email] && merged.sections == source.sections,
              "Unverified words, line numbers and contact changes cannot overwrite the original PDF evidence")
        check(!source.appleSourceLines.contains(where: { $0.contains("Morgan Vendor") }), "References stay out of the Apple Intelligence input")
        check(!source.appleSourceLines.contains(where: { $0.contains("@") }), "Contact e-mails are parsed separately from Apple Intelligence")
        for text in [
            "Nora Example\nEmail: nora@example.test\nLocation: Paris, France\nCountry: Saudi Arabia",
            "Nora Example\nEmail: nora@example.test\nEmployment History\nCity: Paris\nCountry: France"
        ] {
            let profile = CVProfileSuggestions(text: text, fingerprint: "fictional-location")
            let line = profile.appleSourceLines.firstIndex { $0.contains("Paris") }! + 1
            let enriched = profile.addingVerifiedAppleQuotes([("city", line, "Paris")])
            check(enriched.values[.city] == nil && enriched.values[.country] == nil
                  && enriched.values[.email] == "nora@example.test",
                  "CV review excludes conflicting applicant locations and employer cities, including Apple quotes")
        }
        let locationQuote = CVProfileSuggestions(text: "Nora Example\nBased in Riyadh\nEmail: nora@example.test",
                                                 fingerprint: "fictional-location-quote")
        let locationLine = locationQuote.appleSourceLines.firstIndex(of: "Based in Riyadh")! + 1
        check(locationQuote.addingVerifiedAppleQuotes([("city", locationLine, "Riyadh")]).values[.city] == "Riyadh",
              "an exact model quote still fills a city from the applicant's contact header")

        var draft = PhoneApplicationProfile()
        draft.firstName = "Ada"; draft.email = "ada@example.test"; draft.headline = "Saved headline"
        try draft.selectResume(textPDF("Name: Ada Example\nEmail: ada@example.test"), filename: "CV.pdf")
        let linkedin = CVProfileSuggestions(text: linkedInFixture, fingerprint: "separate-source")
        let combined = linkedin.fillingFromLinkedInExport(into: draft)!
        check(combined.resumeData == draft.resumeData && combined.resumeSHA256 == draft.resumeSHA256
              && combined.headline == draft.headline, "A LinkedIn export cannot change the CV or override existing fields")
        check(combined.skills.contains("Swift") && combined.linkedInSections.contains { $0.title == "Experience" },
              "LinkedIn fills skills and retains work history in a distinct local record")
        draft.email = "someone-else@example.test"
        check(linkedin.fillingFromLinkedInExport(into: draft) == nil, "A conflicting LinkedIn email cannot adopt profile fields")
    }

    private static func checkMarkdownCVs() {
        let fixtures: [(String, String, String, String, String?)] = [
            ("English", """
            # Fictional Candidate
            **Professional headline: Software Engineer**
            **City: Riyadh**
            **Country: Saudi Arabia**
            """, "Software Engineer", "Riyadh", nil),
            ("Arabic", """
            # ليان مثال
            **المسمى الوظيفي: مهندسة برمجيات**
            **المدينة: الرياض**
            **الدولة: السعودية**
            """, "مهندسة برمجيات", "الرياض", nil),
            ("Mixed", """
            # Fictional Applicant
            **المسمى الوظيفي:** Data Analyst
            __City__: Jeddah
            **الدولة: Saudi Arabia**
            Email: fictional.applicant@example.test
            """, "Data Analyst", "Jeddah", "fictional.applicant@example.test")
        ]
        let references = """
        ## Projects
        Built C# tools with a method named __init__.
        ## References ##
        Full name: Rowan Referee
        Professional headline: Reference Coordinator
        City: London
        Country: United Kingdom
        Email: rowan.referee@example.test
        Phone: +44 20 7946 0123
        Target roles: Reference Coordinator
        """
        var failures: [String] = []
        for (label, markdown, title, city, email) in fixtures {
            let parsed = CVProfileSuggestions(text: markdown + "\n\n" + references, fingerprint: "fictional-md-\(label)")
            let values = parsed.values
            let search = CVProfileReader.jobSearchProfile(from: parsed)
            if search.headline != title || search.city != city || search.country != "SA"
                || ![search.targetRoles, search.firstName, search.lastName, search.email, search.phone, search.linkedin].allSatisfy(\.isEmpty)
                || !search.cvSections.isEmpty || search.resumeData != nil {
                failures.append("\(label) prepared a search with the wrong role, location or private values")
            }
            if !parsed.sections.contains(where: { $0.text.contains("Built C# tools with a method named __init__.") })
                || !parsed.sections.contains(where: { $0.text.contains(markdown.components(separatedBy: .newlines)[1]) }) {
                failures.append("\(label) changed the original CV text retained for review")
            }
            if values[.headline] != title || values[.city] != city || values[.country] != "SA" {
                failures.append("\(label) role/location: got \(String(describing: values[.headline])), \(String(describing: values[.city])), \(String(describing: values[.country]))")
            }
            if values[.targetRoles] != nil || values[.email] != email || values[.phone] != nil
                || values[.firstName] == "Rowan" || values[.lastName] == "Referee" {
                failures.append("\(label) references changed the candidate contact or role evidence")
            }
        }
        for failure in failures { print("FAIL Markdown CV: \(failure)") }
        guard failures.isEmpty else { exit(1) }
        print("PASS Markdown CV title, city, country and reference separation in English, Arabic and mixed text")
    }

    private static func checkOrdinaryCVOccupations() async {
        checkSearchEvidenceLayouts()
        let occupations = ["Legal Counsel", "Fitness Trainer", "Accountant", "Software Engineer", "Chef",
                           "محاسبة", "مهندسة برمجيات", "ممثل خدمة العملاء", "طاه", "مستشار إداري", "مستشارة إدارية"]
        var failures: [String] = []
        for occupation in occupations {
            let arabic = occupation.first?.isASCII == false
            let name = arabic ? "ندى مثال" : "Avery Example"
            let contact = arabic ? "المدينة: الرياض\nالبريد: ordinary@example.test"
                : "City: Riyadh\nEmail: ordinary@example.test"
            let employment = arabic ? "الخبرة العملية\n\(occupation) | شركة مثال | ٢٠٢١–٢٠٢٤"
                : "Work Experience\n\(occupation) at Example Systems | 2021–2024"
            let workSection = arabic ? "الخبرة" : "Work Experience"
            let employer = arabic ? "شركة مثال" : "Example Gulf Services"
            let projectSection = arabic ? "المهارات\nالمشاريع" : "Projects"
            let surname = arabic ? "الاسم الكامل: ندى \(occupation)" : "Name: Avery \(occupation)"
            let references = arabic ? "المراجع\nريم مثال\n\(occupation)" : "References\nRowan Example\n\(occupation)"
            let unrelated = arabic ? "المشاريع\nأرسلت سجلات المشروع إلى \(occupation)."
                : "Projects\nWe routed records to the \(occupation)."
            let cases: [(String, String, String?)] = [
                ("title first", [occupation, contact].joined(separator: "\n"), occupation),
                ("title beneath labeled identity", [arabic ? "الاسم: ندى مثال" : "Name: Avery Example", occupation, contact].joined(separator: "\n"), occupation),
                ("header", [name, occupation, contact].joined(separator: "\n"), occupation),
                ("single employment", [name, contact, employment].joined(separator: "\n"), occupation),
                ("bulleted employment", [name, contact, workSection, "• \(occupation) | \(employer)"].joined(separator: "\n"), occupation),
                ("surname only", [surname, contact].joined(separator: "\n"), nil),
                ("referee title", [name, contact, references].joined(separator: "\n"), nil),
                ("bulleted referee title", [name, contact, references.replacingOccurrences(of: "\n\(occupation)", with: "\n• \(occupation)")].joined(separator: "\n"), nil),
                ("unrelated body sentence", [name, contact, unrelated].joined(separator: "\n"), nil),
                ("plain project entry", [name, contact, projectSection, occupation].joined(separator: "\n"), nil),
                ("bulleted project entry", [name, contact, projectSection, "• \(occupation)"].joined(separator: "\n"), nil)
            ]
            for (label, text, expected) in cases {
                let suggestions = CVProfileSuggestions(text: text, fingerprint: "fictional-ordinary-occupation")
                let profile = CVProfileReader.jobSearchProfile(from: suggestions)
                let roles = profile.targetRoleShortcuts + (profile.headline.isEmpty ? [] : [profile.headline])
                let matched = expected.map { roles.first == $0 } ?? roles.isEmpty
                if !matched {
                    failures.append("\(occupation) / \(label): expected \(expected?.debugDescription ?? "no role"), got \(roles)")
                }
            }
        }
        for decoy in ["أرسلت السجلات إلى مستشار إداري", "نسقت الاجتماعات مع مستشارة إدارية"] {
            let text = "ندى مثال\nالخبرة العملية\n" + decoy
            let suggestions = CVProfileSuggestions(text: text, fingerprint: "fictional-third-party-consultant")
            if !CVProfileReader.jobSearchProfile(from: suggestions).headline.isEmpty {
                failures.append("Third-party consultant mentioned in a work duty was treated as the applicant’s title")
            }
        }
        for failure in failures { print("FAIL ordinary CV: \(failure)") }
        guard failures.isEmpty else { exit(1) }
        let bulletedWork: [(heading: String, row: String, role: String)] = [
            ("Work Experience", "- Accountant | Example Gulf Services", "Accountant"),
            ("Work Experience", "▪ Software Engineer | Example Gulf Services | 2021–Present", "Software Engineer"),
            ("الخبرة العملية", "◦ مهندسة برمجيات | شركة مثال | ٢٠٢١–حتى الآن", "مهندسة برمجيات"),
            ("Work Experience", "● Software Engineer | Example Gulf Services", "Software Engineer"),
            ("Work Experience", "* Software Engineer | Example Gulf Services", "Software Engineer")
        ]
        for entry in bulletedWork {
            let details = CVProfileSuggestions(text: "\(entry.heading)\n\(entry.row)",
                                               fingerprint: "fictional-bulleted-work")
            check(CVProfileReader.jobSearchProfile(from: details).headline == entry.role
                && details.sections.contains { $0.text == entry.row },
                  "The bullet on \(entry.row.debugDescription) must preserve both the search role and the printed row")
        }
        let nonWork = CVProfileSuggestions(
            text: "Projects\n▪ Software Engineer | Example Gulf Services\nالمراجع\n◦ مهندسة برمجيات | شركة مثال",
            fingerprint: "fictional-bulleted-project-and-reference")
        check(CVProfileReader.jobSearchProfile(from: nonWork).headline.isEmpty,
              "A bullet must not promote a project or reference role to an applicant title")
        let degree = CVProfileSuggestions(text: "Name: Avery Accountant\nEducation\nBachelor of Science in Computer Science",
                                           fingerprint: "fictional-education-role")
        check(CVProfileReader.jobSearchProfile(from: degree).headline == "Computer Science",
              "A named degree field stays searchable when no professional title is given")
        for role in ["منسقة لوجستيات", "معلم رياضيات", "مشرفة موقع", "مشرف مبيعات التجزئة", "منسق أبحاث سريرية",
                     "مشرف مخزون", "ممرضة", "محاسبة", "Accountant"] {
            let history = "Work Experience\n• \(role) | Example Group | 2022–2025\nRecruitment Specialist | Example Group | 2019–2021"
            let decoy = "Name: Avery \(role)\nProjects\n\(role) | Example Group"
            let cases = [(history, role), (decoy, ""), ("Headline: Data Analyst\n" + history, "Data Analyst")]
            for (text, expected) in cases {
                let details = CVProfileSuggestions(text: text, fingerprint: "fictional-work-role")
                check(CVProfileReader.jobSearchProfile(from: details).headline == expected,
                      "Expected search headline \(expected.debugDescription) for fictional CV \(text.debugDescription)")
            }
        }
        let requested = CVProfileSuggestions(text: "Target roles: Software Engineer\nWork Experience\nAccountant",
                                             fingerprint: "fictional-explicit-target")
        check(CVProfileReader.jobSearchProfile(from: requested).targetRoleShortcuts == ["Software Engineer"],
              "An inferred work title keeps the candidate's stated target roles intact")
        let mention = CVProfileSuggestions(text: "الخبرة العملية\nأرسلت السجلات إلى منسقة لوجستيات",
                                           fingerprint: "fictional-third-party-occupation")
        check(CVProfileReader.jobSearchProfile(from: mention).headline.isEmpty,
              "A coordinator mentioned inside an Arabic work sentence is not a coordinator title at the start of the row")
        for decoy in ["Worked with Accountant", "We routed records to the Accountant.", "Name: Avery Accountant"] {
            let cv = CVProfileSuggestions(text: "Work Experience\n\(decoy)\nExample Group | Software Engineer | 2020–2024",
                                          fingerprint: "fictional-employer-first")
            check(CVProfileReader.jobSearchProfile(from: cv).headline == "Software Engineer",
                  "A work duty or contact field cannot outrank a genuine employer-first job row: \(decoy)")
        }
        let imported = await CVProfileReader.importForJobSearch(pdfBytes: textPDF("""
            Avery Accountant
            Email: avery.accountant@example.test
            Projects
            We routed records to the Accountant.
            """), locale: Locale(identifier: "en"), useAppleIntelligence: false)
        check(!imported.isPartial && imported.suggestions?.values[.lastName] == "Accountant"
            && imported.searchProfile.headline.isEmpty && imported.searchProfile.targetRoleShortcuts.isEmpty,
              "A readable PDF preserves the candidate's surname without using it or their project prose to find jobs")
        for (cv, row, quote, expected): (String, String, String, String?) in [
            ("Accountant | Tax operations", "Accountant | Tax operations", "Accountant", "Accountant"),
            ("مهندسة برمجيات", "مهندسة برمجيات", "مهندسة برمجيات", "مهندسة برمجيات"),
            ("Name: Avery Accountant", "Name: Avery Accountant", "Accountant", nil),
            ("Avery Accountant\nEmail: avery.accountant@example.test", "Avery Accountant", "Avery Accountant", nil),
            ("Projects\nWe routed records to the Accountant.", "We routed records to the Accountant.", "Accountant", nil),
            ("مهندسة برمجيات\nالمشاريع\nمهندسة برمجيات", "مهندسة برمجيات", "مهندسة برمجيات", nil)
        ] {
            let source = CVProfileSuggestions(text: cv, fingerprint: "fictional-headline-quote")
            let index = source.appleSourceLines.lastIndex(of: row)!
            let enriched = source.addingVerifiedAppleQuotes([("headline", index + 1, quote)])
            check(source.values[.headline] == nil && enriched.values[.headline] == expected,
                  "An Apple headline quote must come from the applicant's own headline row: \(row)")
        }
        print("PASS ordinary CV occupation headers, education, work history and unrelated text")
    }

    private static func checkSearchEvidenceLayouts() {
        let spacedSummary = CVProfileSuggestions(text: """
            Full name: Nora Example
            City: Riyadh
            Country: Saudi Arabia
            Email: nora@example.test
            Summary    Contacted a former manager at manager@example.test.
            Exampleville, US
            """, fingerprint: "fictional-spaced-summary")
        check(spacedSummary.values[.city] == "Riyadh" && spacedSummary.values[.country] == "SA"
            && spacedSummary.values[.email] == "nora@example.test",
              "A space-separated summary heading ends applicant contact before body locations and emails")
        let arabicSummary = CVProfileSuggestions(text: """
            الاسم الكامل: ندى مثال
            المدينة: الرياض
            الدولة: السعودية
            الملخص    نبذة مهنية خيالية.
            جدة، السعودية
            """, fingerprint: "fictional-arabic-spaced-summary")
        check(arabicSummary.values[.city] == "الرياض" && arabicSummary.values[.country] == "SA",
              "A spaced Arabic summary does not replace the applicant's stated city")
        let profile = CVProfileSuggestions(text: "Profile\nFull name: Avery Example\nEmail: avery@example.test\nProfessional headline: Systems Analyst",
                                           fingerprint: "fictional-labeled-profile-section")
        check(profile.values[.firstName] == "Avery" && profile.values[.email] == "avery@example.test"
            && profile.values[.headline] == "Systems Analyst", "A Profile section can introduce the candidate's own header")
        let job = "**• منسقة لوجستيات | شركة مثال | ٢٠٢٣–الآن**"
        let markdown = CVProfileSuggestions(text: "## الخبرة العملية ##\n\(job)\n## المراجع ##\n**ممرضة**",
                                             fingerprint: "fictional-markdown-job")
        check(CVProfileReader.jobSearchProfile(from: markdown).headline == "منسقة لوجستيات"
            && markdown.sections.first?.text == job, "Markdown work evidence retains its printed spelling in review")
        let arabic = CVProfileSuggestions(text: "الاسم: مها مثال\nالمدينة: الرياض\nالدولة: السعودية\nالمسمى الوظيفي:\nمحلل مالي",
                                          fingerprint: "fictional-wrapped-title-city")
        let location = CVProfileReader.jobSearchProfile(from: arabic)
        check(location.headline == "محلل مالي" && location.city == "الرياض" && location.country == "SA",
              "An Arabic headline on the next line keeps the separately labeled residence")
        let mali = CVProfileSuggestions(text: "الاسم: مها مثال\nالموقع: باماكو، مالي\nالمسمى الوظيفي:\nمحلل مالي",
                                        fingerprint: "fictional-wrapped-title-mali")
        let maliProfile = CVProfileReader.jobSearchProfile(from: mali)
        check(maliProfile.headline == "محلل مالي" && maliProfile.city == "باماكو" && maliProfile.country == "ML",
              "Mali remains a valid country on the candidate's location line")
        let oldest = "Accountant | Example Group | 2012–2016"
        let cases = [
            ("Professional headline:\nDirector of Operations\nWork Experience\n\(oldest)", "Director of Operations"),
            ("Headline:\nProjects\nSoftware Engineer", ""),
            ("Headline:\nWe routed records to the Accountant", ""),
            ("Education\n**Bachelor in**\n**Computer Science**", "Computer Science"),
            ("التعليم\nبكالوريوس في\nعلوم الحاسب", "علوم الحاسب"),
            ("Education\nBachelor in\nProjects\nData Analysis", ""),
            ("Education\nBachelor in\nCity: Riyadh", ""),
            ("Work Experience\n\(oldest)\nSoftware Engineer | Example Group | 2021–Present", "Software Engineer"),
            ("الخبرة العملية\n\(oldest)\nممرضة | شركة مثال | ٢٠٢٣–حتى الآن", "ممرضة"),
            ("Work Experience\nAccountant | Example Group\n2012–2016\nSoftware Engineer | Example Group\n2021–Present", "Software Engineer"),
            ("الخبرة العملية\nمحاسبة | شركة مثال\n٢٠١٢–٢٠١٦\nممرضة | شركة مثال\n٢٠٢٣–حتى الآن", "ممرضة"),
            ("Work Experience\n\(oldest)\nSoftware Engineer | Example Group\nCustomer project 2021–Present", "Accountant"),
            ("Work Experience\n\(oldest)\nSoftware Engineer | Example Group | 2018–2020\n2021–Present", "Accountant"),
            ("Work Experience\n\(oldest)\nSoftware Engineer | Example Group\nProjects\n2021–Present", "Accountant"),
            ("Work Experience\n\(oldest)\nSoftware Engineer | Present Technologies | 2018–2020", "Accountant"),
            ("Work Experience\n\(oldest)\nProjects\nSoftware Engineer | Example Group | 2021–Present", "Accountant")
        ]
        for (text, expected) in cases {
            let source = CVProfileSuggestions(text: text, fingerprint: "fictional-search-layout")
            check(CVProfileReader.jobSearchProfile(from: source).headline == expected,
                  "Expected \(expected.debugDescription) for fictional CV \(text.debugDescription)")
        }
        let education = "Diploma in Network Support\nUniversity coursework in Computer Systems, no degree completed"
        let noDegree = CVProfileSuggestions(
            text: "Work Experience\n\(oldest)\nSoftware Engineer | Example Group\n2021–Present\nEducation\n\(education)",
            fingerprint: "fictional-diploma-and-coursework")
        let search = CVProfileReader.jobSearchProfile(from: noDegree)
        check(search.headline == "Software Engineer" && search.targetRoleShortcuts.isEmpty
            && noDegree.sections.filter { $0.title == "Education" }.map(\.text) == [education],
              "A diploma and unfinished coursework stay as written while current work drives the search")
    }

    static func checkCompactApplicantContacts() {
        let email = "mira@example.invalid", phone = "+966 50 123 4567"
        let github = "github.com/miraquill", linkedIn = "linkedin.com/in/mira-quill-123456/"
        let contact = phone + ", " + email, profiles = github + ", " + linkedIn
        func suggestions(_ tail: String) -> CVProfileSuggestions {
            let header = "Mira Quill\nSoftware Engineer | Applied AI and Full-Stack Development\nRiyadh, Saudi Arabia | Saudi national\n"
            return CVProfileSuggestions(text: header + tail, fingerprint: "fictional-compact-contacts")
        }

        let applicant = suggestions(contact + "\n" + profiles)
        check(applicant.values[.phone] == phone && applicant.values[.email] == email
            && applicant.values[.website] == "https://" + github && applicant.values[.linkedin] != nil,
              "The applicant's phone, email, GitHub and LinkedIn come from two compact contact rows")
        check(applicant.values[.city] == "Riyadh" && applicant.values[.country] == "SA",
              "A comma inside the applicant's location still separates the city and country")
        let search = CVProfileReader.jobSearchProfile(from: applicant)
        check([search.firstName, search.lastName, search.phone, search.email, search.website, search.linkedin].allSatisfy(\.isEmpty)
            && ![email, "miraquill", "mira-quill", "+966"].contains { (search.headline + search.targetRoles).lowercased().contains($0) },
              "The local contacts stay out of the job search profile")

        for row in [email + "   " + phone, phone + "   " + email, email + "," + phone, "+mira@example.invalid " + phone,
                    "📞 +٩٦٦ ٥٠ ١٢٣ ٤٥٦٧، البريد: " + email, "✉ " + email + "، ☎ +۹۶۶ ۵۰ ۱۲۳ ۴۵۶۷"] {
            check(suggestions(row).values[.phone] == phone, "A whole contact pair preserves the international phone")
        }
        for row in [email + " +12 345 67", "+1234567890123456," + email, "966501234567, " + email,
                    "Recruiter: " + contact, contact + ", invoice", "Employer: Fictional Studio | " + contact,
                    contact + "\n+33 612345678," + email, contact + "\nother@example.invalid"] {
            check(suggestions(row).values[.phone] == nil, "Invalid, ambiguous and non-applicant pairs leave the phone empty")
        }
        let laterPair = suggestions("Summary\nBuilds fictional tools.\nContact details:\n0501234567, " + email)
        check(laterPair.values[.phone] == "0501234567", "An applicant contact section accepts a local email-comma pair")
        let contactOnlyLocation = CVProfileSuggestions(text: "Mira Quill\nSoftware Engineer\nSummary\nBuilds fictional tools.\nContact details:\nLocation: Riyadh, Saudi Arabia\n0501234567, " + email,
                                                       fingerprint: "fictional-later-saudi-contact")
        check(contactOnlyLocation.values[.phone] == "0501234567", "An applicant contact section can supply its own Saudi country evidence")
        let laterSearch = CVProfileReader.jobSearchProfile(from: laterPair)
        check(laterSearch.phone.isEmpty && laterSearch.email.isEmpty, "Applicant contact data stays out of the job search profile")
        for row in ["0501234567, " + email, "Phone: 0501234567, Email: " + email, "Phone: +33 612345678"] {
            let thirdParty = suggestions("Summary\nBuilds fictional tools.\nContact details:\nRecruiter: Fictional Studio\n" + row)
            check(thirdParty.values[.phone] == nil, "A recruiter phone inside the contact section stays unresolved")
        }
        let earlierContact = suggestions("Summary\nBuilds fictional tools.\nContact details:\nPhone: 0501234567\nRecruiter: Fictional Studio\nPhone: 0591234567")
        check(earlierContact.values[.phone] == "0501234567", "An applicant phone before a recruiter stays usable")
        let laterAfterEmployer = suggestions("Employer: Fictional Studio\nPhone: +33 612345678\nSummary\nBuilds fictional tools.\nContact details:\nPhone: 0501234567")
        check(laterAfterEmployer.values[.phone] == "0501234567", "A later applicant contact section remains independent of an earlier employer heading")
        for heading in ["Employer: Fictional Studio", "Employer - Fictional Studio", "Company - Fictional Studio",
                        "شركة - جهة خيالية", "Recruiter - Fictional Studio",
                        "Emergency contact - Fictional Referee", "Reference: Fictional Referee"] {
            for row in ["0501234567", "Phone: 0501234567", "Phone: +966 50 123 4567"] {
                check(suggestions(heading + "\n" + row).values[.phone] == nil,
                      "A phone below a third-party heading is not the applicant's")
            }
        }
        check(suggestions("Recruiter | Phone: +33 612345678").values[.phone] == nil,
              "A split recruiter row cannot supply an applicant phone")
        let borrowedCountry = CVProfileSuggestions(text: "Mira Quill\nSoftware Engineer\n0501234567, " + email + "\nEmployer: Fictional Studio\nRiyadh, Saudi Arabia",
                                                   fingerprint: "fictional-employer-country")
        check(borrowedCountry.values[.phone] == nil, "An employer location cannot authorize an applicant's unsigned phone")
        check(suggestions("0501234567\nEmployer: Fictional Studio\n0591234567").values[.phone] == "0501234567"
            && suggestions("Phone: 0501234567\nEmployer: Fictional Studio\nPhone: 0591234567").values[.phone] == "0501234567",
              "An applicant phone before a third-party heading stays usable")
        for (row, expected) in [("0501234567, " + email, "0501234567"),
                                (email + ",050 123 4567", "050 123 4567"),
                                ("Phone: 0501234567, Email: " + email, "0501234567"),
                                ("Email: " + email + ", Phone: 050 123 4567", "050 123 4567"),
                                ("٠٥٠١٢٣٤٥٦٧، " + email, "0501234567"),
                                (email + "، ۰۵۰ ۱۲۳ ۴۵۶۷", "050 123 4567")] {
            check(suggestions(row).values[.phone] == expected, "An email-paired Saudi mobile keeps its local spelling and grouping")
        }
        let localPair = "0501234567, " + email
        let emDashConflict = CVProfileSuggestions(text: "Mira Quill\nSoftware Engineer\nCountry: Saudi Arabia\nLocation: Riyadh — France\n" + localPair,
                                                  fingerprint: "fictional-em-dash-location")
        check(emDashConflict.values[.phone] == nil, "An unsupported explicit location separator cannot authorize a local phone")
        for phoneRow in [localPair, "+966 50 123 4567, " + email] {
            let manager = CVProfileSuggestions(text: "Mira Quill\nManager - Operations\nRiyadh, Saudi Arabia\n" + phoneRow,
                                               fingerprint: "fictional-manager-heading")
            check(manager.values[.phone] == (phoneRow == localPair ? "0501234567" : "+966 50 123 4567"),
                  "A manager role with a dash does not end applicant contact")
        }
        for row in ["Location: Riyadh, Saudi Arabia\n" + localPair,
                    "Location: Riyadh\nCountry: Saudi Arabia\n" + localPair] {
            check(suggestions(row).values[.phone] == "0501234567", "A supported Saudi location accepts the local pair")
        }
        for location in ["", "Paris, France\n", "Riyadh, Saudi Arabia\nCountry: France\n",
                         "Riyadh, Saudi Arabia\nCountry: Atlantis\n",
                         "Riyadh, Saudi Arabia\nLocation: Riyadh, Atlantis\n",
                         "Riyadh, Saudi Arabia\nLocation: Riyadh – Atlantis\n",
                         "Riyadh, Saudi Arabia\nLocation: Atlantis\n"] {
            let uncertain = CVProfileSuggestions(text: "Mira Quill\nSoftware Engineer\n" + location + localPair,
                                                fingerprint: "fictional-domestic-contact")
            check(uncertain.values[.phone] == nil, "A domestic phone pair requires a single supported Saudi country")
        }
        check(suggestions("Location: Atlantis\n0501234567").values[.phone] == nil,
              "An unsupported explicit location cannot authorize a standalone Saudi mobile")
        for row in [localPair + "\nother@example.invalid", "References\n" + localPair, "Employer: Fictional Studio\n" + localPair,
                    localPair + "\n0591234567, " + email, email + " 0501234567", email + "، ٩٦٦٥٠١٢٣٤٥٦٧",
                    "05-12-2026-12, " + email, "Call me on 0501234567, " + email] {
            check(suggestions(row).values[.phone] == nil, "Ambiguous, third-party and invalid domestic phone rows stay unresolved")
        }
        check(suggestions(contact + "\n" + email + " +966501234567").values[.phone]?.filter(\.isNumber) == "966501234567",
              "Two spellings of the same phone represent one number")
        check(suggestions("Phone: +33 612345678\n" + contact).values[.phone] == "+33 612345678",
              "An explicitly labeled phone still takes precedence")
        for label in ["Contact details:", "معلومات التواصل:", "Engineering Manager"] {
            let contactInfo = suggestions(label + "\n" + contact + "\n" + profiles)
            check(contactInfo.values[.phone] == phone && contactInfo.values[.website] == "https://" + github,
                  "The applicant's contact heading or a compound job title preserves compact contacts")
        }
        check(suggestions(github + "، " + linkedIn).values[.website] == "https://" + github,
              "An Arabic comma can separate two profile addresses")
        for row in [github + ",github.com/other-fixture", github + "/project, " + linkedIn, "not" + profiles,
                    "robot@" + profiles, "Employer: " + github + ", contact the office", github + ",archive/path"] {
            check(suggestions(row).values[.website] == nil, "Ambiguous handles, repository paths and prose leave the website empty")
        }
        let otherOwners = ["Reference", "Referee", "Employer", "Employer contact", "Former employer", "Company",
                           "Manager", "Supervisor", "Recruiter", "Recruiter contact", "Emergency contact", "Contact person",
                           "المرجع", "صاحب العمل", "صاحب العمل السابق", "الشركة", "المدير", "المشرف", "مسؤول التوظيف",
                           "جهة اتصال صاحب العمل", "جهة اتصال مسؤول التوظيف", "جهة اتصال للطوارئ", "شخص الاتصال"]
        for label in otherOwners {
            for heading in [label, label + ": Fictional Studio", label + "：جهة خيالية"] {
                let thirdParty = suggestions(heading + "\n" + contact + "\n" + profiles)
                check(thirdParty.values[.phone] == nil && thirdParty.values[.website] == nil,
                      "A third-party heading ended compact applicant contacts: \(heading)")
            }
        }
        for section in ["References", "Work experience", "المراجع"] {
            let other = suggestions(section + "\n" + contact + "\n" + profiles)
            check(other.values[.phone] == nil && other.values[.website] == nil, "Compact contacts stay outside reference and work history")
        }
    }

    static func main() async throws {
        if CommandLine.arguments == [CommandLine.arguments[0], "--compact-contacts-only"] {
            checkCompactApplicantContacts()
            return
        }
        if CommandLine.arguments == [CommandLine.arguments[0], "--image-pages-only"] {
            checkImagePages()
            return
        }
        if CommandLine.arguments == [CommandLine.arguments[0], "--public-links-only"] {
            checkPublicLinksAfterInlineSkills()
            return
        }
        if CommandLine.arguments == [CommandLine.arguments[0], "--ordinary-cv-occupations-only"] {
            await checkOrdinaryCVOccupations()
            return
        }
        if CommandLine.arguments == [CommandLine.arguments[0], "--markdown-cv-only"] {
            checkMarkdownCVs()
            return
        }
        if CommandLine.arguments == [CommandLine.arguments[0], "--apple-intelligence-smoke"] {
            let data = textPDF("Name: Nora Example\nEmail: nora@example.test\nI use Swift and VoiceOver every week.")
            let result = await CVProfileReader.inspectForAutofill(data, fingerprint: "apple-smoke", locale: Locale(identifier: "en-US"), useAppleIntelligence: true)
            guard case .suggestions(let profile, _) = result.outcome else { preconditionFailure("The synthetic PDF did not parse") }
            let skills = MobileApplicationPolicy.profileListItems(profile.values[.skills] ?? "")
            print("Apple Intelligence: \(result.appleStatus.rawValue). Synthetic skills: \(skills).")
            guard result.usedAppleIntelligence, skills.contains("Swift"), profile.values[.city] == nil else { exit(1) }
            return
        }
        checkCompactApplicantContacts()
        try checkGroundedAppleAutofill()
        try checkLinkedInAnnotation()
        for availability in [" · On-site, hybrid or remote", " — Available Full-Time (On-Site, Hybrid, or Remote)"] {
            let header = CVProfileSuggestions(text: "Nora Example\nJeddah, Saudi Arabia (Saudi National)" + availability + "\nnora@example.test",
                                              fingerprint: "fictional-location-with-availability")
            check(header.values[.city] == "Jeddah" && header.values[.country] == "SA"
                && header.values[.workModes] == "on-site, hybrid, remote",
                "read location and explicit availability as separate contact header details")
        }
        let fullyRemotePDF = renderedTextPDF("Nora Example\nJeddah, Saudi Arabia · Fully remote · Full-time or part-time\nnora@example.test | +966 501234567")
        if case .suggestions(let value, scanned: false) = CVProfileReader.inspect(fullyRemotePDF, fingerprint: "fictional-fully-remote").outcome {
            check(value.values[.city] == "Jeddah" && value.values[.country] == "SA"
                && value.values[.workModes] == "remote",
                "a fully remote contact-header segment expresses remote preference without treating hours as a mode")
        } else { preconditionFailure("fictional fully remote PDF must be reviewable") }
        for explicitRemote in ["Remote only", "100% remote"] {
            let value = CVProfileSuggestions(text: "Nora Example\nJeddah, Saudi Arabia · \(explicitRemote)\nnora@example.test",
                                             fingerprint: "fictional-explicit-remote-equivalent")
            check(value.values[.workModes] == "remote", "an equivalent explicit remote-only contact segment is recognized")
        }
        let pastRemote = CVProfileSuggestions(text: """
            Nora Example
            Jeddah, Saudi Arabia
            nora@example.test
            PROFESSIONAL EXPERIENCE
            Jeddah, Saudi Arabia · Fully remote
            Built fictional training tools in a past role.
            """, fingerprint: "fictional-past-remote")
        check(pastRemote.values[.workModes] == nil,
              "a past employment location and fully remote work arrangement do not set current preferences")
        let proseRemote = CVProfileSuggestions(text: "Nora Example\nJeddah, Saudi Arabia · Worked fully remote on fictional tooling\nnora@example.test",
                                               fingerprint: "fictional-remote-prose")
        check(proseRemote.values[.workModes] == nil, "remote employment prose in the header is not a preference")
        let qaRole = "Nora Example\nSoftware QA | Web, Mobile & API Testing\n"
        let noLocation = CVProfileSuggestions(text: qaRole + "nora@example.test", fingerprint: "role-only")
        let withLocation = CVProfileSuggestions(text: qaRole + "Jeddah, Saudi Arabia | Available immediately\nnora@example.test",
                                                fingerprint: "role-and-location")
        let inQatar = CVProfileSuggestions(text: "Nora Example\nDoha QA\nnora@example.test", fingerprint: "qatar")
        check(noLocation.values[.city] == nil && noLocation.values[.country] == nil
            && withLocation.values[.city] == "Jeddah" && withLocation.values[.country] == "SA"
            && inQatar.values[.city] == "Doha" && inQatar.values[.country] == "QA",
            "job abbreviations never override a real location, and city plus country code remains supported")
        let nonPreference = CVProfileSuggestions(text: "Nora Example\nTarget countries: Saudi Arabia (Saudi National)\nWorked on on-site, hybrid or remote tooling\nnora@example.test",
                                                 fingerprint: "fictional-narrative")
        check(nonPreference.values[.city] == nil && nonPreference.values[.country] == nil
            && nonPreference.values[.workModes] == nil, "targets and work descriptions do not set home location or preferences")

        let a = textPDF("Full name: Ada Example\nEmail: ada@example.test\nPhone: +966 501234567\nCity: Riyadh\nProfessional headline: Software Engineer\nSkills: Swift, PDFKit\nhttps://www.linkedin.com/in/ada-example\nhttps://example.com/portfolio")
        let b = textPDF("Full name: Bea Example\nEmail: bea@example.test\nPhone: +966 509876543")
        let realistic = textPDF("Career Finder Profile · 1\nAda Noor Example\nSoftware Engineer\nRiyadh, Saudi Arabia (UTC+3) · Available for synthetic roles\na.example@example.test | +966 501234567\nlinkedin.com/in/ada-noor-example\nProfessional Summary\nBuilt synthetic systems for testing.\nReferences\nBea Reviewer\nbea.reviewer@example.test | +966 509876543")
        let laterContactNativeText = """
            Education
            Fictional Systems Institute
            Contact me
            Full name: Mira Example
            Email: mira@example.test
            Phone: +966 501234567
            Jeddah, Saudi Arabia
            LinkedIn: https://www.linkedin.com/in/mira-example
            Portfolio: https://example.com/portfolio/mira
            References
            Bea Reviewer
            Email: bea@example.test
            LinkedIn: https://www.linkedin.com/in/bea-reviewer
            Portfolio: https://example.com/portfolio/bea
            """
        let wrappedExpertiseText = """
            Full name: Talia Example
            Email: talia@example.test
            RELEVANT EXPERTISE
            Ceramics production | Training schedules | Batch planning and
            quality review | Kiln maintenance | Inventory
            checks | Client handoffs | Safety inspections
            TOOLS & ADDITIONAL CAPABILITY
            Blender, Krita and Inkscape.
            Also used GIMP, Rhino and AutoCAD in exhibition design
            and gallery planning.
            PROFESSIONAL EXPERIENCE
            Workshop lead | Fictional Gallery | 2020-2023
            - Managed studio workflows.
            """
        let physicalToolLinesText = """
            Full name: Talia Example
            Email: talia@example.test
            Skills
            Swift
            Tools
            Git
            SQL
            PROFESSIONAL EXPERIENCE
            Workshop lead | Fictional Gallery
            """
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--emit-search-formats" {
            let folder = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
            let lines = ["Ada Example", "Professional headline: Software Engineer", "City: Riyadh"]
            let text = lines.joined(separator: "\n")
            let attributed = NSAttributedString(string: text)
            let docx = try attributed.data(from: NSRange(location: 0, length: attributed.length),
                                           documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
            try docx.write(to: folder.appendingPathComponent("CV-Word.docx"), options: .withoutOverwriting)
            let image = scanImage(lines)
            guard let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
            else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to: folder.appendingPathComponent("CV-Photo.png"), options: .withoutOverwriting)
            let twoPage = tiffPages([
                ["Full name: Ada Example", "Email: ada@example.test"],
                ["Professional headline: Software Engineer", "City: Riyadh"]
            ])
            check(twoPage.count <= MobileApplicationPolicy.maximumSearchCVBytes, "The two-page TIFF fits the search CV limit")
            try twoPage.write(to: folder.appendingPathComponent("CV-Photo-Two-Pages.tiff"), options: .withoutOverwriting)
            try Data(text.utf8).write(to: folder.appendingPathComponent("CV-Text.txt"), options: .withoutOverwriting)
            return
        }
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--emit-home-import-files" {
            let folder = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
            let role = textPDF("Full name: Ada Example\nEmail: ada@example.test\nTarget roles: Software Engineer\nCity: Riyadh")
            let filler = (1...12).map { textPDF("Synthetic page \($0) with readable text and no profile claims") }
            func paginated(_ pages: [Data]) -> Data {
                let result = PDFDocument()
                for data in pages { result.insert(PDFDocument(data: data)!.page(at: 0)!, at: result.pageCount) }
                return result.dataRepresentation()!
            }
            let malformed = Data("%PDF-1.4\nNo objects or trailer\n".utf8)
            check(PDFDocument(data: malformed) == nil, "malformed fixture must fail PDFKit parsing")
            let locked = PDFDocument(data: role)!.dataRepresentation(options: [
                PDFDocumentWriteOption.userPasswordOption: "synthetic-CV-user-password",
                PDFDocumentWriteOption.ownerPasswordOption: "synthetic-CV-owner-password"
            ])!
            check(PDFDocument(data: locked)?.isLocked == true, "encrypted fixture requires its user password")
            let markdown = """
            # Fictional Candidate
            **Professional headline: Software Engineer**
            **المدينة: الرياض**
            **Country: Saudi Arabia**
            **Email: candidate@example.test**

            ## References
            Professional headline: Reference Coordinator
            City: London
            Country: United Kingdom
            Email: referee@example.test
            """
            let fixtures = [
                ("CV-Home-Mixed.md", Data(markdown.utf8)),
                ("CV-Home-Structured.pdf", role),
                ("CV-Home-Roleless-Education.pdf", textPDF(
                    "Full name: Ada Example\nEmail: ada@example.invalid\nEducation\nExample University\nGraduated 2026")),
                ("CV-Home-Bulleted-Experience.pdf", renderedTextPDF(
                    "Name: Ada Example\nEmail: ada@example.test\nCity: Riyadh\nWork Experience\n• Software Engineer | Example Gulf Services")),
                ("CV-Home-Bulleted-Experience-Arabic.txt", Data(
                    "الاسم: مها مثال\nالمدينة: الرياض\nالخبرة\n• مهندسة برمجيات | شركة مثال".utf8)),
                ("CV-Home-Accountant.pdf", textPDF("Full name: Ada Example\nEmail: ada@example.test\nTarget roles: Accountant\nCity: Riyadh")),
                ("CV-Home-Partial.pdf", paginated([role] + filler)),
                ("CV-Home-Role-On-Page-13.pdf", paginated(filler + [role])),
                ("CV-Home-Blank.pdf", textPDF("")),
                ("CV-Home-Malformed.pdf", malformed),
                ("CV-Home-Locked.pdf", locked),
                ("CV-Home-Different-Identity.pdf", textPDF("Full name: Eli Example\nEmail: eli@example.test\nTarget roles: Software Engineer")),
                ("CV-Home-Arabic-Scan.pdf", scanPDF(["مها مثال", "المسميات المستهدفة: محاسب تمهير", "المدينة: الرياض", "Email: scan@example.test"]))
            ]
            for (name, data) in fixtures { try data.write(to: folder.appendingPathComponent(name), options: .withoutOverwriting) }
            return
        }
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--emit-publication-boundary-file" {
            let folder = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
            try renderedTextPDF("ليان مثال\nالبريد الإلكتروني: publication@example.test\nالمدينة: الرياض\nالمسميات المستهدفة\nمهندس برمجيات")
                .write(to: folder.appendingPathComponent("CV-Reader-Publication-Ar.pdf"), options: .withoutOverwriting)
            return
        }
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--emit-files" {
            let folder = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try a.write(to: folder.appendingPathComponent("CV-Reader-A.pdf"), options: .withoutOverwriting)
            try b.write(to: folder.appendingPathComponent("CV-Reader-B.pdf"), options: .withoutOverwriting)
            let submitted = b + Data("\n% CV preview fixture A\n".utf8)
            let alternate = b + Data("\n% CV preview fixture B\n".utf8)
            try submitted.write(to: folder.appendingPathComponent("CV-Reader-Review.pdf"), options: .withoutOverwriting)
            try submitted.write(to: folder.appendingPathComponent("CV-Reader-Review-copy.pdf"), options: .withoutOverwriting)
            try alternate.write(to: folder.appendingPathComponent("CV-Reader-Review-alternate.pdf"), options: .withoutOverwriting)
            try realistic.write(to: folder.appendingPathComponent("CV-Reader-Realistic.pdf"), options: .withoutOverwriting)
            try textPDF("Full name: Luc Example\nEmail: luc@example.test\nLocation: Paris, France")
                .write(to: folder.appendingPathComponent("CV-Reader-Paris.pdf"), options: .withoutOverwriting)
            try textPDF(laterContactNativeText).write(to: folder.appendingPathComponent("CV-Reader-Later-Contact.pdf"), options: .withoutOverwriting)
            try textPDF(wrappedExpertiseText).write(to: folder.appendingPathComponent("CV-Reader-Expertise.pdf"), options: .withoutOverwriting)
            try textPDF(physicalToolLinesText).write(to: folder.appendingPathComponent("CV-Reader-Tools-Lines.pdf"), options: .withoutOverwriting)
            try textPDF(linkedInFixture).write(to: folder.appendingPathComponent("CV-Reader-LinkedIn.pdf"), options: .withoutOverwriting)
            try scanPDF(["المدينة: الرياض", "البريد: arabic@example.test"])
                .write(to: folder.appendingPathComponent("CV-Reader-Scan.pdf"), options: .withoutOverwriting)
            try renderedTextPDF("Name: Example Applicant\nCity: Riyadh\nTarget roles\nAccountant — Tamheer")
                .write(to: folder.appendingPathComponent("CV-Reader-Tamheer.pdf"), options: .withoutOverwriting)
            try renderedTextPDF("Name: Example Applicant\nCity: Riyadh\nالمسميات المستهدفة\nمحاسب – تمهير")
                .write(to: folder.appendingPathComponent("CV-Reader-Tamheer-Ar.pdf"), options: .withoutOverwriting)
            print("Synthetic text and scan-only PDF fixtures created")
            return
        }
        try checkLegacyDirectPDFReplacement()
        checkTerminalOCRFailure()
        checkMarkdownCVs()
        await checkOrdinaryCVOccupations()
        check(PDFDocument(data: a)?.page(at: 0)?.string?.contains("ada@example.test") == true, "real PDFKit text document")
        for (text, expected) in [
            ("Target roles\nAccountant — Tamheer", "Accountant Tamheer"),
            ("Job title: Tamheer Program — Accountant", "Tamheer Program Accountant"),
            ("Target roles\nAccountant (Co-op)", "Accountant Co-op"),
            ("Job title: Accountant — Example Employer", "Accountant")
        ] {
            let input = renderedTextPDF("Name: Example Applicant\nCity: Riyadh\n" + text)
            let imported = await CVProfileReader.jobSearchProfile(input, locale: Locale(identifier: "en_SA"),
                                                                  useAppleIntelligence: false)
            check((imported.targetRoleShortcuts.first ?? imported.headline) == expected &&
                  imported.firstName.isEmpty && imported.email.isEmpty,
                  "The automatic search keeps a labeled program next to its occupation and excludes unrelated text")
        }
        let programArabic = renderedTextPDF("Name: Example Applicant\nCity: Riyadh\nالمسميات المستهدفة\nمحاسب – تمهير")
        check(CVProfileReader.hasCorruptArabicTextLayer(#"اﻟﻤﺴﻤٮ.ﺎت اﻟﻤﺴٮ&ﻬﺪڡ" ﺔ ﻣﺤﺎﺳﺐ – ٮ&ﻤﻬٮ.ﺮ"#),
              "ASCII punctuation attached to dotless glyphs identifies a damaged Arabic PDF text layer")
        let programImport = await CVProfileReader.importForJobSearch(pdfBytes: programArabic, locale: Locale(identifier: "ar_SA"),
                                                                    useAppleIntelligence: false)
        let programProfile = programImport.searchProfile
        let programRole = programProfile.targetRoleShortcuts.first ?? programProfile.headline
        let recoveredProgram = programRole.contains("محاسب") && programRole.contains("تمهير")
        if !recoveredProgram {
            let repeatRead = CVProfileReader.inspect(programArabic, fingerprint: "fictional-arabic-program")
            let pageText = PDFDocument(data: programArabic)?.page(at: 0)?.string ?? ""
            let languages = (try? VNRecognizeTextRequest().supportedRecognitionLanguages()) ?? []
            FileHandle.standardError.write(Data("Arabic Vision fixture: role=\(programRole.debugDescription), partial=\(programImport.isPartial), pdfText=\(pageText.debugDescription), languages=\(languages), repeatCoverage=\(repeatRead.coverage.limitations), repeatOCRPages=\(repeatRead.coverage.ocrPages)\n".utf8))
        }
        check(recoveredProgram, "Vision recovers enough Arabic role evidence for the automatic search")
        var initial = PhoneApplicationProfile()
        try initial.selectResume(a, filename: "A.pdf")
        let first: CVProfileSuggestions
        switch CVProfileReader.read(a, fingerprint: initial.resumeSHA256!) {
        case .suggestions(let value, scanned: false): first = value
        default: preconditionFailure("text PDF did not yield reviewable suggestions")
        }
        check(first.values[.firstName] == "Ada" && first.values[.lastName] == "Example", "explicit name")
        check(first.values[.email] == "ada@example.test" && first.values[.phone] == "+966 501234567", "contact details")
        check(first.values[.city] == "Riyadh" && first.values[.headline] == "Software Engineer", "labeled profile details")
        check(first.values[.linkedin] != nil && first.values[.website] != nil, "validated public links")
        let specialtyHeader = """
            LINA MASRI
            Museum Collection Operations | Cataloguing & Research
            Jeddah, Saudi Arabia | intake@example.test | +966 501234567
            PROFESSIONAL SUMMARY
            Fictional museum collection work.
            """
        let specialtyPDF = textPDF(specialtyHeader)
        check(PDFDocument(data: specialtyPDF)?.page(at: 0)?.string?.contains("Cataloguing & Research") == true,
              "fictional specialty header survives the PDF text layer")
        let specialtyRead = CVProfileReader.inspect(specialtyPDF, fingerprint: "fictional-specialty-header")
        if case .suggestions(let value, scanned: false) = specialtyRead.outcome {
            check(value.values[.firstName] == "LINA" && value.values[.lastName] == "MASRI"
                && value.values[.headline] == "Museum Collection Operations | Cataloguing & Research",
                "a paired professional specialty between a name and verified contact is suggested")
            check(value.values[.city] == "Jeddah" && value.values[.country] == "SA"
                && value.values[.email] == "intake@example.test" && value.values[.phone] == "+966 501234567",
                "inline city, country and contact details remain independently sourced")
        } else { preconditionFailure("fictional specialty PDF must be reviewable") }
        for role in ["Creative Studio Operations | Contracts & Performance",
                     "Creative Studio Operations | Sourcing & Assurance"] {
            let commercePDF = textPDF("LINA MASRI\n\(role)\nJeddah, Saudi Arabia | intake@example.test | +966 501234567")
            let commerceRead = CVProfileReader.inspect(commercePDF, fingerprint: "fictional-commerce-header")
            if case .suggestions(let value, scanned: false) = commerceRead.outcome {
                check(value.values[.firstName] == "LINA" && value.values[.lastName] == "MASRI"
                    && value.values[.headline] == role,
                    "business disciplines on the second side are copied exactly from the PDF")
            } else { preconditionFailure("fictional commerce PDF must be reviewable") }
        }
        let toolHeadline = CVProfileSuggestions(text: """
            MIRA QUILL
            AI Application Developer | Python · Swift
            Jeddah, Saudi Arabia · On-site, hybrid or remote
            intake@example.test | +966 501234567
            PROFESSIONAL SUMMARY
            Fictional application work.
            """, fingerprint: "fictional-inline-tool-headline")
        check(toolHeadline.values[.firstName] == "MIRA" && toolHeadline.values[.lastName] == "QUILL"
            && toolHeadline.values[.headline] == "AI Application Developer | Python · Swift",
            "an explicit role and tools tagline remain the complete source headline")
        check(toolHeadline.values[.city] == "Jeddah" && toolHeadline.values[.country] == "SA"
            && toolHeadline.values[.email] == "intake@example.test" && toolHeadline.values[.phone] == "+966 501234567",
            "the adjacent location and contact are parsed independently of a tools headline")
        let unicodeToolPDF = renderedTextPDF("MIRA QUILL\nAI Application Developer | Python · Swift\nJeddah, Saudi Arabia\nintake@example.test | +966 501234567")
        check(PDFDocument(data: unicodeToolPDF)?.page(at: 0)?.string?.contains("Python · Swift") == true,
              "the fictional Unicode tool line survives the native PDF text layer")
        if case .suggestions(let value, scanned: false) = CVProfileReader.inspect(unicodeToolPDF, fingerprint: "fictional-unicode-tool-pdf").outcome {
            check(value.values[.firstName] == "MIRA" && value.values[.lastName] == "QUILL"
                && value.values[.headline] == "AI Application Developer | Python · Swift",
                "the production PDFKit reader keeps a complete role and Unicode tools tagline")
        } else { preconditionFailure("fictional Unicode tools PDF must be reviewable") }
        let wrappedToolHeadline = CVProfileSuggestions(text: """
            Mira Quill — Curriculum Vitae Page 1 of 2
            Mira Quill
            AI Application Developer — Python ·
            Swift
            Jeddah, Saudi Arabia
            intake@example.test | +966 501234567
            """, fingerprint: "fictional-wrapped-tool-headline")
        check(wrappedToolHeadline.values[.firstName] == "Mira" && wrappedToolHeadline.values[.lastName] == "Quill"
            && wrappedToolHeadline.values[.headline] == "AI Application Developer — Python · Swift",
            "a page label is ignored while a wrapped role and tool line are preserved")
        let wrappedAfterDivider = CVProfileSuggestions(text: """
            MIRA QUILL
            AI Application Developer |
            Python · Swift
            Jeddah, Saudi Arabia
            intake@example.test | +966 501234567
            """, fingerprint: "fictional-wrapped-after-divider")
        check(wrappedAfterDivider.values[.headline] == "AI Application Developer | Python · Swift",
              "a tools tagline wrapped after the role divider is retained")
        let wrappedNamedTool = CVProfileSuggestions(text: "MIRA QUILL\nAI Application Developer | Python\nSwift\nJeddah, Saudi Arabia\nintake@example.test | +966 501234567",
                                                     fingerprint: "fictional-wrapped-named-tool")
        check(wrappedNamedTool.values[.headline] == "AI Application Developer | Python Swift",
              "one unmistakable named tool on the next line completes the headline")
        let wrappedBackend = CVProfileSuggestions(text: """
            MIRA QUILL
            AI Application Developer | Python · Native, Web &
            Backend
            Jeddah, Saudi Arabia
            intake@example.test | +966 501234567
            """, fingerprint: "fictional-wrapped-backend")
        check(wrappedBackend.values[.headline] == "AI Application Developer | Python · Native, Web & Backend"
            && wrappedBackend.values[.city] == "Jeddah" && wrappedBackend.values[.country] == "SA",
            "a short tools continuation after an ampersand is retained before verified contact")
        let wrappedPlatformsPDF = renderedTextPDF("MIRA QUILL\nAI Application Developer | Python · Native & Web\nPlatforms\nJeddah, Saudi Arabia | intake@example.test | +966 501234567")
        if case .suggestions(let value, scanned: false) = CVProfileReader.inspect(wrappedPlatformsPDF, fingerprint: "fictional-wrapped-platforms").outcome {
            check(value.values[.headline] == "AI Application Developer | Python · Native & Web Platforms"
                && value.values[.city] == "Jeddah" && value.values[.email] == "intake@example.test",
                "a short tools continuation without terminal punctuation survives PDFKit before verified contact")
        } else { preconditionFailure("fictional wrapped platforms PDF must be reviewable") }
        for falseContinuation in ["Skills", "Languages", "Projects", "Contact Details"] {
            let value = CVProfileSuggestions(text: "MIRA QUILL\nAI Application Developer | Python · Native & Web\n\(falseContinuation)\nJeddah, Saudi Arabia | intake@example.test | +966 501234567",
                                             fingerprint: "fictional-standalone-section-after-headline")
            check(value.values[.headline] == "AI Application Developer | Python · Native & Web",
                  "a standalone section or contact heading is not a tools continuation")
        }
        let unverifiedContinuation = CVProfileSuggestions(text: "MIRA QUILL\nAI Application Developer | Python · Native & Web\nPlatforms\nJeddah, Saudi Arabia",
                                                         fingerprint: "fictional-unverified-continuation")
        check(unverifiedContinuation.values[.headline] == "AI Application Developer | Python · Native & Web",
              "a free-standing short word without verified contact does not extend a headline")
        let wrappedPDF = textPDF("MIRA QUILL\nAI Application Developer | Python /\nSwift\nJeddah, Saudi Arabia\nintake@example.test | +966 501234567")
        if case .suggestions(let value, scanned: false) = CVProfileReader.inspect(wrappedPDF, fingerprint: "fictional-wrapped-pdf").outcome {
            check(value.values[.headline] == "AI Application Developer | Python / Swift",
                  "a physical PDFKit line wrap retains the explicit role and tools")
        } else { preconditionFailure("fictional wrapped tools PDF must be reviewable") }
        let arabicToolHeadline = CVProfileSuggestions(text: """
            ليلى مثال
            مطورة تطبيقات | Python · Swift
            Riyadh, Saudi Arabia | intake@example.test | +966 501234567
            """, fingerprint: "fictional-arabic-tool-headline")
        check(arabicToolHeadline.values[.firstName] == "ليلى" && arabicToolHeadline.values[.lastName] == "مثال"
            && arabicToolHeadline.values[.headline] == "مطورة تطبيقات | Python · Swift",
            "an Arabic explicit role with Latin tools is retained without a translated guess")
        for specialty in ["Studio QA | Web, Mobile & API Testing",
                          "Arabic AI Training & Model Evaluation | Transcription · Data",
                          "AI Training & Model Evaluation | Ruby · Lua · C++"] {
            let value = CVProfileSuggestions(text: "MIRA QUILL\n\(specialty)\nJeddah, Saudi Arabia | intake@example.test | +966 501234567",
                                             fingerprint: "fictional-anchored-qa-training")
            check(value.values[.firstName] == "MIRA" && value.values[.lastName] == "QUILL"
                && value.values[.headline] == specialty,
                "a verified name, professional specialty and adjacent contact anchor the complete headline")
            check(value.values[.city] == "Jeddah" && value.values[.country] == "SA"
                && value.values[.email] == "intake@example.test" && value.values[.phone] == "+966 501234567",
                "the professional QA line does not create a false country before the actual contact location")
        }
        let qaPDF = renderedTextPDF("MIRA QUILL\nStudio QA | Web, Mobile & API Testing\nJeddah, Saudi Arabia | intake@example.test | +966 501234567")
        if case .suggestions(let value, scanned: false) = CVProfileReader.inspect(qaPDF, fingerprint: "fictional-qa-pdf").outcome {
            check(value.values[.headline] == "Studio QA | Web, Mobile & API Testing"
                && value.values[.city] == "Jeddah" && value.values[.country] == "SA",
                "the actual PDFKit path distinguishes QA specialty from country")
        } else { preconditionFailure("fictional QA PDF must be reviewable") }
        let titlecaseSpecialty = CVProfileSuggestions(text: """
            Mira Quill — Curriculum Vitae Page 1 of 2
            Mira Quill
            Studio QA | Web, Mobile & API Testing
            Jeddah, Saudi Arabia
            mira.quill@example.test | +966 501234567
            """, fingerprint: "fictional-titlecase-qa")
        check(titlecaseSpecialty.values[.firstName] == "Mira" && titlecaseSpecialty.values[.lastName] == "Quill"
            && titlecaseSpecialty.values[.headline] == "Studio QA | Web, Mobile & API Testing"
            && titlecaseSpecialty.values[.city] == "Jeddah" && titlecaseSpecialty.values[.country] == "SA",
            "a repeated printed name and two-line contact block also anchor a QA specialty")
        let genuineQALocation = CVProfileSuggestions(text: """
            MIRA QUILL
            AI Application Developer | Python
            Doha QA | intake@example.test | +966 501234567
            """, fingerprint: "fictional-genuine-qa-location")
        check(genuineQALocation.values[.city] == "Doha" && genuineQALocation.values[.country] == "QA",
              "a genuine Doha QA contact location remains available")
        for unanchored in ["MIRA QUILL\nStudio QA | Web, Mobile & API Testing\nJeddah, Saudi Arabia | intake@example.test",
                           "MIRA QUILL\nStudio QA | Contact Details\nJeddah, Saudi Arabia | intake@example.test | +966 501234567",
                           "MIRA QUILL\nAI Training & Model Evaluation | Find Your Next Opportunity\nJeddah, Saudi Arabia | intake@example.test | +966 501234567"] {
            let value = CVProfileSuggestions(text: unanchored, fingerprint: "fictional-unanchored-specialty")
            check(value.values[.headline] == nil, "an unverified or marketing specialty cannot become a headline")
        }
        for falseTagline in ["References | Contact Details", "Open to Work | Find Your Next Opportunity",
                             "AI Application Developer | Contact Details", "AI Application Developer — Open to Work",
                             "AI Application Developer | Jeddah"] {
            let value = CVProfileSuggestions(text: "MIRA QUILL\n\(falseTagline)\nJeddah, Saudi Arabia | intake@example.test | +966 501234567",
                                             fingerprint: "fictional-non-tool-header")
            check(value.values[.headline] == nil, "reference, contact and marketing text is not a tools headline")
        }
        let contactFollowingTitle = CVProfileSuggestions(text: """
            MIRA QUILL
            AI Application Developer | Python
            Jeddah, Saudi Arabia | intake@example.test | +966 501234567
            """, fingerprint: "fictional-title-contact-boundary")
        check(contactFollowingTitle.values[.headline] == "AI Application Developer | Python",
              "a contact and location line must not extend the headline")
        for nonRole in ["References | Contact Details", "Open to Work | Find Your Next Opportunity",
                        "Project Portfolio | Case Studies"] {
            let value = CVProfileSuggestions(text: "LINA MASRI\n\(nonRole)\nJeddah, Saudi Arabia | intake@example.test | +966 501234567",
                                             fingerprint: "non-role-header")
            check(value.values[.firstName] == nil && value.values[.lastName] == nil
                && value.values[.headline] == nil, "reference and marketing headings never become names or headlines")
        }
        let contactAsRole = CVProfileSuggestions(text: "LINA MASRI\nJeddah, Saudi Arabia | intake@example.test | +966 501234567\nProfessional Summary\nFictional work.",
                                                  fingerprint: "contact-not-role")
        check(contactAsRole.values[.headline] == nil && contactAsRole.values[.firstName] == nil,
              "an inline contact line does not stand in for a professional specialty")
        let unverifiedHeader = CVProfileSuggestions(text: "LINA MASRI\nMuseum Collection Operations | Cataloguing & Research\nJeddah, Saudi Arabia",
                                                    fingerprint: "specialty-without-contact")
        check(unverifiedHeader.values[.firstName] == nil && unverifiedHeader.values[.headline] == nil,
              "a specialty pair alone cannot establish the adjacent name and headline")
        let healthcareText = """
            Muna Example
            Clinical Operations Director | Healthcare
            Riyadh, Saudi Arabia | +966 501234567 | muna@example.test
            PROFESSIONAL SUMMARY
            Led patient services across three sites.
            Built safe and responsive care processes.
            CORE SKILLS
            Clinical governance, patient safety,
            service design, workforce planning
            PROFESSIONAL EXPERIENCE
            Director of Clinical Operations | 2021 - Present
            - Led a 120-person care team.
            - Improved referral turnaround.
            EDUCATION
            Bachelor of Nursing | 2014
            LANGUAGES
            Arabic - native; English - fluent
            ADDITIONAL INFORMATION
            Licensed nurse and quality trainer.
            REFERENCES
            Available on request.
            """
        let healthcare = CVProfileReader.inspect(textPDF(healthcareText), fingerprint: "synthetic-healthcare")
        if case .suggestions(let value, scanned: false) = healthcare.outcome {
            check(value.sections.map(\.title) == ["", "PROFESSIONAL SUMMARY", "CORE SKILLS", "PROFESSIONAL EXPERIENCE",
                                                 "EDUCATION", "LANGUAGES", "ADDITIONAL INFORMATION", "REFERENCES"],
                  "source-language section titles remain in CV order, including references")
            check(value.sections[0].text.contains("Clinical Operations Director | Healthcare")
                && value.sections[0].text.contains("Riyadh, Saudi Arabia | +966 501234567 | muna@example.test"),
                  "role, sector and compact contact header are retained beyond flat fields")
            check(value.sections[2].text == "Clinical governance, patient safety,\nservice design, workforce planning"
                && value.sections[3].text.contains("2021 - Present\n- Led a 120-person care team.\n- Improved referral turnaround."),
                  "wrapped core skills, experience dates and bullet points retain their source lines")
            check(value.sections[4].text == "Bachelor of Nursing | 2014"
                && value.sections[5].text == "Arabic - native; English - fluent"
                && value.sections[6].text == "Licensed nurse and quality trainer.",
                  "education, languages and additional information remain available")
            check(value.values[.email] == "muna@example.test" && value.values[.phone] == "+966 501234567",
                  "structured contact suggestions still use direct source evidence")
        } else { preconditionFailure("synthetic healthcare PDF must expose its sections") }
        let joinedDate = textPDF("""
            PROFESSIONAL EXPERIENCE
            Operations Lead, Orchard ToolsAug 2018 - Oct 2019
            Built OpenAI/iOS tools for US/UK brands.
            OTHER PARTNERSHIPS
            Worked with a local team.
            """)
        check(PDFDocument(data: joinedDate)?.page(at: 0)?.string?.contains("ToolsAug 2018") == true,
              "the PDF fixture reproduces PDFKit's missing date separator")
        let repairedDate = CVProfileReader.inspect(joinedDate, fingerprint: "synthetic-pdfkit-month-seam")
        if case .suggestions(let value, scanned: false) = repairedDate.outcome {
            check(value.sections.map(\.title) == ["PROFESSIONAL EXPERIENCE", "OTHER PARTNERSHIPS"]
                && value.sections[0].text.contains("Orchard Tools Aug 2018 - Oct 2019")
                && value.sections[0].text.contains("OpenAI/iOS tools for US/UK brands.")
                && value.sections[1].text == "Worked with a local team.",
                "only the PDFKit month/year seam is separated while source headings and brand tokens survive")
        } else { preconditionFailure("synthetic joined-month PDF must expose repaired sections") }
        check(CVProfileReader.repairPDFKitMonthDateSeams("OrchardAug plan; USJul 2020; OpenAI/iOS; OrchardAugust 2018")
            == "OrchardAug plan; USJul 2020; OpenAI/iOS; Orchard August 2018",
            "month words require a following year and a lowercase word ending")
        let complete = CVProfileSuggestions(text: """
            Lina Noor
            Software Engineer
            Jeddah, Saudi Arabia
            Email: tester@example.test
            Phone: +966 501234568
            Portfolio: github.com/lina-fixture
            linkedin.com/in/lina-fixture
            Technical Skills
            Languages: Swift, SQL
            Tools: Git, XCTest
            Target roles: iOS Developer, QA Engineer
            Target countries: KSA, United Kingdom
            Experience level: Mid-level
            Work preferences: Remote and hybrid
            References
            Email: reviewer@example.test
            """, fingerprint: String(repeating: "d", count: 64))
        let newProfile = complete.applying(Set(CVProfileSuggestions.Field.allCases), to: PhoneApplicationProfile(),
                                           allowDefaultPreferences: true)
        check(newProfile.firstName == "Lina" && newProfile.lastName == "Noor" && newProfile.headline == "Software Engineer", "name and title from CV layout")
        check(newProfile.city == "Jeddah" && newProfile.country == "SA" && newProfile.email == "tester@example.test"
            && newProfile.phone == "+966 501234568", "contact and location only from the primary candidate")
        check(newProfile.website == "https://github.com/lina-fixture" && newProfile.linkedin.contains("/in/lina-fixture"), "both profile links")
        check(newProfile.skills == "Swift, SQL, Git, XCTest" && newProfile.targetRoles == "iOS Developer, QA Engineer"
            && newProfile.targetCountries == "SA, GB" && newProfile.experienceLevel == "mid"
            && newProfile.remote && newProfile.hybrid && !newProfile.onsite, "explicit skills and preferences across every supported profile field")
        let defaults = PhoneApplicationProfile()
        let owned = complete.fillingApplicationProfile(defaults, identityProfile: defaults)
        check(owned.cvFieldOwnership.fields.count == CVProfileField.allCases.count, "Every supported field records its CV source")
        let shorter = CVProfileSuggestions(text: "Full name: Lina Noor", fingerprint: "shorter")
        let replaced = shorter.fillingApplicationProfile(owned, identityProfile: owned)
        check(replaced.firstName == "Lina" && replaced.email.isEmpty && replaced.headline.isEmpty && replaced.city.isEmpty
              && replaced.experienceLevel == "any" && replaced.remote && replaced.hybrid && replaced.onsite,
              "A shorter matching CV clears prior CV-only facts and restores the neutral preference defaults")
        let otherPreferences = CVProfileSuggestions(text: "Full name: Lina Noor\nExperience level: Senior\nWork preferences: Hybrid",
                                                   fingerprint: "new-preferences")
        let updated = otherPreferences.fillingApplicationProfile(owned, identityProfile: owned)
        check(updated.experienceLevel == "senior" && updated.hybrid && !updated.remote && !updated.onsite,
              "A replacement updates both previously imported preferences on a populated application profile")
        let initiallySparse = shorter.fillingApplicationProfile(defaults, identityProfile: defaults)
        let learned = otherPreferences.fillingApplicationProfile(initiallySparse, identityProfile: initiallySparse)
        check(learned.experienceLevel == "senior" && learned.hybrid && !learned.remote && !learned.onsite,
              "Previously unknown preferences can be learned from the next CV when neither default was chosen manually")
        var enteredCity = defaults
        enteredCity.city = "Jeddah"; enteredCity.recordManualCVChanges(from: defaults)
        let currentBytes = try JSONEncoder().encode(enteredCity)
        let currentDraft = try JSONDecoder().decode(PhoneApplicationProfile.self, from: currentBytes)
        let firstUpload = otherPreferences.fillingApplicationProfile(currentDraft, identityProfile: currentDraft)
        check(firstUpload.city == "Jeddah" && firstUpload.experienceLevel == "senior"
              && firstUpload.hybrid && !firstUpload.remote && !firstUpload.onsite,
              "Editing a city before the first CV does not make unknown preferences into manual choices after cold reopen")
        var legacyJSON = try JSONSerialization.jsonObject(with: currentBytes) as! [String: Any]
        legacyJSON.removeValue(forKey: "cvFieldOwnership")
        let oldDraft = try JSONDecoder().decode(PhoneApplicationProfile.self, from: JSONSerialization.data(withJSONObject: legacyJSON))
        let oldUpload = otherPreferences.fillingApplicationProfile(oldDraft, identityProfile: oldDraft)
        check(oldUpload.experienceLevel == "any" && oldUpload.remote && oldUpload.hybrid && oldUpload.onsite,
              "Only a genuinely missing ownership key protects ambiguous older neutral preferences")
        legacyJSON["cvFieldOwnership"] = NSNull()
        check((try? JSONDecoder().decode(PhoneApplicationProfile.self, from: JSONSerialization.data(withJSONObject: legacyJSON))) == nil,
              "A present malformed ownership value is rejected rather than treated as an older draft")
        var chosenDefaults = currentDraft
        chosenDefaults.cvFieldOwnership.fields["experienceLevel"] = .manual
        chosenDefaults.cvFieldOwnership.fields["workModes"] = .manual
        let chosenUpload = otherPreferences.fillingApplicationProfile(chosenDefaults, identityProfile: chosenDefaults)
        check(chosenUpload.experienceLevel == "any" && chosenUpload.remote && chosenUpload.hybrid && chosenUpload.onsite,
              "Explicitly selected Any and all work modes remain unchanged on the first CV")
        var differentName = defaults
        differentName.firstName = "Another"
        let differentFirstUpload = otherPreferences.fillingApplicationProfile(differentName, identityProfile: differentName)
        check(differentFirstUpload.experienceLevel == "any" && differentFirstUpload.remote
              && differentFirstUpload.hybrid && differentFirstUpload.onsite,
              "A name entered into a new editor prevents automatic preferences from a different person's first CV")
        var manualCity = owned
        manualCity.city = "Tabuk"; manualCity.recordManualCVChanges(from: owned)
        let abroad = CVProfileSuggestions(text: "Full name: Lina Noor\nCity: Dubai\nCountry: United Arab Emirates", fingerprint: "abroad")
        let countryOnly = CVProfileSuggestions(text: "Full name: Lina Noor\nCountry: United Arab Emirates", fingerprint: "country-only")
        for (city, expectedCountry) in [("Jeddah", ""), (" Dubai ", "AE")] {
            var entered = defaults
            entered.city = city; entered.recordManualCVChanges(from: defaults)
            let first = abroad.fillingApplicationProfile(entered, identityProfile: entered)
            let reread = abroad.fillingApplicationProfile(first, identityProfile: first, explicitReview: true)
            check(first.city == city && first.country == expectedCountry && reread.city == city && reread.country == expectedCountry,
                  "First import and reread keep a manual city coherent with the supplied country without rewriting its whitespace")
        }
        for replacement in [abroad, countryOnly] {
            let heldLocation = replacement.fillingApplicationProfile(manualCity, identityProfile: manualCity)
            check(heldLocation.city == "Tabuk" && heldLocation.country.isEmpty,
                  "A retained manual city is never paired with a replacement country's conflicting or missing city")
        }
        var clearedCity = owned
        clearedCity.city = "  "; clearedCity.recordManualCVChanges(from: owned)
        let countryWithBlankCity = countryOnly.fillingApplicationProfile(clearedCity, identityProfile: clearedCity)
        check(countryWithBlankCity.city == "  " && countryWithBlankCity.country == "AE",
              "A deliberately blank city stays blank while a provided country can fill")
        var manuallyCleared = owned
        for field in CVProfileField.allCases { field.assign(field.current(in: defaults), to: &manuallyCleared) }
        manuallyCleared.recordManualCVChanges(from: owned)
        let restored = complete.fillingApplicationProfile(manuallyCleared,
            identityProfile: manuallyCleared, explicitReview: true)
        check(CVProfileField.allCases.allSatisfy { $0.current(in: restored) == $0.current(in: defaults) }
              && restored.cvFieldOwnership.manualFields.count == CVProfileField.allCases.count,
              "All explicit clears and neutral preferences stay protected")
        let different = CVProfileSuggestions(text: "Full name: Another Candidate\nCity: London\nTarget roles: Accountant", fingerprint: "other")
        let guarded = different.fillingApplicationProfile(owned, identityProfile: owned)
        check(guarded.firstName == "Lina" && guarded.city == "Jeddah" && guarded.targetRoles == owned.targetRoles,
              "The editor cannot replace existing automatic fields when the new document names another person")
        var legacy = defaults
        legacy.firstName = "Lina"
        let repeated = complete.fillingApplicationProfile(legacy,
            identityProfile: legacy, sameSavedSearchFile: true)
        let reopenedLegacy = try JSONDecoder().decode(PhoneApplicationProfile.self, from: JSONEncoder().encode(repeated))
        let later = CVProfileSuggestions(text: "Full name: Lina Noor\nEmail: tester@example.test\nExperience level: Senior\nWork preferences: Hybrid",
                                         fingerprint: String(repeating: "b", count: 64))
        let replacedLegacy = later.fillingApplicationProfile(reopenedLegacy, identityProfile: reopenedLegacy)
        check(repeated.firstName == "Lina" && repeated.cvFieldOwnership.fields["firstName"] == nil
              && replacedLegacy.email.isEmpty && replacedLegacy.experienceLevel == "any"
              && replacedLegacy.remote && replacedLegacy.hybrid && replacedLegacy.onsite,
              "Legacy blanks and neutral preferences stay protected across cold reopen and a different CV")
        let chosen = later.fillingApplicationProfile(reopenedLegacy,
            identityProfile: reopenedLegacy, explicitReview: true)
        check(chosen.email == "tester@example.test", "An explicit reread may adopt a previously ambiguous legacy blank")
        let summaryIntent = CVProfileSuggestions(text: """
            Name: Layla Example
            Location: Jeddah, Saudi Arabia
            Profile Summary
            I build fictional mobile products. Seeking mobile engineering roles in Jeddah.
            Professional Experience
            Fictional Workshop
            """, fingerprint: "fictional-summary-intent")
        check(summaryIntent.values[.targetRoles] == "mobile engineering"
            && summaryIntent.values[.targetCountries] == nil && summaryIntent.values[.experienceLevel] == nil,
            "a direct Profile Summary role intent fills only the named role, not a country or seniority")
        if case .suggestions(let pdfIntent, scanned: false) = CVProfileReader.read(textPDF("""
            Name: Layla Example
            Location: Jeddah, Saudi Arabia
            Profile Summary
            Seeking mobile engineering roles in Jeddah.
            Professional Experience
            Fictional Workshop
            """), fingerprint: "fictional-summary-intent-pdf") {
            check(pdfIntent.values[.targetRoles] == "mobile engineering", "PDFKit preserves the explicit summary intent")
        } else { preconditionFailure("fictional summary PDF must produce text suggestions") }
        let listIntent = CVProfileSuggestions(text: """
            Summary
            Seeking ceramics production, training schedules, batch planning, and content roles.
            Experience
            Fictional Studio
            """, fingerprint: "fictional-list-intent")
        check(listIntent.values[.targetRoles] == "ceramics production, training schedules, batch planning, content",
              "named role families in a summary remain separate source-backed items")
        let alternativeIntent = CVProfileSuggestions(text: """
            City: Jeddah
            Career Objective
            Seeking a Technical Writer role or Product Designer in Jeddah.
            """, fingerprint: "fictional-alternative-intent")
        check(alternativeIntent.values[.targetRoles] == "Technical Writer, Product Designer"
            && alternativeIntent.values[.targetCountries] == nil,
            "explicit alternative named roles exclude the city and do not invent a target country")
        check(CVProfileSuggestions(text: "Summary\nSeeking research and development roles.",
                                   fingerprint: "fictional-unsplit-discipline").values[.targetRoles] == "research and development",
              "a compound discipline remains one role family")
        var chosenProfile = PhoneApplicationProfile()
        chosenProfile.targetRoles = "Accessibility Engineer"
        check(summaryIntent.applying([.targetRoles], to: chosenProfile).targetRoles == "Accessibility Engineer",
              "a user-entered target role takes precedence over a CV suggestion")
        let explicitIntent = CVProfileSuggestions(text: """
            Summary
            Seeking mobile engineering roles in Jeddah.
            Target roles: Backend Developer
            """, fingerprint: "fictional-explicit-preference")
        check(explicitIntent.values[.targetRoles] == "Backend Developer", "a labeled target role takes precedence over a summary")
        let arabicIntent = CVProfileSuggestions(text: """
            الاسم الكامل: ليلى المثال
            المدينة: جدة
            نبذة مهنية
            أعمل على منتجات تقنية خيالية. أبحث عن دور في هندسة البرمجيات والذكاء الاصطناعي في جدة.
            الخبرات المهنية
            مشروع تجريبي.
            """, fingerprint: "fictional-arabic-role-intent")
        check(arabicIntent.values[.targetRoles] == "هندسة البرمجيات والذكاء الاصطناعي"
            && arabicIntent.values[.targetCountries] == nil,
            "direct Arabic candidate intent preserves the named discipline without a country inference")
        for (name, text) in [
            ("employer", "Summary\nClient teams seeking mobile engineering roles in Jeddah."),
            ("history", "Professional Experience\nSeeking mobile engineering roles in Jeddah."),
            ("references", "References\nSeeking mobile engineering roles in Jeddah."),
            ("vague", "Profile Summary\nSeeking roles in Jeddah."),
            ("work-mode", "Profile Summary\nSeeking flexible remote roles."),
            ("arabic-city", "نبذة مهنية\nأبحث عن دور في الرياض."),
            ("arabic-unknown-city", "نبذة مهنية\nأبحث عن دور في هندسة البرمجيات في مدينة مجهولة."),
            ("conflict", "Summary\nSeeking mobile engineering roles.\nCareer Objective\nSeeking product design roles.")
        ] {
            check(CVProfileSuggestions(text: text, fingerprint: "fictional-negative-\(name)").values[.targetRoles] == nil,
                  "\(name) is not a unique named applicant intent in a summary")
        }
        let wrappedExpertise = CVProfileSuggestions(text: wrappedExpertiseText, fingerprint: "fictional-expertise")
        let expectedExpertise = "Ceramics production, Training schedules, Batch planning and quality review, Kiln maintenance, Inventory checks, Client handoffs, Safety inspections, Blender, Krita, Inkscape, GIMP, Rhino, AutoCAD"
        check(wrappedExpertise.values[.skills] == expectedExpertise,
              "physical list wraps and two source-named tool sentences yield only thirteen distinct skills")
        check(wrappedExpertise.sections.contains { $0.title == "RELEVANT EXPERTISE"
                && $0.text.contains("Batch planning and\nquality review") }
            && wrappedExpertise.sections.contains { $0.title == "TOOLS & ADDITIONAL CAPABILITY"
                && $0.text.contains("exhibition design\nand gallery planning.") }
            && wrappedExpertise.sections.contains { $0.title == "PROFESSIONAL EXPERIENCE"
                && $0.text.contains("Fictional Gallery") },
            "the original CV sections keep their heading and line wording")
        if case .suggestions(let pdfExpertise, scanned: false) = CVProfileReader.read(textPDF(wrappedExpertiseText), fingerprint: "fictional-expertise-pdf") {
            check(pdfExpertise.values[.skills] == expectedExpertise,
                  "the physical PDFKit line breaks produce the same source-backed skills")
        } else { preconditionFailure("synthetic expertise PDF must provide text suggestions") }
        let programmingList = CVProfileSuggestions(text: """
            Full name: Nora Example
            TECHNICAL & AI CAPABILITIES
            Programming: Personal use of Rust (four years), Haskell,
            Elixir and Lua.
            Credentials
            Fictional course.
            """, fingerprint: "fictional-wrapped-programming")
        check(programmingList.values[.skills] == "Rust, Haskell, Elixir, Lua"
            && programmingList.sections.contains { $0.text.contains("(four years)") },
            "a wrapped programming list preserves technologies without putting durations in Skills")
        let projectCapabilities = CVProfileSuggestions(text: """
            Full name: Nora Example
            TECHNICAL & AI CAPABILITIES — PERSONAL PROJECTS
            Core languages: Ruby, Lua, Dart and Kotlin.
            Data pipelines — personal projects: Five years of development; private and community work,
            including test cases and deployment notes.
            Credentials
            Fictional badge
            """, fingerprint: "fictional-capability-claims")
        check(projectCapabilities.values[.skills] == "Ruby, Lua, Dart, Kotlin, Data pipelines"
            && projectCapabilities.sections.contains { $0.text.contains("Five years of development") },
            "project-scoped lists retain individual languages and capability labels without turning prose into skills")
        let professionalSectionsText = """
            Full name: Talia Example
            Email: talia@example.test
            Selected independent projects
            Built a fictional orchard planner.
            Additional engineering work
            Maintained a sample kiln controller.
            Selected contributions and prototypes
            Created a classroom prototype.
            TECHNICAL & AI CAPABILITIES
            Swift | PDFKit | Model evaluation
            Credentials
            Fictional training badge.
            Education and languages
            Fictional Academy; Arabic and English.
            """
        let professionalSections = CVProfileSuggestions(text: professionalSectionsText,
            fingerprint: "fictional-professional-sections")
        let expectedSections = ["", "Selected independent projects", "Additional engineering work",
            "Selected contributions and prototypes", "TECHNICAL & AI CAPABILITIES", "Credentials",
            "Education and languages"]
        check(professionalSections.sections.map(\.title) == expectedSections
            && professionalSections.sections[1].text == "Built a fictional orchard planner."
            && professionalSections.sections[2].text == "Maintained a sample kiln controller."
            && professionalSections.sections[3].text == "Created a classroom prototype."
            && professionalSections.sections[4].text == "Swift | PDFKit | Model evaluation"
            && professionalSections.sections[5].text == "Fictional training badge."
            && professionalSections.sections[6].text == "Fictional Academy; Arabic and English.",
            "the professional headings preserve seven distinct source blocks and their own text")
        check(professionalSections.values[.skills] == "Swift, PDFKit, Model evaluation",
              "the technical capabilities list fills only its explicit skill items")
        if case .suggestions(let fromPDF, scanned: false) = CVProfileReader.read(textPDF(professionalSectionsText),
            fingerprint: "fictional-professional-sections-pdf") {
            check(fromPDF.sections.map(\.title) == expectedSections
                && fromPDF.values[.skills] == "Swift, PDFKit, Model evaluation",
                "PDFKit text follows the same section grouping and explicit capabilities path")
        } else { preconditionFailure("synthetic professional sections PDF must provide text suggestions") }
        let narrativeCapabilities = CVProfileSuggestions(text: """
            Full name: Talia Example
            Technical and AI capabilities
            Model evaluation, built a fictional planner.
            I worked on a classroom prototype.
            Credentials
            Fictional training badge.
            """, fingerprint: "fictional-capabilities-narrative")
        check(narrativeCapabilities.values[.skills] == nil
            && narrativeCapabilities.sections.map(\.title) == ["", "Technical and AI capabilities", "Credentials"],
            "narrative under the alternate heading stays reviewable without becoming skills")
        let bulletCapabilities = CVProfileSuggestions(text: """
            Full name: Talia Example
            Technical & AI Capabilities
            • Swift
            • Model evaluation
            Selected independent projects
            Built a fictional orchard planner.
            """, fingerprint: "fictional-bullet-capabilities")
        check(bulletCapabilities.values[.skills] == "Swift, Model evaluation"
            && bulletCapabilities.sections.map(\.title) == ["", "Technical & AI Capabilities", "Selected independent projects"],
            "explicit bullet capabilities fill while the next project's prose stays in its own section")
        let plainCapabilities = CVProfileSuggestions(text: """
            Full name: Talia Example
            Technical & AI Capabilities
            Swift
            Model evaluation
            PDFKit
            Selected contributions and prototypes
            Built sample tooling
            for an imaginary team.
            """, fingerprint: "fictional-plain-capabilities")
        check(plainCapabilities.values[.skills] == "Swift, Model evaluation, PDFKit"
            && plainCapabilities.sections.map(\.title) == ["", "Technical & AI Capabilities", "Selected contributions and prototypes"],
            "short plain capability lines remain distinct while the next section's wrapped prose is excluded")
        let wrappedNarrativeCapabilities = CVProfileSuggestions(text: """
            Full name: Talia Example
            Technical & AI Capabilities
            Built sample tooling
            for an imaginary team.
            Credentials
            Fictional training badge.
            """, fingerprint: "fictional-wrapped-capabilities-narrative")
        check(wrappedNarrativeCapabilities.values[.skills] == nil,
              "a wrapped narrative is not inferred as a list of capabilities")
        let bulletExpertise = CVProfileSuggestions(text: """
            Full name: Talia Example
            Email: talia@example.test
            RELEVANT EXPERTISE
            • Ceramics production
            • Training schedules
            • ceramics production
            PROFESSIONAL EXPERIENCE
            Workshop lead | Fictional Gallery
            """, fingerprint: "separate-skill-bullets")
        check(bulletExpertise.values[.skills] == "Ceramics production, Training schedules",
              "separate bullets are not joined, duplicates and role prose are excluded")
        let repeatedTools = CVProfileSuggestions(text: """
            Full name: Talia Example
            Email: talia@example.test
            RELEVANT EXPERTISE
            Blender | Ceramics production
            TOOLS & ADDITIONAL CAPABILITY
            Blender, Krita and InDesign.
            Also used Rhino, AutoCAD and GIMP in gallery planning.
            PROFESSIONAL EXPERIENCE
            Workshop lead | Fictional Gallery
            """, fingerprint: "fictional-repeated-tools")
        check(repeatedTools.values[.skills] == "Blender, Ceramics production, Krita, InDesign, Rhino, AutoCAD, GIMP",
              "a tool named twice appears once and in inside a brand name is not treated as usage context")
        let shortToolLists = CVProfileSuggestions(text: """
            Full name: Talia Example
            Email: talia@example.test
            TECHNICAL TOOLS
            Node.js, C++
            TOOLS
            SQL and Excel
            TOOLS & ADDITIONAL CAPABILITY
            Blender.
            PROFESSIONAL EXPERIENCE
            Workshop lead | Fictional Gallery
            """, fingerprint: "fictional-short-tool-lists")
        check(shortToolLists.values[.skills] == "Node.js, C++, SQL, Excel, Blender",
              "clearly labeled one and two item tool lists keep internal periods and conjunctions")
        let wrappedToolList = CVProfileSuggestions(text: """
            Full name: Talia Example
            Tools
            Used Blender, Krita and
            Inkscape for studio work.
            PROFESSIONAL EXPERIENCE
            Workshop lead | Fictional Gallery
            """, fingerprint: "fictional-wrapped-tool-list")
        check(wrappedToolList.values[.skills] == "Blender, Krita, Inkscape",
              "a trailing conjunction keeps an explicitly wrapped tool enumeration together")
        check(wrappedToolList.sections.contains { $0.title == "Tools"
            && $0.text.contains("Krita and\nInkscape for studio work.") },
              "the source section retains the original physical wrap and context wording")
        let commaWrappedTools = CVProfileSuggestions(text: """
            Full name: Talia Example
            Tools
            Blender, Krita,
            Inkscape for studio work.
            PROFESSIONAL EXPERIENCE
            Workshop lead | Fictional Gallery
            """, fingerprint: "fictional-comma-wrapped-tools")
        check(commaWrappedTools.values[.skills] == "Blender, Krita, Inkscape",
              "a trailing comma likewise continues the list before usage context")
        let physicalToolLines = CVProfileSuggestions(text: physicalToolLinesText,
            fingerprint: "fictional-physical-tool-lines")
        check(physicalToolLines.values[.skills] == "Swift, Git, SQL",
              "plain physical tool lines remain distinct under an existing Skills section")
        check(physicalToolLines.sections.contains { $0.title == "Tools" && $0.text == "Git\nSQL" },
              "the source Tools heading and its separate lines remain reviewable")
        if case .suggestions(let pdfToolLines, scanned: false) = CVProfileReader.read(textPDF(physicalToolLinesText), fingerprint: "fictional-tools-pdf") {
            check(pdfToolLines.values[.skills] == "Swift, Git, SQL",
                  "the physical PDFKit tool lines remain separate and source-backed")
        } else { preconditionFailure("synthetic tools PDF must provide text suggestions") }
        let standaloneToolLines = CVProfileSuggestions(text: """
            Full name: Talia Example
            TOOLS
            Blender
            Krita
            Inkscape
            PROFESSIONAL EXPERIENCE
            Workshop lead | Fictional Gallery
            """, fingerprint: "fictional-standalone-tool-lines")
        check(standaloneToolLines.values[.skills] == "Blender, Krita, Inkscape",
              "a standalone plain multiline tools list does not become one fabricated name")
        let arabicToolHeading = CVProfileSuggestions(text: """
            الاسم الكامل: ليلى مثال
            البريد: layla@example.test
            الأدوات التقنية
            Node.js، C++
            الخبرات المهنية
            مشرفة ورشة | مؤسسة افتراضية
            """, fingerprint: "fictional-arabic-tool-heading")
        check(arabicToolHeading.values[.skills] == "Node.js, C++",
              "the Arabic tools heading permits an explicit short list without role prose")
        let arabicNamedTools = CVProfileSuggestions(text: """
            الاسم الكامل: ليلى مثال
            الأدوات التقنية
            بلندر، مايكروسوفت وورد، كريتا وإنكسكيب
            الخبرات المهنية
            مشرفة ورشة | مؤسسة افتراضية
            """, fingerprint: "fictional-arabic-named-tools")
        check(arabicNamedTools.values[.skills] == "بلندر, مايكروسوفت وورد, كريتا, إنكسكيب",
              "explicit Arabic names split the list conjunction but keep وورد as part of its name")
        let arabicBulletTools = CVProfileSuggestions(text: """
            الاسم الكامل: ليلى مثال
            الأدوات التقنية
            • بلندر
            • وورد
            • كريتا
            الخبرات المهنية
            مشرفة ورشة | مؤسسة افتراضية
            """, fingerprint: "fictional-arabic-bullet-tools")
        check(arabicBulletTools.values[.skills] == "بلندر, وورد, كريتا",
              "Arabic bullet items remain distinct, including a name beginning with و")
        let arabicPhysicalTools = CVProfileSuggestions(text: """
            الاسم الكامل: ليلى مثال
            الأدوات التقنية
            بلندر
            كريتا
            وورد
            الخبرات المهنية
            مشرفة ورشة | مؤسسة افتراضية
            """, fingerprint: "fictional-arabic-physical-tools")
        check(arabicPhysicalTools.values[.skills] == "بلندر, كريتا, وورد",
              "plain Arabic tool lines remain distinct without stripping the initial و")
        let arabicToolNarrative = CVProfileSuggestions(text: """
            الاسم الكامل: ليلى مثال
            الأدوات التقنية
            أدرت الورشة، وقدمت التدريب للمشاركين.
            الخبرات المهنية
            مشرفة ورشة | مؤسسة افتراضية
            """, fingerprint: "fictional-arabic-tool-narrative")
        check(arabicToolNarrative.values[.skills] == nil,
              "Arabic narrative under a tools heading is not promoted into named tools")
        let narrativeTools = CVProfileSuggestions(text: """
            Full name: Talia Example
            Email: talia@example.test
            TOOLS & ADDITIONAL CAPABILITY
            Planned exhibits and prepared training materials for the studio.
            PROFESSIONAL EXPERIENCE
            Workshop lead | Fictional Gallery
            """, fingerprint: "fictional-narrative-tools")
        check(narrativeTools.values[.skills] == nil,
              "ordinary capability prose and the next role are not promoted to tool names")
        let wrappedToolNarrative = CVProfileSuggestions(text: """
            Full name: Talia Example
            Tools
            Planned exhibits and prepared training
            materials for the studio.
            PROFESSIONAL EXPERIENCE
            Workshop lead | Fictional Gallery
            """, fingerprint: "fictional-wrapped-tool-narrative")
        check(wrappedToolNarrative.values[.skills] == nil,
              "plain narrative across physical lines remains in source text, not Skills")
        let arabicExpertise = CVProfileSuggestions(text: """
            الاسم الكامل: ليلى مثال
            البريد: layla@example.test
            المهارات الأساسية
            صناعة الخزف | جداول التدريب | تخطيط الدفعات
            الخبرات المهنية
            مشرفة ورشة | مؤسسة افتراضية
            """, fingerprint: "fictional-arabic-expertise")
        check(arabicExpertise.values[.skills] == "صناعة الخزف, جداول التدريب, تخطيط الدفعات",
              "a recognized Arabic skills heading retains only the explicit list")
        let existingDefaults = complete.applying(Set(CVProfileSuggestions.Field.allCases), to: PhoneApplicationProfile())
        check(existingDefaults.experienceLevel == "any" && existingDefaults.onsite, "existing broad preferences kept")
        let laterContactEnglishText = """
            Full name: Ava Example
            Education
            Fictional Systems Institute
            Contact Information
            Email: ava@example.test
            Phone: +966 501234567
            Location: Riyadh, Saudi Arabia
            LinkedIn: https://www.linkedin.com/in/ava-example
            Portfolio: https://example.com/portfolio/ava
            References
            Bea Reviewer
            Email: bea@example.test
            LinkedIn: https://www.linkedin.com/in/bea-reviewer
            Portfolio: https://example.com/jobs
            """
        let laterContactEnglish = CVProfileSuggestions(text: laterContactEnglishText, fingerprint: "later-contact-en")
        check(laterContactEnglish.values[.email] == "ava@example.test"
            && laterContactEnglish.values[.phone] == "+966 501234567"
            && laterContactEnglish.values[.city] == "Riyadh" && laterContactEnglish.values[.country] == "SA"
            && laterContactEnglish.values[.linkedin] == "https://www.linkedin.com/in/ava-example"
            && laterContactEnglish.values[.website] == "https://example.com/portfolio/ava",
            "an explicit later candidate contact section fills only its labeled contact and personal links")
        check(laterContactEnglish.values.values.allSatisfy { !$0.contains("bea-reviewer") && !$0.contains("bea@example") && !$0.contains("/jobs") },
              "later referee and employer links are excluded")
        let laterContactNative = CVProfileSuggestions(text: laterContactNativeText, fingerprint: "later-contact-native")
        check(laterContactNative.values[.firstName] == "Mira" && laterContactNative.values[.lastName] == "Example"
            && laterContactNative.values[.city] == "Jeddah" && laterContactNative.values[.country] == "SA"
            && laterContactNative.values[.linkedin] == "https://www.linkedin.com/in/mira-example"
            && laterContactNative.values[.website] == "https://example.com/portfolio/mira",
            "a later explicit full name and standalone city/country are candidate-only suggestions")
        let conflictingNames = CVProfileSuggestions(text: """
            Full name: Ava Example
            Education
            Fictional Systems Institute
            Contact Details
            Full name: Mira Example
            Email: mira@example.test
            References
            Full name: Bea Reviewer
            """, fingerprint: "conflicting-names")
        check(conflictingNames.values[.firstName] == nil && conflictingNames.values[.lastName] == nil,
              "conflicting explicit candidate names remain unfilled; the referee name is excluded")
        for heading in ["Contact", "Contact me"] {
            let suggestion = CVProfileSuggestions(text: """
                Education
                Fictional Systems Institute
                \(heading)
                Full name: Mira Example
                LinkedIn: https://www.linkedin.com/in/mira-example
                Portfolio: https://example.com/portfolio/mira
                References
                LinkedIn: https://www.linkedin.com/in/bea-reviewer
                Portfolio: https://example.com/portfolio/bea
                """, fingerprint: "standalone-\(heading)")
            check(suggestion.values[.firstName] == "Mira" && suggestion.values[.lastName] == "Example"
                && suggestion.values[.linkedin] == "https://www.linkedin.com/in/mira-example"
                && suggestion.values[.website] == "https://example.com/portfolio/mira",
                "standalone English contact heading reads only the candidate block")
        }
        for heading in ["التواصل", "للتواصل"] {
            let suggestion = CVProfileSuggestions(text: """
                التعليم
                معهد الأنظمة الافتراضية
                \(heading)
                الاسم الكامل: ليلى مثال
                LinkedIn: linkedin.com/in/layla-example
                معرض الأعمال: https://example.com/portfolio/layla
                المراجع
                LinkedIn: https://www.linkedin.com/in/referee-example
                معرض الأعمال: https://example.com/portfolio/referee
                """, fingerprint: "standalone-\(heading)")
            check(suggestion.values[.firstName] == "ليلى" && suggestion.values[.lastName] == "مثال"
                && suggestion.values[.linkedin] == "https://www.linkedin.com/in/layla-example"
                && suggestion.values[.website] == "https://example.com/portfolio/layla",
                "standalone Arabic contact heading reads only the candidate block")
        }
        let inlineContactPhone = CVProfileSuggestions(text: """
            Full name: Ava Example
            Contact: +966 501234567
            Education
            Fictional Systems Institute
            """, fingerprint: "inline-contact-phone")
        check(inlineContactPhone.values[.phone] == "+966 501234567"
            && !inlineContactPhone.sections.contains(where: { $0.title == "Contact:" }),
            "an inline Contact phone remains a field, not a standalone section")
        let conflictingSplitNames = CVProfileSuggestions(text: """
            Education
            Fictional Systems Institute
            Contact
            Full name: Mira Example
            Given name: Ava
            Surname: Example
            References
            Full name: Bea Reviewer
            """, fingerprint: "conflicting-split-names")
        check(conflictingSplitNames.values[.firstName] == nil && conflictingSplitNames.values[.lastName] == nil,
              "conflicting full and split names remain unfilled before References")
        let ambiguousContactSections = CVProfileSuggestions(text: """
            Education
            Fictional Systems Institute
            Contact
            LinkedIn: https://www.linkedin.com/in/mira-example
            Contact me
            LinkedIn: https://www.linkedin.com/in/ava-example
            References
            LinkedIn: https://www.linkedin.com/in/bea-reviewer
            """, fingerprint: "ambiguous-contact-sections")
        check(ambiguousContactSections.values[.linkedin] == nil,
              "two candidate contact sections do not select one identity")
        let inlineReferences = CVProfileSuggestions(text: """
            Education
            Fictional Systems Institute
            Contact
            LinkedIn: https://www.linkedin.com/in/mira-example
            References: Bea Reviewer
            City: Dammam
            LinkedIn: https://www.linkedin.com/in/bea-reviewer
            """, fingerprint: "inline-references")
        check(inlineReferences.values[.linkedin] == "https://www.linkedin.com/in/mira-example"
            && inlineReferences.values[.city] == nil,
            "an inline References heading also excludes referee details from candidate fields")
        let laterContactPDF = textPDF(laterContactEnglishText)
        if case .suggestions(let value, scanned: false) = CVProfileReader.read(laterContactPDF, fingerprint: "later-contact-pdf") {
            check(value.values[.linkedin] == laterContactEnglish.values[.linkedin]
                && value.values[.website] == laterContactEnglish.values[.website],
                "PDFKit text from a later contact section follows the same candidate-only link rule")
        } else { preconditionFailure("synthetic later-contact PDF must provide text suggestions") }
        var prefilledContact = PhoneApplicationProfile()
        prefilledContact.email = "entered@example.test"; prefilledContact.phone = "+971 501234567"
        prefilledContact.city = "Dubai"; prefilledContact.country = "AE"
        prefilledContact.linkedin = "https://www.linkedin.com/in/entered-person"
        prefilledContact.website = "https://example.com/portfolio/entered"
        let keptContact = laterContactEnglish.applying(Set(CVProfileSuggestions.Field.allCases), to: prefilledContact)
        check(keptContact.email == prefilledContact.email && keptContact.phone == prefilledContact.phone
            && keptContact.city == prefilledContact.city && keptContact.country == prefilledContact.country
            && keptContact.linkedin == prefilledContact.linkedin && keptContact.website == prefilledContact.website,
            "later contact suggestions never overwrite entered fields")
        let laterContactArabic = CVProfileSuggestions(text: """
            الاسم الكامل: ليلى مثال
            التعليم
            معهد الأنظمة الافتراضية
            معلومات التواصل
            البريد: layla@example.test
            الجوال: ٠٥٠ ١٢٣ ٤٥٦٧
            الموقع: الرياض، السعودية
            LinkedIn: linkedin.com/in/layla-example
            معرض الأعمال: https://example.com/portfolio/layla
            المراجع
            مرجعة افتراضية
            LinkedIn: https://www.linkedin.com/in/referee-example
            معرض الأعمال: https://example.com/jobs
            """, fingerprint: "later-contact-ar")
        check(laterContactArabic.values[.email] == "layla@example.test"
            && laterContactArabic.values[.phone] == "050 123 4567"
            && laterContactArabic.values[.city] == "الرياض" && laterContactArabic.values[.country] == "SA"
            && laterContactArabic.values[.linkedin] == "https://www.linkedin.com/in/layla-example"
            && laterContactArabic.values[.website] == "https://example.com/portfolio/layla",
            "Arabic later candidate contact section reads only explicit candidate fields")
        let noCandidateContact = CVProfileSuggestions(text: """
            Full name: Ava Example
            Education
            Fictional Systems Institute
            Experience
            Employer: Example Organization
            LinkedIn: https://www.linkedin.com/company/example-organization
            Website: https://example.com/jobs
            References
            LinkedIn: https://www.linkedin.com/in/bea-reviewer
            """, fingerprint: "no-candidate-contact")
        check(noCandidateContact.values[.linkedin] == nil && noCandidateContact.values[.website] == nil,
              "employer and referee links cannot become candidate suggestions without a contact section")
        let employerInContact = CVProfileSuggestions(text: """
            Full name: Ava Example
            Education
            Fictional Systems Institute
            Contact Details
            LinkedIn: https://www.linkedin.com/in/ava-example
            https://example.com/jobs
            Portfolio: https://example.com/careers
            Website: https://example.com/company
            References
            Website: https://example.com/portfolio/referee
            """, fingerprint: "employer-in-contact")
        check(employerInContact.values[.linkedin] == "https://www.linkedin.com/in/ava-example"
            && employerInContact.values[.website] == nil,
            "bare and job-path employer URLs, and a generic company website, are not inferred as a portfolio")
        let ambiguousContacts = CVProfileSuggestions(text: """
            Full name: Ava Example
            Education
            Fictional Systems Institute
            Contact Information
            LinkedIn: https://www.linkedin.com/in/ava-one
            LinkedIn: https://www.linkedin.com/in/ava-two
            Portfolio: https://example.com/portfolio/one
            Portfolio: https://example.com/portfolio/two
            """, fingerprint: "ambiguous-contact")
        check(ambiguousContacts.values[.linkedin] == nil && ambiguousContacts.values[.website] == nil,
              "conflicting later contact links remain unfilled")
        let arabic = CVProfileSuggestions(text: """
            الاسم الكامل: ليلى مثال
            المسمى المهني: مهندسة برمجيات
            المهارات التقنية:
            سويفت، تحليل البيانات
            الوظائف المستهدفة: مهندسة برمجيات، محللة نظم
            الدول المستهدفة: السعودية، الإمارات
            مستوى الخبرة: متوسط
            نمط العمل: عن بعد، هجين
            """, fingerprint: "arabic")
        check(arabic.values[.skills] == "سويفت, تحليل البيانات" && arabic.values[.targetCountries] == "SA, AE"
            && arabic.values[.experienceLevel] == "mid" && arabic.values[.workModes] == "hybrid, remote"
            && arabic.values[.headline] == "مهندسة برمجيات", "Arabic headings, lists and explicit preferences")
        let printedArabicHeader = CVProfileSuggestions(text: """
            |نورة المثال
            1
            نورة المثال
            مطوّرة برمجيات وذكاء اصطناعي تطبيقي
            | |جدة، المملكة العربية السعودية سعودي متاح للبدء فورًا
            noura@example.test | +966 501234567 | github.com/noura-example
            نبذة مهنية
            بنت نموذجًا تعليميًا خياليًا.
            المراجع
            ليلى المثال
            مهندسة نظم
            الرياض، المملكة العربية السعودية
            """, fingerprint: "fictional-printed-arabic-header")
        check(printedArabicHeader.values[.firstName] == "نورة"
            && printedArabicHeader.values[.lastName] == "المثال"
            && printedArabicHeader.values[.headline] == "مطوّرة برمجيات وذكاء اصطناعي تطبيقي"
            && printedArabicHeader.values[.city] == "جدة"
            && printedArabicHeader.values[.country] == "SA"
            && printedArabicHeader.values[.workModes] == nil
            && printedArabicHeader.values[.targetCountries] == nil,
            "Arabic printed name, diacritized role, separator-prefixed location and explicit country remain distinct from availability and references")
        let markedArabicName = CVProfileSuggestions(text: """
            |نورة المثال
            مطوّرة برمجيات
            | |الرياض، المملكة العربية السعودية سعودية متاحة للبدء فورًا
            noura@example.test
            نبذة مهنية
            بنت نموذجًا خياليًا.
            """, fingerprint: "fictional-marked-arabic-name")
        check(markedArabicName.values[.firstName] == "نورة"
            && markedArabicName.values[.lastName] == "المثال"
            && markedArabicName.values[.headline] == "مطوّرة برمجيات"
            && markedArabicName.values[.city] == "الرياض"
            && markedArabicName.values[.country] == "SA",
            "a separator-prefixed Arabic name and feminine nationality/availability still yield only the explicit profile fields")
        let ambiguousArabicLocation = CVProfileSuggestions(text: """
            نورة المثال
            مطوّرة برمجيات
            | |جدة، المملكة العربية السعودية تفاصيل غير معروفة
            noura@example.test
            """, fingerprint: "fictional-arabic-location-unknown-tail")
        check(ambiguousArabicLocation.values[.city] == nil && ambiguousArabicLocation.values[.country] == nil,
              "unknown prose after an Arabic country is not silently treated as a location")
        let arabicSections = CVProfileSuggestions(text: """
            منى مثال
            مديرة عمليات الرعاية | القطاع الصحي
            الرياض | ٠٥٠ ١٢٣ ٤٥٦٧ | testing@example.test
            الملخص المهني
            أدرت خدمات الرعاية في ثلاثة مواقع.
            المهارات الأساسية
            سلامة المرضى، الحوكمة السريرية،
            تخطيط القوى العاملة
            الخبرات المهنية
            مديرة العمليات | ٢٠٢١ - الآن
            • حسنت سرعة الإحالات.
            التعليم
            بكالوريوس التمريض | ٢٠١٤
            اللغات
            العربية، الإنجليزية
            معلومات إضافية
            مدربة جودة معتمدة.
            مبادرات مجتمعية:
            نظمت حملة توعية محلية.
            """, fingerprint: "synthetic-arabic-sections")
        check(arabicSections.sections.map(\.title) == ["", "الملخص المهني", "المهارات الأساسية", "الخبرات المهنية",
                                                        "التعليم", "اللغات", "معلومات إضافية", "مبادرات مجتمعية:"],
              "Arabic section headings keep their source wording and order")
        check(arabicSections.sections[0].text.contains("الرياض | ٠٥٠ ١٢٣ ٤٥٦٧ | testing@example.test")
            && arabicSections.sections[2].text == "سلامة المرضى، الحوكمة السريرية،\nتخطيط القوى العاملة"
            && arabicSections.sections[3].text.contains("٢٠٢١ - الآن\n• حسنت سرعة الإحالات.")
            && arabicSections.sections[7].text == "نظمت حملة توعية محلية.",
              "Arabic compact contact, wrapped skills, dates and bullets remain intact")
        let custom = CVProfileSuggestions(text: "Muna Example\nClinical Nurse | Healthcare\nCOMMUNITY HEALTH INITIATIVES:\nBuilt a local care program.\n\nOTHER PARTNERSHIPS\nLed volunteer teams.",
                                          fingerprint: "synthetic-custom")
        check(custom.sections.map(\.title) == ["", "COMMUNITY HEALTH INITIATIVES:", "OTHER PARTNERSHIPS"]
            && custom.sections[1].text == "Built a local care program."
            && custom.sections[2].text == "Led volunteer teams.",
              "unknown source headings are preserved without inventing profile claims")
        let missing = CVProfileSuggestions(text: "Curriculum Vitae\nSoftware Engineer\nExperience\nPreviously led a remote project abroad.", fingerprint: "missing")
        check(missing.values[.targetRoles] == nil && missing.values[.targetCountries] == nil && missing.values[.workModes] == nil
            && missing.values[.experienceLevel] == nil && missing.values[.firstName] == nil, "occupation and past work do not imply name, job goals or seniority")
        let realisticValue = CVProfileSuggestions(text: PDFDocument(data: realistic)!.page(at: 0)!.string!, fingerprint: "synthetic-realistic")
        check(realisticValue.values[.firstName] == "Ada" && realisticValue.values[.lastName] == "Example",
              "unlabeled three-word header yields given and email-corroborated family fields")
        check(realisticValue.values[.email] == "a.example@example.test"
              && realisticValue.values[.phone] == "+966 501234567"
              && realisticValue.values[.linkedin] == "https://www.linkedin.com/in/ada-noor-example",
              "corroborated name, compact contact line and bare LinkedIn are reviewable")
        check(realisticValue.values[.city] == "Riyadh" && realisticValue.values[.country] == "SA"
              && realisticValue.values.values.allSatisfy({ !$0.contains("bea.reviewer") && !$0.contains("509876543") }),
              "standalone city-country header is recognized and reference contacts are omitted")
        let compactEnglish = CVProfileSuggestions(text: "Muna Lab\nSoftware Engineer\nEmail: testing@example.test | Mobile: 050 123 4567 | Location: Riyadh, Saudi Arabia",
                                                  fingerprint: "compact-en")
        check(compactEnglish.values[.email] == "testing@example.test" && compactEnglish.values[.phone] == "050 123 4567"
              && compactEnglish.values[.city] == "Riyadh" && compactEnglish.values[.country] == "SA",
              "English labeled contact segments retain the phone and location")
        let compactArabic = CVProfileSuggestions(text: "منى مثال\nمهندسة برمجيات\nالموقع: الرياض، السعودية | الجوال: ٠٥٠ ١٢٣ ٤٥٦٧ | البريد: testing@example.test",
                                                 fingerprint: "compact-ar")
        check(compactArabic.values[.email] == "testing@example.test" && compactArabic.values[.phone] == "050 123 4567"
              && compactArabic.values[.city] == "الرياض" && compactArabic.values[.country] == "SA",
              "Arabic labeled contact segments retain the phone and location")
        check(CVProfileReader.hasCorruptArabicTextLayer("ﻣﲎ ﻣٮ#ﺎل\nﻣﻬٮ0ﺪﺳﺔ ٮ)ﺮﻣﺤ) ٮ(ﺎت"),
              "repeated Latin glyphs inside shaped Arabic words signal a damaged PDF text layer")
        check(!CVProfileReader.hasCorruptArabicTextLayer("ﻣﻨﻰ ﻣﺜﺎﻝ\nاﻟﻤﻮﻗﻊ: اﻟﺮﻳﺎﺽ | اﻟﺒﺮﻳﺪ: testing@example.test")
              && !CVProfileReader.hasCorruptArabicTextLayer("الموقع: الرياض | الجوال: ٠٥٠ ١٢٣ ٤٥٦٧ | البريد: testing@example.test")
              && !CVProfileReader.hasCorruptArabicTextLayer("ﻣﻨﻰ ﻣﺜﺎﻝ\nمهندسAبيانات")
              && !CVProfileReader.hasCorruptArabicTextLayer("ﻣﻨﻰ ﻣﺜﺎﻝ\nاﻟﺮﻳﺎﺽ/ﺟﺪة واﻟﺮﻳﺎﺽ/ﺟﺪة"),
              "valid shaped Arabic, bilingual contact details and one mixed token do not warn")
        let saudiBarePhone = CVProfileSuggestions(text: "Muna Lab\nSoftware Engineer\nRiyadh, Saudi Arabia\ntesting@example.test | 050 123 4567",
                                                  fingerprint: "saudi-bare")
        check(saudiBarePhone.values[.phone] == "050 123 4567" && saudiBarePhone.values[.city] == "Riyadh"
              && saudiBarePhone.values[.country] == "SA", "standalone Saudi mobile requires an identified Saudi applicant location")
        let foreignInvoice = CVProfileSuggestions(text: "Nom Exemple\nSoftware Engineer\nLocation: Paris, France\nInvoice ID: 0501234567",
                                                  fingerprint: "foreign-invoice")
        check(foreignInvoice.values[.city] == "Paris" && foreignInvoice.values[.country] == "FR"
              && foreignInvoice.values[.phone] == nil, "invoice identifier is not an applicant phone")
        let inlineInternational = CVProfileSuggestions(text: "Test Person\nSoftware Engineer\nParis, France\ntesting@example.test   +966 50 123 4567",
                                                       fingerprint: "inline-international")
        check(inlineInternational.values[.email] == "testing@example.test" && inlineInternational.values[.phone] == "+966 50 123 4567",
              "email and international phone on one segment remain readable")
        let glyphInternational = CVProfileSuggestions(text: "Test Person\nSoftware Engineer\nParis, France\n✉ testing@example.test   ☎ +966 50 123 4567",
                                                      fingerprint: "glyph-international")
        check(glyphInternational.values[.email] == "testing@example.test" && glyphInternational.values[.phone] == "+966 50 123 4567",
              "email and telephone glyphs remain readable")
        let telInternational = CVProfileSuggestions(text: "Test Person\nSoftware Engineer\nParis, France\nTel: +966 50 123 4567",
                                                    fingerprint: "tel-international")
        check(telInternational.values[.phone] == "+966 50 123 4567", "Tel label remains readable")
        let invoiceInternational = CVProfileSuggestions(text: "Test Person\nSoftware Engineer\nParis, France\nInvoice ID: +966 50 123 4567",
                                                        fingerprint: "invoice-international")
        check(invoiceInternational.values[.phone] == nil, "same shaped number in an invoice label stays omitted")
        let contactWithPrefix = CVProfileSuggestions(text: "Nom Exemple\nSoftware Engineer\nParis, France\nContact: +33 612345678",
                                                     fingerprint: "contact-plus")
        check(contactWithPrefix.values[.phone] == "+33 612345678", "explicit international contact remains supported")
        let foreignBarePhone = CVProfileSuggestions(text: "Nom Exemple\nSoftware Engineer\nParis, France\nexample@example.test | 050 123 4567",
                                                    fingerprint: "foreign-bare")
        check(foreignBarePhone.values[.phone] == nil, "unlabeled Saudi mobile is not inferred for a foreign applicant location")
        let conflictingCountries = CVProfileSuggestions(text: "Muna Lab\nSoftware Engineer\nParis, France\nCountry: Saudi Arabia | 050 123 4567",
                                                        fingerprint: "country-conflict")
        check(conflictingCountries.values[.city] == nil && conflictingCountries.values[.country] == nil
              && conflictingCountries.values[.phone] == nil,
              "conflicting residence evidence cannot prefill an inconsistent location or infer a domestic number")
        let uppercaseLocation = CVProfileSuggestions(text: "Nora Example\nSoftware Engineer\nRIYADH SAUDI ARABIA\nnora@example.test",
                                                     fingerprint: "uppercase-location")
        check(uppercaseLocation.values[.city] == "RIYADH" && uppercaseLocation.values[.country] == "SA",
              "uppercase locations before the work history remain valid")
        let ambiguousBarePhones = CVProfileSuggestions(text: "Muna Lab\nSoftware Engineer\nRiyadh, Saudi Arabia\n050 123 4567 | 059 123 4567",
                                                       fingerprint: "ambiguous-bare")
        check(ambiguousBarePhones.values[.phone] == nil, "distinct bare mobile candidates remain ambiguous")
        let ambiguousLabeledPhones = CVProfileSuggestions(text: "Muna Lab\nSoftware Engineer\nRiyadh, Saudi Arabia\nMobile: 050 123 4567 | Phone: 059 123 4567",
                                                          fingerprint: "ambiguous-labeled")
        check(ambiguousLabeledPhones.values[.phone] == nil, "conflicting labeled phone candidates remain ambiguous")
        let dateAndReference = CVProfileSuggestions(text: "Muna Lab\nSoftware Engineer\nRiyadh, Saudi Arabia\n05-12-2026-12\nReferences\n0501234567",
                                                    fingerprint: "date-reference")
        check(dateAndReference.values[.phone] == nil, "date-shaped and reference values are not applicant phones")
        var enteredCompact = PhoneApplicationProfile()
        enteredCompact.phone = "+971 501234567"; enteredCompact.city = "Dubai"; enteredCompact.country = "AE"
        let preservedCompact = compactEnglish.applying(Set(CVProfileSuggestions.Field.allCases), to: enteredCompact)
        check(preservedCompact.phone == enteredCompact.phone && preservedCompact.city == enteredCompact.city
              && preservedCompact.country == enteredCompact.country, "CV contact suggestions preserve entered phone and location")
        enteredCompact.country = ""; enteredCompact.city = "Jeddah"
        let filledCountry = compactEnglish.applying([.city, .country], to: enteredCompact)
        check(filledCountry.city == "Jeddah" && filledCountry.country == "SA",
              "autofill fills the country while preserving the manually entered city")
        enteredCompact.country = "FR"; enteredCompact.city = ""
        check(!compactEnglish.availableFields(in: enteredCompact).contains(.city),
              "autofill does not pair a PDF city with a different saved country")
        enteredCompact.country = " sa "
        check(compactEnglish.availableFields(in: enteredCompact).contains(.city),
              "autofill fills a missing city when the saved country matches")
        let targetSentence = CVProfileSuggestions(text: "Target jobs in Riyadh, Saudi Arabia (UTC+3) · Preferred location\nContact: a.example@example.test",
                                                  fingerprint: "synthetic-negative")
        check(targetSentence.values[.city] == nil && targetSentence.values[.country] == nil,
              "target-jobs sentence is not a current city")
        var kept = initial
        kept.email = "my-entered@example.test"; kept.city = "Jeddah"
        let applied = first.applying(Set(CVProfileSuggestions.Field.allCases), to: kept)
        check(applied.email == kept.email && applied.city == kept.city, "existing entries never overwritten")
        check(applied.firstName == "Ada" && applied.resumeSHA256 == kept.resumeSHA256 && applied.resumeData == a,
              "review fills empty fields and preserves exact CV bytes")
        var metadataOnly = PhoneApplicationProfile()
        metadataOnly.adoptResumeMetadata(from: initial)
        check(metadataOnly.resumeData == nil && metadataOnly.resumeName == "A.pdf"
              && metadataOnly.resumeSHA256 == initial.resumeSHA256,
              "a saved cloud CV exposes metadata only and must be reselected for local reading")
        let noDetails = textPDF("Synthetic document with no explicit profile fields or contact details")
        var retained = initial
        try retained.selectResume(noDetails, filename: "No-details.pdf")
        if case .suggestions(let value, scanned: false) = CVProfileReader.read(noDetails, fingerprint: retained.resumeSHA256!) {
            check(value.values.isEmpty && value.sections == [CVProfileSection(title: "", text: "Synthetic document with no explicit profile fields or contact details")]
                  && retained.resumeData == noDetails,
                  "readable unclassified content remains available without invented profile fields")
        } else { preconditionFailure("readable unclassified text must remain available as a section") }

        var gate = CVReviewGate()
        let pendingA = gate.next()
        check(gate.accepts(pendingA, expectedFingerprint: initial.resumeSHA256!, profile: initial), "current read")
        // File-picker cancellation neither changes the selected CV nor invalidates its review.
        check(gate.accepts(pendingA, expectedFingerprint: initial.resumeSHA256!, profile: initial), "cancel keeps earlier result")
        try initial.selectResume(b, filename: "B.pdf")
        let pendingB = gate.next()
        check(!gate.accepts(pendingA, expectedFingerprint: first.fingerprint, profile: initial), "replacement rejects old read")
        check(gate.accepts(pendingB, expectedFingerprint: initial.resumeSHA256!, profile: initial), "new read accepted")
        _ = gate.next()
        check(!gate.accepts(pendingB, expectedFingerprint: initial.resumeSHA256!, profile: initial), "dismiss/reset rejects late completion")

        let ambiguous = CVProfileSuggestions(text: "Email: one@example.test\nEmail: two@example.test\nName: Ada Example\nName: Bea Example", fingerprint: "test")
        check(ambiguous.values[.email] == nil && ambiguous.values[.firstName] == nil, "ambiguous identity omitted")

        let scan = scanPDF(["Email: scan@example.test", "Phone: +966 501234567"])
        check((PDFDocument(data: scan)?.page(at: 0)?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              "scan fixture has no PDF text layer")
        let recognition = VNRecognizeTextRequest(); recognition.recognitionLevel = .accurate
        let supported = try recognition.supportedRecognitionLanguages()
        check(supported.contains { $0.hasPrefix("en") }, "English OCR language advertised")
        switch CVProfileReader.read(scan, fingerprint: "synthetic-scan") {
        case .suggestions(let value, scanned: true):
            check(value.values[.email] == "scan@example.test", "Vision extracted scan email on-device")
        default: preconditionFailure("scan-only PDF did not reach Vision review")
        }
        check(supported.contains { $0.hasPrefix("ar") }, "Arabic OCR language advertised")
        let arabicScan = scanPDF(["المدينة: الرياض", "البريد: arabic@example.test"])
        switch CVProfileReader.read(arabicScan, fingerprint: "synthetic-arabic-scan") {
        case .suggestions(let value, scanned: true):
            check(value.values[.city] == "الرياض", "Vision extracted Arabic city label on-device")
        default: preconditionFailure("Arabic scan-only PDF did not reach Vision review")
        }
        print("CV PDF text, on-device scan, language support, replacement, cancel, stale and existing-field checks passed")
    }

    private static func checkPublicLinksAfterInlineSkills() {
        let printed = textPDF("Full name: Ada Example\nEmail: ada@example.test\nPhone: +966 501234567\nCity: Riyadh\nProfessional headline: Software Engineer\nSkills: Swift, PDFKit\nhttps://www.linkedin.com/in/ada-example\nhttps://example.com/portfolio")
        guard case .suggestions(let value, scanned: false) = CVProfileReader.read(printed, fingerprint: "fictional-inline-skills-links") else {
            preconditionFailure("The text PDF should yield candidate suggestions")
        }
        check(value.values[.linkedin] == "https://www.linkedin.com/in/ada-example"
            && value.values[.website] == "https://example.com/portfolio",
              "Adjacent candidate links after inline Skills survive PDF text extraction")
        let body = CVProfileSuggestions(text: """
            Full name: Ada Example
            Email: ada@example.test
            Skills: Swift
            https://www.linkedin.com/in/ada-example
            https://example.com/portfolio
            Summary    Worked for Example Group.
            https://www.linkedin.com/in/referee-example
            https://example.com/company
            """, fingerprint: "fictional-skill-link-boundary")
        check(body.values[.linkedin] == value.values[.linkedin] && body.values[.website] == value.values[.website],
              "Body links after Summary cannot replace the candidate links")
        let resource = CVProfileSuggestions(text: "Full name: Ada Example\nEmail: ada@example.test\nSkills: Swift\nhttps://example.com/portfolio",
                                            fingerprint: "fictional-skill-resource")
        check(resource.values[.website] == nil, "A lone skill resource is not a candidate website")
        print("PASS candidate links after inline Skills and body boundary")
    }

    private static func checkImagePages() {
        let two = tiffPages([
            ["Full name: Ada Example", "Email: ada@example.test"],
            ["Professional headline: Software Engineer", "City: Riyadh"]
        ])
        check(CGImageSourceGetCount(CGImageSourceCreateWithData(two as CFData, nil)!) == 2,
              "The fictional TIFF has two actual image frames")
        var visited = 0
        let scanned = CVProfileReader.photoText(two) { _ in
            visited += 1
            return visited == 1 ? "Full name: Ada Example\nEmail: ada@example.test"
                : "Professional headline: Software Engineer\nCity: Riyadh"
        }!
        let profile = CVProfileReader.jobSearchProfile(from: CVProfileSuggestions(text: scanned.text, fingerprint: "two-frame-tiff"))
        check(visited == 2 && profile.headline == "Software Engineer" && profile.city == "Riyadh" && !scanned.isPartial,
              "Both TIFF frames are decoded in order and the second page can supply the role")
        var failedVisits = 0
        let recovered = CVProfileReader.photoText(two) { _ in
            failedVisits += 1
            return failedVisits == 1 ? nil : "Professional headline: Software Engineer"
        }
        check(failedVisits == 2 && recovered?.isPartial == true
            && recovered?.text.contains("Software Engineer") == true,
              "A failed first frame does not hide a later title and keeps a partial warning")
        let one = tiffPages([["Professional headline: Accountant", "City: Jeddah"]])
        let single = CVProfileReader.photoText(one) { _ in "Professional headline: Accountant\nCity: Jeddah" }
        check(single?.text.contains("Accountant") == true && single?.isPartial == false,
              "A single image frame still reads fully")
        check(CVProfileReader.photoText(Data(), recognize: { _ in "Accountant" }) == nil,
              "Invalid image bytes fail without a profile")
        let oversizedText = CVProfileReader.photoText(one) { _ in String(repeating: "A", count: 5_000) }
        check(oversizedText?.isPartial == true && oversizedText?.text.count == CVProfileReader.maximumOCRCharactersPerPage,
              "Recognized text stays within the existing per-page character bound")
        let capped = tiffPages([["Professional headline: Software Engineer"]]
            + Array(repeating: [], count: 11) + [["Professional headline: Accountant"]])
        check(capped.count <= MobileApplicationPolicy.maximumSearchCVBytes, "The 13-page TIFF fits the import byte limit")
        var cappedVisits = 0
        let limited = CVProfileReader.photoText(capped) { _ in
            cappedVisits += 1
            return cappedVisits == 1 ? "Professional headline: Software Engineer" : "Blank page"
        }
        check(cappedVisits == 12 && limited?.isPartial == true && limited?.text.contains("Software Engineer") == true
            && limited?.text.contains("Accountant") == false,
              "A 13-page image decodes at most 12 frames and marks partial coverage")
        print("PASS real TIFF frame traversal, single frame, invalid image, and 12-page cap")
    }
}
