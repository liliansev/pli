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
}

/// Les derniers aperçus déjà dessinés : revenir dans une discussion ne les redessine pas.
@MainActor @Observable final class MailPages: NSObject, WKNavigationDelegate {
    fileprivate struct Saved { let content: WebPage.Coordinator.Page; let page: WebPage.Page; let size: MailSize }
    @ObservationIgnored private var recent: [Saved] = []
    // Les dimensions survivent à la page : la place d'un e-mail est la bonne dès la première image.
    @ObservationIgnored private var heights: [(id: String, width: CGFloat, height: CGFloat)] = []

    func height(_ id: String, width: CGFloat) -> CGFloat? { heights.last { $0.id == id && abs(width - $0.width) < 1 }?.height }

    fileprivate func take(_ content: WebPage.Coordinator.Page) -> Saved? {
        guard let i = recent.firstIndex(where: { $0.content.id == content.id }) else { return nil }
        let saved = recent.remove(at: i)
        guard saved.content == content, saved.page.superview == nil else { return nil }
        return saved
    }
    fileprivate func keep(_ saved: Saved) {
        heights.removeAll { $0.id == saved.content.id }
        heights.append((saved.content.id, saved.page.frame.width, saved.size.shown))
        if heights.count > 80 { heights.removeFirst() }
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
private struct WebPage: UIViewRepresentable {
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
    @Binding var size: MailSize
    var follow: (URL, String) -> Void
    private var content: Coordinator.Page { .init(id: id, html: html, paint: paint) }

    final class Page: WKWebView {
        var onWidth: () -> Void = {}
        var onReady: () -> Void = {}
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
        let saved = cache?.take(content)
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
        if let cache = coordinator.parent.cache, let content = coordinator.loaded, !page.isLoading, coordinator.measured.height > 0 {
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
                const put = text => text.replace(/data:image\\/gif;base64,[^#"')]*#pli-(\\d+)-/g, (mark, n) => pictures[n] ?? mark);
                for (const name of ['src', 'background', 'style'])
                    for (const one of document.querySelectorAll(`[${name}*="#pli-"]`)) one.setAttribute(name, put(one.getAttribute(name)));
                for (const sheet of document.querySelectorAll('style')) if (sheet.textContent.includes('#pli-')) sheet.textContent = put(sheet.textContent);
                """
            let pictures = Dictionary(uniqueKeysWithValues: new.map { (String($0.key), $0.value) })
            Task { _ = try? await page.callAsyncJavaScript(script, arguments: ["pictures": pictures], contentWorld: .defaultClient) }
        }

        /// La page dit elle-même quand son texte et ses images sont là. Une image qui traîne ne retient pas l'e-mail plus d'une demi-seconde.
        func measureWhileLoading() {
            task?.cancel()
            task = Task {
                for pause in [200, 350, 1000, 2000, 4000] {
                    try? await Task.sleep(for: .milliseconds(pause))
                    // Une hauteur, et plus rien à attendre. Sans elle, on insiste : une image jointe qui n'arrive jamais cacherait l'e-mail.
                    guard !Task.isCancelled, let page, page.isLoading || measured.height == 0 else { return }
                    measure(late: pause >= 350)
                }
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
                    { \(MailPaint.margins) }
                    \(paint == nil ? "" : "{ \(MailPaint.script) }")
                }
                \(paint == nil ? "" : MailPaint.halo)
                for (const name of ['width', 'margin-left', 'box-sizing', 'max-width']) body.style.removeProperty(name);
                body.style.setProperty('margin', '0', 'important');
                body.style.zoom = 1;
                let zoom = Math.min(1, root.clientWidth / Math.max(body.scrollWidth, root.scrollWidth));
                body.style.zoom = zoom;
                \(parent.isFree ? "" : MailPaint.sides)
                const height = Math.ceil(Math.max(body.getBoundingClientRect().height, body.scrollHeight * zoom));
                \(MailPaint.hollow)
                // Ne pas réduire l'aperçu tant que les images peuvent encore le remplir.
                if (!late && [...document.images].some(img => !img.complete || img.src.includes('#pli-'))
                    && height * (1 - hollow[0] - hollow[1]) <= \(Crop.small.most)) return 0;
                \(MailPaint.sheet)
                \(MailPaint.lines)
                return [height, hollow[0] * height - (flush[0] ? 0 : 18), hollow[1] * height - (flush[1] ? 0 : 18), ...sheet, pictures.length, ...pictures, ...lines];
                """
            Task {
                let values: [String: Any] = ["late": late, "inset": MailWeb.inset, "paper": paint?.paper ?? [], "ink": paint?.ink ?? [], "tint": paint?.link ?? []]
                guard let found = try? await page.callAsyncJavaScript(script, arguments: values, contentWorld: .defaultClient) as? [Double],
                      found.count >= 7, found[0] > 0, found.count >= 7 + Int(found[6]), loaded == current, abs(page.frame.width - width) < 1 else { return }
                let texts = 7 + Int(found[6])
                let size = MailSize(height: min(found[0], 60_000), top: max(0, found[1]).rounded(), bottom: max(0, found[2]).rounded(), paper: Array(found[3..<6]), lines: Array(found[texts...]), pictures: Array(found[7..<texts]))
                measured = size
                if abs(parent.size.height - size.height) > 1 || abs(parent.size.shown - size.shown) > 1 || parent.size.paper != size.paper || parent.size.lines != size.lines || parent.size.pictures != size.pictures { parent.size = size }
            }
        }
    }
}

extension View {
    /// Vrai en approchant de l'écran, faux une fois bien loin. Entre les deux, rien ne change : on ne charge pas pour décharger aussitôt.
    func onNearness(_ run: @escaping (Bool) -> Void) -> some View {
        onGeometryChange(for: Bool?.self) { area in
            let frame = area.frame(in: .scrollView), seen = area.bounds(of: .scrollView)?.height ?? 800
            let gap = max(-frame.maxY, frame.minY - seen)
            return gap < seen ? true : gap > seen * 3 ? false : nil
        } action: { if let near = $0 { run(near) } }
    }
}

/// Un e-mail mis en page, dans sa bulle ou en grand.
struct MailWeb: View {
    @Environment(AppModel.self) private var app
    @Environment(MailPages.self) private var pages
    @Environment(\.colorScheme) private var scheme
    /// Lu pour que la page se recompose quand la taille du texte change.
    @Environment(\.dynamicTypeSize) private var type
    var box: Mailbox
    var message: Message
    var isFull = false
    var width: CGFloat = 0
    /// Dans la discussion, un e-mail long n'est qu'un aperçu, tant qu'on ne demande pas la suite.
    var crop = Crop.small
    var isOpen = false
    @Binding var isTall: Bool
    /// Le fond de l'e-mail, quand ce n'est pas celui de la bulle : elle le prolonge jusqu'à son pied.
    @Binding var sheet: Color?
    var rounding: CGFloat = 0
    var open: () -> Void = {}
    @State private var size = MailSize()
    @State private var pictures: [Int: String] = [:]
    /// Près de l'écran : une page par e-mail coûte cher, celles qu'on ne voit pas attendent.
    @State private var isNear = false

    /// Du bord de la carte à son texte.
    static let inset: CGFloat = 14

    private var showsImages: Bool { app.shownImages.contains(message.id) }
    private var images: Bool { ShowImages.isAllowed(for: message, box, app) }
    private var paint: MailPaint? {
        guard scheme == .dark, Look.shared.darkensMail, !app.plainMails.contains(message.id) else { return nil }
        return MailPaint(paper: UIColor(isFull ? Theme.background : Theme.bubble), ink: UIColor(Theme.foreground), link: UIColor(Theme.link))
    }

    /// Les images glissées dans l'e-mail voyagent en pièces jointes. Leur place est marquée : le texte n'attend pas leur arrivée.
    private var embedded: [(place: Int, file: Attachment, name: String)] {
        message.attachments.enumerated().compactMap { index, file in
            guard let cid = file.cid else { return nil }
            // L'e-mail écrit parfois l'identifiant autrement : « %40 » pour « @ ».
            let names = [cid, cid.replacing("@", with: "%40"), cid.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed) ?? cid]
            return names.first { message.html.range(of: "cid:\($0)", options: .caseInsensitive) != nil }.map { (index, file, $0) }
        }.sorted { $0.name.count > $1.name.count } // « image1 » est aussi le début de « image10 ».
    }
    private var page: String {
        var html = Reader.page(message, images: images, own: !isFull).html
        for (place, _, name) in embedded { html = html.replacingOccurrences(of: "cid:\(name)", with: "\(Reader.blank)#pli-\(place)-", options: .caseInsensitive) }
        // Dans la discussion, l'appui long ouvre le menu de la bulle : le texte ne se sélectionne qu'en grand.
        let zoom = isFull ? "maximum-scale=5" : "maximum-scale=1"
        // Le texte suit le réglage de l'iPhone. Au-delà, les colonnes d'une newsletter éclatent : la page s'agrandit à deux doigts.
        let scale = type == .large ? 100 : Int(min(max(UIFontMetrics(forTextStyle: .body).scaledValue(for: 100), 90), 170))
        return """
            <!doctype html><html data-pli-mail><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, minimum-scale=1, \(zoom), shrink-to-fit=no"><meta http-equiv="Content-Security-Policy" content="\(Reader.policy(images: images))"><meta name="referrer" content="no-referrer">
            <style>html{\(isFull ? "" : "overflow:hidden;-webkit-user-select:none;")-webkit-text-size-adjust:\(scale)%}body{margin:0;background:#fff;color:#1a2036;font:16px/1.5 -apple-system,sans-serif;overflow-wrap:anywhere}img{max-width:100%}</style></head>\(html)</html>
            """
    }
    private func readPictures() async {
        await withTaskGroup(of: (Int, String)?.self) { group in
            for (place, file, _) in embedded where pictures[place] == nil {
                group.addTask { await box.picture(file).map { (place, "data:\(file.mime);base64,\($0.base64EncodedString())") } }
            }
            for await case let (place, picture)? in group { pictures[place] = picture }
        }
    }

    var body: some View {
        if isFull { full } else { preview }
    }
    private var full: some View {
        VStack(spacing: 0) {
            if !images, Reader.page(message, images: false, own: false).hasRemote { blocked }
            WebPage(id: message.id, html: page, pictures: pictures, paint: paint, hidesBlanks: !images, isFree: true, size: $size, follow: app.follow)
                .opacity(size.height > 0 ? 1 : 0).ignoresSafeArea(edges: .bottom)
        }
        .background(paint == nil ? .white : Theme.background).overlay { if size.height == 0 { ProgressView() } }.task(id: box.isOffline) { await readPictures() }
    }
    private var preview: some View {
        let estimate = pages.height(message.id, width: width) ?? crop.kept
        let height = size.height > 0 ? size.shown : estimate
        let tall = height > crop.most, long = tall && !isOpen
        let paper = paint == nil ? sheet ?? .white : Theme.bubble
        // Une page blanche posée dans la bulle a ses coins ; une page de la couleur de la bulle n'en montre pas.
        let foot: CGFloat = paint == nil && sheet == nil ? 12 : 0
        let cut = size.cut(crop.kept), shown = long ? cut.height.rounded() : max(height, 40)
        return ZStack(alignment: .top) {
            size.height > 0 ? paper : Theme.bubble
            if isNear {
                WebPage(id: message.id, cache: showsImages ? nil : pages, html: page, pictures: pictures, paint: paint, hidesBlanks: !images, size: $size, follow: app.follow)
                    .frame(height: max(size.height, 60)).offset(y: -size.top).opacity(size.height > 0 ? 1 : 0).animation(.easeOut(duration: 0.12), value: size.height > 0)
            }
        }
        .frame(height: shown, alignment: .top).clipped()
        .overlay(alignment: .bottom) { if long, size.height > 0 { Veil(color: paper).opacity(cut.isClean ? 0 : 1).contentShape(.rect).onTapGesture(perform: open) } }
        .clipShape(.rect(topLeadingRadius: rounding, bottomLeadingRadius: foot, bottomTrailingRadius: foot, topTrailingRadius: rounding, style: .continuous))
        .onNearness { isNear = $0 }
        .onChange(of: tall && size.height > 0, initial: true) { _, now in if isTall != now { isTall = now } }
        .onChange(of: tone, initial: true) { _, now in sheet = now }
        // Le réseau est revenu : celles qui manquaient se redemandent.
        .task(id: [isNear, box.isOffline]) { if isNear { await readPictures() } }
        .accessibilityElement(children: .contain).accessibilityLabel("E-mail : \(message.subject.isEmpty ? "sans objet" : message.subject)")
    }

    /// Seulement un fond très clair : l'heure, écrite par-dessus, garde un contraste de 4,5.
    private var tone: Color? {
        guard scheme == .light, size.paper.count == 3, let low = size.paper.min(), let high = size.paper.max(), low >= 218, high - low <= 24, low < 255 else { return nil }
        return Color(.sRGB, red: size.paper[0] / 255, green: size.paper[1] / 255, blue: size.paper[2] / 255)
    }

    private var blocked: some View {
        HStack(spacing: 14) {
            Label("Images bloquées", systemImage: "photo").foregroundStyle(Theme.muted)
            Spacer(minLength: 0)
            ShowImages(box: box, message: message, name: "Afficher").frame(minHeight: 44)
        }
        .font(.pli(13, 600)).lineLimit(1).padding(.horizontal, 14).foregroundStyle(Theme.primary).overlay(alignment: .bottom) { Theme.border.frame(height: 1) }
    }
}

/// Montrer les images d'un e-mail : cette fois, ou toujours pour cet expéditeur.
struct ShowImages: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var message: Message
    var name = "Afficher les images"
    /// Faute de place, l'image suffit.
    var isShort = false

    static func isAllowed(for message: Message, _ box: Mailbox, _ app: AppModel) -> Bool {
        app.shownImages.contains(message.id) || !isDoubtful(message, box) && (!box.preferences.blockImages || box.preferences.imageSenders.contains(message.from.email))
    }
    /// Un spam, ou un message qui se fait passer pour moi : ses images diraient à l'expéditeur que l'adresse est lue. Aucun réglage ne vaut accord, il se donne à chaque fois.
    private static func isDoubtful(_ message: Message, _ box: Mailbox) -> Bool { box.view == "SPAM" && !box.isSearching || box.mine.usurped(message.meta) }
    /// Cet e-mail a des images, et elles attendent.
    static func isNeeded(for message: Message, _ box: Mailbox, _ app: AppModel) -> Bool {
        !isAllowed(for: message, box, app) && Reader.page(message, images: false, own: true).hasRemote
    }

    var body: some View {
        Menu {
            Button("Cette fois") { app.shownImages.insert(message.id) }
            if !Self.isDoubtful(message, box) { Button("Toujours pour cet expéditeur") { box.trustImages(message.from.email) } }
        } label: {
            if isShort { Image(systemName: "photo").font(.system(size: 17, weight: .medium)).frame(minWidth: 44, minHeight: 44) } else { Text(name) }
        }.accessibilityLabel("Afficher les images")
    }
}

/// La suite se devine sous un voile court : il ne cache pas ce qu'on peut déjà lire.
struct Veil: View {
    var color: Color
    var height: CGFloat = 44
    var body: some View { LinearGradient(colors: [color.opacity(0), color], startPoint: .top, endPoint: .bottom).frame(height: height).accessibilityHidden(true) }
}
