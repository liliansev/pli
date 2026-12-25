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
        if let kind = criteria.kind { return kind.shelf?.symbol ?? "person.2" }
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
    /// Un point de départ : ils ne s'effacent qu'une fois choisis, pour ne pas faire sauter le formulaire sous le pointeur.
    @State private var picked = false
    private var examples: [SavedView] { request.isNew && request.view.criteria.isEmpty && !picked ? SavedView.examples.filter { one in !box.views.contains { $0.name == one.name } } : [] }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(request.isNew ? "Nouvelle vue" : "Modifier la vue").font(.pli(17, 700)).accessibilityAddTraits(.isHeader)
                    Text("Un filtre gardé à portée de main. Il se met à jour tout seul et ne change rien dans Gmail.").font(.pli(12.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                CloseButton(close: close)
            }.padding(20).padding(.bottom, -4)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !examples.isEmpty {
                        FormGroup(title: "Partir d'un exemple") {
                            VStack(spacing: 0) { ForEach(examples) { example in
                                ExampleRow(example: example) { (typed, view.scope, view.criteria, picked) = (typed ?? example.name, example.scope, example.criteria, true) }
                            } }.padding(4).background(Theme.fill, in: .rect(cornerRadius: 12, style: .continuous))
                        }
                    }
                    FormGroup(title: "Nom") { 
                        TextField("Nom", text: Binding { name } set: { typed = String($0.prefix(60)) }, prompt: Text("")).textFieldStyle(.plain).labelsHidden().focused($naming)
                            .prompt("Ex. Clients à relancer", when: name.isEmpty).fieldFrame(focused: naming)
                    }
                    FormGroup(title: "Rechercher dans") {
                        Picker("Rechercher dans", selection: $view.scope) {
                            ForEach(SavedView.scopes, id: \.self) { Text(SavedView.title(of: $0, box.labels)).tag($0) }
                            if !SavedView.scopes.contains(view.scope) { Text(SavedView.title(of: view.scope, box.labels)).tag(view.scope) }
                        }.labelsHidden().fixedSize()
                    }
                    CriteriaForm(labels: box.labels.filter(\.isUser), criteria: $view.criteria, folds: true)
                }.padding(.horizontal, 20).padding(.vertical, 12)
            }.scrollBounceBehavior(.basedOnSize)
            Theme.border.frame(height: 1)
            HStack(spacing: 10) {
                if !request.isNew { Button("Supprimer", role: .destructive) { close(); box.remove(request.view) }.buttonStyle(.pliQuiet) }
                Text(status).font(.pli(12.5)).foregroundStyle(Theme.muted).lineLimit(1)
                Spacer(minLength: 8)
                Button(request.isNew ? "Créer la vue" : "Enregistrer") {
                    view.name = name
                    close()
                    box.save(view)
                }.buttonStyle(.pliPrimary).keyboardShortcut(.defaultAction).disabled(!isReady)
            }.padding(.horizontal, 20).padding(.vertical, 14)
        }
        .frame(maxWidth: 440, maxHeight: 700)
        .task { if !request.isNew || !request.view.criteria.isEmpty { naming = true } }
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

private struct ExampleRow: View {
    var example: SavedView
    var pick: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: pick) {
            HStack(spacing: 10) {
                Image(systemName: example.symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted).frame(width: 20)
                Text(example.name).font(.pli(13, 550))
                Spacer(minLength: 8)
                Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted).opacity(over ? 1 : 0.6)
            }.padding(.horizontal, 10).frame(height: 32).background(over ? Theme.selection : .clear, in: .rect(cornerRadius: 9, style: .continuous)).contentShape(.rect)
        }.buttonStyle(.plain).contentShape(.focusEffect, .rect(cornerRadius: 9)).onHover { over = $0 }.accessibilityLabel("Partir de l'exemple \(example.name)")
    }
}
