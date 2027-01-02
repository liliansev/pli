#if os(macOS)
import Testing
import WebKit
@testable import PliKit

/// Mesures réelles du lecteur commun au Mac et à l’iPhone, sans aucune ressource distante.
@MainActor @Suite struct MailLayoutTests {
    private func reader() async throws -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let page = WKWebView(frame: CGRect(x: 0, y: 0, width: 374, height: 500), configuration: config)
        page.loadHTMLString("<!doctype html><html><body></body></html>", baseURL: nil)
        for _ in 0..<200 where page.isLoading { try await Task.sleep(for: .milliseconds(10)) }
        return page
    }

    @Test func textDoesNotWaitForAnImageFurtherDown() async throws {
        let page = try await reader()
        let script = """
            document.body.innerHTML = '<div>Premier paragraphe</div><img src="' + source + '">';
            const canRead = late => {
                const firstText = document.querySelector('div').getBoundingClientRect().top;
                \(Reader.waitForPictures)
                return 1;
            };
            const textFirst = canRead(false);
            document.body.prepend(document.images[0]);
            document.images[0].style.display = 'block';
            document.images[0].style.height = '40px';
            const waiting = canRead(false);
            document.images[0].height = 40;
            return [textFirst, waiting, canRead(false), canRead(true)];
            """
        let result = try await page.callAsyncJavaScript(script, arguments: [
            "source": Reader.blank + "#pli-1-"
        ], contentWorld: .defaultClient) as? [Int]
        #expect(result == [1, 0, 1, 1])
    }

    @Test func latePictureDoesNotRewrapTheFirstParagraph() async throws {
        let page = try await reader()
        let script = """
            const body = document.body, root = document.documentElement;
            body.innerHTML = '<p>' + 'Une lettre au bord de la mer. '.repeat(12) + '</p>';
            const measure = () => {
                \(Reader.mailLayout())
                \(Reader.keepLayout)
                const r = document.querySelector('p').getBoundingClientRect();
                return [r.left, r.top, r.width, r.height];
            };
            const before = measure();
            const image = new Image();
            image.width = 620;
            image.height = 240;
            body.append(image);
            return [before, measure()];
            """
        let result = try await page.callAsyncJavaScript(script, arguments: ["inset": 14], contentWorld: .defaultClient) as? [[Double]]
        let positions = try #require(result)
        #expect(positions[0] == positions[1])
    }

    @Test func textKeepsItsGutterAfterScaling() async throws {
        let page = try await reader()
        let script = """
            const body = document.body, root = document.documentElement;
            body.style.cssText = style;
            body.innerHTML = '<table cellspacing="0" cellpadding="0" width="' + width + '"><tr><td style="' + cell + '">Bonjour</td></tr></table>';
            \(Reader.mailLayout())
            const range = document.createRange();
            range.selectNodeContents(document.querySelector('td'));
            const rect = range.getBoundingClientRect();
            const edge = document.querySelector('table').getBoundingClientRect().right;
            return [rect.left, rect.top, viewport - edge];
            """
        for (style, width, cell, expected) in [
            ("padding:20px", "100%", "", 14.0),
            ("margin:20px", "100%", "", 14.0),
            ("margin:0;padding:0;width:100%", "100%", "", 14.0),
            ("margin:0", "600", "", 14.0),
            ("padding:20px", "100%", "padding:24px", 24.0)
        ] {
            let result = try await page.callAsyncJavaScript(script, arguments: [
                "style": style, "width": width, "cell": cell, "inset": 14
            ], contentWorld: .defaultClient) as? [Double]
            let edges = try #require(result)
            #expect(abs(edges[0] - expected) <= 1, "Gauche : \(style), \(width), \(cell)")
            #expect(edges[1] >= 13)
            // Le tableau qui porte sa propre marge peut garder son fond jusqu’au bord.
            if cell.isEmpty { #expect(edges[2] >= 13) }
        }
    }
}
#endif
