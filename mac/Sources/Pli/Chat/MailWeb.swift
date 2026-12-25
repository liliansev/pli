import PliKit
import SwiftUI
import WebKit

/// La hauteur de la page, et le vide qu'on peut rogner en haut et en bas.
private struct MailSize: Equatable {
    var height: CGFloat = 0
    var top: CGFloat = 0
    var bottom: CGFloat = 0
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
    // Garder les dimensions indépendamment de WebKit. Même une page réutilisée
    // ne rend sa taille à SwiftUI qu'après la première mise en page.
    @ObservationIgnored private var heights: [(id: String, width: CGFloat, height: CGFloat)] = []

    fileprivate func height(_ id: String, width: CGFloat) -> CGFloat? {
        heights.last { $0.id == id && abs(width - $0.width) < 1 }?.height
    }

    fileprivate func take(_ content: WebPage.Coordinator.Page) -> Saved? {
        guard let i = recent.firstIndex(where: { $0.content.id == content.id }) else { return nil }
        let saved = recent.remove(at: i)
        guard saved.content == content, saved.page.superview == nil else { return nil }
        return saved
    }

    fileprivate func keep(_ saved: Saved) {
        heights.removeAll { $0.id == saved.content.id }
        heights.append((saved.content.id, saved.page.frame.width, saved.size.shown))
        if heights.count > 48 { heights.removeFirst() }
        guard saved.content.html.utf8.count <= 4_000_000 else { return }
        saved.page.navigationDelegate = self
        recent.removeAll { $0.content.id == saved.content.id }
        recent.append(saved)
        if recent.count > 4 { recent.removeFirst() }
    }

    // Au repos, une page ne navigue pas. Si macOS libère son processus, elle sera recréée.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy { .cancel }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { recent.removeAll { $0.page === webView } }
}

/// Un e-mail mis en page par son auteur. Aucun script ne s'exécute, et les liens s'ouvrent dans le navigateur.
private struct WebPage: NSViewRepresentable {
    var id: String
    var cache: MailPages?
    var html: String
    /// Les couleurs du sombre, ou rien pour laisser l'e-mail tel quel.
    var paint: MailPaint?
    var hidesBlanks: Bool
    @Binding var size: MailSize
    private var content: Coordinator.Page { .init(id: id, html: html, paint: paint) }

    /// Le défilement traverse l'e-mail : c'est la discussion qui bouge.
    final class Page: WKWebView {
        override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }
        var onWidth: () -> Void = {}
        override func setFrameSize(_ size: NSSize) {
            let changed = size.width != frame.width
            super.setFrameSize(size)
            if changed { onWidth() }
        }
    }

    private func newPage() -> Page {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        let page = Page(frame: .zero, configuration: configuration)
        page.appearance = NSAppearance(named: .aqua)
        // Tant que la page n'est pas dessinée, on voit la bulle et non un éclair blanc.
        page.setValue(false, forKey: "drawsBackground")
        #if DEBUG
        // Les essais se passent derrière les autres fenêtres, où WebKit cesse sinon de dessiner.
        page.setValue(false, forKey: "windowOcclusionDetectionEnabled")
        #endif
        return page
    }
    func makeNSView(context: Context) -> Page {
        let saved = cache?.take(content)
        let page = saved?.page ?? newPage()
        page.navigationDelegate = context.coordinator
        page.onWidth = { [weak coordinator = context.coordinator] in coordinator?.measure() }
        context.coordinator.page = page
        if let saved {
            #if DEBUG
            Pilot.shared.reusedPages += 1
            #endif
            let coordinator = context.coordinator
            let previousWidth = page.frame.width
            coordinator.loaded = saved.content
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
        let wanted = content
        guard context.coordinator.loaded != wanted else { return }
        context.coordinator.loaded = wanted
        context.coordinator.retried = false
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
        page.onWidth = {}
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
        var retried = false
        var measured = MailSize()
        weak var page: WebPage.Page?
        var task: Task<Void, Never>?
        init(_ parent: WebPage) { self.parent = parent }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            if action.navigationType == .linkActivated {
                if let url = action.request.url, let safe = safeHref(url.absoluteString), let target = URL(string: safe) { NSWorkspace.shared.open(target) }
                return .cancel
            }
            // Seul le texte qu'on a donné se charge : ni redirection, ni formulaire.
            return action.navigationType == .other && action.request.url?.absoluteString == "about:blank" ? .allow : .cancel
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { task?.cancel(); measure() }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            guard let loaded, !retried else { measured = MailSize(); return }
            retried = true
            webView.loadHTMLString(loaded.html, baseURL: nil)
            measureWhileLoading()
        }

        /// Les images arrivent après le texte : la hauteur se corrige en route.
        func measureWhileLoading() {
            task?.cancel()
            task = Task {
                for pause in [80, 200, 500, 1000, 2000, 4000] {
                    try? await Task.sleep(for: .milliseconds(pause))
                    if Task.isCancelled { return }
                    measure(late: pause >= 1000)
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
                body.style.zoom = 1;
                const zoom = Math.min(1, root.clientWidth / Math.max(body.scrollWidth, root.scrollWidth));
                body.style.zoom = zoom;
                const height = Math.ceil(Math.max(body.getBoundingClientRect().height, body.scrollHeight * zoom));
                \(MailPaint.hollow)
                // Ne pas réduire l'aperçu tant que les images peuvent encore le remplir.
                if (!late && document.readyState !== 'complete' && [...document.images].some(img => !img.complete)
                    && height * (1 - hollow[0] - hollow[1]) <= \(MailWeb.long)) return 0;
                return [height, hollow[0] * height, hollow[1] * height];
                """
            Task {
                let values: [String: Any] = ["late": late, "paper": paint?.paper ?? [], "ink": paint?.ink ?? []]
                guard let found = try? await page.callAsyncJavaScript(script, arguments: values, contentWorld: .defaultClient) as? [Double],
                      found.count == 3, found[0] > 0, loaded == current, abs(page.frame.width - width) < 1 else { return }
                // On garde une marge : le texte ne touche pas le bord de la bulle.
                let size = MailSize(height: found[0], top: max(0, found[1] - 18).rounded(), bottom: max(0, found[2] - 18).rounded())
                measured = size
                if abs(parent.size.height - size.height) > 1 || abs(parent.size.shown - size.shown) > 1 { parent.size = size }
            }
        }
    }
}

struct MailMeasured: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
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
    @State private var size = MailSize()
    @State private var pictures: [String: String]?
    @State private var showsImages = false
    /// Dans la discussion, un e-mail n'est qu'un aperçu : de quoi savoir de quoi il parle. Le reste se lit en grand.
    private static let folded: CGFloat = 250
    fileprivate static let long: CGFloat = 330

    private var sender: String { message.from.email }
    private var images: Bool { !box.preferences.blockImages || showsImages || box.preferences.imageSenders.contains(sender) }
    private var hasRemote: Bool { message.html.range(of: #"<img[^>]+src\s*=\s*["']?(https?:)?//"#, options: [.regularExpression, .caseInsensitive]) != nil }
    private var paint: MailPaint? {
        guard scheme == .dark, Look.shared.darkensMail, !app.plainMails.contains(message.id) else { return nil }
        return MailPaint(paper: NSColor(full ? Theme.background : Theme.bubble), ink: Theme.Ink.bubble)
    }

    private func page(_ pictures: [String: String]) -> String {
        var html = message.html
        for (cid, data) in pictures { html = html.replacingOccurrences(of: "cid:\(cid)", with: data, options: .caseInsensitive) }
        let policy = "default-src 'none'; base-uri 'none'; form-action 'none'; img-src data:\(images ? " https: http:" : ""); style-src 'unsafe-inline'\(images ? " https:" : ""); font-src data:\(images ? " https:" : "")"
        return """
            <!doctype html><html data-pli-mail><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="\(policy)"><meta name="referrer" content="no-referrer">
            <style>html{overflow:hidden}body{margin:0;background:#fff;color:#1a2036;font:14px/1.5 -apple-system,sans-serif;overflow-wrap:anywhere}img{max-width:100%}</style></head>\(html)</html>
            """
    }

    /// Les images glissées dans l'e-mail voyagent en pièces jointes : on les remet à leur place.
    private func readPictures() async {
        var found: [String: String] = [:]
        for file in message.attachments {
            guard let cid = file.cid, message.html.range(of: "cid:\(cid)", options: .caseInsensitive) != nil, let data = try? await box.content(file) else { continue }
            found[cid] = "data:\(file.mime);base64,\(data.base64EncodedString())"
        }
        pictures = found
    }

    var body: some View {
        let embedded = message.attachments.contains { $0.cid != nil }
        let top = full ? 0 : size.top
        let estimate = pages?.height(message.id, width: previewWidth) ?? Self.folded
        let height = full ? size.height : (size.height > 0 ? size.shown : estimate)
        let long = !full && height > Self.long
        let paint = paint
        let paper = paint == nil ? Color.white : full ? Theme.background : Theme.bubble
        let shown = long ? Self.folded : max(height, full ? 120 : 40)
        VStack(spacing: 0) {
            if !images, hasRemote { blocked }
            ZStack(alignment: .top) {
                paper
                if let pictures = pictures ?? (embedded ? nil : [:]) {
                    // Ni la lecture en grand ni une autorisation d'images ponctuelle ne survivent à la fermeture.
                    WebPage(id: message.id, cache: full || showsImages ? nil : pages, html: page(pictures), paint: paint, hidesBlanks: !images, size: $size)
                        .frame(height: max(size.height, 60)).offset(y: -top).opacity(size.height > 0 ? 1 : 0)
                }
                if size.height == 0 { ProgressView().controlSize(.small).environment(\.colorScheme, paint == nil ? .light : .dark).frame(height: shown) }
            }
            .frame(height: shown, alignment: .top).clipped()
            // La suite se devine sous un voile. Cliquer dessus ouvre aussi l'e-mail.
            .overlay(alignment: .bottom) { if long { LinearGradient(colors: [paper.opacity(0), paper.opacity(0.85), paper], startPoint: .top, endPoint: .bottom).frame(height: 90).contentShape(.rect).onTapGesture { app.view(message) }.accessibilityHidden(true) } }
            .overlay(alignment: .topTrailing) { if !full, size.height > 0 { tools(long: long) } }
        }
        .preference(key: MailMeasured.self, value: size.height > 0)
        .task { if embedded { await readPictures() } }
        .accessibilityElement(children: .contain).accessibilityLabel("E-mail : \(message.subject.isEmpty ? "sans objet" : message.subject)")
    }

    /// Les outils de l'e-mail, dans son coin en haut à droite.
    private func tools(long: Bool) -> some View {
        HStack(spacing: 0) {
            if over {
                if !box.mine.contains(sender), !box.isElsewhere { tool("Créer une règle", "wand.and.stars") { app.rule(for: message.from) } }
                if scheme == .dark, Look.shared.darkensMail {
                    tool(app.plainMails.contains(message.id) ? "Adapter les couleurs au mode sombre" : "Voir les couleurs d'origine", "circle.lefthalf.filled") { app.toggleColors(message.id) }
                }
            }
            tool("Afficher en entier", "arrow.up.left.and.arrow.down.right") { app.view(message) }
        }
        .background(Theme.background.opacity(0.94), in: .capsule).overlay { Capsule().stroke(Theme.border, lineWidth: 1) }
        .shadow(color: .black.opacity(0.14), radius: 5, y: 1).opacity(over || long ? 1 : 0).padding(8)
    }
    private func tool(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.foreground).frame(width: 30, height: 28).contentShape(.rect) }
            .buttonStyle(.plain).help(title).accessibilityLabel(title)
    }

    private var blocked: some View {
        HStack(spacing: 14) {
            Label("Images bloquées", systemImage: "photo").foregroundStyle(Theme.muted)
            Spacer(minLength: 0)
            Button("Afficher") { showsImages = true }
            Button("Toujours pour cet expéditeur") { box.preferences.imageSenders.insert(sender) }.help("Toujours afficher les images de \(sender)")
        }
        .buttonStyle(.plain).font(.pli(12, 600)).foregroundStyle(Theme.primary).lineLimit(1).padding(.horizontal, 14).frame(height: 34)
        .overlay(alignment: .bottom) { Theme.border.frame(height: 1) }
    }
}
