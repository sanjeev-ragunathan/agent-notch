import Foundation

/// Claude's messages are Markdown. The panel shows a short preview, so block syntax
/// (headings, lists, quotes, fences, tables, rules) is flattened into plain lines and
/// inline syntax (bold, italics, `code`, links) is rendered.
enum MarkdownPreview {
    static func attributed(_ text: String) -> AttributedString {
        let flat = flatten(text)
        let opts = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace,
                                                           failurePolicy: .returnPartiallyParsedIfPossible)
        return (try? AttributedString(markdown: flat, options: opts)) ?? AttributedString(flat)
    }

    /// The same preview as plain text (tooltips, one-line rows).
    static func plain(_ text: String) -> String {
        String(attributed(text).characters)
    }

    static func flatten(_ text: String) -> String {
        var out: [String] = []
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") || line.hasPrefix("~~~") { continue }               // code fences
            if line.range(of: #"^([-*_]\s*){3,}$"#, options: .regularExpression) != nil { continue } // rules
            if line.range(of: #"^\|?\s*:?-{3,}"#, options: .regularExpression) != nil { continue }   // table divider
            if let r = line.range(of: #"^#{1,6}\s+"#, options: .regularExpression) {      // headings
                line = "**" + line[r.upperBound...] + "**"
            }
            while line.hasPrefix(">") { line = String(line.dropFirst()).trimmingCharacters(in: .whitespaces) } // quotes
            if let r = line.range(of: #"^[-*+]\s+(\[[ xX]\]\s+)?"#, options: .regularExpression) { // bullets / tasks
                line = "• " + line[r.upperBound...]
            }
            if line.hasPrefix("|") && line.hasSuffix("|") {                               // table rows
                line = line.trimmingCharacters(in: CharacterSet(charactersIn: "|"))
                    .components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " · ")
            }
            if line.isEmpty, out.last?.isEmpty ?? true { continue }                       // collapse blank lines
            out.append(line)
        }
        while out.last?.isEmpty == true { out.removeLast() }
        return out.joined(separator: "\n")
    }
}
