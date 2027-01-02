import Testing
@testable import PliKit

@Suite struct VerificationCodeTests {
    @Test func messages() {
        let mail = message("Your Atlas Access code\n\n037261\n\nThis code expires after 10 minutes.", subject: "Atlas Access login code for desk.example")
        #expect(VerificationCode.find(in: mail) == "037261")
        #expect(VerificationCode.find(in: message("Votre code de vérification : 001 724. Il expire dans 10 minutes.")) == "001724")
        #expect(VerificationCode.find(in: message("Code d’authentification : 7401")) == "7401")
        #expect(VerificationCode.find(in: message("724-810 is your sign-in code.")) == "724810")
        #expect(VerificationCode.find(in: message("Code à usage unique : 44128705")) == "44128705")
        #expect(VerificationCode.find(in: message("Votre code est 02961. Il est valable pendant 5 minutes.")) == "02961")
        #expect(VerificationCode.find(in: message("712015", subject: "712015 is your login code")) == "712015")
        #expect(VerificationCode.find(in: message("021052", subject: "Votre code de connexion : 021052")) == "021052")
        #expect(VerificationCode.find(in: message("932148", subject: "Votre code de connexion : 021052")) == nil)
        #expect(VerificationCode.find(in: message("Ce code expire dans 5 min.", subject: "Votre code de connexion : 031721")) == "031721")
    }

    @Test func lettersAndLongCodes() {
        for (text, expected) in [
            ("Your Steam Guard code is K7J4P.", "K7J4P"),
            ("Voici le code Steam Guard dont vous avez besoin pour vous connecter à votre compte :\n\nRZKTM\n\nNe le partagez pas.", "RZKTM"),
            ("Votre code Steam Guard : 3R8ZW", "3R8ZW"),
            ("Steam Guard code: H3Q5D", "H3Q5D"),
            ("Votre code Steam : 7QX6M", "7QX6M"),
            ("Votre code de vérification est le suivant : fQbTk", "fQbTk"),
            ("One-time code: JQRTV-DFPST", "JQRTV-DFPST"),
            ("ABCDZ is your verification code.", "ABCDZ"),
            ("Code de vérification : 012345678901", "012345678901"),
            ("Your verification code: ZB123456", "ZB123456"),
            ("Your verification code: 123456X", "123456X"),
            ("Code de sécurité : 0jQ2-F6tN-sW9a-3JHz", "0jQ2-F6tN-sW9a-3JHz"),
            ("Login code: FjvP90dbx4rET8UBhJ7bGv6k3pXzUC51", "FjvP90dbx4rET8UBhJ7bGv6k3pXzUC51"),
            ("YOUR VERIFICATION CODE IS 32m9p. THIS CODE EXPIRES IN 5 MINUTES.", "32m9p")
        ] {
            #expect(VerificationCode.find(in: message(text)) == expected, "\(text)")
        }
        #expect(VerificationCode.find(in: message("jR7Wp", subject: "Steam Guard")) == "jR7Wp")
        #expect(VerificationCode.find(in: message("Votre code de connexion : N3wYt", subject: "N3wYt")) == "N3wYt")
        #expect(VerificationCode.find(in: message(html: "<p>Steam Guard code</p><table><tr><td>R</td><td>4</td><td>k</td><td>J</td><td>6</td></tr></table>")) == "R4kJ6")
        #expect(VerificationCode.find(in: message(html: "<b>Code de connexion</b><div hidden>K7ABC</div><p>0D3Xt</p>")) == "0D3Xt")
    }

    @Test func layout() {
        let cells = "012360".map { "<td>\($0)</td>" }.joined()
        let html = """
        <div style="display:none">Verification code: 199855</div>
        <h1>Your verification code</h1><table><tr>\(cells)</tr></table>
        <div class="gmail_quote">Verification code 771122</div>
        <p>© 2027 Atelier</p>
        """
        #expect(VerificationCode.find(in: message("Access code 998844", html: html, bulk: true)) == "012360")
        #expect(VerificationCode.find(in: message(html: "<b>Code de sécurité</b> <em>175&nbsp;980</em>")) == "175980")
        #expect(VerificationCode.find(in: message(html: "<p>Votre code de connexion</p><div hidden>674308</div>")) == nil)
    }

    @Test func ambiguousNumbers() {
        for text in [
            "Code de vérification : 123456 ou 654321", "Votre commande est prête. Code de retrait : 625319.",
            "Votre code promo 237899 expire demain", "Votre code postal est 75019",
            "Code de connexion : 6TzJR ou 25GgT", "Code de connexion : 757517 ou A45m8",
            "Steam Guard code: https://studio.example/code/4k9AZ", "Steam Guard code: aBc139@example.org",
            "YOUR STEAM GUARD CODE", "Code Steam Guard envoyé à studio2027.example",
            "Code de vérification : merci de consulter votre messagerie.",
            "Steam Guard code: 4dg9P\nSteam Guard code: 4DG9P",
            "Steam Guard. Commande 6ABG93Z", "Votre code promo : SUMMER22. Il expire dans 10 minutes.",
            "Code de connexion : 10-02-2027", "Code de connexion : " + String(repeating: "R3q", count: 40),
            "Pour obtenir un code de vérification : https://compte.example/validation/827364",
            "Code de connexion envoyé. Téléphone : 01 44 66 77 88", "Votre code de vérification expire en 2027.",
            "Problème de code de connexion. Commande 532982", "Facture 223344 pour demain",
            "Votre code de connexion : 4221 8723 4233 3374", "Bonjour\n> Votre code de sécurité : 662132",
            "Code de connexion : 784-894-7474"
        ] {
            #expect(VerificationCode.find(in: message(text)) == nil, "\(text)")
        }
    }

    @Test func exclusions() {
        var mail = message("Code de vérification : 012345")
        for label in ["SENT", "DRAFT", "SPAM", "TRASH"] {
            mail.meta.labelIds = [label]
            #expect(VerificationCode.find(in: mail) == nil)
        }
        #expect(VerificationCode.find(in: message("Code de connexion 013579", subject: "Fwd: Vérification")) == nil)
        #expect(VerificationCode.find(in: message("Merci !", html: "<blockquote>OTP: 622308</blockquote>")) == nil)
    }

    @Test func demo() async throws {
        let server = DemoServer(presentation: true)
        for _ in 0..<3 { await server.receiveCodeExample() }
        let examples = await server.examples()
        let samples = examples.messages.filter { $0.from.email == "connexion@studio-atlas.example" }
        let codes = try samples.map { sample in
            let code = try #require(VerificationCode.find(in: sample))
            #expect(sample.text.contains(code))
            return code
        }
        #expect(codes.map(\.count).sorted() == [5, 6, 19])
        #expect(codes.contains { $0.allSatisfy(\.isNumber) })
        #expect(codes.contains { $0.hasPrefix("pL7t-") && $0.hasSuffix("-kV4z") })
    }
}
