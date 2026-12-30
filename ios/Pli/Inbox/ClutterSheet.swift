import PliKit
import SwiftUI

/// Newsletters, publicités et notifications d'Inbox. On choisit par sortes, d'un rond ; qui part se voit et se change sur la page des expéditeurs.
struct ClutterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    var box: Mailbox
    @State private var pick = ClutterPick()
    @State private var showsSenders = false
    @State private var showsSubscriptions = false
    @State private var isLooking = true
    @State private var looks = 0

    var body: some View {
        let clutter = box.clutter, picked = pick.picked(clutter), topics = picked.reduce(0) { $0 + $1.threads.count }
        GlassSheet(title: "Faire le ménage", showsPage: $showsSenders) {
            if clutter.groups.isEmpty, !isLooking { empty }
            else {
                RoundMarks(marks: marks(clutter))
                Text("Ce que tu choisis quitte Inbox, sans être supprimé. Colis, billets et relevés sont dans Notifications.").font(.pli(14)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4).padding(.bottom, 2)
                SheetCard {
                    if !clutter.groups.isEmpty { senders(clutter, picked); SheetRule(inset: 14) }
                    Button { showsSubscriptions = true } label: {
                        SheetLine(symbol: "bell.slash", title: "Désabonnement groupé") { Image(systemName: "chevron.right").foregroundStyle(Theme.muted) }
                    }.buttonStyle(.row).disabled(isLooking)
                    SheetRule()
                    further(clutter)
                }
            }
        } page: { SenderChoices(box: box, pick: pick) } foot: {
            if !clutter.groups.isEmpty { Button(topics == 0 ? "Archiver" : "Archiver \(plural(topics, "sujet"))") { dismiss(); box.clear(picked) }.buttonStyle(.pli(.strong, wide: true)).disabled(topics == 0).padding(.horizontal, 16).padding(.top, 14) }
        }
        .sensoryFeedback(.selection, trigger: pick.flipped)
        .onAppear { box.lookClutter(true) }.onDisappear { box.lookClutter(false) }
        .sheet(isPresented: $showsSubscriptions) { Subscriptions(box: box).modifier(Dress()) }
        .task(id: looks) { await look() }
    }
    /// Quelques pages d'un coup : assez pour un bon ménage, sans lire toute la boîte.
    private func look() async {
        isLooking = true
        defer { isLooking = false }
        for _ in 0..<4 where box.clutter.more && !box.isOffline && !Task.isCancelled { if await !box.deepenInbox() { return } }
    }

    /// Toujours les quatre : une sorte qui n'a rien s'efface, sans faire bouger les autres.
    private func marks(_ clutter: Clutter) -> [RoundMarks.Mark] {
        [Shelf.newsletters, .promotions, .social, .news].map { shelf in
            let group = clutter.groups.first { $0.shelf == shelf }, all = group.map(topics) ?? 0, on = group.map { topics($0, pick) } ?? 0
            return .init(title: shelf == .social ? "Réseaux" : shelf.title, symbol: shelf.symbol.replacing(".fill", with: ""), note: on == 0 || on == all ? "\(all)" : "\(on) sur \(all)", isOn: all > 0 && on == all, isPart: on > 0 && on < all, isOff: all == 0, spoken: on == 0 || on == all ? plural(all, "sujet") : "\(on) sur \(plural(all, "sujet"))") {
                if let group { pick.turn(group) }
            }
        }
    }
    private func topics(_ group: Clutter.Group) -> Int { group.rows.reduce(0) { $0 + $1.threads.count } }
    private func topics(_ group: Clutter.Group, _ pick: ClutterPick) -> Int { group.rows.reduce(0) { $0 + (pick.isOn(group.shelf, $1) ? $1.threads.count : 0) } }

    /// Qui part, en quelques visages, et le chemin vers la liste.
    private func senders(_ clutter: Clutter, _ picked: [Conversation]) -> some View {
        let all = Set(clutter.rows.map(\.key)).count, some = Dictionary(picked.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a }).count
        let faces = (picked.isEmpty ? clutter.rows : picked).reduce(into: [Conversation]()) { list, row in if list.count < 5, !list.contains(where: { $0.key == row.key }) { list.append(row) } }
        let count = some == all || some == 0 ? "\(all)" : "\(some) sur \(all)", full = count + (all > 1 ? " expéditeurs" : " expéditeur")
        func line(_ text: String, _ most: Int = 5) -> some View {
            HStack(spacing: 10) {
                HStack(spacing: -5) {
                    ForEach(faces.prefix(most), id: \.key) { row in
                        Avatar(kind: row.kind, people: row.people, isService: row.isService, size: 31).background { Circle().fill(Theme.background).padding(-2) }
                    }
                }.opacity(picked.isEmpty ? Theme.off : 1)
                Spacer(minLength: 4)
                SheetValue(text: text, isOn: some > 0, mark: "chevron.right")
            }.padding(.horizontal, 14).frame(minHeight: 58).contentShape(.rect)
        }
        return Button { showsSenders = true } label: {
            if size.isAccessibilitySize { SheetLine(symbol: "person.2", title: "Expéditeurs") { SheetValue(text: count, isOn: some > 0, mark: "chevron.right") } }
            else { ViewThatFits(in: .horizontal) { line(full); line(full, 3); line(count) } }
        }.buttonStyle(.row).accessibilityLabel("Expéditeurs").accessibilityValue(count)
    }
    /// Jusqu'où Pli a regardé. Cette ligne reste en place, quoi qu'elle dise.
    @ViewBuilder private func further(_ clutter: Clutter) -> some View {
        if isLooking { SheetLine(symbol: "", title: "Je regarde tes e-mails…", ink: Theme.muted, isBusy: true) }
        else if !clutter.more { SheetLine(symbol: "checkmark.circle", title: "Inbox a été vue en entier", ink: Theme.muted) }
        else if box.isOffline { SheetLine(symbol: "wifi.slash", title: "Hors connexion", ink: Theme.muted) }
        else { Button { looks += 1 } label: { SheetLine(symbol: "arrow.down.circle", title: "Chercher plus loin") }.buttonStyle(.row) }
    }
    private var empty: some View {
        Group {
            if box.isOffline { EmptyState(title: "Hors connexion", text: "Rien à ranger parmi les e-mails déjà sur cet iPhone.") }
            else if box.clutter.more { EmptyState(title: "Rien à ranger pour l’instant", text: "Pli a regardé tes e-mails les plus récents.", action: "Chercher plus loin") { looks += 1 } }
            else { EmptyState(title: "Rien à ranger", text: "Aucune newsletter ni notification dans Inbox.", isDone: true) }
        }.frame(minHeight: 240)
    }
}

/// Ce qui est choisi pour partir, et où en sont les désabonnements.
@MainActor @Observable private final class ClutterPick {
    /// Ce dont on a changé la case : une ligne qui arrive ensuite est cochée comme les autres de sa sorte.
    private(set) var flipped: Set<String> = []
    private(set) var notes: [String: String] = [:]
    private(set) var asking: String?
    private var settled: Set<String> = []

    func id(_ shelf: Shelf, _ row: Conversation) -> String { "\(shelf.rawValue) \(row.key)" }
    /// Un colis, un billet ou un relevé peut encore servir : ceux-là ne partent que si on les choisit.
    func isOn(_ shelf: Shelf, _ row: Conversation) -> Bool { (shelf != .news) != flipped.contains(id(shelf, row)) }
    func picked(_ clutter: Clutter) -> [Conversation] { clutter.groups.flatMap { group in group.rows.filter { isOn(group.shelf, $0) } } }
    func flip(_ shelf: Shelf, _ row: Conversation) { let id = id(shelf, row); if flipped.remove(id) == nil { flipped.insert(id) } }
    /// Tout est pris : on lâche tout. Sinon, on prend ce qui manque.
    func turn(_ group: Clutter.Group) {
        let on = !group.rows.allSatisfy { isOn(group.shelf, $0) }
        for row in group.rows where isOn(group.shelf, row) != on { flip(group.shelf, row) }
    }

    func canLeave(_ shelf: Shelf, _ row: Conversation) -> Bool { (row.last.mailingList ?? row.last.bulk) && !settled.contains(id(shelf, row)) }
    func leave(_ shelf: Shelf, _ row: Conversation, _ box: Mailbox, _ app: AppModel) {
        guard asking == nil else { return }
        let key = id(shelf, row)
        asking = key
        Task {
            defer { asking = nil }
            do {
                guard let found = try await box.unsubscribing(from: row) else { settled.insert(key); return tell(key, "Cet expéditeur ne propose pas de se désabonner.") }
                guard app.box === box else { return }
                app.askLeave(found, row.title, from: box.sender(of: row.last)) { [self] result in settled.insert(key); tell(key, result) }
            } catch { tell(key, box.isOffline ? "Hors connexion : réessaie au retour du réseau." : "Gmail n’a pas répondu. Réessaie.") }
        }
    }
    private func tell(_ key: String, _ text: String) { notes[key] = text; AccessibilityNotification.Announcement(text).post() }
}

/// Une ligne par expéditeur, sorte par sorte : ce qui part, ce qui reste, et de quoi ne plus rien en recevoir.
private struct SenderChoices: View {
    var box: Mailbox
    var pick: ClutterPick

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(box.clutter.groups) { group in
                    Text(group.shelf.title).font(.pli(14, 650)).foregroundStyle(Theme.muted).padding(.leading, 14).padding(.bottom, 8).padding(.top, group.id == box.clutter.groups.first?.id ? 4 : 22).accessibilityAddTraits(.isHeader)
                    ForEach(group.rows) { row in SenderLine(box: box, pick: pick, shelf: group.shelf, row: row, isFirst: row.id == group.rows.first?.id, isLast: row.id == group.rows.last?.id) }
                }
            }.padding(.horizontal, 16).padding(.bottom, 16)
        }
        .navigationTitle("Expéditeurs")
    }
}

private struct SenderLine: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var size
    var box: Mailbox
    var pick: ClutterPick
    var shelf: Shelf
    var row: Conversation
    /// La liste est longue : chaque ligne porte son morceau de la carte, au lieu d'une carte dessinée en entier.
    var isFirst, isLast: Bool

    var body: some View {
        let key = pick.id(shelf, row), on = pick.isOn(shelf, row), note = pick.notes[key]
        HStack(spacing: 0) {
            Button { pick.flip(shelf, row) } label: {
                HStack(spacing: 10) {
                    PickMark(isOn: on, size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .firstTextBaseline, spacing: 7) { Text(row.title).font(.pli(15, 600)); if row.threads.count > 1 { Text("\(row.threads.count)").font(.pli(14, 500)).monospacedDigit().foregroundStyle(Theme.muted) } }
                        Text(note ?? row.subject).font(.pli(14)).foregroundStyle(note == nil ? Theme.muted : Theme.foreground)
                    }.lineLimit(size.isAccessibilitySize ? 3 : 1).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }.padding(.leading, 8).padding(.vertical, 9).contentShape(.rect)
            }.buttonStyle(.row).accessibilityLabel("\(row.title), \(note ?? row.subject)\(row.threads.count > 1 ? ", \(row.threads.count) sujets" : "")").accessibilityValue(on ? "coché" : "décoché")
            if pick.asking == key { ProgressView().frame(width: 50, height: 52) }
            else if pick.canLeave(shelf, row) { Button { pick.leave(shelf, row, box, app) } label: { Image(systemName: "bell.slash").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.muted).frame(width: 50, height: 52).contentShape(.rect) }.buttonStyle(.press).accessibilityLabel("Se désabonner de \(row.title)") }
        }
        .background(Theme.frost).overlay(alignment: .top) { if !isFirst { SheetRule(inset: 54) } }
        .clipShape(.rect(topLeadingRadius: isFirst ? Theme.card : 0, bottomLeadingRadius: isLast ? Theme.card : 0, bottomTrailingRadius: isLast ? Theme.card : 0, topTrailingRadius: isFirst ? Theme.card : 0, style: .continuous))
    }
}
