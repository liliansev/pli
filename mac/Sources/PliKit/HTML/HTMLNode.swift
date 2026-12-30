import Foundation
import libxml2

/// Balises privées d'Office (« <o:p> ») : libxml2 les prendrait pour de vrais paragraphes.
private let office = Pattern(#"</?(?:o|v|w|m|st1):[^<>]*>"#, .caseInsensitive)

/// Arbre HTML modifiable, lu par la bibliothèque libxml2 fournie avec macOS. Rien n'est exécuté ni téléchargé.
final class HTMLNode {
    /// En minuscules ; vide pour un morceau de texte.
    let tag: String
    var text: String
    var attributes: [String: String]
    private(set) var children: [HTMLNode] = []
    private(set) weak var parent: HTMLNode?

    init(tag: String, text: String = "", attributes: [String: String] = [:]) {
        (self.tag, self.text, self.attributes) = (tag, text, attributes)
    }

    /// Renvoie le corps du document. Un HTML bancal est réparé, comme dans un navigateur.
    static func parse(_ html: String) -> HTMLNode {
        let body = HTMLNode(tag: "body")
        var bytes = Array(office.replace(Reader.oneBody(html).replacingOccurrences(of: "\0", with: "")).utf8)
        guard !bytes.isEmpty else { return body }
        let options = HTML_PARSE_RECOVER.rawValue | HTML_PARSE_NOERROR.rawValue | HTML_PARSE_NOWARNING.rawValue | HTML_PARSE_NONET.rawValue
        let count = Int32(bytes.count)
        let document = bytes.withUnsafeMutableBytes { htmlReadMemory($0.baseAddress!.assumingMemoryBound(to: CChar.self), count, nil, "UTF-8", Int32(options)) }
        guard let document else { return body }
        defer { xmlFreeDoc(document) }
        guard let root = xmlDocGetRootElement(document) else { return body }
        // Les styles et le titre de l'en-tête ne sont pas du texte à lire : seul le corps compte.
        var found = false
        var child = root.pointee.children
        while let node = child {
            if name(node) == "body" {
                found = true
                body.attributes.merge(attributes(node)) { a, _ in a }
                copy(node, into: body)
            }
            child = node.pointee.next
        }
        if !found { copy(root, into: body) }
        return body
    }

    private static func name(_ node: xmlNodePtr) -> String { node.pointee.name.map { String(cString: $0).lowercased() } ?? "" }

    private static func attributes(_ node: xmlNodePtr) -> [String: String] {
        var out: [String: String] = [:]
        var attribute = node.pointee.properties
        while let current = attribute {
            if let key = current.pointee.name {
                let value = xmlNodeListGetString(node.pointee.doc, current.pointee.children, 1)
                out[String(cString: key).lowercased()] = value.map { String(cString: $0) } ?? ""
                if let value { free(value) } // xmlFree, sauf réglage particulier, est free.
            }
            attribute = current.pointee.next
        }
        return out
    }

    /// Au-delà, c'est un e-mail piégé : le texte est gardé, mais sans s'imbriquer davantage.
    private static let deepest = 150

    private static func copy(_ source: xmlNodePtr, into target: HTMLNode) {
        var pending: [(node: xmlNodePtr, target: HTMLNode, depth: Int)] = []
        func push(_ parent: xmlNodePtr, _ target: HTMLNode, _ depth: Int) {
            var child = parent.pointee.last
            while let node = child { pending.append((node, target, depth)); child = node.pointee.prev }
        }
        push(source, target, 0)
        while let (node, target, depth) = pending.popLast() {
            switch node.pointee.type {
            case XML_TEXT_NODE:
                if let content = node.pointee.content { target.append(HTMLNode(tag: "", text: String(cString: content))) }
            case XML_ELEMENT_NODE:
                if depth >= deepest { push(node, target, depth); continue }
                let copied = HTMLNode(tag: name(node), attributes: attributes(node))
                target.append(copied)
                push(node, copied, depth + 1)
            default: break
            }
        }
    }

    /* --- Modifier --- */

    func append(_ node: HTMLNode) {
        node.remove()
        node.parent = self
        children.append(node)
    }
    func remove() {
        parent?.children.removeAll { $0 === self }
        parent = nil
    }

    /// D'un coup : un par un, chacun relirait tous ses voisins.
    static func remove(_ nodes: [HTMLNode]) {
        for (_, group) in Dictionary(grouping: nodes.filter { $0.parent != nil }, by: { ObjectIdentifier($0.parent!) }) {
            let gone = Set(group.map { ObjectIdentifier($0) })
            group[0].parent?.children.removeAll { gone.contains(ObjectIdentifier($0)) }
            group.forEach { $0.parent = nil }
        }
    }

    /* --- Chercher --- */

    /// Le tout dernier morceau de la page.
    var last: HTMLNode {
        var node = self
        while let child = node.children.last { node = child }
        return node
    }

    var isText: Bool { tag.isEmpty }
    var id: String { attributes["id"] ?? "" }
    var classes: String { attributes["class"] ?? "" }
    func hasClass(_ names: Set<String>) -> Bool { classes.split(whereSeparator: \.isWhitespace).contains { names.contains(String($0)) } }

    /// Tous les éléments, dans l'ordre du document, sans le nœud de départ.
    var descendants: [HTMLNode] {
        var out: [HTMLNode] = []
        func walk(_ node: HTMLNode) { for child in node.children where !child.isText { out.append(child); walk(child) } }
        walk(self)
        return out
    }
    func all(_ matches: (HTMLNode) -> Bool) -> [HTMLNode] { descendants.filter(matches) }
    /// Les premiers rencontrés, sans chercher dans ce qu'ils contiennent.
    func outermost(_ matches: (HTMLNode) -> Bool) -> [HTMLNode] {
        var out: [HTMLNode] = []
        func walk(_ node: HTMLNode) { for child in node.children where !child.isText { if matches(child) { out.append(child) } else { walk(child) } } }
        walk(self)
        return out
    }
    func hasAncestor(_ matches: (HTMLNode) -> Bool) -> Bool {
        var node = parent
        while let current = node {
            if matches(current) { return true }
            node = current.parent
        }
        return false
    }
    var textContent: String { isText ? text : children.map(\.textContent).joined() }
    private var place: (siblings: [HTMLNode], at: Int)? {
        guard let siblings = parent?.children, let at = siblings.firstIndex(where: { $0 === self }) else { return nil }
        return (siblings, at)
    }

    /// Détache ce nœud et tout ce qui le suit dans le document, jusqu'à la fin de `root`.
    func cutToEnd(of root: HTMLNode) -> HTMLNode {
        let cut = HTMLNode(tag: "div")
        var removed: [HTMLNode] = [self]
        var node = self
        while node !== root, let (siblings, at) = node.place, let above = node.parent {
            removed += siblings[(at + 1)...]
            node = above
        }
        HTMLNode.remove(removed)
        removed.forEach(cut.append)
        return cut
    }

    /* --- Écrire --- */

    private static let single: Set = ["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr"]
    /// La page réparée, prête à être affichée.
    var html: String {
        var out = ""
        func write(_ node: HTMLNode) {
            if node.isText { out += escapeHtml(node.text); return }
            out += "<\(node.tag)"
            for (name, value) in node.attributes.sorted(by: { $0.key < $1.key }) { out += " \(name)=\"\(escapeHtml(value))\"" }
            out += ">"
            if Self.single.contains(node.tag) { return }
            node.children.forEach(write)
            out += "</\(node.tag)>"
        }
        write(self)
        return out
    }
}
