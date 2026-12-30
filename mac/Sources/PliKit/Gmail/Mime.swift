import Foundation

/// Un morceau d'e-mail au format standard (RFC 5322 et 2045), prêt à être écrit.
indirect enum MimePart {
    case leaf(type: String, headers: [(String, String)], data: Data)
    case multi(subtype: String, parts: [MimePart])

    static func text(_ text: String, _ type: String) -> MimePart { .leaf(type: "\(type); charset=utf-8", headers: [], data: Data(text.utf8)) }

    static func file(_ file: LocalFile, cid: String? = nil) -> MimePart {
        let name = Mime.clean(file.name)
        let safe = name.replacingOccurrences(of: "\"", with: "'")
        // Le nom est donné deux fois : la forme moderne, et la forme ancienne que certains logiciels attendent encore.
        let encoded = name.addingPercentEncoding(withAllowedCharacters: Mime.token) ?? "fichier"
        var headers = [("Content-Disposition", "\(cid == nil ? "attachment" : "inline"); filename=\"\(Mime.word(safe))\"; filename*=UTF-8''\(encoded)")]
        if let cid { headers.append(("Content-ID", "<\(Mime.clean(cid))>")) }
        return .leaf(type: "\(Mime.clean(file.mime)); name=\"\(Mime.word(safe))\"", headers: headers, data: file.data)
    }

    func write(into out: inout Data) {
        func line(_ text: String) { out.append(Data((text + "\r\n").utf8)) }
        switch self {
        case .leaf(let type, let headers, let data):
            line("Content-Type: \(type)")
            line("Content-Transfer-Encoding: base64")
            headers.forEach { line("\($0.0): \($0.1)") }
            line("")
            out.append(data.base64EncodedData(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed]))
            line("")
        case .multi(let subtype, let parts):
            let boundary = "pli-\(UUID().uuidString)"
            line("Content-Type: multipart/\(subtype); boundary=\"\(boundary)\"")
            line("")
            for part in parts { line("--\(boundary)"); part.write(into: &out) }
            line("--\(boundary)--")
        }
    }
}

enum Mime {
    static let token = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")

    /// Un retour à la ligne dans un objet ou un nom permettrait d'ajouter des en-têtes en douce.
    static func clean(_ value: String) -> String {
        // Seulement ces signes-là : les liants invisibles tiennent les emojis composés et l'écriture persane.
        String(String.UnicodeScalarView(value.unicodeScalars.map { $0.properties.generalCategory == .control || CharacterSet.newlines.contains($0) ? " " : $0 }))
    }

    /// Mot encodé (RFC 2047), par morceaux de 45 octets sans couper un caractère.
    static func word(_ value: String) -> String {
        let text = clean(value)
        if text.utf8.allSatisfy({ $0 < 128 }) { return text }
        var chunks = [""]
        for char in text {
            if chunks[chunks.count - 1].utf8.count + String(char).utf8.count > 45 { chunks.append("") }
            chunks[chunks.count - 1].append(char)
        }
        return chunks.map { "=?UTF-8?B?\(Data($0.utf8).base64EncodedString())?=" }.joined(separator: "\r\n ")
    }

    static func address(_ address: Address) -> String {
        let email = clean(address.email).replacingOccurrences(of: " ", with: "")
        if address.name.isEmpty { return email }
        if address.name.utf8.allSatisfy({ $0 < 128 }) { return formatAddress(Address(name: clean(address.name), email: email)) }
        return "\(word(address.name)) <\(email)>"
    }

    static func build(headers: [(String, String)], body: MimePart) -> Data {
        var out = Data()
        for (name, value) in headers where !value.isEmpty { out.append(Data("\(name): \(value)\r\n".utf8)) }
        out.append(Data("MIME-Version: 1.0\r\n".utf8))
        body.write(into: &out)
        return out
    }
}
