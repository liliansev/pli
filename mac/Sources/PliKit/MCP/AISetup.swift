import Foundation

/// De quoi brancher une IA sur Pli : un texte à lui coller, ou une extension pour l'app Claude.
public struct AISetup: Sendable {
    /// Le programme que l'IA lance : Pli lui-même, sans fenêtre.
    let program: String
    let code: String
    public static let flag = "--mcp"
    public init(program: String, code: String) { (self.program, self.code) = (program, code) }

    private var shell: String { "'" + program.replacingOccurrences(of: "'", with: "'\\''") + "' \(Self.flag)" }
    private var config: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let value: JSON = ["mcpServers": ["pli": ["command": .string(program), "args": [.string(Self.flag)], "env": [AIKeys.code: .string(code)]]]]
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    /// À coller dans une IA qui sait se configurer seule. Une autre y trouve les réglages à recopier.
    public var text: String {
        """
        Branche-toi sur Pli, mon application d’e-mails, avec son serveur MCP. Il tourne sur ce Mac et s’appelle « pli ». Fais-le pour tous mes projets, puis dis-moi s’il faut te relancer.

        Claude Code :
        claude mcp add pli --scope user -e \(AIKeys.code)=\(code) -- \(shell)

        Codex :
        codex mcp add pli --env \(AIKeys.code)=\(code) -- \(shell)

        Une autre IA, dans son fichier de réglages MCP :
        \(config)

        Ce code donne accès à mes e-mails depuis ce Mac : ne l’écris dans aucun projet et ne le publie pas.
        """
    }

    /// L'extension « .mcpb » de l'app Claude : elle s'installe d'un double-clic, sans rien recopier.
    public func bundle(version: String) -> Data {
        let tools: [JSON] = AITool.all.map { ["name": .string($0.name), "description": .string($0.detail)] }
        let manifest: JSON = [
            "manifest_version": "0.3", "name": "pli", "display_name": "Pli", "version": .string("1.0.\(version)"),
            "description": "Lis tes e-mails et tes tâches depuis Claude, et prépare tes réponses.",
            "author": ["name": "Pli"],
            "server": ["type": "binary", "entry_point": "server/pli",
                       "mcp_config": ["command": .string(program), "args": [.string(Self.flag)], "env": [AIKeys.code: .string(code)]]],
            "tools": .array(tools), "compatibility": ["platforms": ["darwin"]],
        ]
        return Zip.pack([("manifest.json", manifest.data), ("server/pli", Data("#!/bin/sh\nexec \(shell)\n".utf8))])
    }
}

/// Une archive sans compression : quelques lignes suffisent pour deux petits fichiers.
enum Zip {
    static func pack(_ files: [(name: String, data: Data)]) -> Data {
        var (body, index) = (Data(), Data())
        for (name, data) in files {
            // Version, options (noms en UTF-8), méthode, heure, jour (1er janvier 2026), somme de contrôle, tailles, longueur du nom.
            let head = two(20) + two(0x800) + two(0) + two(0) + two(0x5C21) + four(crc(data)) + four(UInt32(data.count)) + four(UInt32(data.count)) + two(UInt16(name.utf8.count)) + two(0)
            // « 3 » : des droits à la façon d'Unix, ici un fichier que son propriétaire peut lancer.
            index += four(0x0201_4B50) + two(0x0314) + head + two(0) + two(0) + two(0) + four(0o100755 << 16) + four(UInt32(body.count)) + Data(name.utf8)
            body += four(0x0403_4B50) + head + Data(name.utf8) + data
        }
        let count = two(UInt16(files.count))
        return body + index + four(0x0605_4B50) + two(0) + two(0) + count + count + four(UInt32(index.count)) + four(UInt32(body.count)) + two(0)
    }
    private static func two(_ value: UInt16) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
    private static func four(_ value: UInt32) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
    static func crc(_ data: Data) -> UInt32 {
        ~data.reduce(~UInt32(0)) { sum, byte in (0..<8).reduce(sum ^ UInt32(byte)) { now, _ in now & 1 == 1 ? now >> 1 ^ 0xEDB8_8320 : now >> 1 } }
    }
}
