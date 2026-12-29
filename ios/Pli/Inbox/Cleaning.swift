import PliKit
import SwiftUI

/// Newsletters, publicités et notifications d'Inbox, une ligne par expéditeur. Tout part d'un geste, sauf ce qu'on décoche.
struct ClutterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    var box: Mailbox
    /// Ce dont on a changé la case : une ligne qui arrive ensuite est cochée comme les autres de sa partie.
    @State private var flipped: Set<String> = []
    @State private var notes: [String: String] = [:]
    @State private var settled: Set<String> = []
    @State private var asking: String?
    @State private var isLooking = true
    @State private var looks = 0

    private func id(_ group: Clutter.Group, _ row: Conversation) -> String { "\(group.shelf.rawValue) \(row.key)" }
    /// Un colis, un billet ou un relevé peut encore servir : ceux-là ne partent que si on les coche.
    private func isOn(_ group: Clutter.Group, _ row: Conversation) -> Bool { (group.shelf != .news) != flipped.contains(id(group, row)) }
    private var picked: [Conversation] { box.clutter.groups.flatMap { group in group.rows.filter { isOn(group, $0) } } }

    var body: some View {
        let clutter = box.clutter, picked = picked, topics = picked.reduce(0) { $0 + $1.threads.count }
        NavigationStack {
            List {
                if clutter.groups.isEmpty { empty.plainRow() } else {
                    Text(clutter.groups.contains { $0.shelf == .news } ? "Ce qui est coché quitte Inbox, sans être supprimé. Les colis, billets et relevés restent, sauf si tu les coches." : "Ce qui est coché quitte Inbox, sans être supprimé.").font(.pli(16)).foregroundStyle(Theme.muted).padding(.horizontal, 20).padding(.top, 4).plainRow()
                }
                ForEach(clutter.groups) { group in
                    head(group).plainRow()
                    ForEach(group.rows) { line(group, $0).plainRow() }
                }
                if !clutter.groups.isEmpty, clutter.more, !box.isOffline {
                    if isLooking { ProgressView().frame(maxWidth: .infinity).frame(height: 64).plainRow() }
                    else { Button("Chercher plus loin") { looks += 1 }.buttonStyle(.pli()).frame(maxWidth: .infinity).padding(.vertical, 18).plainRow() }
                }
            }
            .listStyle(.plain).environment(\.defaultMinListRowHeight, 0).scrollContentBackground(.hidden).background(Theme.background)
            .safeAreaBar(edge: .bottom, spacing: 0) {
                if !clutter.groups.isEmpty { Button(topics == 0 ? "Archiver" : "Archiver \(plural(topics, "sujet"))") { dismiss(); box.clear(picked) }.buttonStyle(.pli(.strong, wide: true)).disabled(topics == 0).padding(.horizontal, 20).padding(.vertical, 10) }
            }
            .navigationTitle("Faire le ménage").navigationBarTitleDisplayMode(.inline).toolbar { CloseItem() }
        }
        .onAppear { box.lookClutter(true) }.onDisappear { box.lookClutter(false) }
        .task(id: looks) { await look() }
    }
    /// Quelques pages d'un coup : assez pour un bon ménage, sans lire toute la boîte.
    private func look() async {
        isLooking = true
        defer { isLooking = false }
        for _ in 0..<4 where box.clutter.more && !box.isOffline && !Task.isCancelled { if await !box.deepenInbox() { return } }
    }
    @ViewBuilder private var empty: some View {
        Group {
            if isLooking { ProgressView().frame(maxWidth: .infinity) }
            else if box.isOffline { EmptyState(title: "Hors connexion", text: "Rien à ranger parmi les e-mails déjà sur cet iPhone.") }
            else if box.clutter.more { EmptyState(title: "Rien à ranger pour l’instant", text: "Pli a regardé tes e-mails les plus récents.", action: "Chercher plus loin") { looks += 1 } }
            else { EmptyState(title: "Rien à ranger", text: "Aucune newsletter ni notification dans Inbox.", isDone: true) }
        }.padding(.top, 120)
    }

    private func head(_ group: Clutter.Group) -> some View {
        let ids = Set(group.rows.map { id(group, $0) }), out = group.rows.count { !isOn(group, $0) }
        return Wrap(spacing: 8, stretches: false, spreads: true) {
            HStack(spacing: 8) {
            Text(group.shelf.title).font(.pli(20, 700)).accessibilityAddTraits(.isHeader)
            Text("\(group.rows.reduce(0) { $0 + $1.threads.count })").font(.pli(17, 500)).monospacedDigit().foregroundStyle(Theme.muted)
            }.lineLimit(1).frame(minHeight: 44)
            // Tout est coché : on décoche tout. Sinon, on coche ce qui manque.
            Button(out == 0 ? "Tout décocher" : "Tout cocher") { if (out == 0) == (group.shelf != .news) { flipped.formUnion(ids) } else { flipped.subtract(ids) } }.buttonStyle(.word).font(.pli(16, 600)).foregroundStyle(Theme.primary)
        }.padding(.horizontal, 20).padding(.top, 16)
    }
    private func line(_ group: Clutter.Group, _ row: Conversation) -> some View {
        let key = id(group, row), on = isOn(group, row), canLeave = (row.last.mailingList ?? row.last.bulk) && !settled.contains(key)
        return HStack(spacing: 0) {
            Button { if flipped.remove(key) == nil { flipped.insert(key) } } label: {
                HStack(spacing: 14) {
                    PickMark(isOn: on, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 7) { Text(row.title).font(.pli(17, 600)); if row.threads.count > 1 { Text("\(row.threads.count)").font(.pli(15, 500)).monospacedDigit().foregroundStyle(Theme.muted) } }
                        Text(notes[key] ?? row.subject).font(.pli(15)).foregroundStyle(notes[key] == nil ? Theme.muted : Theme.foreground)
                    }.lineLimit(1)
                    Spacer(minLength: 0)
                }.padding(.leading, 14).padding(.vertical, 10).contentShape(.rect)
            }.buttonStyle(.row).accessibilityLabel("\(row.title), \(notes[key] ?? row.subject)\(row.threads.count > 1 ? ", \(row.threads.count) sujets" : "")").accessibilityValue(on ? "coché" : "décoché")
            if asking == key { ProgressView().frame(width: 56, height: 52) }
            else if canLeave { Button { ask(key, row) } label: { Image(systemName: "bell.slash").font(.system(size: 18, weight: .medium)).foregroundStyle(Theme.muted).frame(width: 56, height: 52).contentShape(.rect) }.buttonStyle(.press).accessibilityLabel("Se désabonner de \(row.title)") }
        }
    }
    private func ask(_ key: String, _ row: Conversation) {
        guard asking == nil else { return }
        asking = key
        Task {
            defer { asking = nil }
            do {
                guard let found = try await box.unsubscribing(from: row) else { settled.insert(key); return tell(key, "Cet expéditeur ne propose pas de se désabonner.") }
                app.askLeave(found, row.title, from: box.sender(of: row.last)) { settled.insert(key); tell(key, found.url == nil ? "Demande de désabonnement envoyée." : "Page de désabonnement ouverte.") }
            } catch { tell(key, box.isOffline ? "Hors connexion : réessaie au retour du réseau." : "Gmail n’a pas répondu. Réessaie.") }
        }
    }
    private func tell(_ key: String, _ text: String) { notes[key] = text; AccessibilityNotification.Announcement(text).post() }
}

/// « Repartir à neuf » : ce qui dort dans Inbox part dans Archives. On voit ce qui part, et ce qui reste, avant de le faire.
struct FreshSheet: View {
    @Environment(\.dismiss) private var dismiss
    var box: Mailbox
    @State private var age = FreshStart.Age.month
    @State private var plan: FreshStart?
    @State private var failed = false
    @State private var attempt = 0
    @State private var isRestoring = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Archiver ce qui n’a pas bougé depuis plus de").font(.pli(17, 600)).fixedSize(horizontal: false, vertical: true)
                        Wrap(spacing: 8, stretches: false) { ForEach(FreshStart.Age.allCases) { one in Choice(title: one.title, isOn: age == one) { age = one } } }
                    }
                    result.frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
                    if let record = box.freshRecord { undo(record) }
                }.padding(.horizontal, 20).padding(.vertical, 12)
            }
            .background(Theme.background)
            .safeAreaBar(edge: .bottom, spacing: 0) {
                if let plan, plan.topics > 0 { Button("Archiver \(plan.topics == 1 ? "1 sujet" : "\(plan.topics.formatted(.number.locale(Locale(identifier: "fr_FR")))) sujets")") { dismiss(); box.start(plan) }.buttonStyle(.pli(.strong, wide: true)).disabled(isRestoring).padding(.horizontal, 20).padding(.vertical, 10) }
            }
            .navigationTitle("Repartir à neuf").navigationBarTitleDisplayMode(.inline).toolbar { CloseItem() }
        }
        .presentationDetents([.medium, .large])
        .task { await box.recallFresh() }
        .task(id: "\(age.rawValue) \(attempt)") {
            (plan, failed) = (nil, false)
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            do { let found = try await box.measure(age); if !Task.isCancelled { plan = found } } catch { if !Task.isCancelled { failed = true } }
        }
    }
    @ViewBuilder private var result: some View {
        if let plan {
            VStack(alignment: .leading, spacing: 14) {
                if plan.topics == 0 { Text(plan.stays == 0 ? "Rien d’aussi vieux ne traîne dans Inbox." : "Rien d’aussi vieux à archiver.").font(.pli(17)) }
                else { HStack(alignment: .firstTextBaseline, spacing: 8) { Text(plan.topics.formatted(.number.locale(Locale(identifier: "fr_FR")))).font(.pliDisplay(36)).monospacedDigit(); Text(plan.topics == 1 ? "sujet quitte Inbox, sans être supprimé" : "sujets quittent Inbox, sans être supprimés").font(.pli(16)).foregroundStyle(Theme.muted) }.accessibilityElement(children: .combine) }
                if plan.stays > 0 {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Restent dans Inbox").font(.pli(16, 700))
                        stays(plan.questions, "questionmark.bubble", "question sans réponse", "questions sans réponse")
                        stays(plan.starred, "star", "favori", "favoris")
                        stays(plan.planned, "checklist", "sujet noté à faire", "sujets notés à faire")
                        stays(plan.unread, "eye.slash", "sujet que je n’ai pas pu vérifier", "sujets que je n’ai pas pu vérifier")
                    }
                } else if plan.topics > 0 { Text("Les questions sans réponse, les favoris et les choses à faire restent toujours. Ici, il n’y en a pas.").font(.pli(16)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
            }
        } else if failed {
            VStack(alignment: .leading, spacing: 14) { Text("Gmail ne répond pas : je ne peux pas compter ce qui partirait.").font(.pli(16)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true); Button("Réessayer") { attempt += 1 }.buttonStyle(.pli()) }
        } else { HStack(spacing: 12) { ProgressView(); Text("Je compte, et je cherche les questions sans réponse.").font(.pli(16)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) } }
    }
    @ViewBuilder private func stays(_ count: Int, _ symbol: String, _ one: String, _ many: String) -> some View {
        if count > 0 { Label { Text(plural(count, one, many)).font(.pli(16)) } icon: { Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.muted).frame(width: 24) } }
    }
    /// Des jours plus tard, tout se remet encore d'un geste.
    private func undo(_ record: FreshRecord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(plural(record.topics, "sujet archivé", "sujets archivés")) \(Calendar.current.isDate(record.at, inSameDayAs: box.clock()) ? "aujourd’hui" : "le \(record.at.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "fr_FR"))))").").font(.pli(16)).foregroundStyle(Theme.muted)
            Button("Tout remettre dans Inbox") { isRestoring = true; Task { await box.restoreFresh(); isRestoring = false; dismiss() } }.buttonStyle(.pli()).disabled(isRestoring)
        }
    }
}
