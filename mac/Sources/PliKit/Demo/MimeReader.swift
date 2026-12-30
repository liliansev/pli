import Foundation

private let encodedWord = Pattern(#"=\?utf-8\?b\?([^?]*)\?="#, .caseInsensitive)
private let betweenWords = Pattern(#"\?=\s+=\?"#)
private let boundaryName = Pattern(#"boundary="([^"]+)""#)
private let modernName = Pattern(#"filename\*=UTF-8''([^;\s]+)"#)

/// Relit les e-mails écrits par Pli, comme Gmail le fait de son côté. Sert à la démo et aux tests.
enum MimeReader {
    /// `keep` reçoit le contenu d'un fichier et rend son identifiant.
    static func read(_ data: Data, keep: (Data) -> String) -> RawPart {
        let split = data.range(of: Data("\r\n\r\n".utf8))
        let headers = Self.headers(data[..<(split?.lowerBound ?? data.endIndex)])
        let body = split.map { data[$0.upperBound...] } ?? Data()
        var part = RawPart(headers: headers)
        let type = part.header("Content-Type")
        part.mimeType = type.split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        if let boundary = boundaryName.first(type)?[1] {
            part.parts = pieces(body, Data("--\(boundary)".utf8)).map { read($0, keep: keep) }
            return part
        }
        let content = Data(base64Encoded: Data(body), options: .ignoreUnknownCharacters) ?? Data()
        part.filename = modernName.first(part.header("Content-Disposition"))?[1].removingPercentEncoding
        part.body = part.filename == nil ? RawBody(size: content.count, data: content.base64url) : RawBody(size: content.count, attachmentId: keep(content))
        return part
    }

    private static func pieces(_ body: Data, _ mark: Data) -> [Data] {
        var out: [Data] = []
        var start: Data.Index?
        var from = body.startIndex
        while let found = body.range(of: mark, in: from..<body.endIndex) {
            if let start { out.append(Data(body[start..<found.lowerBound])) }
            from = found.upperBound
            start = min(found.upperBound + 2, body.endIndex)
        }
        return out
    }

    private static func headers(_ data: Data) -> [RawHeader] {
        String(decoding: data, as: UTF8.self).unixLines.replacingOccurrences(of: "\n ", with: " ").lines.compactMap { line in
            guard let colon = line.firstIndex(of: ":") else { return nil }
            return RawHeader(name: String(line[..<colon]), value: decode(String(line[line.index(after: colon)...]).trimmed))
        }
    }

    static func decode(_ value: String) -> String {
        var text = betweenWords.replace(value, "?==?")
        for match in encodedWord.matches(text).reversed() {
            text.replaceSubrange(match.range, with: Data(base64Encoded: match[1]).map { String(decoding: $0, as: UTF8.self) } ?? "")
        }
        return text
    }
}
