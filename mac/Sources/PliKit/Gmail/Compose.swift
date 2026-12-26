import Foundation

private let bodyEdges = Pattern(#"^[\s\S]*?<body[^>]*>|</body>[\s\S]*$"#, .caseInsensitive)

/// Transforme la saisie en e-mail complet.
enum Compose {
    struct Carried: Sendable { var file: LocalFile; var cid: String? }

    private static func html(of message: Message) -> String {
        let inner = bodyEdges.replace(Reader.oneBody(message.html))
        return inner.isEmpty ? escapeHtml(message.text).replacingOccurrences(of: "\n", with: "<br>") : inner
    }

    /// Ce qu'on a tapé, en tête de l'e-mail. Un brouillon se relit à partir de là.
    static func body(_ typed: String) -> String { "<div dir=\"auto\">\(Markdown.html(typed))</div>" }

    static func build(_ input: Outgoing, files: [LocalFile], sender: SendAs?, fallbackName: String, origin: Message?, forward: Message?, draft: Message? = nil, carried: [Carried]) -> GmailRequest.Envelope {
        var subject = input.subject.trimmed
        if subject.isEmpty, let origin {
            let base = stripSubjectPrefix(origin.subject)
            subject = base.isEmpty ? "" : "Re: \(base)"
        }
        let name = sender?.displayName ?? ""
        func list(_ people: [Address]) -> String { people.map(Mime.address).joined(separator: ",\r\n ") }
        var headers = [
            ("From", sender.map { Mime.address(Address(name: name, email: $0.sendAsEmail)) } ?? ""),
            ("To", list(input.to)), ("Cc", list(input.cc)), ("Bcc", list(input.bcc)), ("Subject", Mime.word(subject)),
        ]
        if let id = origin?.rfcId, !id.isEmpty {
            headers.append(("In-Reply-To", Mime.clean(id)))
            headers.append(("References", Mime.clean(blankRuns.replace("\(origin!.references) \(id)", " ").trimmed).replacingOccurrences(of: " ", with: "\r\n ")))
        }
        // Une réponse commencée dans Gmail reste dans son fil.
        let answered = origin == nil && draft?.inReplyTo.isEmpty == false ? draft : nil
        if let answered {
            headers.append(("In-Reply-To", Mime.clean(answered.inReplyTo)))
            headers.append(("References", Mime.clean(blankRuns.replace(answered.references.isEmpty ? answered.inReplyTo : answered.references, " ").trimmed).replacingOccurrences(of: " ", with: "\r\n ")))
        }
        func pack(_ body: MimePart) -> GmailRequest.Envelope { .init(raw: Mime.build(headers: headers, body: body), threadId: (origin ?? answered)?.threadId, kind: .message) }

        if let emoji = input.reaction {
            struct Reaction: Encodable { var version = 1; var emoji: String }
            let line = "\(name.isEmpty ? fallbackName : name) a réagi avec \(emoji)"
            let json = String(decoding: (try? JSONEncoder().encode(Reaction(emoji: emoji))) ?? Data(), as: UTF8.self)
            // Ordre recommandé par Google : texte, réaction, HTML.
            return pack(.multi(subtype: "alternative", parts: [.text(line, "text/plain"), .text(json, Parse.reactionType), .text("<p>\(escapeHtml(line))</p>", "text/html")]))
        }

        var text = input.text
        var html = body(input.text)
        if input.signature, let signature = sender?.signature, !signature.isEmpty {
            html += "<br><div class=\"gmail_signature\">\(signature)</div>"
            text += "\n\n-- \n\(Reader.plain(html: signature))"
        }
        if let origin, input.quote {
            let line = "Le \(Dates.quoted(origin.date)), \(displayName(origin.from)) <\(origin.from.email)> a écrit :"
            html += "<br><div class=\"gmail_quote\"><div dir=\"ltr\" class=\"gmail_attr\">\(escapeHtml(line))<br></div><blockquote class=\"gmail_quote\" style=\"margin:0 0 0 .8ex;border-left:1px solid #ccc;padding-left:1ex\">\(self.html(of: origin))</blockquote></div>"
            text += "\n\n\(line)\n" + origin.text.lines.map { "> \($0)" }.joined(separator: "\n")
        }
        if let forward {
            let lines = [
                "---------- Message transféré ----------", "De : \(displayName(forward.from)) <\(forward.from.email)>", "Date : \(Dates.quoted(forward.date))",
                "Objet : \(forward.subject)", "À : \(forward.to.map(\.email).joined(separator: ", "))",
            ]
            html += "<br><div class=\"gmail_quote\"><div dir=\"ltr\" class=\"gmail_attr\">\(lines.map(escapeHtml).joined(separator: "<br>"))<br><br></div>\(self.html(of: forward))</div>"
            text += "\n\n\(lines.joined(separator: "\n"))\n\n\(forward.text)"
        }
        if let below = input.below {
            html += "<br>\(below)"
            text += "\n\n\(Reader.plain(html: below))"
        }

        // Les images glissées dans le texte voyagent avec le HTML qui les appelle ; le reste est en pièce jointe.
        let inline = carried.filter { $0.cid != nil }
        var rich = MimePart.text(html, "text/html")
        if !inline.isEmpty { rich = .multi(subtype: "related", parts: [rich] + inline.map { .file($0.file, cid: $0.cid) }) }
        let body = MimePart.multi(subtype: "alternative", parts: [.text(text, "text/plain"), rich])
        let attached = files + carried.filter { $0.cid == nil }.map(\.file)
        return pack(attached.isEmpty ? body : .multi(subtype: "mixed", parts: [body] + attached.map { .file($0) }))
    }
}
private let blankRuns = Pattern(#"\s+"#)
