import PliKit
import SwiftUI

/// Une vue à créer ou à modifier.
struct ViewRequest: Identifiable {
    let id = UUID()
    var view: SavedView
    var isNew: Bool
}

extension SavedView {
    /// L'icône dit ce que la vue cherche d'abord.
    var symbol: String {
        if let turn = criteria.turn { return turn == .answer ? "arrowshape.turn.up.left" : "hourglass" }
        if criteria.files { return "paperclip" }
        if criteria.starred { return "star" }
        if !criteria.who.isEmpty { return "person" }
        if !criteria.labels.isEmpty { return "tag" }
        if !criteria.words.isEmpty { return "text.magnifyingglass" }
        if criteria.unread { return "envelope.badge" }
        if let kind = criteria.kind { return kind == .channel ? "bell" : kind == .group ? "person.2" : "person" }
        return criteria.period == nil ? "line.3.horizontal.decrease" : "calendar"
    }
}

struct ViewCard: View {
    var box: Mailbox
    var request: ViewRequest
    var close: () -> Void
    @State private var view: SavedView
    /// Tant qu'on n'a rien tapé, le nom suit les critères.
    @State private var typed: String?
    @FocusState private var naming: Bool

    init(box: Mailbox, request: ViewRequest, close: @escaping () -> Void) {
        (self.box, self.request, self.close) = (box, request, close)
        _view = State(initialValue: request.view)
        _typed = State(initialValue: request.view.name.isEmpty ? nil : request.view.name)
    }

    private var suggestion: String {
        let parts = view.criteria.parts(box.labels).prefix(2)
        // Les guillemets d'une pastille ne font pas partie du nom de la vue.
        return String(parts.map { $0.id == "words" ? view.criteria.tidy.words : $0.text }.joined(separator: ", ").prefix(60))
    }
    private var name: String { typed ?? suggestion }
    private var isReady: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && !view.criteria.isEmpty }
    private var examples: [SavedView] { request.isNew && request.view.criteria.isEmpty ? SavedView.examples.filter { one in !box.views.contains { $0.name == one.name } } : [] }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(request.isNew ? "Nouvelle vue" : "Modifier la vue").font(.pli(16, 700)).accessibilityAddTraits(.isHeader)
                    Text("Un filtre gardé à portée de main. Il se met à jour tout seul et ne change rien dans Gmail.").font(.pli(12.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                CloseButton(close: close)
            }.padding(20).padding(.bottom, -4)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !examples.isEmpty {
                        FormGroup(title: "Partir d'un exemple") { PillFlow { ForEach(examples) { example in
                            let on = typed == example.name && view.criteria == example.criteria
                            Pill(title: example.name, on: on, outlined: true) { (typed, view.scope, view.criteria) = (example.name, example.scope, example.criteria) } mark: { Image(systemName: example.symbol).font(.system(size: 10)) }
                        } } }
                    }
                    FormGroup(title: "Nom") { TextField("Nom", text: Binding { name } set: { typed = String($0.prefix(60)) }, prompt: Text("Clients à relancer")).textFieldStyle(.roundedBorder).labelsHidden().focused($naming) }
                    FormGroup(title: "Chercher dans") {
                        Picker("Chercher dans", selection: $view.scope) {
                            ForEach(SavedView.scopes, id: \.self) { Text(SavedView.title(of: $0, box.labels)).tag($0) }
                            if !SavedView.scopes.contains(view.scope) { Text(SavedView.title(of: view.scope, box.labels)).tag(view.scope) }
                        }.labelsHidden().fixedSize()
                    }
                    CriteriaForm(labels: box.labels.filter(\.isUser), criteria: $view.criteria)
                }.padding(.horizontal, 20).padding(.vertical, 12)
            }.scrollBounceBehavior(.basedOnSize)
            Theme.border.frame(height: 1)
            HStack(spacing: 10) {
                if !request.isNew { Button("Supprimer", role: .destructive) { close(); box.remove(request.view) }.buttonStyle(.plain).font(.pli(12.5, 600)).foregroundStyle(Theme.destructive) }
                Text(status).font(.pli(12.5)).foregroundStyle(Theme.muted).lineLimit(1)
                Spacer(minLength: 8)
                Button(request.isNew ? "Créer la vue" : "Enregistrer") {
                    view.name = name
                    close()
                    box.save(view)
                }.keyboardShortcut(.defaultAction).controlSize(.large).disabled(!isReady)
            }.padding(.horizontal, 20).padding(.vertical, 14)
        }
        .frame(maxWidth: 440, maxHeight: 700)
        .onAppear { if !request.isNew || !request.view.criteria.isEmpty { naming = true } }
        // Ce que la vue montrerait maintenant : on ne la crée pas à l'aveugle.
        .task(id: view) {
            guard !view.criteria.isEmpty else { return }
            do { try await Task.sleep(for: .seconds(0.4)); await box.look(view) } catch {}
        }
        .onDisappear { box.stopLooking() }
    }

    private var status: String {
        if view.criteria.isEmpty { return "Choisis au moins un critère." }
        guard let found = box.found(view), found.isReady else { return "Recherche…" }
        return foundText(found.count, more: found.more)
    }
}
