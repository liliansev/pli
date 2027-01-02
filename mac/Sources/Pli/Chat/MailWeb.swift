import PliKit
import SwiftUI
import WebKit

/// La hauteur de la page, et le vide qu'on peut rogner en haut et en bas.
struct MailSize: Equatable {
    var height: CGFloat = 0
    var top: CGFloat = 0
    var bottom: CGFloat = 0
    /// Le fond de toute la page : une newsletter est souvent posée sur un gris très clair.
    var paper: [Double] = []
    /// Haut et bas de chaque ligne de texte du début.
    var lines: [Double] = []
    /// Où couper l'aperçu : juste au-dessus de la ligne que la limite ou le voile rendrait illisible.
    func cut(_ limit: CGFloat) -> CGFloat {
        var cut = limit
        for _ in 0..<3 {
            let crossed = stride(from: 0, to: lines.count - 1, by: 2).filter { lines[$0] - top < cut && lines[$0 + 1] - top > cut - 12 }.map { lines[$0] - top }.min()
            guard let crossed, crossed < cut, crossed > limit * 0.72 else { break }
            cut = crossed
        }
        return cut
    }
    var shown: CGFloat { height - top - bottom }
}

/// Les derniers aperçus déjà dessinés. Le HTML comprend la politique d'images et les fichiers
/// intégrés : changer l'un d'eux, ou le thème, impose une nouvelle mise en page.
@MainActor @Observable final class MailPages: NSObject, WKNavigationDelegate {
    fileprivate struct Saved {
        let content: WebPage.Coordinator.Page
        let page: WebPage.Page
        let size: MailSize
    }
    @ObservationIgnored private var recent: [Saved] = []
    /// Même durée de vie que la boîte ouverte. Aucune vignette ne traverse un changement de compte.
    @ObservationIgnored let thumbnails: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 12 * 1024 * 1024
        return cache
    }()
    // Garder les dimensions indépendamment de WebKit. Même une page réutilisée
    // ne rend sa taille à SwiftUI qu'après la première mise en page.
    @ObservationIgnored private var heights: [(id: String, width: CGFloat, size: MailSize)] = []

    fileprivate func layout(_ id: String, width: CGFloat) -> MailSize? {
        heights.last { $0.id == id && abs(width - $0.width) < 1 }?.size
    }

    /// Seules les pages encore en mémoire peuvent être affichées dès la première image.
    /// La vérification complète du contenu et des droits d’images reste dans take.
    func readySize(_ id: String, width: CGFloat) -> MailSize? {
        recent.first { $0.content.id == id && $0.page.superview == nil && abs(width - $0.page.frame.width) < 1 }?.size
    }

    fileprivate func take(_ content: WebPage.Coordinator.Page) -> Saved? {
        guard let i = recent.firstIndex(where: { $0.content.id == content.id }) else { return nil }
        let saved = recent.remove(at: i)
        guard saved.content == content, saved.page.superview == nil else { return nil }
        return saved
    }

    fileprivate func keep(_ saved: Saved) {
        heights.removeAll { $0.id == saved.content.id }
        heights.append((saved.content.id, saved.page.frame.width, saved.size))
        if heights.count > 48 { heights.removeFirst() }
        guard saved.content.html.utf8.count <= 4_000_000 else { return }
        saved.page.navigationDelegate = self
        recent.removeAll { $0.content.id == saved.content.id }
        recent.append(saved)
        if recent.count > 4 { recent.removeFirst() }
    }

    /// Une page vierge attend, son moteur déjà lancé : le premier e-mail ouvert n'a plus qu'à se dessiner.
    @ObservationIgnored private var spare: WebPage.Page?
    fileprivate func fresh() -> WebPage.Page {
        defer { Task { warm() } }
        guard let page = spare else { return .make() }
        spare = nil
        return page
    }
    func warm() {
        guard spare == nil else { return }
        let page = WebPage.Page.make()
        page.loadHTMLString("", baseURL: nil)
        spare = page
    }

    // Au repos, une page ne navigue pas. Si macOS libère son processus, elle sera recréée.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy { .cancel }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { recent.removeAll { $0.page === webView } }
}

/// La page prévient quand son texte est posé, puis à chaque image reçue. Rien ne la retient en mémoire.
private final class PageSignal: NSObject, WKScriptMessageHandler {
    weak var page: WebPage.Page?
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) { page?.onReady() }
}

/// Un e-mail mis en page par son auteur. Aucun script ne s'exécute, et les liens s'ouvrent dans le navigateur.
private struct WebPage: NSViewRepresentable {
    var id: String
    var cache: MailPages?
    var html: String
    /// Les images jointes au message, dès qu'elles arrivent : la place de chacune est déjà marquée dans la page.
    var pictures: [Int: String]
    /// Les couleurs du sombre, ou rien pour laisser l'e-mail tel quel.
    var paint: MailPaint?
    var hidesBlanks: Bool
    /// Ce que la bulle laisse voir de la page, en hauteur.
    var shown: Range<CGFloat>
    @Binding var size: MailSize
    var previewed: (() -> Void)?
    /// Un lien cliqué, et le texte qu'il affichait.
    var follow: (URL, String) -> Void
    /// Le menu du clic droit.
    var actions: () -> [NSMenuItem]
    private var content: Coordinator.Page { .init(id: id, html: html, paint: paint) }

    /// Le défilement traverse l'e-mail : c'est la discussion qui bouge.
    final class Page: WKWebView {
        override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }
        /// Coupée, la page garde toute sa hauteur sous la bulle : un clic n'y atteint que ce qu'on voit.
        /// Son vide du haut déborde aussi, sur le bandeau « Images bloquées » et ce qui le précède.
        override func hitTest(_ point: NSPoint) -> NSView? {
            let place = convert(point, from: superview)
            return visibleRect.contains(place) && shown.contains(place.y) ? super.hitTest(point) : nil
        }
        /// Ce que la bulle laisse voir de la page, en hauteur.
        var shown: Range<CGFloat> = 0..<CGFloat.infinity
        override func keyDown(with event: NSEvent) { if !KeyReturn.give(event) { super.keyDown(with: event) } }
        /// Les actions du message, au lieu de celles d'un navigateur : ici, « Recharger » ne veut rien dire. Copier reste possible.
        var actions: () -> [NSMenuItem] = { [] }
        private static let kept = ["WKMenuItemIdentifierCopy": "Copier la sélection", "WKMenuItemIdentifierCopyLink": "Copier le lien", "WKMenuItemIdentifierCopyImage": "Copier l’image"]
        override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
            let copies = menu.items.filter { item in
                guard let title = item.identifier.flatMap({ Self.kept[$0.rawValue] }) else { return false }
                item.title = title
                return true
            }
            let own = actions()
            menu.items = copies + (copies.isEmpty || own.isEmpty ? [] : [.separator()]) + own
        }
        /// Recouverte, la page n'entend plus la souris : ses liens ne s'allument pas et le curseur reste une flèche.
        var isBehind = false { didSet { if isBehind != oldValue { hush() } } }
        private var hushed: [NSTrackingArea] = []
        private func hush() {
            if isBehind { hushed = trackingAreas; hushed.forEach(removeTrackingArea) }
            else { hushed.filter { !trackingAreas.contains($0) }.forEach(addTrackingArea); hushed = [] }
        }
        var onWidth: () -> Void = {}
        var onReady: () -> Void = {}

        // Quand une WKWebView revient dans la fenêtre, WebKit remet ses calques
        // une image plus tard. Garder le début de la page avec elle, seulement en mémoire.
        var preview: NSImage?
        private final class Cover: NSImageView {
            override func hitTest(_ point: NSPoint) -> NSView? { nil }
        }
        private weak var cover: NSImageView?
        func uncover() { cover?.removeFromSuperview() }
        func coverUntilPainted() {
            guard let preview, abs(preview.size.width - bounds.width) < 1 else { return }
            let image = Cover(frame: CGRect(origin: .zero, size: preview.size))
            image.image = preview
            image.setAccessibilityElement(false)
            addSubview(image, positioned: .above, relativeTo: nil)
            cover = image
            Task { [weak image] in
                try? await Task.sleep(for: .milliseconds(90))
                image?.removeFromSuperview()
            }
        }

        /// Toutes les pages partagent la même mémoire : les images déjà vues reviennent aussitôt, et leur moteur est déjà lancé.
        /// Elle disparaît avec l'app, et aucun cookie n'y entre.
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
            let signal = PageSignal()
            configuration.userContentController.addUserScript(Self.signal)
            configuration.userContentController.add(signal, contentWorld: .defaultClient, name: "pli")
            let page = Page(frame: .zero, configuration: configuration)
            signal.page = page
            page.appearance = NSAppearance(named: .aqua)
            // Tant que la page n'est pas dessinée, on voit la bulle et non un éclair blanc.
            page.setValue(false, forKey: "drawsBackground")
            #if DEBUG
            // Les essais se passent derrière les autres fenêtres, où WebKit cesse sinon de dessiner.
            page.setValue(false, forKey: "windowOcclusionDetectionEnabled")
            #endif
            return page
        }
        override func setFrameSize(_ size: NSSize) {
            let changed = size.width != frame.width
            super.setFrameSize(size)
            if changed { onWidth() }
        }
    }

    func makeNSView(context: Context) -> Page {
        let saved = cache?.take(content)
        let page = saved?.page ?? cache?.fresh() ?? .make()
        page.navigationDelegate = context.coordinator
        page.onWidth = { [weak coordinator = context.coordinator] in coordinator?.measure() }
        page.onReady = { [weak coordinator = context.coordinator] in coordinator?.ready() }
        context.coordinator.page = page
        if let saved {
            #if DEBUG
            Pilot.shared.reusedPages += 1
            #endif
            let coordinator = context.coordinator
            let previousWidth = page.frame.width
            page.coverUntilPainted()
            coordinator.loaded = saved.content
            coordinator.isReady = true
            Task {
                guard coordinator.loaded == saved.content else { return }
                // La fenêtre a pu changer de largeur pendant qu'on lisait une autre discussion.
                if abs(previousWidth - page.frame.width) < 1, coordinator.measured.height == 0 {
                    coordinator.measured = saved.size
                    coordinator.parent.size = saved.size
                }
                coordinator.measure()
            }
        }
        return page
    }
    func updateNSView(_ page: Page, context: Context) {
        context.coordinator.parent = self
        page.actions = actions
        page.shown = shown
        page.isBehind = context.environment.cover?.isBehind == true
        let wanted = content
        guard context.coordinator.loaded != wanted else { return context.coordinator.fill() }
        page.uncover()
        page.preview = nil
        context.coordinator.previewTask?.cancel()
        context.coordinator.loaded = wanted
        (context.coordinator.isReady, context.coordinator.filled) = (false, [])
        context.coordinator.revived = 0
        context.coordinator.measured = MailSize()
        #if DEBUG
        Pilot.shared.newPages += 1
        #endif
        page.underPageBackgroundColor = paint.map { NSColor(srgbRed: $0.paper[0] / 255, green: $0.paper[1] / 255, blue: $0.paper[2] / 255, alpha: 1) } ?? .white
        page.loadHTMLString(html, baseURL: nil)
        context.coordinator.measureWhileLoading()
    }
    static func dismantleNSView(_ page: Page, coordinator: Coordinator) {
        coordinator.task?.cancel()
        coordinator.previewTask?.cancel()
        page.uncover()
        page.onWidth = {}
        page.onReady = {}
        page.actions = { [] }
        page.isBehind = false
        page.navigationDelegate = nil
        if let cache = coordinator.parent.cache, let content = coordinator.loaded,
           !page.isLoading, coordinator.measured.height > 0 {
            cache.keep(.init(content: content, page: page, size: coordinator.measured))
        } else { page.stopLoading() }
        coordinator.loaded = nil
        coordinator.page = nil
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate {
        struct Page: Equatable { var id: String; var html: String; var paint: MailPaint? }
        var parent: WebPage
        var loaded: Page?
        /// Combien de fois cette page a été relancée.
        var revived = 0
        var measured = MailSize()
        /// Le texte est dans la page.
        var isReady = false
        var filled: Set<Int> = []
        weak var page: WebPage.Page?
        var task: Task<Void, Never>?
        var previewTask: Task<Void, Never>?
        init(_ parent: WebPage) { self.parent = parent }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            if action.navigationType == .linkActivated {
                if let url = action.request.url {
                    let script = "return [...document.links].filter(link => link.href === url).slice(0, 20).map(link => link.innerText)"
                    let texts = try? await webView.callAsyncJavaScript(script, arguments: ["url": url.absoluteString], contentWorld: .defaultClient) as? [String]
                    parent.follow(url, texts?.first { LinkCheck.lie($0, url) != nil } ?? "")
                }
                return .cancel
            }
            // Seul le texte qu'on a donné se charge : ni redirection, ni formulaire.
            return action.navigationType == .other && action.request.url?.absoluteString == "about:blank" ? .allow : .cancel
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // Le chargement de la page peut finir avant celui des pièces jointes.
            // Le même délai de secours reste valable dans les deux cas.
            measure()
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            // macOS arrête parfois ce qui dessine la page, pour reprendre de la mémoire. On la recharge avec ses images :
            // tout de suite, puis en laissant souffler le Mac, et pas en boucle si c'est la page qui échoue.
            // Sa hauteur ne vaut plus rien : sans elle, la page n'est pas gardée pour plus tard, vide.
            measured = MailSize()
            previewTask?.cancel()
            page?.preview = nil
            parent.size = MailSize()
            guard let loaded, revived < 5 else { return }
            let pause = revived == 0 ? 0 : 5
            revived += 1
            (isReady, filled) = (false, [])
            task?.cancel()
            task = Task { [weak self, weak webView] in
                try? await Task.sleep(for: .seconds(pause))
                guard !Task.isCancelled, let self, let webView, self.loaded == loaded else { return }
                webView.loadHTMLString(loaded.html, baseURL: nil)
                measureWhileLoading()
            }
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
                const put = text => text.replace(/data:image\\/gif;base64,[^#"')]*#pli-(\\d+)-/g, (mark, n) => pictures[n] ?? mark);
                for (const name of ['src', 'background', 'style'])
                    for (const one of document.querySelectorAll(`[${name}*="#pli-"]`)) one.setAttribute(name, put(one.getAttribute(name)));
                for (const sheet of document.querySelectorAll('style')) if (sheet.textContent.includes('#pli-')) sheet.textContent = put(sheet.textContent);
                """
            let pictures = Dictionary(uniqueKeysWithValues: new.map { (String($0.key), $0.value) })
            Task { _ = try? await page.callAsyncJavaScript(script, arguments: ["pictures": pictures], contentWorld: .defaultClient) }
        }

        /// Les événements de la page assurent la suite dès la première mesure.
        func measureWhileLoading() {
            task?.cancel()
            task = Task {
                for pause in [160, 400, 1000, 2000, 4000] {
                    try? await Task.sleep(for: .milliseconds(pause))
                    guard !Task.isCancelled, let page, page.isLoading || measured.height == 0 else { return }
                    measure(late: true)
                }
            }
        }
        private func savePreview() {
            guard parent.cache != nil, let page else { return }
            previewTask?.cancel()
            previewTask = Task { [weak page, weak self] in
                do { try await Task.sleep(for: .milliseconds(90)) } catch { return }
                guard let page, page.window != nil, !Task.isCancelled,
                      page.bounds.width > 10, page.bounds.width <= 700 else { return }
                let config = WKSnapshotConfiguration()
                config.rect = CGRect(x: 0, y: 0, width: page.bounds.width, height: min(page.bounds.height, 620))
                guard let preview = try? await page.takeSnapshot(configuration: config), !Task.isCancelled else { return }
                page.preview = preview
                self?.parent.previewed?()
            }
        }

        /// Prépare la page une fois lue, puis donne sa hauteur. Les newsletters ont une largeur fixe : on les réduit au lieu de les couper.
        func measure(late: Bool = false) {
            guard let page, page.frame.width > 10, loaded != nil else { return }
            let (paint, current, width) = (parent.paint, loaded, page.frame.width)
            let script = """
                const body = document.body, root = document.documentElement;
                if (!body || !root.hasAttribute('data-pli-mail')) return 0;
                const styled = !document.querySelector('link[rel~=stylesheet]');
                { const all = \(parent.hidesBlanks); \(MailPaint.blanks) }
                if (!root.dataset.pli) {
                    if (document.readyState !== 'complete' && !late && !(document.readyState === 'interactive' && styled)) return 0;
                    root.dataset.pli = 1;
                    // Au survol, l'adresse où mène vraiment le lien.
                    for (const link of [...document.links].slice(0, 2000)) link.title = link.href.slice(0, 180);
                    \(paint == nil ? "" : "{ \(MailPaint.script) }")
                }
                \(paint == nil ? "" : MailPaint.halo)
                \(Reader.mailLayout())
                const height = Math.ceil(Math.max(body.getBoundingClientRect().height, body.scrollHeight * zoom));
                \(MailPaint.hollow)
                \(Reader.waitForPictures)
                \(Reader.keepLayout)
                \(MailPaint.sheet)
                \(MailPaint.lines)
                return [height, hollow[0] * height, hollow[1] * height, ...sheet, ...lines];
                """
            Task {
                let values: [String: Any] = ["late": late, "inset": 16, "paper": paint?.paper ?? [], "ink": paint?.ink ?? []]
                guard let found = try? await page.callAsyncJavaScript(script, arguments: values, contentWorld: .defaultClient) as? [Double],
                      found.count >= 6, found[0] > 0, loaded == current, abs(page.frame.width - width) < 1 else { return }
                // On garde une marge : le texte ne touche pas le bord de la bulle.
                let size = MailSize(height: min(found[0], 60_000), top: max(0, found[1] - 18).rounded(), bottom: max(0, found[2] - 18).rounded(), paper: Array(found[3..<6]), lines: Array(found[6...]))
                #if DEBUG
                if measured.height == 0 { Pilot.shared.note("e-mail visible") }
                #endif
                if measured != size || page.preview == nil { savePreview() }
                measured = size
                if abs(parent.size.height - size.height) > 1 || abs(parent.size.shown - size.shown) > 1 || parent.size.paper != size.paper || parent.size.lines != size.lines { parent.size = size }
            }
        }
    }
}

struct MailMeasured: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// Le fond de l'e-mail, quand ce n'est pas celui de la bulle : elle le prolonge jusqu'à son pied.
struct MailPaper: PreferenceKey {
    static let defaultValue: Color? = nil
    static func reduce(value: inout Color?, nextValue: () -> Color?) { value = value ?? nextValue() }
}

struct MailWeb: View {
    @Environment(AppModel.self) private var app
    @Environment(MailPages.self) private var pages: MailPages?
    @Environment(\.colorScheme) private var scheme
    var box: Mailbox
    var message: Message
    var full = false
    var previewWidth: CGFloat = 0
    /// Le pointeur est sur le message : tous les outils se montrent.
    var over = false
    /// Tab est arrivé sur ses outils : ils se montrent comme sous la souris.
    @FocusState private var reached: Bool
    /// Dans la discussion, un e-mail long n'est qu'un aperçu, tant qu'on ne demande pas la suite.
    var crop = Crop.small
    var isOpen = false
    var open: () -> Void = {}
    /// Le haut de l'e-mail suit celui de la bulle.
    var rounding: CGFloat = 0
    /// Ce que propose le clic droit, comme la petite flèche à côté du message.
    var entries: [[Entry]] = []
    var react: ((String) -> Void)?
    @State var size = MailSize()
    var isTall: Binding<Bool?> = .constant(nil)
    var previewed: (() -> Void)? = nil
    var preparing = false
    @State private var pictures: [Int: String] = [:]
    @State private var showsImages = false
    @State private var fallback = false
    @State private var attempt = 0

    private var sender: String { message.from.email }
    // Même avec WebKit actif, seuls les fichiers locaux peuvent illustrer la présentation.
    private var images: Bool { !preparing && !Start.isPresentation && (showsImages || box.loadsImages(of: message)) }
    private var hasRemote: Bool { Reader.page(message, images: images, own: !full).hasRemote }
    private var paint: MailPaint? {
        guard scheme == .dark, Look.shared.darkensMail, !app.plainMails.contains(message.id) else { return nil }
        return MailPaint(paper: NSColor(full ? Theme.background : Theme.bubble), ink: Theme.Ink.bubble)
    }

    private var page: String {
        // Les images glissées dans l'e-mail voyagent en pièces jointes. Leur place est marquée : le texte n'attend pas leur arrivée.
        let html = Reader.placing(message.embedded.map { ($0.file.cid ?? "", "\(Reader.blank)#pli-\($0.place)-") }, in: Reader.page(message, images: images, own: !full).html)
        return """
            <!doctype html><html data-pli-mail><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="\(Reader.policy(images: images))"><meta name="referrer" content="no-referrer">
            <style>html{overflow:hidden}body{margin:0;background:#fff;color:#1a2036;font:14px/1.5 -apple-system,sans-serif;overflow-wrap:anywhere}img{max-width:100%}</style></head>\(html)</html>
            """
    }

    private func readPictures() async {
        guard !preparing else { return }
        await withTaskGroup(of: (Int, String)?.self) { group in
            for (place, file) in message.embedded where pictures[place] == nil {
                group.addTask { await box.picture(file).map { (place, "data:\(file.mime);base64,\($0.base64EncodedString())") } }
            }
            for await case let (place, picture)? in group { pictures[place] = picture }
        }
    }

    /// Le bouton de dépliage occupe sa place dès la mesure de la page.
    private var measurement: Binding<MailSize> {
        Binding(get: { size }, set: { value in
            size = value
            let tall = value.shown > crop.most
            if isTall.wrappedValue != tall { isTall.wrappedValue = tall }
        })
    }

    var body: some View {
        let drawn = size.height > 0
        // Une page réutilisée retrouve sa coupe exacte dès le premier tracé.
        let layout = !drawn && !full ? pages?.layout(message.id, width: previewWidth) ?? size : size
        let top = full ? 0 : layout.top
        let height = full ? size.height : (layout.height > 0 ? layout.shown : crop.kept)
        let tall = !full && height > crop.most, long = tall && !isOpen
        let paint = paint
        let sheet = full || paint != nil ? nil : self.sheet
        let paper = !drawn || paint != nil ? (full ? Theme.background : Theme.bubble) : sheet ?? .white
        // Une page blanche posée dans la bulle a ses coins ; une page de la couleur de la bulle n'en montre pas.
        let foot: CGFloat = !full && paint == nil && sheet == nil ? 12 : 0
        let shown = long ? layout.cut(crop.kept).rounded() : max(height, full || fallback ? 150 : 40)
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                if !Start.isPresentation, !images, hasRemote { blocked }
                ZStack(alignment: .top) {
                    paper
                    // Ni la lecture en grand ni une autorisation d'images ponctuelle ne survivent à la fermeture.
                    WebPage(id: message.id, cache: full || showsImages ? nil : pages, html: page, pictures: pictures, paint: paint, hidesBlanks: !images, shown: top..<(top + shown), size: measurement, previewed: previewed, follow: app.follow) {
                        (react.map { [.reactions($0), .separator()] } ?? []) + EntryItem.items(entries)
                    }
                        .id(attempt)
                        // WebKit dessine toute la zone visible tout de suite, même pendant sa première mesure.
                        .frame(height: max(layout.height, shown, 60)).offset(y: -top)
                        .opacity(drawn ? 1 : 0).allowsHitTesting(drawn).accessibilityHidden(!drawn)
                    if !drawn, fallback { plainPreview.frame(height: shown) }
                    else if !drawn, full { ChatLoading().frame(height: shown) }
                }
                .frame(height: shown, alignment: .top).clipped()
                .overlay(alignment: .bottom) { if long, drawn { Veil(color: paper, height: 44).contentShape(.rect).onTapGesture(perform: open) } }
                .overlay(alignment: .topTrailing) { if !full, size.height > 0 { tools(tall: tall) } }
            }
            .clipShape(.rect(topLeadingRadius: rounding, bottomLeadingRadius: foot, bottomTrailingRadius: foot, topTrailingRadius: rounding, style: .continuous))
        }
        .task(id: drawn ? nil : attempt) {
            guard !drawn else { fallback = false; return }
            do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            if !Task.isCancelled, size.height == 0 { fallback = true }
        }
        .preference(key: MailMeasured.self, value: drawn || fallback)
        .preference(key: MailPaper.self, value: sheet)
        .onChange(of: tall, initial: true) { _, now in
            if drawn && isTall.wrappedValue != now { isTall.wrappedValue = now }
        }
        // De retour en ligne, celles qui manquaient sont redemandées.
        .task(id: box.isOffline) { await readPictures() }
        .accessibilityElement(children: .contain).accessibilityLabel("E-mail : \(message.subject.isEmpty ? "sans objet" : message.subject)")
    }

    /// Si le moteur de rendu est indisponible, laisser au moins le texte et une issue.
    private var plainPreview: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(message.text.isEmpty ? message.snippet : message.text)
                .font(.pli(14)).lineLimit(full ? 3 : 7).textSelection(.enabled)
            Button("Réessayer la mise en page") { attempt += 1 }.buttonStyle(.pliWord)
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(Theme.foreground)
    }

    /// Seulement un fond très clair : l'heure, écrite par-dessus, garde un contraste de 4,5.
    private var sheet: Color? {
        guard scheme == .light, size.paper.count == 3, let low = size.paper.min(), let high = size.paper.max(), low >= 218, high - low <= 24, low < 255 else { return nil }
        return Color(.sRGB, red: size.paper[0] / 255, green: size.paper[1] / 255, blue: size.paper[2] / 255)
    }

    /// Les outils de l'e-mail, dans son coin en haut à droite. Trop long, il a déjà « Voir en grand » à son pied.
    @ViewBuilder private func tools(tall: Bool) -> some View {
        let rules = !box.mine.contains(sender) && !box.isElsewhere, darkens = scheme == .dark && Look.shared.darkensMail
        if !tall || rules || darkens { HStack(spacing: 0) {
            if over || reached {
                if rules { tool("Créer une règle", "wand.and.stars") { app.rule(for: message.from) } }
                if darkens {
                    tool(app.plainMails.contains(message.id) ? "Adapter les couleurs au mode sombre" : "Voir les couleurs d’origine", "circle.lefthalf.filled") { app.toggleColors(message.id) }
                }
            }
            if !tall { tool("Voir en grand", "arrow.up.left.and.arrow.down.right", keys: " (Espace)") { app.view(message) } }
        }
        .background(Theme.background.opacity(0.94), in: .capsule).overlay { Capsule(style: .circular).stroke(Theme.border, lineWidth: 1) }
        .shadow(color: .black.opacity(0.14), radius: 5, y: 1).focused($reached).opacity(over || reached ? 1 : 0).padding(8) }
    }
    private func tool(_ title: String, _ symbol: String, keys: String = "", action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 11.5, weight: .semibold)).frame(width: 30, height: 28).contentShape(.rect) }
            .buttonStyle(.pliAction(14)).tip(title + keys).accessibilityLabel(title)
    }

    /// À l'étroit, le nom de l'expéditeur attend dans l'infobulle.
    private var blocked: some View {
        Group {
            // Jamais « toujours » pour un indésirable, ni pour qui écrit sous mon adresse.
            if box.isDoubtful(message) { blockedLine(nil) } else { ViewThatFits(in: .horizontal) { blockedLine("Toujours pour cet expéditeur"); blockedLine("Toujours", 8) } }
        }
            .font(.pli(12, 600)).foregroundStyle(Theme.primary).lineLimit(1).frame(height: 34)
            .overlay(alignment: .bottom) { Theme.border.frame(height: 1) }
    }
    private func blockedLine(_ always: String?, _ gap: CGFloat = 14) -> some View {
        HStack(spacing: gap) {
            Label("Images bloquées", systemImage: "photo").foregroundStyle(Theme.muted).fixedSize()
            Spacer(minLength: 0)
            Button("Afficher") { showsImages = true }.fixedSize()
            if let always { Button(always) { box.trustImages(sender) }.fixedSize().tip("Toujours afficher les images de \(sender)") }
        }.buttonStyle(.pliWord(Theme.primary)).padding(.horizontal, gap)
    }
}

/// Une seule carte d’avance, locale et à la largeur réelle du tri.
struct NextMail: View {
    let box: Mailbox
    let width: CGFloat
    @State private var next: Message?

    var body: some View {
        ZStack {
            if let next {
                MailWeb(box: box, message: next, previewWidth: width, previewed: { self.next = nil }, preparing: true)
                    .frame(width: width)
            }
        }
        .opacity(0).allowsHitTesting(false).accessibilityHidden(true)
        .task(id: Int(width)) {
            next = nil
            guard width > 100 else { return }
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            next = await box.nextSortingMail()
        }
    }
}

/// Les pages locales de la présentation se préparent à la largeur réelle de la colonne.
/// Seuls les exemples locaux de la démo sont concernés.
struct DemoPreviews: View {
    @Environment(MailPages.self) private var pages
    let box: Mailbox
    let width: CGFloat
    @State private var examples: [Message] = []

    var body: some View {
        ZStack {
            ForEach(examples) { example in
                MailWeb(box: box, message: example, previewWidth: width, previewed: {
                    examples.removeAll { $0.id == example.id }
                }).frame(width: width)
            }
        }
        .opacity(0).allowsHitTesting(false).accessibilityHidden(true)
        .task(id: Int(width)) {
            examples = []
            guard Start.isPresentation, box.me.demo, width > 100 else { return }
            do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
            guard !Task.isCancelled, box.openKey == nil else { return }
            examples = Array(box.bodies.values.filter {
                !box.mine.wrote($0.meta) && $0.from.email.hasSuffix(".example") && Reader.body($0) == .rich &&
                    pages.readySize($0.id, width: width) == nil
            }.sorted {
                if $0.embedded.isEmpty != $1.embedded.isEmpty { return !$0.embedded.isEmpty }
                return $0.date > $1.date
            }.prefix(4))
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            examples = []
        }
    }
}
