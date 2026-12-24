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

/// Un e-mail mis en page par son auteur. Aucun script ne s'exécute, et les liens s'ouvrent dans le navigateur.
private struct WebPage: NSViewRepresentable {
    var html: String
    /// Les couleurs du sombre, ou rien pour laisser l'e-mail tel quel.
    var paint: MailPaint?
    var hidesBlanks: Bool
    @Binding var size: MailSize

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

    func makeNSView(context: Context) -> Page {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        let page = Page(frame: .zero, configuration: configuration)
        page.navigationDelegate = context.coordinator
        page.appearance = NSAppearance(named: .aqua)
        // Tant que la page n'est pas dessinée, on voit la bulle et non un éclair blanc.
        page.setValue(false, forKey: "drawsBackground")
        #if DEBUG
        // Les essais se passent derrière les autres fenêtres, où WebKit cesse sinon de dessiner.
        page.setValue(false, forKey: "windowOcclusionDetectionEnabled")
        #endif
        page.onWidth = { [weak coordinator = context.coordinator] in coordinator?.measure() }
        context.coordinator.page = page
        return page
    }
    func updateNSView(_ page: Page, context: Context) {
        context.coordinator.parent = self
        let wanted = Coordinator.Page(html: html, paint: paint)
        guard context.coordinator.loaded != wanted else { return }
        context.coordinator.loaded = wanted
        page.underPageBackgroundColor = paint.map { NSColor(srgbRed: $0.paper[0] / 255, green: $0.paper[1] / 255, blue: $0.paper[2] / 255, alpha: 1) } ?? .white
        page.loadHTMLString(html, baseURL: nil)
        context.coordinator.measureWhileLoading()
    }
    static func dismantleNSView(_ page: Page, coordinator: Coordinator) { coordinator.task?.cancel(); page.stopLoading() }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate {
        struct Page: Equatable { var html: String; var paint: MailPaint? }
        var parent: WebPage
        var loaded: Page?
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
            guard let page, page.frame.width > 10 else { return }
            let (paint, current) = (parent.paint, loaded)
            let script = """
                const body = document.body, root = document.documentElement; if (!body) return 0;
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
                return [height, hollow[0] * height, hollow[1] * height];
                """
            Task {
                let values: [String: Any] = ["late": late, "paper": paint?.paper ?? [], "ink": paint?.ink ?? []]
                guard let found = try? await page.callAsyncJavaScript(script, arguments: values, contentWorld: .defaultClient) as? [Double], found.count == 3, found[0] > 0, loaded == current else { return }
                // On garde une marge : le texte ne touche pas le bord de la bulle.
                let size = MailSize(height: found[0], top: max(0, found[1] - 18).rounded(), bottom: max(0, found[2] - 18).rounded())
                if abs(parent.size.height - size.height) > 1 || abs(parent.size.shown - size.shown) > 1 { parent.size = size }
            }
        }
    }
}

struct MailWeb: View {
    @Environment(AppModel.self) private var app
    @Environment(ChatScroll.self) private var scroll: ChatScroll?
    @Environment(\.colorScheme) private var scheme
    var box: Mailbox
    var message: Message
    var full = false
    /// Le pointeur est sur le message : tous les outils se montrent.
    var over = false
    @State private var size = MailSize()
    @State private var pictures: [String: String]?
    @State private var showsImages = false
    @State private var expanded = false
    /// On ne replie que les e-mails vraiment longs : une confirmation ou un reçu se lit d'un coup.
    private static let folded: CGFloat = 480
    private static let long: CGFloat = 720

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
            <!doctype html><html><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="\(policy)"><meta name="referrer" content="no-referrer">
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
        let top = full ? 0 : size.top
        let height = full ? size.height : size.shown
        let long = !full && height > Self.long
        let cut = long && !expanded
        let paint = paint
        let paper = paint == nil ? Color.white : full ? Theme.background : Theme.bubble
        let shown = cut ? Self.folded : max(height, full ? 120 : 40)
        VStack(spacing: 0) {
            if !images, hasRemote { blocked }
            ZStack(alignment: .top) {
                paper
                if let pictures { WebPage(html: page(pictures), paint: paint, hidesBlanks: !images, size: $size).frame(height: max(size.height, 60)).offset(y: -top).opacity(size.height > 0 ? 1 : 0) }
                if size.height == 0 { ProgressView().controlSize(.small).environment(\.colorScheme, paint == nil ? .light : .dark).frame(height: 120) }
            }
            .frame(height: size.height == 0 ? 120 : shown, alignment: .top).clipped()
            // La suite se devine sous un voile. Cliquer dessus déplie aussi.
            .overlay(alignment: .bottom) { if cut { LinearGradient(colors: [paper.opacity(0), paper.opacity(0.85), paper], startPoint: .top, endPoint: .bottom).frame(height: 110).contentShape(.rect).onTapGesture(perform: toggle).accessibilityHidden(true) } }
            .overlay(alignment: .topTrailing) { if !full, size.height > 0 { tools(long: long, room: shown) } }
        }
        .task { await readPictures() }
        .accessibilityElement(children: .contain).accessibilityLabel("E-mail : \(message.subject.isEmpty ? "sans objet" : message.subject)")
    }

    private func toggle() { scroll?.unfold(message.id, !expanded); expanded.toggle() }

    /// Les outils de l'e-mail, dans son coin en haut à droite. Ils suivent la lecture d'un long e-mail déplié.
    private func tools(long: Bool, room: CGFloat) -> some View {
        HStack(spacing: 0) {
            if over {
                if scheme == .dark, Look.shared.darkensMail {
                    let title = app.plainMails.contains(message.id) ? "Adapter les couleurs au mode sombre" : "Voir les couleurs d'origine"
                    tool(title, "circle.lefthalf.filled") { app.toggleColors(message.id) }
                }
                tool("Ouvrir dans une fenêtre", "macwindow") { app.view(message) }
            }
            if long { tool(expanded ? "Réduire" : "Afficher en entier", expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", action: toggle) }
        }
        .background(Theme.background.opacity(0.94), in: .capsule).overlay { Capsule().stroke(Theme.border, lineWidth: 1) }
        .shadow(color: .black.opacity(0.14), radius: 5, y: 1).opacity(over || long ? 1 : 0).padding(8)
        .visualEffect { [expanded] content, place in
            let hidden = place.bounds(of: .scrollView(axis: .vertical))?.minY ?? 0
            return content.offset(y: expanded ? min(max(0, hidden), max(0, room - 60)) : 0)
        }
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
