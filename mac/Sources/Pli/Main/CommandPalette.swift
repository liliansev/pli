import PliKit
import SwiftUI

/// Les entrées locales vont au bon écran. La dernière propose toujours la recherche Gmail.
struct CommandPalette: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    @State private var query = ""
    @State private var selected = 0
    @State private var contacts: [Address] = []
    @State private var files: [(file: Attachment, from: Address)] = []
    @State private var indexed: [Piece] = []
    @FocusState private var typing: Bool
    private struct Result {
        let title, detail, icon: String
        var run: @MainActor () -> Void
        init(_ title: String, _ icon: String, _ detail: String = "", _ run: @escaping @MainActor () -> Void) {
            (self.title, self.detail, self.icon, self.run) = (title, detail, icon, run)
        }
    }

    private var results: [Result] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        func matches(_ text: String) -> Bool { term.isEmpty || text.localizedStandardContains(term) }
        var rows: [Result] = [
            Result("Écrire un message", "square.and.pencil", "⌘ N") { app.compose() },
            Result("Nouvelle tâche", "plus.circle") { app.newTodo() },
            Result("Aujourd’hui", "sun.max", "⇧ ⌘ H") { box.goHome() },
            Result("Inbox", "tray", "⌘ 1") { box.setView(Folder.inbox.rawValue) },
            Result("Faire le tri", "rectangle.stack", "⇧ ⌘ T") { app.sort() },
            Result("Contacts", "person.2") { box.setView(Folder.contacts.rawValue) },
            Result("Toutes les tâches", "checklist") { box.setView(Folder.todos.rawValue) },
            Result("Faire le ménage", "sparkles") { app.clean(.clutter) },
            Result("Réglages", "gearshape", "⌘ ,") { app.settings(.general) }
        ].filter { matches($0.title) }
        guard !term.isEmpty else { return rows }
        for person in Mailbox.suggest(contacts, term, except: []) {
            rows.append(Result(displayName(person), "person.crop.circle", person.email) { box.meet(person) })
        }
        for task in box.openTodos.filter({ matches($0.title) }).prefix(5) {
            rows.append(Result(task.title, "checklist", "À faire") { app.show(task) })
        }
        var seen = Set<String>()
        let candidates = files + indexed.map { (file: $0.file, from: $0.from) }
        for piece in candidates.filter({ matches($0.file.name) && seen.insert($0.file.stableKey).inserted }).prefix(8) {
            rows.append(Result(piece.file.title, "paperclip", displayName(piece.from)) {
                Task {
                    do {
                        let url = try await box.open(piece.file)
                        if app.box === box { app.paletteFile = url }
                    }
                    catch { box.say(explain(error)) }
                }
            })
        }
        rows.append(Result("Chercher « \(term) »", "magnifyingglass", "Tous les e-mails") {
            box.setView(Folder.inbox.rawValue)
            box.searchText = term
        })
        return rows
    }

    private func perform(_ result: Result) {
        app.palette = false
        Task { await Task.yield(); if app.box === box { result.run() } }
    }

    var body: some View {
        let rows = results
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
                TextField("Personne, fichier, tâche ou action", text: $query)
                    .textFieldStyle(.plain).font(.pli(16)).focused($typing)
                    .onSubmit { if rows.indices.contains(selected) { perform(rows[selected]) } }
                    .onKeyPress(.downArrow) { selected = (selected + 1) % rows.count; return .handled }
                    .onKeyPress(.upArrow) { selected = (selected + rows.count - 1) % rows.count; return .handled }
                CloseButton { app.palette = false }
            }.padding(.horizontal, 18).frame(height: 58)
            Divider()
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(rows.indices, id: \.self) { i in
                            let row = rows[i]
                            Button { perform(row) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: row.icon).frame(width: 20)
                                    Text(row.title).font(.pli(14, 550)).layoutPriority(1)
                                    Spacer(minLength: 4)
                                    Text(row.detail).font(.pli(12)).foregroundStyle(Theme.muted)
                                }.lineLimit(1).padding(.horizontal, 12).frame(height: 40)
                                .background(selected == i ? Theme.selection : Color.clear, in: .rect(cornerRadius: 10))
                                .contentShape(.rect)
                            }.buttonStyle(.pliAction(10)).id(i)
                            .accessibilityAddTraits(selected == i ? .isSelected : [])
                        }
                    }.padding(8)
                }.onChange(of: selected) { reader.scrollTo(selected) }
            }
        }.frame(maxWidth: 550, maxHeight: min(450, 76 + 42 * CGFloat(rows.count)))
        .onChange(of: query) { selected = 0; indexed = [] }
        .task(id: query) {
            let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty else { return }
            do { try await Task.sleep(for: .milliseconds(130)) } catch { return }
            let found = await box.localFiles(matching: term)
            guard !Task.isCancelled, app.box === box else { return }
            indexed = found
        }
        .onAppear {
            contacts = box.contacts
            files = box.bodies.values.filter { !$0.attachments.isEmpty && !$0.meta.has("SPAM") && !$0.meta.has("TRASH") && !$0.meta.has("DRAFT") }
                .sorted { $0.date > $1.date }.flatMap { message in
                    let person = box.mine.wrote(message.meta) ? message.to.first ?? message.from : message.from
                    return box.pieces(of: message, inPlace: false).all.map { ($0, person) }
                }
            typing = true
        }
    }
}
