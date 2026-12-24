import PliKit
import SwiftUI
import WebKit

/// Un e-mail mis en page par son auteur. Aucun script ne s'exécute, et les liens s'ouvrent dans le navigateur.
private struct WebPage: NSViewRepresentable {
    var html: String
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
        page.underPageBackgroundColor = .white
        page.appearance = NSAppearance(named: .aqua)
        page.onWidth = { [weak coordinator = context.coordinator] in coordinator?.measure() }
        context.coordinator.page = page
        return page
    }
    func updateNSView(_ page: Page, context: Context) {
        context.coordinator.parent = self
        guard context.coordinator.loaded != html else { return }
        context.coordinator.loaded = html
        page.loadHTMLString(html, baseURL: nil)
        context.coordinator.measureWhileLoading()
    }
    static func dismantleNSView(_ page: Page, coordinator: Coordinator) { coordinator.task?.cancel(); page.stopLoading() }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: WebPage
        var loaded = ""
        weak var page: Page?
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
                    measure()
                }
            }
        }
        /// Les newsletters ont une largeur fixe : on les réduit au lieu de les couper.
        func measure() {
            guard let page, page.frame.width > 10 else { return }
            Task {
                let script = """
                    const body = document.body, root = document.documentElement; if (!body) return 0;
                    body.style.zoom = 1;
                    const zoom = Math.min(1, root.clientWidth / Math.max(body.scrollWidth, root.scrollWidth));
                    body.style.zoom = zoom;
                    return Math.ceil(Math.max(body.getBoundingClientRect().height, body.scrollHeight * zoom));
                    """
                guard let height = try? await page.callAsyncJavaScript(script, contentWorld: .defaultClient) as? Double, height > 0 else { return }
                if abs(parent.height - height) > 1 { parent.height = height }
            }
        }
    }
}

struct MailWeb: View {
    var box: Mailbox
    var message: Message
    var full = false
    @State private var height: CGFloat = 0
    @State private var pictures: [String: String]?
    @State private var showsImages = false
    @State private var expanded = false
    private static let folded: CGFloat = 440

    private var images: Bool { !box.preferences.blockImages || showsImages }
    private var hasRemote: Bool { message.html.range(of: #"<img[^>]+src\s*=\s*["']?(https?:)?//"#, options: [.regularExpression, .caseInsensitive]) != nil }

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
        let long = height > Self.folded + 80
        let cut = !full && !expanded && long
        VStack(spacing: 0) {
            if !images, hasRemote {
                HStack {
                    Label("Images bloquées", systemImage: "photo").foregroundStyle(Theme.muted)
                    Spacer()
                    Button("Afficher") { showsImages = true }.controlSize(.small)
                }.font(.pli(12.5)).padding(.horizontal, 10).padding(.vertical, 6).background(Theme.fill)
            }
            ZStack(alignment: .top) {
                Color.white
                if let pictures { WebPage(html: page(pictures), height: $height).frame(height: max(height, 60)).opacity(height > 0 ? 1 : 0) }
                if height == 0 { ProgressView().controlSize(.small).environment(\.colorScheme, .light).frame(height: 120) }
            }
            .frame(height: cut ? Self.folded : max(height, 120), alignment: .top).clipped()
            .overlay(alignment: .bottom) { if cut { LinearGradient(colors: [.white.opacity(0), .white], startPoint: .top, endPoint: .bottom).frame(height: 70).allowsHitTesting(false) } }
            if long, !full {
                Button { expanded.toggle() } label: {
                    Text(expanded ? "Réduire" : "Afficher en entier").font(.pli(12.5, 600)).foregroundStyle(Color(nsColor: OKLCH(0.36, 0.12, 264).nsColor)).frame(maxWidth: .infinity).frame(height: 34).background(.white).contentShape(.rect)
                }.buttonStyle(.plain)
            }
        }
        .task { await readPictures() }
        .accessibilityElement(children: .contain).accessibilityLabel("E-mail : \(message.subject.isEmpty ? "sans objet" : message.subject)")
    }
}
