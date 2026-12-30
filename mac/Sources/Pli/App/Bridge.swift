import AppKit
import PliKit

extension NSPasteboard {
    /// Remplace ce qui était copié par ce texte.
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// Pli lancé par une IA, sans fenêtre : il parle avec elle, et passe ses demandes à l'app ouverte. Il ne lit aucun e-mail lui-même.
@main enum Start {
    static let isPresentation = ["app.pli.mac.demo", "app.pli.mac.demo.test"].contains(Bundle.main.bundleIdentifier ?? "")

    @MainActor static func main() {
        guard !isPresentation, CommandLine.arguments.contains(AISetup.flag) else { return PliApp.main() }
        Bridge.run()
    }
}

private enum Bridge {
    /// Une réponse à la fois sur la sortie, quel que soit l'ordre où elles arrivent.
    private actor Output {
        private var waiting = 0, isOver = false
        func begin() { waiting += 1 }
        func end(_ line: Data?) {
            if let line { try? FileHandle.standardOutput.write(contentsOf: line + [10]) }
            waiting -= 1
            if isOver, waiting == 0 { exit(0) }
        }
        /// L'IA est partie : ce qui est commencé finit, puis on s'en va.
        func close() { isOver = true; if waiting == 0 { exit(0) } }
    }

    static func run() -> Never {
        // L'IA partie, écrire échoue au lieu d'arrêter le programme en plein travail.
        signal(SIGPIPE, SIG_IGN)
        let version = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
        let code = ProcessInfo.processInfo.environment[AIKeys.code] ?? ""
        let server = MCPServer(version: version, tools: { AITool.all.filter { !$0.writes || UserDefaults.standard.bool(forKey: AIKeys.prepares) } }) { tool, arguments, client in
            await pass(AIRequest(code: code, client: client, tool: tool, arguments: arguments))
        }
        let output = Output()
        Thread.detachNewThread {
            let gate = DispatchSemaphore(value: 0)
            while let line = readLine() {
                guard !line.allSatisfy(\.isWhitespace) else { continue }
                Task { await output.begin(); gate.signal(); await output.end(await server.answer(Data(line.utf8))) }
                gate.wait()
            }
            Task { await output.close() }
        }
        dispatchMain()
    }

    private static func pass(_ request: AIRequest) async -> AIAnswer {
        if let found = await ask(request) { return found }
        // Fermée aux IA, Pli n'a pas à s'ouvrir pour le dire.
        guard UserDefaults.standard.bool(forKey: AIKeys.opens) else { return .closed }
        guard await open() else { return AIAnswer("Pli est fermé et n’a pas pu s’ouvrir. Demande à la personne de l’ouvrir.", isError: true) }
        for _ in 0..<100 {
            try? await Task.sleep(for: .milliseconds(200))
            if let found = await ask(request) { return found }
        }
        return AIAnswer("Pli s’ouvre encore. Réessaie dans un instant.", isError: true)
    }
    /// La prise attend sa réponse sans rien faire d'autre : pas sur une file partagée.
    private static func ask(_ request: AIRequest) async -> AIAnswer? {
        await withCheckedContinuation { done in Thread.detachNewThread { done.resume(returning: AIDoor.ask(request)) } }
    }
    /// Derrière les autres fenêtres, et cachée : la personne parle à son IA, elle ne regarde pas ses e-mails.
    private static func open() async -> Bool {
        let how = NSWorkspace.OpenConfiguration()
        (how.activates, how.hides, how.addsToRecentItems) = (false, true, false)
        return await withCheckedContinuation { done in
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: how) { _, error in done.resume(returning: error == nil) }
        }
    }
}
