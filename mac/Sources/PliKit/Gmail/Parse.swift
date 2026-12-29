import Foundation

private let named = Pattern(#"^\s*(.*?)\s*<([^<>]+)>\s*$"#, .dotMatchesLineSeparators)
private let outerQuotes = Pattern(#"^"|"$"#)
private let comment = Pattern(#"\s*\(([^()]*)\)"#)
private let groupEdges = Pattern(#"^[^@":]*:|\s*;\s*$"#)
private let escaped = Pattern(#"\\(.)"#)

private let entity = Pattern(#"&#(\d+);"#)
/// Les newsletters remplissent l'aperçu de caractères invisibles.
private let invisible = Pattern("[\u{034f}\u{00ad}\u{200b}-\u{200f}\u{2060}\u{feff}\u{2007}]+")
private let blank = Pattern(#"\s+"#)
private let quoteHeader = Pattern(#"\s+(?:Le|On)\s.{0,24}\d{1,2}.{0,16}\d{4}.{0,140}?(?:a écrit|wrote)\s?(?::.*)?$"#)
/// Gmail coupe l'aperçu vers 200 caractères, parfois au milieu de l'en-tête de citation.
private let cutQuoteHeader = Pattern(#"\s+(?:Le|On)\s(?:lun|mar|mer|jeu|ven|sam|dim|Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*[.,]*\s[^!?]{0,30}\d{4}(?:\sà|\sat|,)\s\d{1,2}:\d{2}[^!?]*$"#)
/// Même chose pour Outlook : « De : … Envoyé : … », sauf dans un message transféré.
private let outlookHeader = Pattern(#"(?<!-)\s+(?:De|From)\s?:\s.{0,160}?(?:Envoyé|Sent|Date)\s?:.*$"#)
/// Gmail colle la signature au texte : dans mes propres messages, elle n'apprend rien.
private let snippetSignature = Pattern(#"\s*(^|\s)-- .*$"#)
private let robot = Pattern(#"^(no-?reply|ne-?pas-?repondre|do-?not-?reply|notifications?|newsletter|news|mailer-daemon|bounce|alerts?|updates?)([+._-].*)?@"#, .caseInsensitive)
private let precedence = Pattern("bulk|list|junk", .caseInsensitive)
private let charsetName = Pattern(#"charset="?([^";\s]+)"#, .caseInsensitive)
private let target = Pattern("<([^>]+)>")
private let attached = Pattern("^attachment", .caseInsensitive)

enum Parse {
    static let metaHeaders = ["From", "To", "Cc", "Subject", "Date", "List-Id", "List-Unsubscribe", "Precedence", "Auto-Submitted"]
    static let reactionType = "text/vnd.google.email-reaction+json"

    /// Découpe « "Doe, Jane" <jane@x.fr>, bob@y.fr » sans casser les virgules entre guillemets.
    static func addresses(_ value: String) -> [Address] {
        var chunks: [String] = []
        var current = ""
        var (quoted, angle, skip) = (false, false, false)
        for char in value {
            if skip { current.append(char); skip = false; continue }
            if char == "\\", quoted { skip = true; current.append(char); continue }
            if char == "\"" { quoted.toggle() } else if char == "<", !quoted { angle = true } else if char == ">", !quoted { angle = false }
            if char == ",", !quoted, !angle { chunks.append(current); current = "" } else { current.append(char) }
        }
        chunks.append(current)
        return chunks.compactMap { chunk in
            let match = named.first(chunk)
            // Sans « <…> », le nom peut suivre entre parenthèses, et l'adresse faire partie d'un groupe : « Équipe: a@b.fr, c@d.fr; ».
            let bare = match == nil ? groupEdges.replace(comment.replace(chunk)) : ""
            let email = (match?[2] ?? bare).trimmed.lowercased()
            guard email.contains("@") else { return nil }
            let name = escaped.replace(outerQuotes.replace(match?[1] ?? comment.first(chunk)?[1] ?? ""), "$1").trimmed
            return Address(name: name.lowercased() == email ? "" : name, email: email)
        }
    }

    private static func decodeEntities(_ value: String) -> String {
        // « & » d'abord : certains envois codent leur texte deux fois, et un « &quot; » restait écrit en toutes lettres.
        let value = value.replacingOccurrences(of: "&amp;", with: "&")
        var text = value
        for match in entity.matches(value).reversed() {
            guard let code = UInt32(match[1]), let scalar = Unicode.Scalar(code) else { continue }
            text = text.replacingOccurrences(of: match[0], with: String(Character(scalar)))
        }
        for (name, char) in [("&quot;", "\""), ("&lt;", "<"), ("&gt;", ">"), ("&apos;", "'"), ("&nbsp;", " "), ("&amp;", "&")] { text = text.replacingOccurrences(of: name, with: char) }
        return blank.replace(invisible.replace(text), " ").trimmed
    }

    /// Aperçu sans l'en-tête « Le … a écrit : » qui précède le message cité.
    static func snippet(_ value: String) -> String {
        let text = decodeEntities(value)
        let cut = outlookHeader.replace(quoteHeader.replace(text))
        return cut == text && text.count > 150 ? cutQuoteHeader.replace(text) : cut
    }

    static func meta(_ raw: RawMessage) -> MessageMeta {
        let from = addresses(raw.header("From")).first ?? Address(name: "Expéditeur inconnu", email: "inconnu@invalid")
        let auto = raw.header("Auto-Submitted")
        let generated = !auto.isEmpty && auto.lowercased() != "no"
        let list = !raw.header("List-Id").isEmpty || !raw.header("List-Unsubscribe").isEmpty
        let priority = raw.header("Precedence")
        let labels = raw.labelIds ?? []
        let text = snippet(raw.snippet ?? "")
        return MessageMeta(
            id: raw.id, threadId: raw.threadId, labelIds: labels, date: Date(timeIntervalSince1970: (Double(raw.internalDate ?? "") ?? 0) / 1000),
            from: from, to: addresses(raw.header("To")), cc: addresses(raw.header("Cc")), subject: raw.header("Subject").trimmed,
            snippet: labels.contains("SENT") || labels.contains("DRAFT") ? snippetSignature.replace(text) : text,
            bulk: list || precedence.test(priority) || generated || robot.test(from.email),
            mailingList: !generated && (list || priority.lowercased() == "list"))
    }

    static func summary(_ raw: RawThread) -> ThreadSummary {
        ThreadSummary(id: raw.id, historyId: raw.historyId, messages: (raw.messages ?? []).map(meta).sorted { $0.date < $1.date })
    }

    private static func text(_ part: RawPart) -> String {
        guard let data = part.body?.data.flatMap(Data.init(base64url:)) else { return "" }
        if let text = String(data: data, encoding: .utf8) { return text }
        let name = charsetName.first(part.header("Content-Type"))?[1] ?? "windows-1252"
        let encoding = CFStringConvertIANACharSetNameToEncoding(name as CFString)
        if encoding != kCFStringEncodingInvalidId,
            let text = String(data: data, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding))) { return text }
        return String(data: data, encoding: .isoLatin1) ?? ""
    }

    private static func reaction(_ json: String) -> String? {
        struct Reaction: Decodable { var emoji: String; var version: Int }
        guard let data = try? JSONDecoder().decode(Reaction.self, from: Data(json.utf8)), data.version == 1, !data.emoji.isEmpty else { return nil }
        return data.emoji
    }

    private static func unsubscribe(_ value: String) -> Unsubscribe? {
        let targets = target.matches(value).map { $0[1].trimmed }
        let url = targets.first { $0.lowercased().hasPrefix("https://") }
        let mailto = targets.first { $0.lowercased().hasPrefix("mailto:") }
        return url == nil && mailto == nil ? nil : Unsubscribe(url: url, mailto: mailto)
    }

    static func message(_ raw: RawMessage) -> Message {
        var texts: [String] = []
        var htmls: [String] = []
        var files: [Attachment] = []
        var emoji: String?
        func walk(_ part: RawPart) {
            if let parts = part.parts, !parts.isEmpty { return parts.forEach(walk) }
            let mime = (part.mimeType ?? "").lowercased()
            let cid = part.header("Content-ID").trimmingCharacters(in: CharacterSet(charactersIn: "<> "))
            let isAttached = attached.test(part.header("Content-Disposition"))
            let name = part.filename ?? ""
            let isFile = !name.isEmpty || isAttached
            if mime == reactionType, !isFile { emoji = reaction(text(part)) }
            else if mime == "text/plain", !isFile { texts.append(text(part)) }
            else if mime == "text/html", !isFile { htmls.append(text(part)) }
            else if let id = part.body?.attachmentId {
                files.append(Attachment(
                    id: id, messageId: raw.id, name: name.isEmpty ? "piece-jointe.\(mime.split(separator: "/").last ?? "bin")" : name,
                    mime: mime.isEmpty ? "application/octet-stream" : mime, size: part.body?.size ?? 0,
                    cid: cid.isEmpty ? nil : cid, inline: !cid.isEmpty && !isAttached))
            }
        }
        raw.payload.map(walk)
        let html = htmls.joined(separator: "\n")
        // Une image « inline » que le HTML n'appelle jamais est en fait une vraie pièce jointe.
        for i in files.indices where files[i].inline { files[i].inline = html.contains("cid:\(files[i].cid ?? "")") }
        return Message(
            meta: meta(raw), bcc: addresses(raw.header("Bcc")), replyTo: addresses(raw.header("Reply-To")), rfcId: raw.header("Message-ID"),
            inReplyTo: raw.header("In-Reply-To"), references: raw.header("References"), text: texts.joined(separator: "\n").unixLines, html: html,
            attachments: files, reaction: emoji, unsubscribe: unsubscribe(raw.header("List-Unsubscribe")))
    }
}
