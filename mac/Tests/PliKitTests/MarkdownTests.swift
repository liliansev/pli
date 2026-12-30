import Foundation
import Testing
@testable import PliKit

/// Le HTML sans ses styles : la structure se lit d'un coup d'œil.
private let styles = Pattern(#" style="[^"]*""#)
private func html(_ text: String) -> String { styles.replace(Markdown.html(text)) }

/// « a|b| » : le texte, et sa sélection entre les barres. Une seule barre : le curseur.
private func parse(_ marked: String) -> (text: String, selection: NSRange) {
    let parts = marked.components(separatedBy: "|")
    let lengths = parts.map { ($0 as NSString).length }
    return (parts.joined(), NSRange(location: lengths[0], length: parts.count > 2 ? lengths[1] : 0))
}
private func show(_ text: String, _ selection: NSRange) -> String {
    let whole = text as NSString
    guard selection.upperBound <= whole.length else { return "sélection hors du texte" }
    let end = whole.substring(from: selection.upperBound)
    return whole.substring(to: selection.location) + "|" + (selection.length > 0 ? whole.substring(with: selection) + "|" : "") + end
}
private func apply(_ edit: Markdown.Edit?, to text: String) -> String? {
    edit.map { show((text as NSString).replacingCharacters(in: $0.range, with: $0.text), $0.selection) }
}
private func toggle(_ format: Format, _ marked: String) -> String {
    let (text, selection) = parse(marked)
    return apply(Markdown.toggle(format, in: text, selection), to: text)!
}
private func newline(_ marked: String) -> String? {
    let (text, selection) = parse(marked)
    return apply(Markdown.newline(in: text, selection), to: text)
}
private func indent(_ marked: String, _ step: Int) -> String? {
    let (text, selection) = parse(marked)
    return apply(Markdown.indent(in: text, selection, by: step), to: text)
}
private func active(_ marked: String) -> Set<Format> {
    let (text, selection) = parse(marked)
    return Markdown.active(in: text, selection)
}

@Suite struct MiseEnForme {
    @Test func styles() {
        #expect(html("**gras**, _ital_, *ital* et ~~barré~~ `code`") == "<b>gras</b>, <i>ital</i>, <i>ital</i> et <s>barré</s> <code>code</code>")
        #expect(html("**gras _et ital_** ***les deux***") == "<b>gras </b><b><i>et ital</i></b> <b><i>les deux</i></b>")
        #expect(html("**a *b***") == "<b>a </b><b><i>b</i></b>")
        #expect(html("l'**important**, (**ici**)") == "l'<b>important</b>, (<b>ici</b>)")
        #expect(html("**👍 à l'été**") == "<b>👍 à l'été</b>")
        #expect(html("<b>non</b> & \"oui\"") == "&lt;b&gt;non&lt;/b&gt; &amp; &quot;oui&quot;")
    }

    /// Ce qu'on tape sans penser à la mise en forme arrive tel quel.
    @Test func texteOrdinaire() {
        for text in ["2*3*4 et 5 * 6 * 7", "mon_fichier_final.pdf", "Prix* TTC, *hors livraison", "~10 min ou ~20", "m****e", "**gras*", "**", "#mot-clé", "-5 degrés", "-- ", "2025. Bonne année",
                     ">10 %", "``", "[x] fait", "[a](b c)", "[a]()", "a** b **c", "```\nseul"] {
            #expect(html(text) == escapeHtml(text).replacingOccurrences(of: "\n", with: "<br>"), "\(text)")
        }
        #expect(html(#"\*pas\* \_ici\_ C:\dossier"#) == #"*pas* _ici_ C:\dossier"#)
        #expect(html("Bonjour,\r\n\r\nMerci") == "Bonjour,<br><br>Merci")
    }

    @Test func liens() {
        #expect(html("https://x.fr/a_b_c. Fin") == "<a href=\"https://x.fr/a_b_c\">https://x.fr/a_b_c</a>. Fin")
        #expect(html("**https://x.fr**") == "<a href=\"https://x.fr\"><b>https://x.fr</b></a>")
        #expect(html("[le **site**](x.fr/a) !") == "<a href=\"https://x.fr/a\">le <b>site</b></a> !")
        #expect(html("[Paris](https://fr.wikipedia.org/wiki/Paris_(Texas))") == "<a href=\"https://fr.wikipedia.org/wiki/Paris_(Texas)\">Paris</a>")
        #expect(html("(https://x.fr/Paris_(Texas))") == "(<a href=\"https://x.fr/Paris_(Texas)\">https://x.fr/Paris_(Texas)</a>)")
        #expect(html("[moi](lea@x.fr)") == "<a href=\"mailto:lea@x.fr\">moi</a>")
        #expect(html("[piège](javascript:alert(1))") == "[piège](javascript:alert(1))")
        #expect(html("`https://x.fr`") == "<code>https://x.fr</code>")
    }

    @Test func blocs() {
        #expect(html("Bonjour,\n\n## Le plan\n- un\n- deux\n\nMerci") == "Bonjour,<br><br><h2>Le plan</h2><ul><li>un</li><li>deux</li></ul><br>Merci")
        #expect(html("1. a\n2. b\n4. d\n4. e") == "<ol><li>a</li><li>b</li><li value=\"4\">d</li><li>e</li></ol>")
        #expect(html("3. a\n1. b") == "<ol start=\"3\"><li>a</li><li>b</li></ol>")
        // Des dates en début de ligne gardent leur numéro, dans n'importe quel ordre.
        #expect(html("10. Mai\n8. Juin\n9. Juin") == "<ol start=\"10\"><li>Mai</li><li value=\"8\">Juin</li><li>Juin</li></ol>")
        #expect(html("2. a\n2. b\n2. c") == "<ol start=\"2\"><li>a</li><li>b</li><li>c</li></ol>")
        #expect(html("- a\n  1. b\n  2. c\n- d") == "<ul><li>a<ol><li>b</li><li>c</li></ol></li><li>d</li></ul>")
        #expect(html("- a\n1. b") == "<ul><li>a</li></ul><ol><li>b</li></ol>")
        #expect(html("- a\n  - b\n  1. c") == "<ul><li>a<ul><li>b</li></ul><ol><li>c</li></ol></li></ul>")
        #expect(html("> cité\n> - un\n>> plus\nmoi") == "<blockquote>cité<br><ul><li>un</li></ul><blockquote>plus</blockquote></blockquote>moi")
        #expect(html("avant\n```\nif a < b {\n  **c**\n}\n```\naprès") == "avant<br><pre><code>if a &lt; b {\n  **c**\n}</code></pre>après")
    }

    /// Les positions données au champ d'écriture couvrent tout le texte, sans trou, emojis compris.
    @Test func positions() {
        let text = "👋 **Salut** [toi](x.fr)\n> - _a_ 🎉\n\n# Titre\n```\ncode\n```\n1. fin"
        let lines = Markdown.lines(text)
        #expect(lines.map(\.range.length).reduce(lines.count - 1, +) == (text as NSString).length)
        for line in lines {
            var at = line.prefix.upperBound
            for run in line.runs { #expect(run.range.location == at); at = run.range.upperBound }
            #expect(at == line.range.upperBound)
        }
    }

    @Test func relectureDansLaBulle() {
        let read = Reader.written("Salut **toi**\n\n# Plan\n- un\n  1. a\n  2. b\n> cité\n`x`")
        #expect(read.map(\.text).joined() == "Salut toi\n\nPlan\n• un\n   1. a\n   2. b\ncité\nx")
        #expect(read.first { $0.text == "toi" }?.bold == true && read.first { $0.text == "Plan" }?.title == 1)
        #expect(read.first { $0.text == "cité" }?.quote == true && read.first { $0.text == "x" }?.code == true)
        // Une liste écrite ailleurs, chaque élément dans son paragraphe.
        #expect(Reader.plain(message(html: "<ol start=\"3\"><li><p>a</p></li><li><p>b</p></li></ol><pre>x  y\nz</pre>")) == "3. a\n4. b\nx  y\nz")
    }

    @Test func brouillonFaitAilleurs() {
        let read = Reader.unfinished(message("*Gras* et lien", html: "<div dir=\"ltr\"><b>Gras </b>et <a href=\"https://x.fr\">lien</a> 2*3 <i>a*b*</i><ul><li>un</li></ul></div>")).typed
        #expect(read == "**Gras** et [lien](https://x.fr) 2*3 _a*b*_\n- un")
    }

    /// Ce que la relecture a trouvé : rien ne se perd, rien ne s'abîme.
    @Test func motifsEtChemins() {
        for text in ["Les fichiers *.png et *.jpg", "Regarde ~/Documents puis ~/Bureau", "~10 € ou ~20 €", "2 * 3 * 4 et a_b_c"] { #expect(html(text) == text) }
        #expect(html("**en cours **") == "<b>en cours </b>")
    }
    @Test func numeroDemesure() {
        #expect(Reader.plain(message(html: "<ol start=\"9223372036854775807\"><li>a</li><li value=\"9223372036854775807\">b</li><li>c</li></ol>")) == "1. a\n2. b\n3. c")
    }
    @Test func brouillonsDifficiles() {
        let label = Reader.unfinished(message("x", html: "<div>Voir <a href=\"https://x.fr/a_(b)\">[Doc] rapport_*final*</a></div>")).typed
        #expect(html(label) == "Voir <a href=\"https://x.fr/a_%28b%29\">[Doc] rapport_*final*</a>")
        // Une citation d'Outlook, ou sans aucune marque, reste dans le brouillon.
        let outlook = Reader.unfinished(message("Oui", html: "<div>Oui</div><div id=\"appendonsend\"></div><hr><div id=\"divRplyFwdMsg\"><b>De :</b> Léa &lt;lea@x.fr&gt;<br><b>Envoyé :</b> jeudi 24 décembre 2026 10:02<br><b>Objet :</b> Canoë</div><p>On part ?</p>"))
        #expect(outlook.typed == "Oui" && outlook.below?.contains("On part ?") == true)
        let bare = Reader.unfinished(message("Oui", html: "<div>Oui</div><p>Le jeu. 24 déc. 2026 à 10:02, Léa &lt;lea@x.fr&gt; a écrit :</p><blockquote>On part ?</blockquote>"))
        #expect(bare.typed == "Oui" && bare.below?.contains("On part ?") == true && Reader.quoted(bare.below!)?.who == "Léa")
        // Trop riche pour être retapé : le texte simple dit déjà tout, la signature ne revient pas une seconde fois.
        let rich = Reader.unfinished(message("Texte\n\n-- \nLéa", html: "<div>Texte" + String(repeating: "<img src=\"https://x.fr/i.png\">", count: 5) + "</div><div class=\"gmail_signature\">Léa</div>"))
        #expect(rich.typed == "Texte\n\n-- \nLéa" && !rich.signed && rich.below == nil)
        var picture = Attachment(id: "1", messageId: "m", name: "a.png", mime: "image/png", size: 1, cid: "photo", inline: true)
        #expect(picture.isShown(in: "<img src=\"cid:photo\">") && !picture.isShown(in: "<p>rien</p>") && !picture.isShown(in: nil))
        // Le même identifiant, écrit comme le font d'autres messageries.
        picture.cid = "Photo@X.fr"
        #expect(picture.isShown(in: "<img src='CID:photo%40x.fr'>") && !picture.isShown(in: "<img src='cid:photo%40x.fra'>"))
        picture.cid = "photo"
        picture.inline = false
        #expect(!picture.isShown(in: "<img src=\"cid:photo\">"))
    }

    /// Une réponse commencée dans Gmail garde le message cité et son fil.
    @Test func reponseCommenceeAilleurs() {
        let quote = "<div class=\"gmail_quote gmail_quote_container\"><div dir=\"ltr\" class=\"gmail_attr\">Le jeu. 24 déc. 2026 à 10:02, Léa Marchand &lt;<a href=\"mailto:lea@x.fr\">lea@x.fr</a>&gt; a écrit :<br></div><blockquote class=\"gmail_quote\"><p>On part à <b>9 h</b> ?</p><div class=\"gmail_signature\">Léa</div><img src=\"cid:photo\"></blockquote></div>"
        var draft = message("Oui", html: "<div dir=\"ltr\">Oui</div><br>\(quote)")
        let read = Reader.unfinished(draft)
        #expect(read.typed == "Oui" && read.below == quote && !read.signed)
        #expect(Reader.quoted(quote)?.who == "Léa Marchand")
        let sent = Reader.quoted("<div class=\"gmail_quote\">---------- Forwarded message ---------<br>De : <b>Léa</b> &lt;lea@x.fr&gt;<br>Date: jeu. 24 déc. 2026 à 10:02<br>Subject: Canoë<br>To: &lt;moi@x.fr&gt;<br>Cc: &lt;k@x.fr&gt;<br><br><br>Prends une veste</div>")
        #expect(sent?.who == "Léa" && sent?.segments.map(\.text).joined() == "Prends une veste")
        (draft.inReplyTo, draft.references) = ("<b@x>", "<a@x> <b@x>")
        var out = Outgoing()
        (out.text, out.below, out.draftId) = (read.typed, read.below, "d")
        let envelope = Compose.build(out, files: [], sender: nil, fallbackName: "", origin: nil, forward: nil, draft: draft, carried: [])
        let raw = String(decoding: envelope.raw, as: UTF8.self)
        #expect(raw.contains("In-Reply-To: <b@x>\r\n") && raw.contains("References: <a@x>\r\n <b@x>\r\n") && envelope.threadId == draft.threadId)
        // Un brouillon tout neuf n'est la réponse de personne.
        draft.inReplyTo = ""
        #expect(Compose.build(out, files: [], sender: nil, fallbackName: "", origin: nil, forward: nil, draft: draft, carried: []).threadId == nil)
        let plain = Reader.unfinished(message("Oui\n\nLe jeu. 24 déc. 2026 à 10:02, Léa Marchand <lea@x.fr> a écrit :\n> On part ?"))
        #expect(plain.typed == "Oui" && plain.below?.contains("On part ?") == true)
    }
}

@Suite struct Gestes {
    @Test func debutPourUneListe() {
        #expect(Reader.start("Une **réponse**\n- un\n- [deux](x.fr)") == "Une réponse • un • deux")
        #expect(Reader.start("  ") == "")
    }

    @Test func entourer() {
        #expect(toggle(.bold, "un |mot| ici") == "un **|mot|** ici")
        #expect(toggle(.bold, "un **|mot|** ici") == "un |mot| ici")
        #expect(toggle(.bold, "un |**mot**| ici") == "un |mot| ici")
        #expect(toggle(.bold, "un m|ot ici") == "un **m|ot** ici")
        #expect(toggle(.bold, "un |mot |ici") == "un **|mot** |ici")
        #expect(toggle(.italic, "ab|cd|ef") == "_ab|cd|ef_")
        #expect(toggle(.strike, "|a\n- b\n\nc|") == "~~|a~~\n- ~~b~~\n\n~~c|~~")
        #expect(toggle(.strike, "~~|a~~\n- ~~b~~\n\n~~c|~~") == "|a\n- b\n\nc|")
        #expect(toggle(.bold, "|a **b** c|") == "**|a b c|**")
        #expect(toggle(.italic, "**|a|**") == "**_|a|_**")
        #expect(toggle(.bold, "🎉 |été| 🎉") == "🎉 **|été|** 🎉")
    }

    /// Allumer le gras, écrire, l'éteindre, continuer.
    @Test func auFilDeLaFrappe() {
        #expect(toggle(.bold, "un |") == "un **|**")
        #expect(toggle(.bold, "un **|**") == "un |")
        #expect(toggle(.bold, "un **mot|**") == "un **mot**|")
        #expect(active("un **mot|**") == [.bold] && active("un **mot**|").isEmpty)
        #expect(active("**mot |**") == [.bold])
        #expect(toggle(.code, "|") == "`|`")
        // Collé à un mot, l'italique prend ce mot ; juste après un passage fermé, on y rentre.
        #expect(toggle(.italic, "un deux|") == "un _deux|_" && toggle(.italic, "un _deux|_") == "un _deux_|" && toggle(.italic, "|deux") == "_|deux_")
        #expect(toggle(.italic, "un _deux_|") == "un _deux|_" && toggle(.bold, "un **mot**|") == "un **mot|**")
        #expect(toggle(.italic, "un |") == "un _|_" && toggle(.italic, "un _|_") == "un |" && toggle(.bold, "deux|") == "deux**|**")
    }

    @Test func lignes() {
        #expect(toggle(.bullets, "a|b") == "- a|b")
        #expect(toggle(.bullets, "- a|b") == "a|b")
        #expect(toggle(.numbers, "|- a\n- b\n\nc|") == "|1. a\n2. b\n\n3. c|")
        #expect(toggle(.title, "- a|") == "## a|")
        #expect(toggle(.title, "# a|") == "a|")
        #expect(toggle(.quote, "|a\n- b|") == "> |a\n> - b|")
        #expect(toggle(.quote, "> |a\n> - b|") == "|a\n- b|")
        #expect(toggle(.bullets, "|") == "- |")
        // La ligne suivante n'est pas prise quand la sélection s'arrête à son bord.
        #expect(toggle(.bullets, "|a\n|b") == "- |a\n|b")
        #expect(active("- a|") == [.bullets] && active("> 1. |a|") == [.numbers, .quote] && active("# |") == [.title])
    }

    @Test func blocDeCode() {
        #expect(toggle(.code, "un |mot|") == "un `|mot|`")
        #expect(toggle(.code, "|a\nb|") == "```\n|a\nb|\n```")
        #expect(toggle(.code, "x\n```\n|a\nb|\n```\ny") == "x\n|a\nb|\ny")
        #expect(toggle(.code, "```\na|\n```") == "a|")
        #expect(active("```\na|\n```") == [.code])
    }

    @Test func suiteDeListe() {
        #expect(newline("- a|") == "- a\n- |")
        #expect(newline("- a|b") == "- a\n- |b")
        #expect(newline("1. a|\n2. b\n3. c") == "1. a\n2. |\n3. b\n4. c")
        #expect(newline("9) a|") == "9) a\n10) |")
        #expect(newline("- a\n- |") == "- a\n|")
        #expect(newline("> a|") == "> a\n> |")
        #expect(newline("> 1. a|") == "> 1. a\n> 2. |")
        #expect(newline("> |") == "|")
        #expect(newline("bonjour|") == nil && newline("## a|") == nil && newline("|- a") == nil)
    }

    @Test func decaler() {
        #expect(indent("1. a\n2. b|\n3. c", 1) == "1. a\n    1. b|\n2. c")
        #expect(indent("1. a\n    1. b|\n2. c", -1) == "1. a\n2. b|\n3. c" && indent("- a\n\t- b|", -1) == "- a\n- b|")
        #expect(indent("1. a\n  1. b|\n2. c", -1) == "1. a\n2. b|\n3. c")
        #expect(indent("- a\n- b|", 1) == "- a\n    - b|")
        // Rien à décaler : la touche Tab passe au champ suivant.
        #expect(indent("- a|", 1) == nil && indent("- a\n  - b|", 1) == nil && indent("- a|", -1) == nil && indent("texte|", 1) == nil)
    }

    @Test func liens() {
        func put(_ marked: String, _ label: String, _ address: String) -> String? {
            let (text, selection) = parse(marked)
            return apply(Markdown.setLink(in: text, selection, label: label, address: address), to: text)
        }
        #expect(put("voir |ça| vite", "ça", "x.fr") == "voir [ça](x.fr)| vite")
        #expect(put("voir |", "", "https://x.fr") == "voir https://x.fr|")
        #expect(put("|a|", "[a]", "https://x.fr/(b)") == #"[\[a\]](https://x.fr/%28b%29)|"#)
        #expect(put("|[a](x.fr)|", "a", "") == "a|")
        let (text, cursor) = parse("voir [l|e site](x.fr/a) et https://y.fr")
        let found = Markdown.link(in: text, cursor)
        #expect(found?.label == "le site" && found?.address == "x.fr/a" && found?.range == NSRange(location: 5, length: 17))
        #expect(active("voir [l|e site](x.fr/a)") == [.link] && active("voir https://y|.fr") == [.link])
        #expect(html(#"[\[a\]](https://x.fr)"#) == "<a href=\"https://x.fr\">[a]</a>")
        #expect(Markdown.address("n'importe quoi") == nil && Markdown.address("https://") == nil && Markdown.address("TEL:0102") == "TEL:0102")
    }
}
