import AppKit
import Foundation
import PDFKit

// Run with the production MobileApplicationClient.swift and CVProfileReader.swift.
// All PDF bytes are generated in memory from fictional CV text; no CV is loaded from disk.
@main
struct CVProfileReaderNestedRasterCheck {
    static var failures: [String] = []

    static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() { failures.append(message); print("FAIL: \(message)") }
    }

    static func stream(_ bytes: Data, dictionary: String = "") -> Data {
        var result = Data("<< \(dictionary) /Length \(bytes.count) >>\nstream\n".utf8)
        result.append(bytes)
        result.append(Data("\nendstream".utf8))
        return result
    }

    static func scannedRole() -> Data {
        let width = 1200, height = 400
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        ("Target roles: Software Engineer" as NSString).draw(at: NSPoint(x: 40, y: 250),
            withAttributes: [.font: NSFont.systemFont(ofSize: 52), .foregroundColor: NSColor.black])
        NSGraphicsContext.restoreGraphicsState()
        return Data(bytes: context.data!, count: width * height)
    }

    // A Form is a reusable PDF drawing, not an HTML/application form.
    // Its raster CV section has no selectable text, while the page header does.
    static func pdf(formDepth: Int, image: Data?, cycle: Bool = false) -> Data {
        let header = """
        BT /F1 18 Tf
        1 0 0 1 40 740 Tm (Full name: Ada Example) Tj
        1 0 0 1 40 710 Tm (Email: ada@example.test) Tj
        1 0 0 1 40 680 Tm (City: Riyadh) Tj
        ET
        """
        let draw = image == nil ? "" : "\nq 0.44 0 0 0.44 40 400 cm /CV Do Q"
        var objects: [Data] = [
            Data("<< /Type /Catalog /Pages 2 0 R >>".utf8),
            Data("<< /Type /Pages /Kids [3 0 R] /Count 1 >>".utf8),
            Data("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 5 0 R >> /XObject << /CV 6 0 R >> >> /Contents 4 0 R >>".utf8),
            stream(Data((header + draw).utf8)),
            Data("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>".utf8)
        ]
        if cycle {
            objects.append(stream(Data(), dictionary:
                "/Type /XObject /Subtype /Form /BBox [0 0 1200 400] /Resources << /XObject << /Self 6 0 R >> >>"))
        } else {
            for index in 0..<formDepth {
                let child = 7 + index
                objects.append(stream(Data("/Child Do".utf8), dictionary:
                    "/Type /XObject /Subtype /Form /BBox [0 0 1200 400] /Resources << /XObject << /Child \(child) 0 R >> >>"))
            }
            if let image {
                // PDF image coordinates are a unit square; the innermost Form scales it.
                let imageObject = 7 + formDepth
                objects.append(stream(Data("q 1200 0 0 400 0 0 cm /Scan Do Q".utf8), dictionary:
                    "/Type /XObject /Subtype /Form /BBox [0 0 1200 400] /Resources << /XObject << /Scan \(imageObject) 0 R >> >>"))
                objects.append(stream(image, dictionary:
                    "/Type /XObject /Subtype /Image /Width 1200 /Height 400 /ColorSpace /DeviceGray /BitsPerComponent 8"))
            } else {
                objects.append(stream(Data(), dictionary: "/Type /XObject /Subtype /Form /BBox [0 0 1200 400] /Resources << >>"))
            }
        }
        var bytes = Data("%PDF-1.4\n".utf8), offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(bytes.count)
            bytes.append(Data("\(index + 1) 0 obj\n".utf8))
            bytes.append(object)
            bytes.append(Data("\nendobj\n".utf8))
        }
        let xref = bytes.count
        bytes.append(Data("xref\n0 \(objects.count + 1)\n0000000000 65535 f \n".utf8))
        for offset in offsets { bytes.append(Data(String(format: "%010d 00000 n \n", offset).utf8)) }
        bytes.append(Data("trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n".utf8))
        return bytes
    }

    static func main() async throws {
        let image = scannedRole()
        let nested = pdf(formDepth: 2, image: image)
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--emit-file" {
            try nested.write(to: URL(fileURLWithPath: CommandLine.arguments[2]), options: .withoutOverwriting)
            return
        }
        guard let page = PDFDocument(data: nested)?.page(at: 0), let selectable = page.string else {
            fatalError("The fictional PDF must be readable by PDFKit")
        }
        check(selectable.contains("ada@example.test")
            && selectable.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count > 20,
            "fictional header has enough selectable letters to bypass sparse-text OCR")
        check(!selectable.contains("Software Engineer"), "job title exists only in the nested raster")
        let result = CVProfileReader.inspect(nested, fingerprint: "fictional-nested-raster")
        check(result.coverage.pagesInspected == 1 && result.coverage.ocrPages == 1
            && !result.coverage.isPartial, "nested raster receives one OCR pass with complete coverage")
        if case .suggestions(let value, let scanned) = result.outcome {
            check(scanned && value.values[.targetRoles] == "Software Engineer",
                "nested raster contributes its visible target role")
            check(value.values[.email] == "ada@example.test" && value.values[.city] == "Riyadh",
                "selectable contact and location survive OCR supplementation")
        } else {
            check(false, "mixed nested-raster PDF produces suggestions")
        }
        let profile = await CVProfileReader.jobSearchProfile(nested,
            locale: Locale(identifier: "en_SA"), useAppleIntelligence: false)
        check(profile.targetRoles == "Software Engineer", "actual search-profile entry point receives the recovered role")
        check(profile.firstName.isEmpty && profile.lastName.isEmpty && profile.email.isEmpty
            && profile.phone.isEmpty, "search profile does not include contact identity")

        for (label, fixture) in [
            ("empty Form resources", pdf(formDepth: 2, image: nil)),
            ("cyclic Form resource", pdf(formDepth: 0, image: nil, cycle: true))
        ] {
            let read = CVProfileReader.inspect(fixture, fingerprint: label)
            check(read.coverage.ocrPages == 0 && !read.coverage.isPartial,
                "\(label) terminates without unnecessary OCR")
            if case .suggestions(let value, scanned: false) = read.outcome {
                check(value.values[.email] == "ada@example.test" && value.values[.targetRoles] == nil,
                    "\(label) preserves header without inventing a role")
            } else { check(false, "\(label) preserves readable suggestions") }
        }
        let deep = CVProfileReader.inspect(pdf(formDepth: 300, image: nil), fingerprint: "deep-resource-graph")
        check(deep.coverage.ocrPages == 1 && !deep.coverage.isPartial,
            "resource inspection budget falls back to one bounded OCR pass")
        if case .suggestions(let value, scanned: false) = deep.outcome {
            check(value.values[.email] == "ada@example.test" && value.values[.targetRoles] == nil,
                "budget fallback preserves selectable text without inventing a role")
        } else { check(false, "budget fallback retains readable suggestions") }

        if failures.isEmpty {
            print("PASS: nested PDF raster recovery, search profile, empty, cyclic and bounded Form resources")
        } else {
            print("FAILED: \(failures.count) nested-raster checks")
            exit(1)
        }
    }
}
