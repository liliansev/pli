import Testing
@testable import PliKit

@Suite struct Titres {
    private func says(_ subject: String, _ html: String) -> Bool { Reader.showsSubject(message(html: html, subject: subject)) }

    @Test func leTitreEnHautSuffit() {
        #expect(says("🔍 Nouvelle annonce : studio à louer", "<html><head><title>x</title></head><body><p>Vigie</p><h1>Nouvelle annonce&nbsp;: <b>studio</b> à louer</h1><p>Vue ce matin.</p></body></html>"))
        #expect(says("Re: Votre colis arrive demain", "<table><tr><td>Relais</td></tr><tr><td><h1>VOTRE COLIS<br>arrive demain !</h1></td></tr></table>"))
    }

    @Test func unObjetTresLongPeutEtreAbrege() {
        #expect(says("Votre facture du mois de novembre est disponible dans votre espace client", "<h1>Votre facture du mois de novembre est disponible</h1>"))
        #expect(!says("Votre facture du mois de novembre est disponible", "<h1>Votre facture est disponible</h1>"))
    }

    @Test func ceQuiNeSeVoitPasNeComptePas() {
        let title = "Trois refuges ouverts"
        #expect(!says(title, "<div style=\"display: none; max-height: 0\">Trois refuges ouverts</div><p>Bonjour</p>"))
        #expect(!says(title, "<img src=\"https://x.example/a.jpg\" width=\"600\"><h1>Trois refuges ouverts</h1>"))
        #expect(!says(title, "<img src=\"https://x.example/a.jpg\" style=\"display:block;width: 100%\"><h1>Trois refuges ouverts</h1>"))
        #expect(says(title, "<img src=\"https://x.example/logo.png\" width=\"120\"><h1>Trois refuges ouverts</h1>"))
        #expect(!says(title, "<p>" + String(repeating: "Un long préambule. ", count: 30) + "</p><h1>Trois refuges ouverts</h1>"))
    }

    @Test func unMotTropCourtNeProuveRien() {
        #expect(!says("Devis", "<p>Voici le devis.</p>"))
        #expect(!says("", "<p>Bonjour</p>"))
        #expect(!says("Votre devis signé", ""))
    }
}
