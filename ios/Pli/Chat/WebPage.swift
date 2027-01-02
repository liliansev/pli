import PliKit
import SwiftUI
import WebKit

/// Où mène un lien, écrit en clair.
private final class AddressCard: UIHostingController<AddressCard.Card> {
    struct Card: View {
        var url: URL
        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                if let host = url.host() { Text(host).font(.pli(15, 650)).foregroundStyle(Theme.foreground) }
                Text(url.absoluteString).font(.pli(13)).foregroundStyle(Theme.muted).lineLimit(4)
            }.padding(18).frame(width: 320, alignment: .leading).background(Theme.background)
        }
    }
    init(_ url: URL) {
        super.init(rootView: Card(url: url))
        view.backgroundColor = UIColor(Theme.background)
        preferredContentSize = sizeThatFits(in: CGSize(width: 320, height: 400))
    }
    @available(*, unavailable) required dynamic init?(coder: NSCoder) { nil }
}

/// La hauteur de la page, et le vide qu'on peut rogner en haut et en bas.
struct MailSize: Equatable {
    var height: CGFloat = 0
    var top: CGFloat = 0
    var bottom: CGFloat = 0
    /// Début du contenu, puis première ligne ou premier lien dans le coin droit.
    var first: CGFloat = 0
    var corner: CGFloat = .infinity
    /// Le fond de toute la page : une newsletter est souvent posée sur un gris très clair.
    var paper: [Double] = []
    /// Haut et bas de chaque ligne de texte du début.
    var lines: [Double] = []
    /// Le bas de chaque image du début.
    var pictures: [Double] = []
    /// Où couper l'aperçu : juste au-dessus de la ligne que la limite ou le voile rendrait illisible. `isClean` : dans un blanc, rien n'est coupé.
    func cut(_ limit: CGFloat) -> (height: CGFloat, isClean: Bool) {
        var cut = limit
        for _ in 0..<3 {
            let crossed = stride(from: 0, to: lines.count - 1, by: 2).filter { lines[$0] - top < cut && lines[$0 + 1] - top > cut - 12 }.map { lines[$0] - top }.min()
            guard let crossed, crossed < cut, crossed > limit * 0.72 else { break }
            cut = crossed
        }
        // Un grand blanc avant la suite ne se garde pas : le pied de la carte en tient lieu.
        let last = (stride(from: 1, to: lines.count, by: 2).map { lines[$0] - top } + pictures.map { $0 - top }).filter { $0 <= cut }.max()
        guard let last, cut - last > 16, last > limit * 0.5, !pictures.isEmpty else { return (cut, false) }
        return (last + 12, true)
    }
    var shown: CGFloat { height - top - bottom }
    /// À un point près, rien ne bougerait à l'écran.
    func isClose(to old: MailSize) -> Bool { abs(old.height - height) <= 1 && abs(old.shown - shown) <= 1 && old.first == first && old.corner == corner && (old.paper, old.lines, old.pictures) == (paper, lines, pictures) }
}
extension MailSize {
    /// Hauteur, vide du haut et du bas, début du contenu et du coin droit, trois teintes du fond, nombre d'images, leur bas, puis les lignes.
    init?(_ found: [Double]) {
        guard found.count >= 9, found[0] > 0, found.count >= 9 + Int(found[8]) else { return nil }
        let texts = 9 + Int(found[8])
        self.init(height: min(found[0], 60_000), top: max(0, found[1]).rounded(), bottom: max(0, found[2]).rounded(),
                  first: max(0, found[3]).rounded(.down), corner: max(0, found[4]), paper: Array(found[5..<8]),
                  lines: Array(found[texts...]), pictures: Array(found[9..<texts]))
    }
}

/// Les derniers aperçus déjà dessinés : revenir dans une discussion ne les redessine pas.
@MainActor @Observable final class MailPages: NSObject, WKNavigationDelegate {
    fileprivate struct Saved { let content: WebPage.Coordinator.Page; let page: WebPage.Page; let size: MailSize }
    @ObservationIgnored private var recent: [Saved] = []
    // Les dimensions survivent à la page : la place d'un e-mail est la bonne dès la première image.
    @ObservationIgnored private var sizes: [(id: String, width: CGFloat, size: MailSize)] = []

    func size(_ id: String, width: CGFloat) -> MailSize? { sizes.last { $0.id == id && abs(width - $0.width) < 1 }?.size }

    /// L’ouverture peut utiliser le tracé existant. Seul take restitue une page,
    /// après comparaison du HTML, de la politique des images et des couleurs.
    func hasPage(_ id: String) -> Bool {
        recent.contains { $0.content.id == id && $0.page.superview == nil }
    }

    fileprivate func take(_ content: WebPage.Coordinator.Page) -> Saved? {
        guard let i = recent.firstIndex(where: { $0.content.id == content.id }) else { return nil }
        let saved = recent.remove(at: i)
        guard saved.content == content, saved.page.superview == nil else { return nil }
        return saved
    }
    fileprivate func keep(_ saved: Saved) {
        sizes.removeAll { $0.id == saved.content.id }
        sizes.append((saved.content.id, saved.page.frame.width, saved.size))
        if sizes.count > 80 { sizes.removeFirst() }
        guard saved.content.html.utf8.count <= 2_000_000 else { return }
        saved.page.navigationDelegate = self
        recent.removeAll { $0.content.id == saved.content.id }
        recent.append(saved)
        if recent.count > 3 { recent.removeFirst() }
    }

    /// Deux pages vierges attendent, leur moteur déjà lancé : un e-mail et celui d'avant n'ont plus qu'à se dessiner.
    @ObservationIgnored private var spares: [WebPage.Page] = []
    fileprivate func fresh() -> WebPage.Page {
        defer { Task { warm() } }
        return spares.isEmpty ? .make() : spares.removeFirst()
    }
    func warm() {
        while spares.count < 2 {
            let page = WebPage.Page.make()
            page.loadHTMLString("", baseURL: nil)
            spares.append(page)
        }
    }

    // Au repos, une page ne navigue pas. Si le système libère son processus, elle sera recréée.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy { .cancel }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { recent.removeAll { $0.page === webView } }
}

/// La page prévient quand son texte est posé, puis à chaque image reçue. Rien ne la retient en mémoire.
private final class PageSignal: NSObject, WKScriptMessageHandler {
    weak var page: WebPage.Page?
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) { page?.onReady() }
}

/// Un e-mail mis en page par son auteur. Aucun de ses scripts ne s'exécute, et les liens s'ouvrent dans le navigateur.
struct WebPage: UIViewRepresentable {
    var id: String
    var cache: MailPages?
    var html: String
    /// Les images jointes au message, dès qu'elles arrivent : la place de chacune est déjà marquée dans la page.
    var pictures: [Int: String]
    /// Les couleurs du sombre, ou rien pour laisser l'e-mail tel quel.
    var paint: MailPaint?
    var hidesBlanks: Bool
    /// Lu en grand : la page défile et s'agrandit elle-même.
    var isFree = false
    /// Ce que la bulle laisse voir de la page, en hauteur.
    var shown: Range<CGFloat> = 0..<CGFloat.infinity
    @Binding var size: MailSize
    var follow: (URL, String) -> Void
    private var content: Coordinator.Page { .init(id: id, html: html, paint: paint) }

    final class Page: WKWebView {
        var onWidth: () -> Void = {}
        var onReady: () -> Void = {}
        /// Coupée par la bulle, la page garde toute sa hauteur : ce qui dépasse est invisible, et ne prend pas le doigt à ses voisins.
        var shown: Range<CGFloat> = 0..<CGFloat.infinity
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { super.point(inside: point, with: event) && shown.contains(point.y) }
        private var width: CGFloat = 0
        override func layoutSubviews() {
            super.layoutSubviews()
            if bounds.width != width { width = bounds.width; onWidth() }
        }

        /// Toutes les pages partagent la même mémoire. Elle disparaît avec l'app, et aucun cookie n'y entre.
        private static let store: WKWebsiteDataStore = {
            let store = WKWebsiteDataStore.nonPersistent()
            store.httpCookieStore.setCookiePolicy(.disallow)
            return store
        }()
        /// Notre seul script. Il vit dans un monde à part : ceux de l'e-mail restent interdits.
        private static let signal = WKUserScript(source: """
            if (document.documentElement.hasAttribute('data-pli-mail')) {
                let waits = false;
                const say = () => { waits = false; webkit.messageHandlers.pli.postMessage(0); };
                const soon = () => { if (!waits) { waits = true; setTimeout(say, 25); } };
                for (const name of ['load', 'error']) document.addEventListener(name, soon, true);
                say();
            }
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient)

        static func make() -> Page {
            let configuration = WKWebViewConfiguration()
            configuration.defaultWebpagePreferences.allowsContentJavaScript = false
            configuration.websiteDataStore = store
            configuration.dataDetectorTypes = []
            let signal = PageSignal()
            configuration.userContentController.addUserScript(Self.signal)
            configuration.userContentController.add(signal, contentWorld: .defaultClient, name: "pli")
            let page = Page(frame: .zero, configuration: configuration)
            signal.page = page
            page.overrideUserInterfaceStyle = .light
            // Tant que la page n'est pas dessinée, on voit la bulle et non un éclair blanc.
            page.isOpaque = false
            (page.backgroundColor, page.scrollView.backgroundColor) = (.clear, .clear)
            page.allowsLinkPreview = false
            page.scrollView.contentInsetAdjustmentBehavior = .never
            #if DEBUG
            page.isInspectable = true
            #endif
            return page
        }
    }

    func makeUIView(context: Context) -> Page {
        // En grand, profiter d’une page vierge déjà lancée, sans toucher à l’aperçu.
        let saved = isFree ? nil : cache?.take(content)
        let page = saved?.page ?? cache?.fresh() ?? .make()
        page.navigationDelegate = context.coordinator
        // Dans la discussion, l'appui long appartient à la bulle. En grand, il copie un lien ou une image.
        page.allowsLinkPreview = isFree
        page.uiDelegate = isFree ? context.coordinator : nil
        page.onWidth = { [weak coordinator = context.coordinator] in coordinator?.measure() }
        page.onReady = { [weak coordinator = context.coordinator] in coordinator?.ready() }
        page.scrollView.isScrollEnabled = isFree
        page.scrollView.contentInsetAdjustmentBehavior = isFree ? .automatic : .never
        context.coordinator.page = page
        if let saved {
            let coordinator = context.coordinator
            let previousWidth = page.frame.width
            coordinator.loaded = saved.content
            coordinator.isReady = true
            Task {
                guard coordinator.loaded == saved.content else { return }
                if abs(previousWidth - page.frame.width) < 1, coordinator.measured.height == 0 {
                    coordinator.measured = saved.size
                    coordinator.parent.size = saved.size
                }
                coordinator.measure()
                await coordinator.check()
            }
        }
        return page
    }
    func updateUIView(_ page: Page, context: Context) {
        context.coordinator.parent = self
        page.shown = shown
        let wanted = content
        guard context.coordinator.loaded != wanted else { return context.coordinator.fill() }
        context.coordinator.loaded = wanted
        context.coordinator.measured = MailSize()
        context.coordinator.load()
    }
    static func dismantleUIView(_ page: Page, coordinator: Coordinator) {
        coordinator.task?.cancel()
        page.onWidth = {}
        page.onReady = {}
        (page.navigationDelegate, page.uiDelegate) = (nil, nil)
        if !coordinator.parent.isFree, let cache = coordinator.parent.cache, let content = coordinator.loaded, !page.isLoading, coordinator.measured.height > 0 {
            page.removeFromSuperview()
            cache.keep(.init(content: content, page: page, size: coordinator.measured))
        } else { page.stopLoading() }
        coordinator.loaded = nil
        coordinator.page = nil
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        struct Page: Equatable { var id: String; var html: String; var paint: MailPaint? }
        var parent: WebPage
        var loaded: Page?
        /// Quand iOS a arrêté la page pour la dernière fois.
        var fell: Date?
        var measured = MailSize()
        var isReady = false
        var filled: Set<Int> = []
        weak var page: WebPage.Page?
        var task: Task<Void, Never>?
        init(_ parent: WebPage) { self.parent = parent }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            if action.navigationType == .linkActivated {
                if let url = action.request.url { await follow(url, in: webView) }
                return .cancel
            }
            // Seul le texte qu'on a donné se charge : ni redirection, ni formulaire.
            return action.navigationType == .other && action.request.url?.absoluteString == "about:blank" ? .allow : .cancel
        }
        private func follow(_ url: URL, in webView: WKWebView) async {
            let script = "return [...document.links].filter(link => link.href === url).slice(0, 20).map(link => link.innerText)"
            let texts = try? await webView.callAsyncJavaScript(script, arguments: ["url": url.absoluteString], contentWorld: .defaultClient) as? [String]
            parent.follow(url, texts?.first { LinkCheck.lie($0, url) != nil } ?? "")
        }
        /// Un lien tenu montre sa vraie adresse. L'aperçu du système ouvrirait la page chez l'expéditeur. Une image garde le menu du système.
        func webView(_ webView: WKWebView, contextMenuConfigurationFor element: WKContextMenuElementInfo) async -> UIContextMenuConfiguration? {
            guard let url = element.linkURL else { return nil }
            return UIContextMenuConfiguration(previewProvider: { AddressCard(url) }, actionProvider: { [weak self, weak webView] _ in
                UIMenu(children: [
                    UIAction(title: "Ouvrir le lien", image: UIImage(systemName: "safari")) { _ in Task { if let webView { await self?.follow(url, in: webView) } } },
                    UIAction(title: "Copier le lien", image: UIImage(systemName: "doc.on.doc")) { _ in UIPasteboard.general.url = url },
                ])
            })
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { measure() }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            // iOS arrête les pages quand la mémoire manque : elles se rechargent. Mais pas sans fin, si c'est l'e-mail qui les fait tomber.
            guard loaded != nil, fell.map({ $0.timeIntervalSinceNow < -5 }) ?? true else { return }
            fell = Date()
            load()
        }
        /// Tout est à reposer, les images jointes aussi.
        func load() {
            guard let loaded, let page else { return }
            (isReady, filled) = (false, [])
            page.loadHTMLString(loaded.html, baseURL: nil)
            measureWhileLoading()
        }
        /// Une page gardée de côté a pu être arrêtée sans que personne ne l'entende.
        func check() async {
            guard let page, let before = loaded else { return }
            let isThere = try? await page.callAsyncJavaScript("return document.documentElement.hasAttribute('data-pli-mail')", contentWorld: .defaultClient) as? Bool
            if isThere != true, loaded == before, isReady { load() }
        }

        func ready() {
            isReady = true
            fill()
            measure()
        }
        /// Pose les images jointes à leur place. La page préviendra quand elles seront dessinées.
        func fill() {
            let new = parent.pictures.filter { !filled.contains($0.key) }
            guard isReady, !new.isEmpty, let page else { return }
            filled.formUnion(new.keys)
            let script = """
                // Décoder hors de la page : le texte ne disparaît plus derrière
                // un cadre vide entre le changement de source et sa première image.
                if (visible) await Promise.all(Object.values(pictures).map(async source => {
                    const image = new Image();
                    image.src = source;
                    try { await image.decode(); } catch {}
                }));
                const put = text => text.replace(/data:image\\/gif;base64,[^#"')]*#pli-(\\d+)-/g, (mark, n) => pictures[n] ?? mark);
                for (const name of ['src', 'background', 'style'])
                    for (const one of document.querySelectorAll(`[${name}*="#pli-"]`)) one.setAttribute(name, put(one.getAttribute(name)));
                for (const sheet of document.querySelectorAll('style')) if (sheet.textContent.includes('#pli-')) sheet.textContent = put(sheet.textContent);
                """
            let pictures = Dictionary(uniqueKeysWithValues: new.map { (String($0.key), $0.value) })
            let visible = measured.height > 0
            Task { _ = try? await page.callAsyncJavaScript(script, arguments: ["pictures": pictures, "visible": visible], contentWorld: .defaultClient) }
        }

        /// La page dit elle-même quand son texte et ses images sont là. Une première image manquante ne doit pas masquer le texte.
        func measureWhileLoading() {
            task?.cancel()
            task = Task {
                for pause in [160, 400, 1000, 2000, 4000] {
                    try? await Task.sleep(for: .milliseconds(pause))
                    // Une hauteur, et plus rien à attendre. Sans elle, on insiste : une image jointe qui n'arrive jamais cacherait l'e-mail.
                    guard !Task.isCancelled, let page, page.isLoading || measured.height == 0 else { return }
                    measure(late: true)
                }
            }
        }
        /// Prépare la page une fois lue, puis donne sa hauteur. Les newsletters ont une largeur fixe : on les réduit au lieu de les couper.
        func measure(late: Bool = false) {
            guard let page, page.frame.width > 10, loaded != nil else { return }
            let (paint, current, width, script) = (parent.paint, loaded, page.frame.width, ruler)
            Task {
                let values: [String: Any] = ["late": late, "inset": MailWeb.inset, "control": MailWeb.control, "paper": paint?.paper ?? [], "ink": paint?.ink ?? [], "tint": paint?.link ?? []]
                guard let found = try? await page.callAsyncJavaScript(script, arguments: values, contentWorld: .defaultClient) as? [Double],
                      let size = MailSize(found), loaded == current, abs(page.frame.width - width) < 1 else { return }
                measured = size
                if !size.isClose(to: parent.size) { parent.size = size }
            }
        }
        /// Le script qui prépare la page et la mesure. Il répond 0 tant que c'est trop tôt.
        private var ruler: String {
            let paint = parent.paint
            return """
                const body = document.body, root = document.documentElement;
                if (!body || !root.hasAttribute('data-pli-mail')) return 0;
                const styled = !document.querySelector('link[rel~=stylesheet]');
                { const all = \(parent.hidesBlanks); \(MailPaint.blanks) }
                if (!root.dataset.pli) {
                    if (document.readyState !== 'complete' && !late && !(document.readyState === 'interactive' && styled)) return 0;
                    root.dataset.pli = 1;
                    \(paint == nil ? "" : "{ \(MailPaint.script) }")
                }
                \(paint == nil ? "" : MailPaint.halo)
                \(Reader.mailLayout(sides: parent.isFree ? "" : MailPaint.sides))
                const height = Math.ceil(Math.max(body.getBoundingClientRect().height, body.scrollHeight * zoom));
                \(MailPaint.hollow)
                \(Reader.waitForPictures)
                \(Reader.keepLayout)
                \(MailPaint.sheet)
                \(MailPaint.lines)
                // WebKit peut encore présenter la première image du document
                // quand SwiftUI reçoit la mesure. Dévoiler le texte dans la même
                // mise en page que ses marges, jamais avec celles de l’expéditeur.
                root.style.removeProperty('opacity');
                const beginning = hollow[0] * height;
                return [height, beginning - (flush[0] ? 0 : 18), hollow[1] * height - (flush[1] ? 0 : 18),
                        beginning, corner, ...sheet, pictures.length, ...pictures, ...lines];
                """
        }
    }
}
