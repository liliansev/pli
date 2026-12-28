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
                    Text("Newsletters et notifications").font(.pli(17, 700)).accessibilityAddTraits(.isHeader)
                    Text(clutter.groups.isEmpty ? "Ce qui n’est pas une conversation, dans Inbox." : clutter.groups.contains { $0.shelf == .news } ? "Ce qui est coché quitte Inbox. Les colis, billets et relevés restent, sauf si tu les coches." : "Décoche ce que tu veux garder dans Inbox.").font(.pli(12.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                CloseButton(close: close)
            }.padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 10)
            if clutter.groups.isEmpty { empty } else { list(clutter) }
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
        }.frame(maxWidth: .infinity).frame(height: 220)
    }

    /* --- La liste --- */

    private static let rowHeight: CGFloat = 52, headHeight: CGFloat = 38

    private func list(_ clutter: Clutter) -> some View {
        let height = clutter.groups.reduce(10) { $0 + Self.headHeight + CGFloat($1.rows.count) * Self.rowHeight }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(clutter.groups) { group in
                    head(group)
                    ForEach(group.rows) { line(group, $0) }
                }
            }.padding(.horizontal, 10).padding(.bottom, 10)
        }.scrollBounceBehavior(.basedOnSize).frame(height: min(height, 442))
    }
    private func head(_ group: Clutter.Group) -> some View {
        let ids = Set(group.rows.map { id(group, $0) }), out = group.rows.count { !isOn(group, $0) }
        // Tout est coché : on décoche tout. Sinon, on coche ce qui manque.
        return Button { if (out == 0) == (group.shelf != .news) { flipped.formUnion(ids) } else { flipped.subtract(ids) } } label: {
            HStack(spacing: 10) {
                Tick(on: out == 0, partly: out > 0 && out < ids.count)
                Text(group.shelf.title).font(.pli(12.5, 700))
                Text("\(group.rows.reduce(0) { $0 + $1.threads.count })").font(.pli(12, 600)).monospacedDigit().foregroundStyle(Theme.muted)
                Spacer(minLength: 0)
            }.padding(.horizontal, 10).frame(height: Self.headHeight).contentShape(.rect)
        }.buttonStyle(.pliTouch(9)).accessibilityLabel(group.shelf.title).accessibilityValue(out == 0 ? "tout coché" : out < ids.count ? "coché en partie" : "décoché")
    }
    private func line(_ group: Clutter.Group, _ row: Conversation) -> some View {
        let key = id(group, row)
        return ClutterLine(row: row, on: isOn(group, row), note: notes[key]?.text, canLeave: notes[key]?.isOver != true, isAsking: asking == key, now: box.clock(),
                           leave: row.last.mailingList ?? row.last.bulk ? { @MainActor in ask(key, row) } : nil) {
            if flipped.remove(key) == nil { flipped.insert(key) }
        }.frame(height: Self.rowHeight)
    }

    private func ask(_ key: String, _ row: Conversation) {
        guard asking == nil else { return }
        asking = key
        Task {
            defer { asking = nil }
            do {
                guard let found = try await box.unsubscribing(from: row) else { return tell(key, "Cet expéditeur ne propose pas de se désabonner.") }
                app.askLeave(found, row.title, from: box.sender(of: row.last)) { tell(key, found.url == nil ? "Demande de désabonnement envoyée." : "Page de désabonnement ouverte.") }
            } catch { tell(key, box.isOffline ? "Hors connexion : réessaie au retour du réseau." : "Gmail n’a pas répondu. Réessaie avec la cloche.", isOver: false) }
        }
    }
    private func tell(_ key: String, _ text: String, isOver: Bool = true) {
        notes[key] = Note(text: text, isOver: isOver)
        AccessibilityNotification.Announcement(text).post()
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
            VStack(alignment: .leading, spacing: 8) {
                Text("Ce qui n’a pas bougé depuis plus de").font(.pli(13, 550))
                HStack(spacing: 6) { ForEach(FreshStart.Age.allCases) { one in Pill(one.title, on: age == one, outlined: true) { age = one } } }
            }.padding(.horizontal, 20)
            result.frame(maxWidth: .infinity, minHeight: 124, alignment: .topLeading).padding(.horizontal, 20).padding(.top, 18)
            if let record = box.freshRecord { undo(record) }
            Theme.border.frame(height: 1)
            HStack { Spacer(minLength: 0); button }.padding(.horizontal, 20).frame(height: 60)
        }
        .frame(width: 420)
        .animation(still ? nil : .easeOut(duration: 0.16), value: plan)
        .task { await box.recallFresh() }
        .task(id: "\(age.rawValue) \(attempt)") {
            (plan, failed) = (nil, false)
            // Passer d'une durée à l'autre ne lance pas un compte à chaque clic.
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            do {
                let found = try await box.measure(age)
                if !Task.isCancelled { plan = found }
            } catch { if !Task.isCancelled { failed = true } }
        }
    }

    @ViewBuilder private var result: some View {
        if let plan {
            VStack(alignment: .leading, spacing: 12) {
                if plan.topics == 0, plan.stays == 0 {
                    VStack(spacing: 10) {
                        OpenEnvelope(seed: "clutter", width: 84)
                        Text("Rien d’aussi vieux ne traîne dans Inbox.").font(.pli(14, 550))
                    }.frame(maxWidth: .infinity).padding(.bottom, 6)
                } else if plan.topics == 0 { Text("Rien d’aussi vieux à archiver.").font(.pli(14)).padding(.top, 2) }
                else {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(plan.topics.formatted()).font(.pli(30, 700)).monospacedDigit().contentTransition(still ? .identity : .numericText())
                        Text(plan.topics == 1 ? "sujet quitte Inbox" : "sujets quittent Inbox").font(.pli(14))
                    }.accessibilityElement(children: .combine)
                }
                VStack(alignment: .leading, spacing: 7) {
                    if plan.stays > 0 { Text("Restent dans Inbox").font(.pli(12.5, 700)) }
                    stays(plan.questions, "questionmark.bubble", "question sans réponse", "questions sans réponse")
                    stays(plan.starred, "star", "favori", "favoris")
                    stays(plan.planned, "checklist", "sujet noté à faire", "sujets notés à faire")
                    stays(plan.unread, "eye.slash", "sujet que je n’ai pas pu vérifier", "sujets que je n’ai pas pu vérifier")
                    if plan.topics > 0, plan.stays == 0 {
                        Text("Les questions sans réponse, les favoris et les choses à faire restent toujours. Ici, il n’y en a pas.").font(.pli(13)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        } else if failed {
            VStack(alignment: .leading, spacing: 10) {
                Text("Gmail ne répond pas : je ne peux pas compter ce qui partirait.").font(.pli(13.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                Button("Réessayer") { attempt += 1 }.buttonStyle(.pli)
            }
        } else {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Je compte, et je cherche les questions sans réponse.").font(.pli(13)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }.padding(.top, 6)
        }
    }
    @ViewBuilder private func stays(_ count: Int, _ symbol: String, _ one: String, _ many: String) -> some View {
        if count > 0 {
            Label { Text(plural(count, one, many)).font(.pli(13)) } icon: { Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted).frame(width: 18) }
        }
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
        if let plan, plan.topics > 0 {
            Button("Archiver \(plan.topics == 1 ? "1 sujet" : "\(plan.topics.formatted()) sujets")") { close(); box.start(plan) }.buttonStyle(.pliPrimary).keyboardShortcut(.defaultAction).monospacedDigit().disabled(isRestoring)
        } else if plan != nil { Button("Fermer", action: close).buttonStyle(.pli).keyboardShortcut(.defaultAction) }
        else { Button("Archiver") {}.buttonStyle(.pliPrimary).disabled(true) }
    }
}
