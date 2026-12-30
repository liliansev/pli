import Foundation
import WebKit

/// Change un dessin SVG en image. Ni macOS 14 ni iOS n'en ont de quoi le faire, sauf WebKit.
/// Montré comme une simple image, un SVG n'exécute rien et ne va rien chercher : la page est fermée au réseau en plus.
@MainActor final class Draughtsman: NSObject, WKNavigationDelegate {
    private static var last: Task<Data?, Never>?
    /// Un dessin à la fois : une longue liste n'ouvre pas dix pages.
    static func png(_ svg: Data) async -> Data? {
        let before = last
        let task = Task { _ = await before?.value; return await Draughtsman().draw(svg) }
        last = task
        return await task.value
    }

    private static let side: CGFloat = 144
    private var loaded: CheckedContinuation<Bool, Never>?

    private func draw(_ svg: Data) async -> Data? {
        let settings = WKWebViewConfiguration()
        settings.websiteDataStore = .nonPersistent()
        settings.defaultWebpagePreferences.allowsContentJavaScript = false
        let frame = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        let view = WKWebView(frame: frame, configuration: settings)
        view.navigationDelegate = self
        let page = """
        <!doctype html><meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'">
        <meta name="viewport" content="width=\(Int(Self.side)), initial-scale=1"><style>html,body{margin:0;overflow:hidden;background:#fff}img{display:block;width:\(Int(Self.side))px;height:\(Int(Self.side))px;object-fit:contain}</style>
        <img src="data:image/svg+xml;base64,\(svg.base64EncodedString())">
        """
        let isReady = await withCheckedContinuation { loaded in
            self.loaded = loaded
            view.loadHTMLString(page, baseURL: nil)
            Task { try? await Task.sleep(for: .seconds(6)); self.end(false) }
        }
        guard isReady else { return nil }
        let shot = WKSnapshotConfiguration()
        shot.rect = frame
        guard let image = try? await view.takeSnapshot(configuration: shot) else { return nil }
        #if os(macOS)
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap(Portrait.file)
        #else
        return image.cgImage.flatMap(Portrait.file)
        #endif
    }
    private func end(_ isReady: Bool) { loaded?.resume(returning: isReady); loaded = nil }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { end(true) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { end(false) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { end(false) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { end(false) }
}
