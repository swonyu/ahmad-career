import Foundation

@main
struct OfficialReceiptCopyCheck {
    static func main() {
        let serverFields: Set<String> = ["name", "email", "resume", "phone", "urls", "comments", "consentStore", "consentMarketing"]
        guard Set(OfficialReceiptCopy.fieldLabels.keys) == serverFields else {
            fputs("FAIL supported server fields\n", stderr)
            exit(1)
        }
        let question = "Will this role require visa sponsorship?"
        let english = [
            "Name": "Name",
            "Professional links": "Professional links",
            "Employer data-processing consent": "Employer data-processing consent",
            "Future contact permission": "Future contact permission",
            OfficialReceiptCopy.requirementTemplate: "This employer requires: {0}. Review those fields before submitting.",
        ]
        let arabic = [
            "Name": "الاسم",
            "Professional links": "الروابط المهنية",
            "Employer data-processing consent": "الموافقة على معالجة جهة العمل للبيانات",
            "Future contact permission": "الإذن بالتواصل مستقبلًا",
            OfficialReceiptCopy.requirementTemplate: "تطلب جهة العمل: {0}. راجع هذه الحقول قبل الإرسال.",
        ]
        func translate(_ catalog: [String: String]) -> (String) -> String {{ catalog[$0] ?? $0 }}
        func format(_ catalog: [String: String]) -> (String, [String]) -> String {{ key, args in
            args.enumerated().reduce(catalog[key] ?? key) { text, item in
                text.replacingOccurrences(of: "{\(item.offset)}", with: item.element)
            }
        }}
        func fail(_ message: String) -> Never {
            fputs("FAIL \(message)\n", stderr)
            exit(1)
        }

        let reason = "This employer requires: name, urls, consentStore, consentMarketing. Review those fields before submitting."
        let shown = OfficialReceiptCopy.display(reason, arabic: false, translate: translate(english), format: format(english), fallback: { $0 })
        if shown != "This employer requires: Name, Professional links, Employer data-processing consent, Future contact permission. Review those fields before submitting." {
            fail("english mapping")
        }
        if shown.contains("consentStore") || shown.contains("consentMarketing") || shown.contains("\u{2068}") {
            fail("english boundaries")
        }

        let arabicReason = "This employer requires: name, urls, consentMarketing. Review those fields before submitting."
        let arabicShown = OfficialReceiptCopy.display(arabicReason, arabic: true, translate: translate(arabic), format: format(arabic), fallback: { $0 })
        if arabicShown != "تطلب جهة العمل: الاسم، الروابط المهنية، الإذن بالتواصل مستقبلًا. راجع هذه الحقول قبل الإرسال." {
            fail("arabic mapping")
        }
        let mimicked = "This employer requires: \(question). Review those fields before submitting."
        if OfficialReceiptCopy.requirementInsertion(mimicked, arabic: true, translate: translate(arabic)) != nil ||
            OfficialReceiptCopy.display(mimicked, arabic: true, translate: translate(arabic), format: format(arabic), fallback: { "translated unknown: \($0)" }) != mimicked {
            fail("employer text that mimics official copy")
        }

        let choices = "This employer requires: comments, consentStore, consentMarketing. Review those fields before submitting."
        if OfficialReceiptCopy.requiredApplicationChoices(choices) != ["comments", "consentStore", "consentMarketing"]
            || !OfficialReceiptCopy.requiredApplicationChoices(reason).isEmpty
            || !OfficialReceiptCopy.requiredApplicationChoices(mimicked).isEmpty {
            fail("only known review choices can be completed in the review editor")
        }

        let profile = "This employer requires: phone, consentMarketing, urls. Review those fields before submitting."
        if OfficialReceiptCopy.requiredProfileFields(profile) != ["phone", "urls"]
            || !OfficialReceiptCopy.requiredProfileFields(choices).isEmpty
            || !OfficialReceiptCopy.requiredProfileFields(mimicked).isEmpty {
            fail("only supported profile fields can open the application profile")
        }

        let lease = "The dispatch lease expired without a durable provider result. No automatic resend occurred."
        if OfficialReceiptCopy.requirementInsertion(lease, arabic: false, translate: translate(english)) != nil {
            fail("lease is not a requirements sentence")
        }
        if OfficialReceiptCopy.display(lease, arabic: true, translate: translate(arabic), format: format(arabic), fallback: { $0 }) != lease {
            fail("lease fallback")
        }
        if OfficialReceiptCopy.display(question, arabic: true, translate: translate(arabic), format: format(arabic), fallback: { $0 }) != question {
            fail("employer text")
        }
        if OfficialReceiptCopy.display("false", arabic: true, translate: translate(arabic), format: format(arabic), fallback: { $0 }) != "false" {
            fail("stored value")
        }
        print("official receipt copy: en/ar token mapping ok")
    }
}
