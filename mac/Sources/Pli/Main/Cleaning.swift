import PliKit
import SwiftUI

/// Les deux façons de vider Inbox sans tout lire.
enum Cleaning: Hashable { case clutter, fresh }

/// Newsletters, publicités et notifications d'Inbox, une ligne par expéditeur. Tout part d'un geste, sauf ce qu'on décoche.
struct ClutterCard: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var close: () -> Void
    /// Ce dont on a changé la case, par partie et par expéditeur : une ligne qui arrive ensuite est cochée comme les autres de sa partie.
    @State private var flipped: Set<String> = []
    @State private var subscriptions = false
    private struct Note { var text: String; var isOver = true }
    @State private var notes: [String: Note] = [:]
    @State private var asking: String?
    @State private var isLooking = true
    @State private var looks = 0

    private func id(_ group: Clutter.Group, _ row: Conversation) -> String { "\(group.shelf.rawValue) \(row.key)" }
    /// Un colis, un billet ou un relevé peut encore servir : ceux-là ne partent que si on les coche.
    private func isOn(_ group: Clutter.Group, _ row: Conversation) -> Bool { (group.shelf != .news) != flipped.contains(id(group, row)) }
    private var picked: [Conversation] { box.clutter.groups.flatMap { group in group.rows.filter { isOn(group, $0) } } }
    private var canLookFurther: Bool { box.clutter.more && !isLooking && !box.isOffline }

    var body: some View {
        let clutter = box.clutter, picked = picked, topics = picked.reduce(0) { $0 + $1.threads.count }
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Faire le ménage").font(.pli(17, 700)).accessibilityAddTraits(.isHeader)
                    Text("Ce qui est coché quitte Inbox, sans être supprimé. Colis, billets et relevés sont dans Notifications.").font(.pli(12.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if !clutter.groups.isEmpty { Button("Se désabonner…") { subscriptions = true }.buttonStyle(.pliWord).fixedSize() }
                CloseButton(close: close)
            }.padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 14)
            // La même hauteur du début à la fin : ce qui arrive pendant qu'on regarde ne fait pas grandir la carte.
            Group {
                if clutter.groups.isEmpty { empty } else {
                    VStack(spacing: 0) {
                        HStack(spacing: 8) { ForEach([Shelf.newsletters, .promotions, .social, .news], id: \.self) { sort($0, clutter) } }.padding(.horizontal, 20).padding(.bottom, 10)
                        list(clutter)
                    }
                }
            }.frame(minHeight: 220, idealHeight: 470, maxHeight: 470)
            Theme.border.frame(height: 1)
            HStack(spacing: 10) {
                if isLooking { ProgressView().controlSize(.small); Text("Je regarde plus loin…").font(.pli(12.5)).foregroundStyle(Theme.muted) }
                else if canLookFurther { Button("Chercher plus loin") { looks += 1 }.buttonStyle(.pliQuiet).padding(.leading, -10).tip("Lire des e-mails plus anciens d’Inbox") }
                Spacer(minLength: 0)
                if clutter.groups.isEmpty { Button("Fermer", action: close).buttonStyle(.pliPrimary).keyboardShortcut(.defaultAction) }
                else {
                    Button(topics == 0 ? "Archiver" : "Archiver \(plural(topics, "sujet"))") { close(); box.clear(picked) }
                        .buttonStyle(.pliPrimary).keyboardShortcut(.defaultAction).disabled(topics == 0).monospacedDigit()
                }
            }.padding(.horizontal, 20).frame(height: 60)
        }
        .frame(maxWidth: 560)
        .sheet(isPresented: $subscriptions) {
            Subscriptions(box: box, candidates: box.clutter.groups.flatMap(\.rows)).inFront()
        }
        .onAppear { box.lookClutter(true) }
        .onDisappear { box.lookClutter(false) }
        .task(id: looks) { await look() }
    }

    /// Quelques pages d'un coup : assez pour un bon ménage, sans lire toute la boîte.
    private func look() async {
        isLooking = true
        defer { isLooking = false }
        for _ in 0..<4 where box.clutter.more && !box.isOffline && !Task.isCancelled { if await !box.deepenInbox() { return } }
    }

    private var empty: some View {
        VStack(spacing: 4) {
            if isLooking { ProgressView().controlSize(.small) }
            else {
                OpenEnvelope(seed: "clutter", width: 92).padding(.bottom, 10)
                Text("Rien à ranger").font(.pli(15, 650))
                Text("Aucune newsletter ni notification dans Inbox.").font(.pli(13)).foregroundStyle(Theme.muted)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /* --- La liste --- */

    private static let rowHeight: CGFloat = 52

    /// Toujours les quatre, à la même place : une sorte qui n'a rien s'efface.
    private func sort(_ shelf: Shelf, _ clutter: Clutter) -> some View {
        let group = clutter.groups.first { $0.shelf == shelf }, rows = group?.rows ?? []
        let count = { (rows: [Conversation]) in rows.reduce(0) { $0 + $1.threads.count } }
        let on = group.map { group in rows.filter { isOn(group, $0) } } ?? [], all = count(rows), some = count(on)
        return SortTile(shelf: shelf, all: all, some: some, on: all > 0 && on.count == rows.count) {
            guard let group else { return }
            // Tout est coché : on décoche tout. Sinon, on coche ce qui manque.
            let checks = on.count < rows.count
            for row in rows where isOn(group, row) != checks { flip(id(group, row)) }
        }
    }
    private func flip(_ key: String) { if flipped.remove(key) == nil { flipped.insert(key) } }

    private func list(_ clutter: Clutter) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(clutter.groups) { group in
                    Text(group.shelf.title).font(.pli(12, 650)).foregroundStyle(Theme.muted).padding(.leading, 10).frame(height: 32).accessibilityAddTraits(.isHeader)
                    ForEach(group.rows) { line(group, $0) }
                }
            }.padding(.horizontal, 10).padding(.bottom, 10)
        }.scrollBounceBehavior(.basedOnSize)
    }
    private func line(_ group: Clutter.Group, _ row: Conversation) -> some View {
        let key = id(group, row)
        return ClutterLine(row: row, on: isOn(group, row), note: notes[key]?.text, canLeave: notes[key]?.isOver != true, isAsking: asking == key, now: box.clock(),
                           leave: row.last.mailingList ?? row.last.bulk ? { @MainActor in ask(key, row) } : nil) {
            flip(key)
        }.frame(height: Self.rowHeight)
    }

    private func ask(_ key: String, _ row: Conversation) {
        guard asking == nil else { return }
        asking = key
        Task {
            defer { asking = nil }
            do {
                guard let found = try await box.unsubscribing(from: row) else { return tell(key, "Cet expéditeur ne propose pas de se désabonner.") }
                app.askLeave(found, row.title, from: box.sender(of: row.last)) { tell(key, box.me.demo ? "Demande simulée." : found.url == nil ? "Demande de désabonnement envoyée." : "Page de désabonnement ouverte.") }
            } catch { tell(key, box.isOffline ? "Hors connexion : réessaie au retour du réseau." : "Gmail n’a pas répondu. Réessaie avec la cloche.", isOver: false) }
        }
    }
    private func tell(_ key: String, _ text: String, isOver: Bool = true) {
        notes[key] = Note(text: text, isOver: isOver)
        AccessibilityNotification.Announcement(text).post()
    }
}

/// Une sorte d'envois, prise ou laissée d'un clic.
private struct SortTile: View {
    var shelf: Shelf
    var all, some: Int
    var on: Bool
    var toggle: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous), partly = some > 0 && !on
        Button(action: toggle) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 0) {
                    Image(systemName: shelf.symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(on || partly ? Theme.primary : Theme.muted)
                    Spacer(minLength: 0)
                    Tick(on: on, partly: partly)
                }.frame(height: 20)
                VStack(alignment: .leading, spacing: 0) {
                    Text(shelf == .social ? "Réseaux" : shelf.title).font(.pli(13, 650)).lineLimit(1)
                    Text(partly ? "\(some) sur \(all)" : "\(all)").font(.pli(12.5)).monospacedDigit().foregroundStyle(Theme.muted)
                }
            }
            .padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
            .background(on || partly ? Theme.selection : Theme.fill, in: shape).contentShape(shape)
        }
        .buttonStyle(.pliTouch(12)).disabled(all == 0).opacity(all == 0 ? Theme.off : 1)
        .accessibilityLabel("\(shelf.title), \(plural(all, "sujet"))").accessibilityValue(on ? "tout coché" : partly ? "coché en partie, \(some) sur \(all)" : "décoché")
    }
}

private struct ClutterLine: View {
    var row: Conversation
    var on: Bool
    var note: String?
    /// Rien n'est encore réglé : le bouton reste là.
    var canLeave: Bool
    var isAsking: Bool
    var now: Date
    var leave: (@MainActor () -> Void)?
    var toggle: () -> Void
    @State private var over = false

    var body: some View {
        HStack(spacing: 4) {
            Button(action: toggle) {
                HStack(spacing: 10) {
                    Tick(on: on)
                    Avatar(kind: row.kind, people: row.people, isService: row.isService, size: 32, ring: over ? Theme.fill : Theme.background)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(row.title).font(.pli(13.5, 650)).lineLimit(1)
                            if row.threads.count > 1 { Text("\(row.threads.count)").font(.pli(12, 600)).monospacedDigit().foregroundStyle(Theme.muted) }
                        }
                        Text(note ?? row.subject).font(.pli(12.5)).foregroundStyle(note == nil ? Theme.muted : Theme.foreground).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text(Dates.list(row.last.date, now: now)).font(.pli(12)).monospacedDigit().foregroundStyle(Theme.muted).fixedSize()
                }.contentShape(.rect)
            }.buttonStyle(.plain).accessibilityLabel("\(row.title), \(plural(row.threads.count, "sujet"))").accessibilityValue("\(on ? "coché" : "décoché"), \(note ?? row.subject), \(Dates.list(row.last.date, now: now))")
            // Toujours à sa place : les dates restent alignées.
            ZStack {
                if isAsking { ProgressView().controlSize(.small) }
                else if let leave, canLeave { IconButton(title: "Se désabonner…", symbol: "bell.slash", size: 30, action: leave).accessibilityLabel("Se désabonner de \(row.title)") }
            }.frame(width: 32, height: 32)
        }
        .padding(.leading, 10).padding(.trailing, 4).frame(maxHeight: .infinity)
        .background(over ? Theme.fill : .clear, in: .rect(cornerRadius: 10, style: .continuous)).pointed { over = $0 }
    }
}

/// « Repartir à neuf » : ce qui dort dans Inbox part dans Archives. On voit ce qui part, et ce qui reste, avant de le faire.
struct FreshCard: View {
    @Environment(\.accessibilityReduceMotion) private var still
    var box: Mailbox
    var close: () -> Void
    @State private var age = FreshStart.Age.month
    @State private var plan: FreshStart?
    @State private var failed = false
    @State private var attempt = 0
    @State private var isRestoring = false
    /// Ce qu'on peut encore remettre, lu à l'ouverture : la carte qui se ferme ne change pas de forme, sinon elle resterait posée, invisible, sur la fenêtre.
    @State private var record: FreshRecord?
    init(box: Mailbox, close: @escaping () -> Void) {
        (self.box, self.close) = (box, close)
        _record = State(initialValue: box.freshRecord)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Repartir à neuf").font(.pli(17, 700)).accessibilityAddTraits(.isHeader)
                    Text("Rien n’est supprimé : tout part dans Archives.").font(.pli(12.5)).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 0)
                CloseButton(close: close)
            }.padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 14)
            // Petite fenêtre : le milieu défile, le titre et le bouton restent.
            ViewThatFits(in: .vertical) { details; ScrollView { details } }
            Theme.border.frame(height: 1)
            HStack { Spacer(minLength: 0); button }.padding(.horizontal, 20).frame(height: 60)
        }
        .frame(width: 420)
        .animation(still ? nil : .easeOut(duration: 0.16), value: plan)
        .task(id: "\(age.rawValue) \(attempt)") {
            failed = false
            // Passer d'une durée à l'autre ne lance pas un compte à chaque clic.
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            do {
                let found = try await box.measure(age)
                if !Task.isCancelled { plan = found }
            } catch { if !Task.isCancelled { (plan, failed) = (nil, true) } }
        }
    }
    private var details: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Ce qui n’a pas bougé depuis plus de").font(.pli(13, 550))
                HStack(spacing: 6) { ForEach(FreshStart.Age.allCases) { one in Pill(one.title, on: age == one, outlined: true) { age = one } } }
            }.padding(.horizontal, 20)
            // La même place, qu'il compte, qu'il ait trouvé ou non : rien ne saute d'une durée à l'autre.
            result.frame(maxWidth: .infinity).frame(height: 104).padding(.horizontal, 20)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text("Restent dans Inbox").font(.pli(12.5, 700)).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    if let unread = plan?.unread, unread > 0 { Text("et \(plural(unread, "non vérifié", "non vérifiés"))").font(.pli(12.5)).foregroundStyle(Theme.muted).tip("Trop de sujets à lire d’un coup : dans le doute, ceux-là restent aussi.") }
                }.frame(height: 24)
                stays("questionmark.bubble", "Questions sans réponse", plan?.questions)
                stays("star", "Favoris", plan?.starred)
                stays("checklist", "Notés dans À faire", plan?.planned)
            }.opacity(isStale ? Theme.off : 1).padding(.horizontal, 20).padding(.bottom, 14)
            if let record { undo(record) }
        }
    }
    /// Le compte affiché est celui de la durée d'avant : il reste là, pâle, le temps du nouveau.
    private var isStale: Bool { plan != nil && plan?.age != age }

    private var result: some View {
        VStack(spacing: 2) {
            if failed { say(box.isOffline ? "Hors connexion" : "Gmail ne répond pas", "Je ne peux pas compter ce qui partirait.") }
            else if let plan {
                Group {
                    if plan.topics == 0 { say("Rien à archiver", plan.stays == 0 ? "Rien d’aussi vieux ne traîne dans Inbox." : "Tout ce qui est aussi vieux doit rester.") }
                    else {
                        Text(plan.topics.formatted()).font(.pli(34, 700)).monospacedDigit().contentTransition(still ? .identity : .numericText())
                        Text(isStale ? "Je compte…" : plan.topics == 1 ? "sujet quitte Inbox" : "sujets quittent Inbox").font(.pli(13.5)).foregroundStyle(Theme.muted)
                    }
                }.opacity(isStale ? Theme.off : 1)
            } else {
                ProgressView().controlSize(.small).frame(height: 40)
                Text("Je compte, et je cherche les questions sans réponse.").font(.pli(13.5)).foregroundStyle(Theme.muted)
            }
        }.multilineTextAlignment(.center).accessibilityElement(children: .combine)
    }
    @ViewBuilder private func say(_ title: String, _ text: String) -> some View {
        Text(title).font(.pli(16, 700)).padding(.bottom, 1)
        Text(text).font(.pli(13.5)).foregroundStyle(Theme.muted)
    }
    /// Toujours les trois lignes, même à zéro.
    private func stays(_ symbol: String, _ title: String, _ count: Int?) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted).frame(width: 18)
            Text(title).font(.pli(13))
            Spacer(minLength: 0)
            Text(count?.formatted() ?? "–").font(.pli(13, (count ?? 0) > 0 ? 650 : 500)).monospacedDigit().foregroundStyle((count ?? 0) > 0 ? Theme.foreground : Theme.muted)
        }.frame(height: 27).accessibilityElement(children: .combine)
    }

    /// Des jours plus tard, tout se remet encore d'un clic.
    private func undo(_ record: FreshRecord) -> some View {
        HStack(spacing: 8) {
            Text("\(plural(record.topics, "sujet archivé", "sujets archivés")) \(Calendar.current.isDate(record.at, inSameDayAs: box.clock()) ? "aujourd’hui" : "le \(record.at.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "fr_FR"))))")").font(.pli(12.5)).foregroundStyle(Theme.muted)
            Spacer(minLength: 0)
            Button("Tout remettre") { isRestoring = true; Task { await box.restoreFresh(); isRestoring = false; close() } }.buttonStyle(.pliQuiet).disabled(isRestoring)
        }.padding(.leading, 12).padding(.trailing, 4).frame(height: 40).background(Theme.fill, in: .rect(cornerRadius: 10, style: .continuous)).padding(.horizontal, 20).padding(.bottom, 16)
    }

    @ViewBuilder private var button: some View {
        if failed { Button("Réessayer") { attempt += 1 }.buttonStyle(.pliPrimary).keyboardShortcut(.defaultAction) }
        else if let plan, !isStale, plan.topics == 0 { Button("Fermer", action: close).buttonStyle(.pli).keyboardShortcut(.defaultAction) }
        else {
            // Le nombre est déjà écrit en grand : le bouton garde sa taille.
            Button("Archiver") { if let plan { close(); box.start(plan) } }.buttonStyle(.pliPrimary).keyboardShortcut(.defaultAction).disabled(plan == nil || isStale || isRestoring)
                .accessibilityLabel(plan.map { $0.topics == 1 ? "Archiver 1 sujet" : "Archiver \($0.topics.formatted()) sujets" } ?? "Archiver")
        }
    }
}
