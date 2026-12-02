import Foundation

/// Display-only wording for the server's fixed requirements sentence.
/// Stored consent values, review state, and employer-authored text stay unchanged.
enum OfficialReceiptCopy {
    static let requirementPrefix = "This employer requires: "
    static let requirementSuffix = ". Review those fields before submitting."
    static let requirementTemplate = "This employer requires: {0}. Review those fields before submitting."
    static let fieldLabels = [
        "name": "Name",
        "email": "Email",
        "resume": "CV",
        "phone": "Phone",
        "urls": "Professional links",
        "comments": "Additional information",
        "consentStore": "Employer data-processing consent",
        "consentMarketing": "Future contact permission",
    ]

    static func display(
        _ text: String,
        arabic: Bool,
        translate: (String) -> String,
        format: (String, [String]) -> String,
        fallback: (String) -> String
    ) -> String {
        guard let insertion = requirementInsertion(text, arabic: arabic, translate: translate) else {
            return text.hasPrefix(requirementPrefix) && text.hasSuffix(requirementSuffix) ? text : fallback(text)
        }
        return format(requirementTemplate, [insertion])
    }

    static func requirementInsertion(_ reason: String, arabic: Bool, translate: (String) -> String) -> String? {
        guard reason.hasPrefix(requirementPrefix), reason.hasSuffix(requirementSuffix),
              reason.count > requirementPrefix.count + requirementSuffix.count else { return nil }
        let start = reason.index(reason.startIndex, offsetBy: requirementPrefix.count)
        let end = reason.index(reason.endIndex, offsetBy: -requirementSuffix.count)
        let fields = String(reason[start..<end]).components(separatedBy: ", ")
        guard !fields.isEmpty, fields.allSatisfy({ fieldLabels[$0] != nil }) else { return nil }
        return fields.map { translate(fieldLabels[$0]!) }.joined(separator: arabic ? "، " : ", ")
    }
}
