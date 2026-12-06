import Foundation

/// Exercises the exact production initial helper on the macOS host.
/// Fixtures are fictional names, not live jobs or verified employers.
@main struct EmployerRecognitionCheck {
    static func main() {
        let fixtures: [(String, String, String?)] = [
            ("english", "Example Digital", "E"),
            ("mixed-script", "شركة Example", "ش"),
            ("arabic-hamza", "أفق مثال", "أ"),
            ("arabic-combining-mark", "مُؤسسة مثال", "مُ"),
            ("leading-standalone-mark", "\u{064F}شركة مثال", "ش"),
            ("standalone-mark-only", "\u{064F}", nil),
            ("leading-punctuation", "  «Example Lab»", "E"),
            ("leading-bidi-controls", "\u{2067}\u{200F}Example\u{2069}", "E"),
            ("latin-combining-mark", "e\u{0301}quipe example", "e\u{0301}"),
            ("arabic-decimal", "٣ مثال", "٣"),
            ("latin-decimal", "3 Example", "3"),
            ("no-uppercase-expansion", "ßeta example", "ß"),
            ("leading-emoji", "🚀 Example", "E"),
            ("empty", "", nil),
            ("whitespace-and-controls", " \n\t\u{2067}\u{2069}", nil),
            ("punctuation-only", "«» · —", nil),
            ("leading-tatweel", "ـشركة مثال", "ش"),
            ("tatweel-only", "ــ", nil),
            ("emoji-only", "🚀", nil)
        ]
        var failures = 0
        for (name, company, expected) in fixtures {
            let actual = NativeEmployerInitial.glyph(for: company)
            if actual != expected || (actual != nil && actual!.count != 1) {
                failures += 1
                print("FAIL \(name): expected \(String(reflecting: expected)), received \(String(reflecting: actual))")
            } else {
                print("PASS \(name)")
            }
        }
        print("RESULT employer-recognition fixtures=\(fixtures.count) passed=\(fixtures.count - failures) failed=\(failures)")
        exit(failures == 0 ? 0 : 1)
    }
}
