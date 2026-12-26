import Foundation
import Testing
@testable import PliKit

/// Un e-mail piégé ne trompe pas, et ne prévient personne.
@Suite struct SafetyTests {
    @Test(arguments: [
        ("facture\u{202E}fdp.sh", "facturefdp.sh"), ("relevé\u{2066}\u{200F}.pdf", "relevé.pdf"), ("../../../evasion.sh", "-..-..-evasion.sh"), ("..", ""), (".bashrc", "bashrc"),
        ("a:b/c.txt", "a-b-c.txt"), ("facture.pdf" + String(repeating: " ", count: 90) + ".command", "facture.pdf .command"), ("ligne\nsuivante.txt", "lignesuivante.txt"),
        ("Été 👨‍👩‍👧 2026.jpg", "Été 👨‍👩‍👧 2026.jpg"), ("Devis n°12 (v2).pdf", "Devis n°12 (v2).pdf"),
    ]) func honestNames(_ name: String, _ expected: String) { #expect(Attachment.safe(name) == expected) }

    @Test func shortNames() {
        let long = Attachment.safe(String(repeating: "é", count: 400) + ".pdf")
        #expect(long.utf8.count <= 200 && long.hasSuffix("é.pdf"))
        #expect(Attachment.safe("a." + String(repeating: "x", count: 400)).utf8.count <= 200)
        #expect(Attachment(id: "1", messageId: "m", name: "..", mime: "application/pdf", size: 1, cid: nil, inline: false).title == "piece-jointe")
    }

    @Test(arguments: [
        #"<img src="https://t.example/o.gif" width="1" height="1">"#, #"<IMG WIDTH=1 HEIGHT=1 SRC=https://t.example/o.gif>"#,
        #"<img alt="" src='//t.example/o' style="height:1px !important;width:1px !important;border-width:0">"#, #"<img src="https://t.example/o" width="0" height="0"/>"#,
        #"<img style="width:1px;height:1px" width="600" height="400" srcset="https://t.example/o 1x" src="https://t.example/o">"#,
    ]) func silencesTrackers(_ tag: String) {
        let html = Reader.withoutTrackers("<p>avant</p>\(tag)<p>après</p>")
        #expect(!html.contains("t.example") && html.hasPrefix("<p>avant</p><") && html.hasSuffix("><p>après</p>"))
    }

    @Test(arguments: [
        #"<img src="https://a.example/logo.png" width="120" height="40">"#, #"<img src="https://a.example/filet.gif" width="1" height="20">"#, #"<img src="https://a.example/photo.jpg">"#,
        #"<img src="https://a.example/photo.jpg" style="max-width:1px;line-height:1px" width="600" height="300">"#, #"<img class="mobile" src="https://a.example/m.jpg" width="0" height="0">"#,
        #"<img src="cid:logo" width="1" height="1">"#, #"<p>width="1" height="1"</p>"#,
    ]) func keepsPictures(_ html: String) { #expect(Reader.withoutTrackers(html) == html) }

    /// Un e-mail énorme ne bloque pas l'affichage.
    @Test func staysQuick() {
        let html = String(repeating: #"<img src="https://a.example/x" width="1" height="1"><td style="width:1px">"#, count: 20_000) + "<img " + String(repeating: "src= ", count: 50_000)
        let start = ContinuousClock.now
        #expect(!Reader.withoutTrackers(html).contains("a.example"))
        #expect(ContinuousClock.now - start < .seconds(4))
    }
}
