#if DEBUG
import AppKit
import PliKit
import WebKit

/// Conduit l'app pendant les essais, sans prendre la main sur le Mac : une consigne par ligne sur l'entrée standard,
/// une réponse sur la sortie. Absent des versions livrées. Voir scripts/pilote.sh.
@MainActor final class Pilot {
    static let shared = Pilot()
    var newPages = 0
    var reusedPages = 0
    /// Où est la souris, pour les essais : la vraie reste libre.
    var mouse: CGPoint?
    /// Les zones où elle est entrée. Comme une vraie souris, elle y entre une fois, puis bouge, puis en sort.
    private var entered: Set<ObjectIdentifier> = []
    /// Moments où un e-mail mis en page a trouvé sa hauteur, et où le contenu est apparu.
    var shownAt: [(what: String, at: Double)] = []
    func note(_ what: String) { shownAt.append((what, ProcessInfo.processInfo.systemUptime)) }
    private weak var app: AppModel?
    private var target: Int?
    private var seenMenu: String?

    func start(_ app: AppModel) {
        guard UserDefaults.standard.bool(forKey: "pilote") else { return }
        if Start.isPresentation {
            CodeClipboard.shared = CodeClipboard(board: NSPasteboard(name: .init("app.pli.mac.demo.test.codes")))
        }
        self.app = app
        Logo.admitsExamples = UserDefaults.standard.bool(forKey: "logos")
        // SwiftUI ne construit ce que lit VoiceOver que si quelqu'un écoute.
        NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
        setvbuf(stdout, nil, _IOLBF, 0)
        Thread.detachNewThread {
            while let line = readLine() {
                let done = DispatchSemaphore(value: 0)
                Task { @MainActor in
                    print(await self.run(line))
                    print("—")
                    done.signal()
                }
                done.wait()
            }
        }
    }

    private var windows: [NSWindow] { NSApp.windows.filter { $0.isVisible && $0.canBecomeKey } }
    private var window: NSWindow? {
        let front = windows.first { $0.windowNumber == target } ?? NSApp.keyWindow ?? NSApp.mainWindow ?? windows.first
        return front?.attachedSheet ?? front
    }

    private func run(_ line: String) async -> String {
        let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
        let rest = parts.count > 1 ? parts[1] : ""
        let numbers = rest.split(separator: " ").compactMap { Double($0) }
        switch parts.first ?? "" {
        case "etat": return state()
        case "cache": return "\(app?.box?.bodies.count ?? 0) messages en mémoire, \(newPages) pages chargées, \(reusedPages) réutilisées"
        case "image": return picture()
        case "mesure": return await measure(point(numbers))
        // Ce que l'app garde dans son dossier temporaire : le bac à sable le cache aux autres programmes.
        case "temporaire": return (FileManager.default.subpaths(atPath: FileManager.default.temporaryDirectory.path) ?? []).sorted().joined(separator: "\n")
        // Écrit les pièces jointes de la discussion ouverte comme le ferait un clic, et dit si macOS s'en méfiera.
        case "joints":
            var lines: [String] = []
            for file in app?.box?.timeline.compactMap(\.message).flatMap(\.attachments) ?? [] {
                do {
                    guard let url = try await app?.box?.open(file) else { continue }
                    let marked = getxattr(url.path(percentEncoded: false), "com.apple.quarantine", nil, 0, 0, 0) > 0
                    lines.append("\(url.lastPathComponent.prefix(60).debugDescription) \(marked ? "marqué" : "NON MARQUÉ")")
                } catch { lines.append("\(file.name.prefix(40).debugDescription) refusé : \(error.localizedDescription.prefix(80))") }
            }
            return lines.joined(separator: "\n")
        case "devant": front(rest != "non"); return "ok"
        case "attends": try? await Task.sleep(for: .seconds(numbers.first ?? 0.5)); return "ok"
        case "vise": window?.resignKey(); target = Int(rest); Self.key = window; window?.becomeKey(); return "ok"
        case "taille":
            guard let window, numbers.count == 2 else { return "?" }
            var frame = window.frame
            frame.origin.y += frame.height - numbers[1]
            frame.size = CGSize(width: numbers[0], height: numbers[1])
            window.setFrame(frame, display: true)
            return "\(window.frame.size)"
        // Fait passer les jours, pour voir revenir un e-mail.
        case "avance":
            let days = numbers.first ?? 1
            app?.box?.clock = { Date().addingTimeInterval(days * 86_400) }
            if let one = app?.box?.sorting?.sprint, let now = app?.box?.clock(), one.ends < now { app?.box?.lapse() }
            await app?.box?.landReminders()
            return "\(app?.box?.openTodos.count ?? 0) tâches, \(app?.box?.pendingTodos.count ?? 0) à venir"
        case "reseau": (CutTransport.isCut, CutTransport.dropsSending) = (rest == "coupe", rest == "envoi"); return CutTransport.isCut ? "coupé" : "rétabli"
        case "contraste": Look.shared.isFirm = rest == "oui"; return "ok"
        case "opaque": Look.shared.isOpaque = rest == "oui"; return "ok"
        case "tuepage":  // macOS arrête ce qui dessine un e-mail, comme quand la mémoire manque
            func pages(_ view: NSView) -> [WKWebView] { (view as? WKWebView).map { [$0] } ?? view.subviews.flatMap(pages) }
            var stopped: [String] = []
            for page in window?.contentView.map(pages) ?? [] {
                guard let id = (page.value(forKey: "_webProcessIdentifier") as? NSNumber)?.int32Value, id > 0 else { continue }
                kill(id, SIGKILL)
                try? await Task.sleep(for: .milliseconds(300))
                stopped.append("\(id) → \((page.value(forKey: "_webProcessIdentifier") as? NSNumber)?.int32Value ?? 0)")
            }
            return "arrêtées : \(stopped.joined(separator: ", "))"
        case "apparence": UserDefaults.standard.set(rest, forKey: "appearance"); return "ok"
        case "reglage":
            let pair = rest.split(separator: " ", maxSplits: 1).map(String.init)
            switch pair[0] {
            case "theme": ThemeChoice(rawValue: pair[1]).map { Look.shared.theme = $0 }; return "ok"
            case "density": Density(rawValue: pair[1]).map { Look.shared.density = $0 }; return "ok"
            case "motif": Motif(rawValue: pair[1]).map { Look.shared.motif = $0 }; return "ok"
            case "paper": Paper(rawValue: pair[1]).map { Look.shared.paper = $0 }; return "ok"
            // Un chemin dans l'app d'essai : le bac à sable n'ouvre rien d'autre sans la fenêtre de choix.
            case "photo": return await Look.shared.usePhoto(Bundle.main.bundleURL.appending(path: pair[1])) ? "ok" : "refusée"
            case "textSize": Look.shared.textSize = Double(pair[1]) ?? 14; return "ok"
            default: break
            }
            UserDefaults.standard.set(Double(pair[1]).map { $0 as Any } ?? pair[1], forKey: pair[0]); return "ok"
        case "reglages":
            let own = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:]
            return (own.map { "\($0.key) = \($0.value)" }.filter { rest.isEmpty || $0.localizedCaseInsensitiveContains(rest) }.sorted() + windows.map { "fenêtre \($0.title) : identifiant \($0.identifier?.rawValue ?? "aucun")" }).joined(separator: "\n")
        case "clic", "clicdroit", "double", "cliccmd", "clicmaj":
            let flags: NSEvent.ModifierFlags = parts[0] == "cliccmd" ? .command : parts[0] == "clicmaj" ? .shift : []
            return await click(numbers, right: parts[0] == "clicdroit", choice: Array(rest.components(separatedBy: " > ").dropFirst()), count: parts[0] == "double" ? 2 : 1, flags: flags)
        case "contour": return outline(point(numbers))
        case "souris": return side(rest == "retour" ? 3 : rest == "avancer" ? 4 : 2)
        case "vraimenu": return await realMenu(point(numbers), rest.components(separatedBy: " > ").dropFirst().first)
        case "survol": return hover(point(numbers))
        case "defile":
            // Écran en veille, macOS ne joue pas le défilement d'une molette : on déplace le contenu, puis on l'annonce comme un geste.
            guard let window, numbers.count == 3, let hit = window.contentView?.hitTest(point(numbers)), let scroller = (hit as? NSScrollView) ?? hit.enclosingScrollView else { return "rien à faire défiler" }
            let clip = scroller.contentView
            var goal = clip.bounds
            goal.origin.y += (clip.isFlipped ? -1 : 1) * numbers[2]
            NotificationCenter.default.post(name: NSScrollView.willStartLiveScrollNotification, object: scroller)
            clip.scroll(to: clip.constrainBoundsRect(goal).origin)
            scroller.reflectScrolledClipView(clip)
            NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: scroller)
            return "ok"
        case "rappels": return DemoReminders.shared.run(rest)
        case "logo":  // « logo domaine-de-la-démo site-public »
            let words = rest.split(separator: " ").map(String.init)
            return words.count == 2 ? await Faces.shared.borrow(words[1], for: words[0]) : "logo domaine site"
        case "touche": return key(rest)
        case "annule":  // la fenêtre de fichiers de macOS n'écoute pas les touches du pilote
            guard let panel = NSApp.windows.lazy.compactMap({ $0 as? NSSavePanel }).first(where: \.isVisible) else { return "aucune fenêtre de fichiers" }
            panel.cancel(nil); return "ok"
        case "range":  // tout enregistrer dans un dossier temporaire : la fenêtre de fichiers de macOS ne se pilote pas
            guard let box = app?.box else { return "fermée" }
            let folder = FileManager.default.temporaryDirectory.appending(path: "rangement")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            await Files.save(box.pieces.shown.prefix(4).map(\.file), into: folder, box)
            return (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)))?.sorted().joined(separator: "\n") ?? "rien"
        case "tape": rest.forEach { _ = key(String($0)) }; try? await Task.sleep(for: .milliseconds(150)); return "ok"
        case "texte":
            guard let client = window?.firstResponder as? NSTextInputClient else { return "aucun champ actif : \(String(describing: window?.firstResponder))" }
            client.insertText(rest.replacingOccurrences(of: "\\n", with: "\n"), replacementRange: NSRange(location: NSNotFound, length: 0)); return "ok"
        case "menu": return menu(rest)
        case "menus": return menus()
        case "axe": return tree(rest)
        case "appuie": return await press(rest)
        case "choisis": return choose(rest)
        case "depose": return drop(rest)
        case "notification":  // « notification archiver|lu|repondre|fait|demain [clé] » : comme le bouton d'une vraie, sur la dernière reçue ou la première tâche due
            guard let app, let box = app.box, let action = NoticeAction(rawValue: parts.dropFirst().first?.split(separator: " ").first.map(String.init) ?? "") else { return "inconnu" }
            let key = rest.split(separator: " ").dropFirst().first.map(String.init)
            if let row = box.shown.first(where: { $0.key == key }) { await app.answer(NoticeTarget(id: row.last.id, key: row.key, thread: row.last.threadId), action); return "ok" }
            guard let todo = box.openTodos.first(where: { box.isWaiting(todo: $0.id) }) else { return "rien à annoncer" }
            await app.answer(NoticeTarget(id: "", todo: todo.id), action); return todo.title
        case "imprime":  // la même page, posée dans un PDF : la fenêtre d'impression de macOS ne se pilote pas
            guard let app, let box = app.box, let mail = app.printable else { return "rien à imprimer" }
            return await Printer.write(mail, box, to: URL(filePath: rest)) ? "ok" : "refusé"
        case "ouvre": app?.open([URL(string: rest)!]); return "ok"
        default: return "consigne inconnue"
        }
    }

    /// La fenêtre dessinée par l'app elle-même : marche écran verrouillé, mais sans les pages web.
    private func picture() -> String {
        guard let view = window?.contentView?.superview, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return "" }
        view.cacheDisplay(in: view.bounds, to: image)
        return image.representation(using: .png, properties: [:])?.base64EncodedString() ?? ""
    }

    /// L'app se croit devant, sans passer devant les fenêtres de personne.
    fileprivate static var pretends = false
    fileprivate static weak var key: NSWindow?
    private static let trick: Void = {
        for (type, real, fake): (AnyClass, Selector, Selector) in [(NSWindow.self, #selector(getter: NSWindow.isKeyWindow), #selector(getter: NSWindow.pilotKey)),
            (NSWindow.self, #selector(getter: NSWindow.isMainWindow), #selector(getter: NSWindow.pilotMain)), (NSApplication.self, #selector(getter: NSApplication.isActive), #selector(getter: NSApplication.pilotActive)),
            (NSApplication.self, #selector(getter: NSApplication.keyWindow), #selector(getter: NSApplication.pilotKeyWindow))] {
            if let a = class_getInstanceMethod(type, real), let b = class_getInstanceMethod(type, fake) { method_exchangeImplementations(a, b) }
        }
    }()
    private func front(_ on: Bool) {
        _ = Self.trick
        Self.key = window
        Self.pretends = on
        NotificationCenter.default.post(name: on ? NSApplication.didBecomeActiveNotification : NSApplication.didResignActiveNotification, object: NSApp)
        // Écran verrouillé, macOS ne rend le clavier à aucune fenêtre une fois son dialogue refermé : les touches s'y perdraient.
        if on, let window, let holder = class_getInstanceVariable(NSApplication.self, "_keyWindow"), object_getIvar(NSApp, holder) == nil { object_setIvar(NSApp, holder, window) }
        if on { window?.becomeMain(); window?.becomeKey() } else { window?.resignKey(); window?.resignMain() }
    }

    private func state() -> String {
        var lines = windows.map { "fenêtre \($0.windowNumber) « \($0.title) » \(Int($0.frame.width))×\(Int($0.frame.height)) \($0.isKeyWindow ? "clé" : "")\($0.isMainWindow ? " principale" : "")" }
        lines.append("volet \(app?.panel.map { "\($0)" } ?? "aucun"), pièces \(app?.box?.pieces.shown.count ?? 0) et \(app?.box?.pieces.aside.count ?? 0) de côté, en grand « \(app?.reading?.subject ?? "") », active \(NSApp.isActive), devant \(app?.isFront ?? false), couverte \(app?.isCovered ?? false), question « \(app?.question?.title ?? "") », pastille \(NSApp.dockTile.badgeLabel ?? "aucune"), focus \(window?.firstResponder.map { String(reflecting: type(of: $0)).replacingOccurrences(of: "Pli.", with: "") } ?? "aucun")")
        if let box = app?.box {
            lines.append("vue \(box.view), ouverte \(box.openKey ?? "aucune"), sélection \(box.selection.count), brouillons choisis \(box.pickedDrafts.count), à côté « \(box.openDraft?.row.message.subject ?? "") », \(box.conversations.count) discussions, envois \(box.outbox.count), composeurs \(box.composers.count), avis \(box.notice.map { String(describing: $0) } ?? "aucun")")
            if let sort = box.sorting { lines.append("tri : \(sort.steps.count) réglées sur \(sort.queue.count), à \(sort.at ?? "la fin"), compteur \(sort.sprint.map { $0.isOver ? "fini" : Sorting.countdown($0.ends.timeIntervalSince(box.clock())) } ?? "aucun"), dernière \(sort.steps.last?.sprinted.map(Sorting.brief) ?? "sans compteur")") }
            lines.append("semaine \(box.journal.week(box.clock()))")
            lines.append("hors ligne \(box.isOffline), confirmée \(box.isConfirmed), en attente \(box.waitingCount), recherche « \(box.search) », \(box.shown.count) lignes, état \(box.status)")
        } else { lines.append("séance \(String(describing: app?.session.phase))") }
        return lines.joined(separator: "\n")
    }

    /* --- Souris et clavier. Les points partent du coin haut gauche de la fenêtre. --- */

    /// Échantillonner le haut et la hauteur des lignes à l'ouverture, sans capturer leur contenu.
    private func measure(_ point: CGPoint) async -> String {
        guard let window, let root = window.contentView else { return "?" }
        let start = ProcessInfo.processInfo.systemUptime
        shownAt = []
        send(.leftMouseDown, at: point)
        send(.leftMouseUp, at: point)
        var frames: [String] = []
        func collect(_ view: NSView) {
            if view is ScrollMark.Mark {
                let rect = view.convert(view.bounds, to: nil)
                frames.append("\(Int(window.frame.height - rect.maxY))/\(Int(rect.height))")
            } else {
                for child in view.subviews { collect(child) }
            }
        }
        var result: [String] = []
        var previous = ""
        while ProcessInfo.processInfo.systemUptime - start < 1.4 {
            try? await Task.sleep(for: .milliseconds(12))
            frames.removeAll()
            collect(root)
            let rows = frames.joined(separator: " ")
            if rows != previous {
                result.append("\(Int((ProcessInfo.processInfo.systemUptime - start) * 1000)) ms   \(rows)")
                previous = rows
            }
        }
        result += shownAt.map { "\(Int(($0.at - start) * 1000)) ms   \($0.what)" }
        return result.joined(separator: "\n")
    }

    private func point(_ numbers: [Double]) -> CGPoint {
        CGPoint(x: numbers.first ?? 0, y: (window?.frame.height ?? 0) - (numbers.count > 1 ? numbers[1] : 0))
    }
    @discardableResult private func send(_ type: NSEvent.EventType, at point: CGPoint, count: Int = 1, flags: NSEvent.ModifierFlags = []) -> Bool {
        guard let window, let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1) else { return false }
        // Par la file et dans l'ordre, comme une vraie souris : les contrôles d'AppKit y cherchent eux-mêmes le relâchement.
        NSApp.postEvent(event, atStart: false)
        return true
    }
    /// Un bouton de plus sur la souris : `NSEvent` ne sait pas en choisir le numéro, il faut partir de l'événement du système.
    private func side(_ button: UInt32) -> String {
        guard let window, let raw = CGEvent(mouseEventSource: nil, mouseType: .otherMouseDown, mouseCursorPosition: .zero, mouseButton: CGMouseButton(rawValue: button)!) else { return "?" }
        // La fenêtre visée, que le système remplit pour une vraie souris.
        CGEventField(rawValue: 51).map { raw.setIntegerValueField($0, value: Int64(window.windowNumber)) }
        guard let event = NSEvent(cgEvent: raw) else { return "?" }
        NSApp.postEvent(event, atStart: false)
        return "ok, bouton \(event.buttonNumber), fenêtre \(event.window?.identifier?.rawValue ?? "aucune")"
    }
    /// La vraie souris reste libre : on prévient nous-mêmes les zones de survol.
    private func hover(_ spot: CGPoint) -> String {
        mouse = spot
        Pointer.place = { [weak self] in self?.mouse ?? .zero }
        guard let window, let root = window.contentView?.superview, let event = NSEvent.mouseEvent(with: .mouseMoved, location: spot, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) else { return "?" }
        var told = 0, now: Set<ObjectIdentifier> = []
        func tell(_ view: NSView) {
            for area in view.trackingAreas {
                guard let owner = area.owner as? NSResponder else { continue }
                let seen = view.convert(area.options.contains(.inVisibleRect) ? view.visibleRect : area.rect.intersection(view.visibleRect), to: nil)
                let here = seen.contains(spot), id = ObjectIdentifier(area)
                func cross(_ type: NSEvent.EventType) -> NSEvent? {
                    NSEvent.enterExitEvent(with: type, location: spot, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, trackingNumber: unsafeBitCast(area, to: Int.self), userData: nil)
                }
                if here {
                    if !entered.contains(id), let enter = cross(.mouseEntered) { owner.mouseEntered(with: enter) }
                    owner.mouseMoved(with: event); told += 1; now.insert(id)
                } else if entered.contains(id), let exit = cross(.mouseExited) { owner.mouseExited(with: exit) }
            }
            view.subviews.forEach(tell)
        }
        tell(root)
        entered = now
        return "ok, \(told) zones"
    }
    /// Le voile du clic droit, laissé deux secondes le temps d'une photo, sans ouvrir de menu à l'écran.
    private func outline(_ spot: CGPoint) -> String {
        guard let window, let event = NSEvent.mouseEvent(with: .rightMouseDown, location: spot, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return "?" }
        guard let table = QuietMenus.table(event), let row = QuietMenus.row(event, table) else { return "pas de ligne ici" }
        let veil = QuietMenus.veil(on: row)
        Task { try? await Task.sleep(for: .seconds(2)); veil.removeFromSuperview() }
        return "menu \(table.menu(for: event)?.items.count ?? 0), sélection \(table.selectionHighlightStyle.rawValue)"
    }
    /// Un vrai clic droit : le menu s'ouvre à l'écran une seconde et demie, puis se referme tout seul, en choisissant une entrée si on en nomme une.
    private func realMenu(_ spot: CGPoint, _ choice: String?) async -> String {
        guard let window, let event = NSEvent.mouseEvent(with: .rightMouseDown, location: spot, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return "?" }
        return await inMenu(choice, after: 1.5) { NSApp.sendEvent(event) }
    }
    /// Ouvre un vrai menu, y choisit une entrée, et dit ce qui s'est ouvert.
    private func inMenu(_ choice: String?, after delay: Double, _ open: () -> Void) async -> String {
        seenMenu = nil
        let watch = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
            nonisolated(unsafe) let menu = note.object as? NSMenu
            MainActor.assumeIsolated {
                self.seenMenu = "menu ouvert, \(menu?.items.count ?? 0) entrées"
                // Assez longtemps pour une photo de la ligne : c'est là qu'un cadre du système se verrait.
                let timer = Timer(timeInterval: delay, repeats: false) { _ in MainActor.assumeIsolated {
                    // Un e-mail remplace le menu du navigateur au dernier moment : ses entrées se lisent une fois ouvert.
                    self.seenMenu = "menu ouvert, \(menu?.items.count ?? 0) entrées : \((menu?.items ?? []).map(\.title).filter { !$0.isEmpty }.joined(separator: " | "))"
                    menu?.cancelTrackingWithoutAnimation()
                    if let menu, let choice { menu.performActionForItem(at: menu.indexOfItem(withTitle: choice)) }
                } }
                RunLoop.main.add(timer, forMode: .common); RunLoop.main.add(timer, forMode: .eventTracking)
            }
        }
        open()
        // Celui d'un bouton de SwiftUI s'ouvre un peu après l'appui.
        for _ in 0..<20 where seenMenu == nil { try? await Task.sleep(for: .milliseconds(50)) }
        // Celui d'un e-mail ne retient pas le pilote : on attend qu'il se referme.
        for _ in 0..<40 where seenMenu?.contains(" : ") == false { try? await Task.sleep(for: .milliseconds(50)) }
        NotificationCenter.default.removeObserver(watch)
        return seenMenu ?? "aucun menu"
    }
    private func click(_ numbers: [Double], right: Bool, choice: [String], count: Int, flags: NSEvent.ModifierFlags) async -> String {
        let spot = point(numbers)
        if right {
            guard let view = window?.contentView?.superview?.hitTest(spot), let event = NSEvent.mouseEvent(with: .rightMouseDown, location: spot, modifierFlags: [], timestamp: 0, windowNumber: window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return "rien ici" }
            var place: NSView? = view
            while let here = place { if var menu = here.menu(for: event) {
                for step in choice.dropLast() { if let next = menu.items.first(where: { $0.title == step })?.submenu { menu = next } }
                guard let last = choice.last else { return describe(menu) }
                guard let at = menu.items.firstIndex(where: { $0.title == last }) else { return "introuvable : \(last)" }
                menu.performActionForItem(at: at)
                return "ok"
            }; place = here.superview }
            return "pas de menu"
        }
        for number in 1...count {
            send(.leftMouseDown, at: spot, count: number, flags: flags)
            send(.leftMouseUp, at: spot, count: number, flags: flags)
            try? await Task.sleep(for: .milliseconds(60))
        }
        return "ok"
    }

    private static let keys: [String: (String, UInt16)] = [
        "entree": ("\r", 36), "echap": ("\u{1b}", 53), "tab": ("\t", 48), "espace": (" ", 49), "1": ("1", 18), "7": ("7", 26), "8": ("8", 28), "9": ("9", 25), "suppr": ("\u{7f}", 51),
        "haut": ("\u{F700}", 126), "bas": ("\u{F701}", 125), "gauche": ("\u{F702}", 123), "droite": ("\u{F703}", 124),
        "pagehaut": ("\u{F72C}", 116), "pagebas": ("\u{F72D}", 121),
    ]
    private func key(_ text: String) -> String {
        var flags: NSEvent.ModifierFlags = []
        // Une touche restée enfoncée se répète.
        let held = text.hasPrefix("tenue+")
        var name = held ? String(text.dropFirst(6)) : text
        for (prefix, flag) in [("cmd+", NSEvent.ModifierFlags.command), ("maj+", .shift), ("alt+", .option), ("ctrl+", .control)] where name.contains(prefix) {
            flags.insert(flag); name = name.replacingOccurrences(of: prefix, with: "")
        }
        var (characters, code) = Self.keys[name] ?? (name, 0)
        // Comme un vrai clavier : Maj change aussi le caractère envoyé.
        if flags.contains(.shift) { characters = name == "tab" ? "\u{19}" : characters.uppercased() }
        guard let window, let event = letter(name, flags) ?? NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: held, keyCode: code) else { return "?" }
        if flags.contains(.command) || flags.contains(.control) {
            NSApp.mainMenu?.items.compactMap(\.submenu).forEach(refresh)
            if window.performKeyEquivalent(with: event) { return "fenêtre" }
            if NSApp.mainMenu?.performKeyEquivalent(with: event) == true { return "menu" }
        }
        // Par la file : une liste de suggestions ouverte y attend elle-même ses touches.
        NSApp.postEvent(event, atStart: false)
        return "ok"
    }

    /// Un raccourci sur une lettre part de la touche du clavier réglé sur ce Mac : les menus ne reconnaissent « ⇧⌘Z » que comme ça.
    private func letter(_ name: String, _ flags: NSEvent.ModifierFlags) -> NSEvent? {
        guard flags.contains(.command), name.count == 1, name.first?.isLetter == true else { return nil }
        var pressed: CGEventFlags = []
        for (flag, key) in [(NSEvent.ModifierFlags.command, CGEventFlags.maskCommand), (.shift, .maskShift), (.option, .maskAlternate), (.control, .maskControl)] where flags.contains(flag) { pressed.insert(key) }
        for code in CGKeyCode(0)..<50 {
            guard let press = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true) else { continue }
            press.flags = pressed
            if let event = NSEvent(cgEvent: press), event.charactersIgnoringModifiers?.lowercased() == name { return event }
        }
        return nil
    }

    /* --- Barre de menus --- */

    private func menu(_ path: String) -> String {
        var menu = NSApp.mainMenu
        let names = path.components(separatedBy: " > ")
        for (index, name) in names.enumerated() {
            menu.map(refresh)
            guard let menu_ = menu, let position = menu_.items.firstIndex(where: { $0.title == name }) else { return "introuvable : \(name)" }
            if index == names.count - 1 {
                guard menu_.items[position].isEnabled else { return "grisé" }
                // Hors de la file principale, comme un vrai clic : quitter attend des tâches qui en ont besoin.
                nonisolated(unsafe) let chosen = menu_
                RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { chosen.performActionForItem(at: position) } }
                return "ok"
            }
            menu = menu_.items[position].submenu
        }
        return "?"
    }
    private func refresh(_ menu: NSMenu) {
        menu.delegate?.menuNeedsUpdate?(menu)
        menu.update()
    }
    private func describe(_ menu: NSMenu, _ depth: Int = 0) -> String {
        refresh(menu)
        return menu.items.map { item in
            if item.isSeparatorItem { return String(repeating: "  ", count: depth) + "--" }
            let flags = item.keyEquivalentModifierMask
            let shortcut = item.keyEquivalent.isEmpty ? "" : " [\(flags.contains(.control) ? "⌃" : "")\(flags.contains(.option) ? "⌥" : "")\(flags.contains(.shift) ? "⇧" : "")\(flags.contains(.command) ? "⌘" : "")\(item.keyEquivalent.debugDescription)]"
            return String(repeating: "  ", count: depth) + item.title + shortcut + (item.isEnabled ? "" : " (grisé)") + (item.submenu.map { "\n" + describe($0, depth + 1) } ?? "")
        }.joined(separator: "\n")
    }
    private func menus() -> String { NSApp.mainMenu.map { describe($0) } ?? "" }

    /* --- Ce que VoiceOver lit --- */

    private func walk(_ element: Any, _ depth: Int, _ visit: (NSObject, Int) -> Bool) {
        guard let element = element as? NSObject, depth < 60 else { return }
        guard visit(element, depth) else { return }
        // Une liste donne ses lignes à part.
        let rows = (element as? NSTableView).map { table in table.rows(in: table.visibleRect).lowerBound..<table.rows(in: table.visibleRect).upperBound }?.compactMap { (element as! NSTableView).view(atColumn: 0, row: $0, makeIfNecessary: false) }
        for child in rows ?? (element.value(forAccessibility: "accessibilityChildren") as? [Any]) ?? [] { walk(child, depth + 1, visit) }
    }
    private func words(_ element: NSObject) -> String {
        ["accessibilityLabel", "accessibilityTitle", "accessibilityValue", "accessibilityPlaceholderValue", "accessibilityHelp"].compactMap { element.value(forAccessibility: $0) }
            .map { String(describing: $0) }.filter { !$0.isEmpty }.joined(separator: " | ")
            + ((element.value(forAccessibility: "accessibilityTitleUIElement") as? NSObject).map { " ← " + words($0) } ?? "")
    }
    private func tree(_ filter: String) -> String {
        guard let window else { return "" }
        var lines: [String] = []
        walk(window, 0) { element, depth in
            let role = element.value(forAccessibility: "accessibilityRole") as? String ?? "?"
            let text = words(element)
            let box = (element.value(forAccessibility: "accessibilityFrame") as? NSValue)?.rectValue ?? .zero
            // Une zone de défilement vide peut avoir un cadre nul à l'origine infinie.
            func point(_ n: CGFloat) -> String { Int(exactly: n.rounded(.towardZero)).map(String.init) ?? "?" }
            let place = "\(point(box.minX - window.frame.minX)),\(point(window.frame.maxY - box.maxY)) \(point(box.width))×\(point(box.height))"
            if !text.isEmpty || role == "AXButton" || role.contains("Text") {
                let line = String(repeating: " ", count: min(depth, 20)) + role.replacingOccurrences(of: "AX", with: "") + " " + text.replacingOccurrences(of: "\n", with: "⏎").prefix(160) + "  @" + place
                if filter.isEmpty || line.localizedCaseInsensitiveContains(filter) { lines.append(line) }
            }
            return true
        }
        return lines.joined(separator: "\n")
    }
    /// Actionne le premier élément dont le nom correspond, comme le ferait VoiceOver.
    /// « appuie Bouton », ou « appuie Bouton > entrée de son menu ».
    private func press(_ text: String) async -> String {
        guard let window else { return "?" }
        let parts = text.components(separatedBy: " > "), name = parts[0]
        var found: NSObject?
        walk(window, 0) { element, _ in
            guard found == nil else { return false }
            let role = element.value(forAccessibility: "accessibilityRole") as? String ?? ""
            if ["AXButton", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXRadioButton", "AXLink"].contains(role), words(element).components(separatedBy: " | ").contains(where: { $0.hasPrefix(name) }) { found = element }
            return found == nil
        }
        guard let found else { return "introuvable : \(name)" }
        if parts.count > 1 { return await inMenu(parts[1], after: 0.05) { _ = found.accessibilityPress() } }
        return found.accessibilityPress() ? "ok" : "refusé"
    }

    /// Choisir dans un sélecteur natif sans ouvrir le menu devant la fenêtre de travail.
    private func choose(_ title: String) -> String {
        guard app?.box?.me.demo == true, let root = window?.contentView else { return "?" }
        func select(_ view: NSView) -> Bool {
            if let picker = view as? NSPopUpButton, picker.isEnabled, let menu = picker.menu {
                refresh(menu)
                if let index = menu.items.firstIndex(where: { $0.title == title && $0.isEnabled }) {
                    picker.selectItem(at: index)
                    menu.performActionForItem(at: index)
                    return true
                }
            }
            return view.subviews.contains { select($0) }
        }
        return select(root) ? "ok" : "introuvable"
    }

    /* --- Glisser-déposer de fichiers --- */

    private func drop(_ text: String) -> String {
        let parts = text.split(separator: " ", maxSplits: 2).map(String.init)
        guard parts.count == 3, let window, let x = Double(parts[0]), let y = Double(parts[1]) else { return "?" }
        // Écrit dans le bac à sable de l'app : un fichier d'ailleurs lui serait interdit sans un vrai glisser.
        // « a.txt|dossier/|film-3000.mov » : plusieurs d'un coup, un dossier, un fichier creux de 3 000 Mo.
        let files = parts[2].split(separator: "|").map(String.init).map { name in
            let file = FileManager.default.temporaryDirectory.appending(path: name)
            if name.hasSuffix("/") { try? FileManager.default.createDirectory(at: file, withIntermediateDirectories: true) } else { try? Data("Essai de Pli".utf8).write(to: file) }
            if let size = name.split(separator: "-").last.flatMap({ UInt64($0.prefix { $0.isNumber }) }), name.contains("-"), let handle = try? FileHandle(forWritingTo: file) { try? handle.truncate(atOffset: size * 1_048_576); try? handle.close() }
            return file
        }
        let board = NSPasteboard(name: .init("pli.pilote"))
        board.clearContents()
        board.writeObjects(files.map { $0 as NSURL })
        let drag = Drag(window: window, point: point([x, y]), board: board)
        var place = window.contentView?.hitTest(drag.draggingLocation)
        while let view = place {
            if !view.registeredDraggedTypes.isEmpty, view.draggingEntered(drag) != [] {
                _ = view.draggingUpdated(drag)
                guard view.prepareForDragOperation(drag), view.performDragOperation(drag) else { return "refusé par \(type(of: view))" }
                view.concludeDragOperation(drag)
                return "ok, reçu par \(type(of: view))"
            }
            place = view.superview
        }
        return "personne n'accepte"
    }
    private final class Drag: NSObject, NSDraggingInfo {
        let window: NSWindow, point: CGPoint, board: NSPasteboard
        init(window: NSWindow, point: CGPoint, board: NSPasteboard) { (self.window, self.point, self.board) = (window, point, board) }
        var draggingDestinationWindow: NSWindow? { window }
        var draggingSourceOperationMask: NSDragOperation { .copy }
        var draggingLocation: NSPoint { point }
        var draggedImageLocation: NSPoint { point }
        var draggedImage: NSImage? { nil }
        var draggingPasteboard: NSPasteboard { board }
        var draggingSource: Any? { nil }
        var draggingSequenceNumber: Int { 1 }
        var draggingFormation: NSDraggingFormation = .default
        var animatesToDestination = false
        var numberOfValidItemsForDrop = 1
        var springLoadingHighlight: NSSpringLoadingHighlight { .none }
        func slideDraggedImage(to screenPoint: NSPoint) {}
        func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
        func resetSpringLoading() {}
    }
}

private extension NSWindow {
    @objc dynamic var pilotKey: Bool { Pilot.pretends ? self === Pilot.key : self.pilotKey }
    @objc dynamic var pilotMain: Bool { Pilot.pretends ? self === Pilot.key : self.pilotMain }
}
private extension NSApplication {
    @objc dynamic var pilotActive: Bool { Pilot.pretends || self.pilotActive }
    @objc dynamic var pilotKeyWindow: NSWindow? { Pilot.pretends ? Pilot.key : self.pilotKeyWindow }
}
private extension NSObject {
    func value(forAccessibility name: String) -> Any? {
        let selector = NSSelectorFromString(name)
        guard responds(to: selector) else { return nil }
        if name == "accessibilityFrame" { 
            typealias Frame = @convention(c) (AnyObject, Selector) -> NSRect
            return NSValue(rect: unsafeBitCast(method(for: selector), to: Frame.self)(self, selector))
        }
        return perform(selector)?.takeUnretainedValue()
    }
    func accessibilityPress() -> Bool {
        typealias Press = @convention(c) (AnyObject, Selector) -> Bool
        let selector = NSSelectorFromString("accessibilityPerformPress")
        return responds(to: selector) && unsafeBitCast(method(for: selector), to: Press.self)(self, selector)
    }
}
#endif
