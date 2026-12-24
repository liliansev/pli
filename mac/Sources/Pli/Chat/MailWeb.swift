import PliKit
import SwiftUI
import WebKit

/// Un e-mail mis en page par son auteur. Aucun script ne s'exécute, et les liens s'ouvrent dans le navigateur.
private struct WebPage: NSViewRepresentable {
    var html: String
    /// Les couleurs du sombre, ou rien pour laisser l'e-mail tel quel.
    var paint: MailPaint?
    var hidesBlanks: Bool
    @Binding var height: CGFloat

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
                if (!root.dataset.pli) {
                    if (document.readyState !== 'complete' && !late && !(document.readyState === 'interactive' && styled)) return 0;
                    root.dataset.pli = 1;
                    \(parent.hidesBlanks ? "{ \(MailPaint.blanks) }" : "")
                    \(paint == nil ? "" : "{ \(MailPaint.script) }")
                }
                \(paint == nil ? "" : MailPaint.halo)
                body.style.zoom = 1;
                const zoom = Math.min(1, root.clientWidth / Math.max(body.scrollWidth, root.scrollWidth));
                body.style.zoom = zoom;
                return Math.ceil(Math.max(body.getBoundingClientRect().height, body.scrollHeight * zoom));
                """
            Task {
                let values: [String: Any] = ["late": late, "paper": paint?.paper ?? [], "ink": paint?.ink ?? []]
                guard let height = try? await page.callAsyncJavaScript(script, arguments: values, contentWorld: .defaultClient) as? Double, height > 0, loaded == current else { return }
                if abs(parent.height - height) > 1 { parent.height = height }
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
    @State private var height: CGFloat = 0
    @State private var pictures: [String: String]?
    @State private var showsImages = false
    @State private var expanded = false
    /// On ne replie que les e-mails vraiment longs : une confirmation ou un reçu se lit d'un coup.
    private static let folded: CGFloat = 600
    private static let long: CGFloat = 960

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
            <style>html{overflow:hidden}body{margin:0;padding:16px;background:#fff;color:#1a2036;font:14px/1.5 -apple-system,sans-serif;overflow-wrap:anywhere}img{max-width:100%}</style></head>\(html)</html>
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
        let long = height > Self.long
        let cut = !full && !expanded && long
        let paint = paint
        let paper = paint == nil ? Color.white : full ? Theme.background : Theme.bubble
        VStack(spacing: 0) {
            if !images, hasRemote { blocked }
            ZStack(alignment: .top) {
                paper
                if let pictures { WebPage(html: page(pictures), paint: paint, hidesBlanks: !images, height: $height).frame(height: max(height, 60)).opacity(height > 0 ? 1 : 0) }
                if height == 0 { ProgressView().controlSize(.small).environment(\.colorScheme, paint == nil ? .light : .dark).frame(height: 120) }
            }
            .frame(height: cut ? Self.folded : max(height, full ? 120 : 60), alignment: .top).clipped()
            .overlay(alignment: .bottom) { if cut { LinearGradient(colors: [paper.opacity(0), paper], startPoint: .top, endPoint: .bottom).frame(height: 90).allowsHitTesting(false) } }
            if long, !full {
                Button { scroll?.unfold(message.id, !expanded); expanded.toggle() } label: {
                    HStack(spacing: 6) {
                        Text(expanded ? "Réduire" : "Lire la suite")
                        Image(systemName: "chevron.down").font(.system(size: 9.5, weight: .bold)).rotationEffect(.degrees(expanded ? 180 : 0))
                    }
                    .font(.pli(12.5, 600)).foregroundStyle(paint == nil ? Theme.ink : Theme.primary).padding(.horizontal, 14).frame(height: 28)
                    .background((paint == nil ? Theme.ink : Theme.primary).opacity(0.1), in: .capsule).frame(maxWidth: .infinity).frame(height: 42).background(paper).contentShape(.rect)
                }.buttonStyle(.plain)
            }
        }
        .task { await readPictures() }
        .accessibilityElement(children: .contain).accessibilityLabel("E-mail : \(message.subject.isEmpty ? "sans objet" : message.subject)")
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
