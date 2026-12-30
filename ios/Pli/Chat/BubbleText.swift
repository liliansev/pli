import PliKit
import SwiftUI
import UIKit

/// Le texte d'un message, en paragraphes : une ligne sautée devient un demi-blanc, une liste garde son retrait, une citation son trait.
struct BubbleText: View {
    @Environment(AppModel.self) private var app
    /// Le même texte se relit à chaque défilement : il n'est découpé qu'une fois.
    var id: String
    var segments: [Segment]
    var size: CGFloat = 16
    var ink = Theme.foreground
    var link = Theme.link
    /// La place que l'heure prend au bout de la dernière ligne. Sans elle, l'heure se poserait sur le texte.
    var tail: CGFloat = 0
    /// Des lignes serrées comme dans une messagerie : 21 points pour un texte de 16.
    static let leading: CGFloat = 0.05

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let blocks = TextBlock.read(id, segments)
            ForEach(Array(blocks.enumerated()), id: \.offset) { i, block in
                line(block, i == blocks.count - 1 ? tail : 0).padding(.top, i == 0 ? 0 : block.isApart ? size * 0.55 : block.marker == nil ? 0 : 2)
            }
        }
        .environment(\.openURL, OpenURLAction { url in
            app.follow(url, shown: Self.shown(url, in: segments))
            return .handled
        })
    }

    /// Ce que le texte montre à la place de cette adresse. Un lien à moitié en gras est en deux morceaux, et la même adresse peut servir deux fois : c'est l'endroit qui ment qui compte.
    static func shown(_ url: URL, in segments: [Segment]) -> String {
        var texts: [String] = [], before: String?
        for piece in segments {
            if let href = piece.href, URL(string: href) == url { if href == before { texts[texts.count - 1] += piece.text } else { texts.append(piece.text) } }
            before = piece.href
        }
        return texts.first { LinkCheck.lie($0, url) != nil } ?? texts.first ?? ""
    }

    @ViewBuilder private func line(_ block: TextBlock, _ tail: CGFloat) -> some View {
        if let marker = block.marker {
            HStack(alignment: .firstTextBaseline, spacing: 7) { Text(marker).font(.pli(size)).foregroundStyle(ink); words(block, tail) }
        } else if block.isQuote {
            words(block, tail).padding(.leading, 12).overlay(alignment: .leading) { Capsule().fill(ink.opacity(0.3)).frame(width: 3) }
        } else { words(block, tail) }
    }
    private func words(_ block: TextBlock, _ tail: CGFloat) -> some View {
        let text = Text(block.pieces.reduce(into: AttributedString()) { out, piece in
            var run = AttributedString(piece.text)
            let head: CGFloat = piece.title == 0 ? 1 : piece.title == 1 ? 1.24 : 1.12
            run.font = piece.code ? .system(size: size * 0.94, design: .monospaced) : .pli(size * head, piece.bold || piece.title > 0 ? 700 : 400)
            if piece.italic { run.font = run.font?.italic() }
            if piece.code { run.backgroundColor = ink.opacity(0.09) }
            if piece.strike { run.strikethroughStyle = .single }
            run.foregroundColor = ink
            if let url = piece.href.flatMap(URL.init) { run.link = url; run.foregroundColor = link; run.underlineStyle = .single }
            out += run
        })
        // Le caractère invisible de la fin compte : sans lui, une ligne faite du seul blanc disparaît quand le texte porte un lien.
        return Group { if tail > 0 { Text("\(text)\(Text(Image(uiImage: Self.blank(tail))).font(.pli(12)))\(Text("\u{2060}").font(.pli(12)))") } else { text } }
        .lineSpacing(size * Self.leading).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
    }
}

extension BubbleText {
    /// Un blanc de cette largeur, qui passe à la ligne d'un bloc s'il ne tient pas.
    @MainActor private static var blanks: [CGFloat: UIImage] = [:]
    @MainActor fileprivate static func blank(_ width: CGFloat) -> UIImage {
        if let known = blanks[width] { return known }
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: 1)).image { _ in }
        image.accessibilityLabel = ""
        blanks[width] = image
        return image
    }
}

/// Un paragraphe, un élément de liste ou une citation.
struct TextBlock {
    var pieces: [Segment] = []
    var marker: String?
    var isQuote = false
    /// Une ligne sautée le sépare de ce qui précède.
    var isApart = false

    @MainActor private static var known: [String: [TextBlock]] = [:]
    @MainActor static func read(_ id: String, _ segments: [Segment]) -> [TextBlock] {
        let key = "\(id)/\(segments.count)/\(segments.reduce(0) { $0 + $1.text.utf8.count })"
        if let found = known[key] { return found }
        if known.count > 300 { known = [:] }
        let found = cut(segments)
        known[key] = found
        return found
    }

    static func cut(_ segments: [Segment]) -> [TextBlock] {
        var lines: [[Segment]] = [[]]
        for segment in segments {
            for (i, part) in segment.text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                if i > 0 { lines.append([]) }
                guard !part.isEmpty else { continue }
                var piece = segment
                piece.text = String(part)
                lines[lines.count - 1].append(piece)
            }
        }
        var blocks: [TextBlock] = [], isApart = false
        for line in lines {
            let text = line.map(\.text).joined()
            guard text.contains(where: { !$0.isWhitespace }) else { isApart = !blocks.isEmpty; continue }
            let quote = line.contains(where: \.quote)
            if let found = text.prefixMatch(of: /\s*(•|\d{1,3}\.)\s+/), !quote {
                blocks.append(TextBlock(pieces: drop(found.output.0.count, line), marker: String(found.output.1), isApart: isApart))
            } else if !isApart, let last = blocks.last, last.marker == nil, last.isQuote == quote {
                blocks[blocks.count - 1].pieces += [Segment("\n")] + line
            } else { blocks.append(TextBlock(pieces: line, isQuote: quote, isApart: isApart)) }
            isApart = false
        }
        return blocks
    }
    private static func drop(_ count: Int, _ line: [Segment]) -> [Segment] {
        var left = count
        return line.compactMap { piece in
            guard left > 0 else { return piece }
            var rest = piece
            rest.text = String(piece.text.dropFirst(left))
            left -= min(left, piece.text.count)
            return rest.text.isEmpty ? nil : rest
        }
    }
}

/// La taille d'une bulle : au-delà de `most`, elle se coupe et ne garde que `kept`. L'écart entre les deux évite de cacher trois lignes.
struct Crop: Hashable {
    var most: CGFloat, kept: CGFloat
    /// De quoi savoir de quoi parle un message qu'on ne fait que croiser.
    static let small = Crop(most: 380, kept: 270)
    /// Le dernier message, c'est lui qu'on vient lire : il prend ce que la discussion peut montrer d'un coup.
    static func roomy(_ space: CGFloat) -> Crop { Crop(most: max(small.most, space), kept: max(small.kept, space - 44)) }

    private struct Key: Hashable { var id: String; var width, size: CGFloat }
    @MainActor private static var known: [Key: CGFloat] = [:]
    /// Ce texte dépasse-t-il ? Mesuré à part, une seule fois : la bulle prend sa taille du premier coup.
    @MainActor func isExceeded(by text: String, _ id: String, width: CGFloat) -> Bool {
        let size = UIFontMetrics(forTextStyle: .body).scaledValue(for: 16)
        let turns = text.utf8.reduce(1) { $1 == 10 ? $0 + 1 : $0 }
        guard width > 20, (CGFloat(turns) + CGFloat(text.utf16.count) * size * 0.6 / width) * size * 1.6 > most else { return false }
        let key = Key(id: id, width: width, size: size)
        if let height = Self.known[key] { return height > most }
        if Self.known.count > 400 { Self.known = [:] }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = size * BubbleText.leading
        let font = UIFont.systemFont(ofSize: size)
        let height = (text as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font, .paragraphStyle: paragraph], context: nil).height
        Self.known[key] = height
        return height > most
    }
}
