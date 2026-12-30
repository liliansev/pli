import Foundation

/// Ce qu'un outil a répondu. Une erreur se dit à l'IA dans ses mots : elle peut alors s'y prendre autrement.
public struct AIAnswer: Codable, Hashable, Sendable {
    public var text: String
    public var isError = false
    public init(_ text: String, isError: Bool = false) { (self.text, self.isError) = (text, isError) }
    static func no(_ text: String) -> AIAnswer { AIAnswer(text, isError: true) }
}

/// Le protocole MCP, par lequel une IA découvre et appelle les outils de Pli. Il ne connaît ni les e-mails, ni le tuyau.
///
/// La norme de 2026 ne garde rien d'une demande à l'autre ; celles d'avant s'ouvrent par `initialize`. Les deux se parlent encore.
public actor MCPServer {
    public typealias Call = @Sendable (_ tool: String, _ arguments: JSON, _ client: String) async -> AIAnswer
    static let modern = ["2026-07-28"]
    static let legacy = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    private static let mark = "io.modelcontextprotocol/"

    private let info: JSON
    private let tools: @Sendable () -> [AITool]
    private let call: Call
    /// Le nom donné à l'ouverture, avec l'ancienne norme.
    private var client = ""

    public init(version: String, tools: @escaping @Sendable () -> [AITool], call: @escaping Call) {
        info = ["name": "pli", "title": "Pli", "version": .string(version)]
        (self.tools, self.call) = (tools, call)
    }

    /// Une ligne reçue, et la ligne à rendre. `nil` : elle n'attend pas de réponse.
    public func answer(_ line: Data) async -> Data? {
        guard let message = JSON.read(line) else { return Self.failure(.null, -32700, "Ce n’est pas du JSON.").data }
        guard case .object = message, message["jsonrpc"] == "2.0" else { return Self.failure(.null, -32600, "Demande illisible.").data }
        guard let method = message["method"]?.text else {
            // Une réponse à une demande que Pli ne fait jamais.
            return message["result"] != nil || message["error"] != nil ? nil : Self.failure(message["id"] ?? .null, -32600, "Demande sans méthode.").data
        }
        guard let id = message["id"], id != .null else { return nil }
        return await answer(method, message["params"] ?? [:], id).data
    }

    private func answer(_ method: String, _ params: JSON, _ id: JSON) async -> JSON {
        let meta = params["_meta"], version = meta?[Self.mark + "protocolVersion"]?.text
        if let version, !Self.modern.contains(version) {
            return Self.failure(id, -32022, "Unsupported protocol version", ["supported": .array((Self.modern + Self.legacy).map(JSON.string)), "requested": .string(version)])
        }
        let isModern = version != nil
        /// La norme de 2026 veut savoir si la réponse est entière, et combien de temps elle vaut.
        func success(_ result: [String: JSON], lasts: Bool = false) -> JSON {
            var result = result
            if isModern {
                result["resultType"] = "complete"
                // Les réglages de Pli peuvent changer la liste d'un instant à l'autre.
                if lasts { (result["ttlMs"], result["cacheScope"]) = (0, "private") }
            }
            return ["jsonrpc": "2.0", "id": id, "result": .object(result)]
        }
        switch method {
        case "initialize":
            client = params["clientInfo"]?["name"]?.text ?? ""
            let asked = params["protocolVersion"]?.text ?? ""
            return success(["protocolVersion": .string(Self.legacy.contains(asked) ? asked : Self.legacy[0]), "capabilities": ["tools": [:]], "serverInfo": info, "instructions": .string(AITool.manners)])
        case "server/discover":
            guard isModern else { return Self.failure(id, -32602, "Il manque la version du protocole.") }
            return success(["supportedVersions": .array(Self.modern.map(JSON.string)), "capabilities": ["tools": [:]], "instructions": .string(AITool.manners), "_meta": [Self.mark + "serverInfo": info]], lasts: true)
        case "ping": return success([:])
        case "tools/list": return success(["tools": .array(tools().map(\.json))], lasts: true)
        case "tools/call":
            guard let name = params["name"]?.text, tools().contains(where: { $0.name == name }) else { return Self.failure(id, -32602, "Pli n’a pas cet outil, ou ne l’autorise pas.") }
            let found = await call(name, params["arguments"] ?? [:], meta?[Self.mark + "clientInfo"]?["name"]?.text ?? client)
            return success(["content": [["type": "text", "text": .string(found.text)]], "isError": .bool(found.isError)])
        default: return Self.failure(id, -32601, "Pli ne connaît pas « \(method.prefix(60)) ».")
        }
    }

    private static func failure(_ id: JSON, _ code: Int, _ text: String, _ data: JSON? = nil) -> JSON {
        var error: [String: JSON] = ["code": .int(code), "message": .string(text)]
        error["data"] = data
        return ["jsonrpc": "2.0", "id": id, "error": .object(error)]
    }
}
