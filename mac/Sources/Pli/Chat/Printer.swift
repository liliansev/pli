import PliKit
import SwiftUI
import WebKit

/// Un e-mail sur le papier : qui, quand, à qui, puis la mise en page de son auteur. La fenêtre de macOS propose aussi le PDF.
@MainActor final class Printer: NSObject, WKNavigationDelegate {
    /// Celui qui travaille. La page doit vivre jusqu'à la fin de l'impression.
    private static var current: Printer?

    static func show(_ message: Message, _ box: Mailbox) {
        // Une fenêtre d'impression est déjà ouverte, ou se prépare.
        guard current == nil, let window = NSApp.keyWindow, window.attachedSheet == nil else { return }
        let printer = Printer()
        current = printer
        Task {
            let work = await printer.prepare(message, box)
            guard window.isVisible, window.attachedSheet == nil else { return current = nil }
            work.jobTitle = message.subject.isEmpty ? "E-mail" : message.subject
            work.runModal(for: window, delegate: printer, didRun: #selector(over), contextInfo: nil)
        }
    }
    @objc nonisolated private func over(_ work: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) { Task { @MainActor in Self.current = nil } }

    #if DEBUG
    static func write(_ message: Message, _ box: Mailbox, to file: URL) async -> Bool {
        let printer = Printer()
        current = printer
        defer { current = nil }
        let work = await printer.prepare(message, box)
        work.printInfo.jobDisposition = .save
        work.printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = file
        (work.showsPrintPanel, work.showsProgressPanel) = (false, false)
        guard let window = NSApp.keyWindow ?? NSApp.windows.first else { return false }
        work.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        for _ in 0..<100 { if FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) { return true }; try? await Task.sleep(for: .milliseconds(50)) }
        return false
    }
    #endif

    private static let margin = 42.0
    /// Ce qui reste d'une feuille entre ses marges, à l'échelle de WebKit : il écrit un quart plus large, puis réduit d'autant.
    private static var paper: NSSize { let sheet = NSPrintInfo.shared.paperSize; return NSSize(width: (sheet.width - 2 * margin) * 1.25, height: (sheet.height - 2 * margin) * 1.25) }
    private let page: WKWebView = {
        let how = WKWebViewConfiguration()
        how.defaultWebpagePreferences.allowsContentJavaScript = false
        how.websiteDataStore = .nonPersistent()
        how.websiteDataStore.httpCookieStore.setCookiePolicy(.disallow)
        let page = WKWebView(frame: NSRect(x: 0, y: 0, width: paper.width, height: paper.height), configuration: how)
        page.appearance = NSAppearance(named: .aqua)
        return page
    }()
    private var isLoaded = false

    private func prepare(_ message: Message, _ box: Mailbox) async -> NSPrintOperation {
        page.navigationDelegate = self
        page.loadHTMLString(await MailWeb.printed(message, box), baseURL: nil)
        // Une image qui ne vient pas ne retient pas le reste.
        for _ in 0..<80 where !isLoaded { try? await Task.sleep(for: .milliseconds(100)) }
        // Trop large pour la feuille, l'e-mail se réduit, et lui seul : ses en-têtes restent lisibles et rien n'est coupé.
        _ = try? await page.evaluateJavaScript("(m => { const w = Math.max(m.scrollWidth, document.documentElement.scrollWidth); if (w > innerWidth) m.style.setProperty('zoom', innerWidth / w, 'important') })(document.getElementById('pli-mail'))", contentWorld: .defaultClient)
        let info = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo()
        (info.topMargin, info.bottomMargin, info.leftMargin, info.rightMargin) = (Self.margin, Self.margin, Self.margin, Self.margin)
        (info.horizontalPagination, info.verticalPagination, info.isHorizontallyCentered, info.isVerticallyCentered) = (.fit, .automatic, false, false)
        let work = page.printOperation(with: info)
        // Sans taille, WebKit imprime des feuilles blanches.
        work.view?.frame = page.bounds
        return work
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        action.navigationType == .other && action.request.url?.absoluteString == "about:blank" ? .allow : .cancel
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { isLoaded = true }
}

extension Entry {
    @MainActor static func print(_ message: Message, _ box: Mailbox) -> Entry { Entry("Imprimer…", "printer", shortcut: "⌘P") { Printer.show(message, box) } }
}

extension MailWeb {
    /// L'e-mail entier, sous ses en-têtes. Les images bloquées à l'écran le restent sur le papier.
    static func printed(_ message: Message, _ box: Mailbox) async -> String {
        let images = !box.preferences.blockImages || box.preferences.imageSenders.contains(message.from.email)
        var html = message.html.isEmpty ? "<div style=\"white-space:pre-wrap\">\(escapeHtml(message.text))</div>" : Reader.page(message, images: images).html
        for (_, file) in embedded(message) {
            guard let data = await box.picture(file) else { continue }
            html = html.replacingOccurrences(of: "cid:\(file.cid ?? "")", with: "data:\(file.mime);base64,\(data.base64EncodedString())", options: .caseInsensitive)
        }
        func people(_ list: [Address]) -> String { list.map { $0.name.isEmpty ? $0.email : "\($0.name) <\($0.email)>" }.joined(separator: ", ") }
        let date = Dates.full(message.date), files = message.attachments.filter { !$0.inline }.map(\.title).joined(separator: ", ")
        let rows = [("De", people([message.from])), ("À", people(message.to)), ("Cc", people(message.cc)), ("Date", date.prefix(1).uppercased() + date.dropFirst()), ("Pièces jointes", files)].filter { !$0.1.isEmpty }
        let head = rows.map { "<div style=\"margin:2px 0\"><span style=\"color:#666\">\($0.0) : </span>\(escapeHtml(String($0.1)))</div>" }.joined()
        // Les styles de l'e-mail n'atteignent pas ses en-têtes : il ne peut ni les cacher, ni les refaire.
        let own = "all:initial;display:block;position:relative;z-index:2147483647;background:#fff;font:12px/1.45 -apple-system,sans-serif;color:#111;padding:0 0 12px;margin:0 0 18px;border-bottom:1px solid #ccc;overflow-wrap:anywhere".replacingOccurrences(of: ";", with: "!important;") + "!important"
        return """
            <!doctype html><html><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="\(Reader.policy(images: images))"><meta name="referrer" content="no-referrer">
            <style>html{-webkit-print-color-adjust:exact}body{margin:0;background:#fff;color:#111;font:13px/1.5 -apple-system,sans-serif;overflow-wrap:anywhere}img{max-width:100%}</style></head>
            <div style="\(own)"><template shadowrootmode="open"><div style="font-size:18px;font-weight:700;margin:0 0 8px">\(escapeHtml(message.subject.isEmpty ? "Sans objet" : message.subject))</div>\(head)</template></div><div id="pli-mail" style="display:block!important">\(html)</div></html>
            """
    }
}
