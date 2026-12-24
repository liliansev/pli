import Foundation

public func escapeHtml(_ value: String) -> String {
    value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
}

private let links = Pattern(#"\bhttps?://[^\s<>"']+[^\s<>"'.,;:!?)\]}]"#)
private let bold = Pattern(#"(^|[\s(])\*(?=\S)([^*\n]+?)(?<=\S)\*(?=$|[\s).,;:!?])"#)
private let italic = Pattern(#"(^|[\s(])_(?=\S)([^_\n]+?)(?<=\S)_(?=$|[\s).,;:!?])"#)
private let strike = Pattern(#"(^|[\s(])~(?=\S)([^~\n]+?)(?<=\S)~(?=$|[\s).,;:!?])"#)

/// Saisie façon messagerie (*gras*, _italique_, ~barré~, liens) vers le HTML envoyé.
public func chatToHtml(_ text: String) -> String {
    func emphasis(_ chunk: Substring) -> String {
        strike.replace(italic.replace(bold.replace(escapeHtml(String(chunk)), "$1<b>$2</b>"), "$1<i>$2</i>"), "$1<s>$2</s>")
    }
    var out = ""
    var at = text.startIndex
    for match in links.matches(text) {
        out += emphasis(text[at..<match.range.lowerBound])
        let href = escapeHtml(match[0])
        out += "<a href=\"\(href)\">\(href)</a>"
        at = match.range.upperBound
    }
    out += emphasis(text[at...])
    return out.replacingOccurrences(of: "\n", with: "<br>")
}

private let prefix = Pattern(#"^(\s*(re|ré|fwd?|tr|aw|sv)\s*(\[\d+\])?\s*:\s*)+"#, .caseInsensitive)
public func stripSubjectPrefix(_ subject: String) -> String { prefix.replace(subject).trimmed }

public func subjectOf(_ thread: ThreadSummary) -> String {
    let subject = stripSubjectPrefix(thread.messages.last?.subject ?? "")
    return subject.isEmpty ? "Sans objet" : subject
}

public func displayName(_ address: Address) -> String {
    address.name.isEmpty ? String(address.email.split(separator: "@").first ?? "?") : address.name
}
public func firstName(_ address: Address) -> String { String(displayName(address).split(separator: " ").first ?? "?") }

private let wordBreaks = Pattern(#"[\s._-]+"#)
public func initials(_ address: Address) -> String {
    let parts = wordBreaks.replace(displayName(address), " ").split(separator: " ").filter { $0.contains { $0.isLetter || $0.isNumber } }
    guard let first = parts.first?.first else { return "?" }
    guard parts.count > 1, let last = parts.last?.first else { return String(first).uppercased() }
    return "\(first)\(last)".uppercased()
}

public func formatAddress(_ address: Address) -> String {
    guard !address.name.isEmpty else { return address.email }
    let name = address.name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    return "\"\(name)\" <\(address.email)>"
}

public func formatSize(_ bytes: Int) -> String {
    if bytes < 1024 { return "\(bytes) o" }
    if bytes < 1024 * 1024 { return "\(Int((Double(bytes) / 1024).rounded())) Ko" }
    return (Double(bytes) / 1024 / 1024).formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "fr_FR"))) + " Mo"
}

private let emailShape = Pattern(#"^[^\s@<>"(),:;\[\]\\]+@[^\s@<>"(),:;\[\]\\.]+(\.[^\s@<>"(),:;\[\]\\.]+)+$"#)
public func isEmail(_ value: String) -> Bool { emailShape.test(value) }

private let typedAddress = Pattern(#"^"?([^"<]*)"?\s*<([^>]+)>$"#)
/// « Nom <adresse> », adresse seule, ou plusieurs collées d'un coup.
public func readTypedAddresses(_ text: String) -> (valid: [Address], rest: String) {
    var valid: [Address] = []
    var rest: [String] = []
    for part in text.unixLines.split(whereSeparator: { ",;\n".contains($0) }).map({ String($0).trimmed }) where !part.isEmpty {
        let match = typedAddress.first(part)
        let address = Address(name: match?[1].trimmed ?? "", email: (match?[2] ?? part).trimmed.lowercased())
        if isEmail(address.email) { valid.append(address) } else { rest.append(part) }
    }
    return (valid, rest.joined(separator: ", "))
}

/// « 1 brouillon », « 3 brouillons ».
public func plural(_ count: Int, _ one: String, _ many: String? = nil) -> String { "\(count) \(count > 1 ? (many ?? one + "s") : one)" }
