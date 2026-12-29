import PliKit
import SwiftUI

/// Un choix dans un formulaire : une pastille qu'on prend ou qu'on lâche.
struct Choice: View {
    var title: String
    var isOn: Bool
    var label: MailLabel?
    var run: () -> Void
    var body: some View {
        Button(action: run) {
            HStack(spacing: 7) { if let label { LabelDot(label: label, size: 10) }; Text(title).font(.pli(15, 600)).lineLimit(1) }
                .foregroundStyle(isOn ? Theme.onPrimary : Theme.foreground).padding(.horizontal, 13).padding(.vertical, 4).frame(minHeight: 34).background(isOn ? Theme.primary : Theme.accent, in: .capsule).padding(.vertical, 5).contentShape(.rect)
        }.buttonStyle(.press).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Filtrer la liste : elle change derrière pendant qu'on choisit.
struct FilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    var box: Mailbox
    @State private var criteria: Criteria
    /// D'où vient ce filtre : si la liste a changé entre-temps, il ne s'y applique plus.
    @State private var origin: Mailbox.FilterContext
    @State private var isNaming = false
    @State private var isRenaming = false
    @State private var name = ""
    init(box: Mailbox) {
        self.box = box
        _criteria = State(initialValue: box.criteria)
        _origin = State(initialValue: box.filterContext)
    }
    private func settle() { box.filter(criteria.tidy, from: origin) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    group("État") {
                        Choice(title: "Non lus", isOn: criteria.unread) { criteria.unread.toggle() }
                        Choice(title: "Favoris", isOn: criteria.starred) { criteria.starred.toggle() }
                        Choice(title: "Pièce jointe", isOn: criteria.files) { criteria.files.toggle() }
                    }
                    group("Réponse") { ForEach(Criteria.Turn.allCases, id: \.self) { turn in Choice(title: turn.title, isOn: criteria.turn == turn) { criteria.turn = criteria.turn == turn ? nil : turn } } }
                    group("Date") { ForEach(Criteria.Period.allCases, id: \.self) { period in Choice(title: period.title, isOn: criteria.period == period) { criteria.period = criteria.period == period ? nil : period } } }
                    field("De ou à", "Nom, adresse ou domaine", $criteria.who)
                    field("Contient les mots", "devis", $criteria.words)
                    field("Sans les mots", "facture", $criteria.without)
                    let labels = box.labels.filter(\.isUser)
                    if !labels.isEmpty { group("Libellés") { ForEach(labels) { label in
                        Choice(title: label.name, isOn: criteria.labels.contains(label.id), label: label) { if criteria.labels.remove(label.id) == nil { criteria.labels.insert(label.id) } }
                    } } }
                    if let saved = box.saved {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Cette vue").font(.pli(14, 700)).accessibilityAddTraits(.isHeader)
                            Button("Renommer…") { name = saved.name; isRenaming = true }.buttonStyle(.word).font(.pli(15, 600)).foregroundStyle(Theme.primary)
                            Button("Supprimer la vue") { box.remove(saved); dismiss() }.buttonStyle(.word).font(.pli(15, 600)).foregroundStyle(Theme.destructive)
                        }
                    }
                }.padding(.horizontal, 20).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively).background(Theme.background)
            .safeAreaBar(edge: .bottom, spacing: 0) { foot }
            .navigationTitle("Filtrer").navigationBarTitleDisplayMode(.inline)
            .toolbar { CloseItem() }
        }
        .presentationDetents([.medium, .large])
        .onChange(of: box.criteria) { origin = box.filterContext; if criteria.tidy != box.criteria { criteria = box.criteria } }
        // Une pastille agit tout de suite. Un mot attend qu'on ait fini de le taper.
        .onChange(of: criteria) { old, now in if (old.who, old.words, old.without) == (now.who, now.words, now.without) { settle() } }
        .task(id: criteria) { do { try await Task.sleep(for: .seconds(0.5)); settle() } catch {} }
        .onDisappear(perform: settle)
        .alert("Garder ce filtre", isPresented: $isNaming) {
            TextField("Nom", text: $name, prompt: Text(suggestion))
            Button("Garder") { settle(); var view = box.draftView; view.name = name.allSatisfy(\.isWhitespace) ? suggestion : name; box.save(view); criteria = view.criteria; dismiss() }
            Button("Annuler", role: .cancel) {}
        } message: { Text("Il se retrouvera dans la barre latérale, sous « Vues ».") }
        .alert("Renommer la vue", isPresented: $isRenaming) {
            TextField("Nom", text: $name)
            Button("Renommer") { if var view = box.saved, !name.allSatisfy(\.isWhitespace) { view.name = name; box.save(view) } }
            Button("Annuler", role: .cancel) {}
        }
    }

    private var foot: some View {
        HStack(spacing: 10) {
            if let saved = box.saved {
                Button("Rétablir") { criteria = saved.criteria }.buttonStyle(.pli(.glass)).disabled(criteria.tidy == saved.criteria.tidy)
                Button("Garder dans la vue") { settle(); box.save(SavedView(id: saved.id, name: saved.name, scope: saved.scope, criteria: criteria)); dismiss() }.buttonStyle(.pli(.glass, wide: true)).disabled(criteria.isEmpty || criteria.tidy == saved.criteria.tidy)
            } else if !criteria.isEmpty {
                Button("Effacer") { criteria = Criteria() }.buttonStyle(.pli(.glass))
                Button("Garder ce filtre…") { name = ""; isNaming = true }.buttonStyle(.pli(.glass, wide: true))
            }
        }.padding(.horizontal, 16).padding(.vertical, criteria.isEmpty && box.saved == nil ? 0 : 10)
    }
    private var suggestion: String { criteria.parts(box.labels).prefix(2).map(\.text).joined(separator: ", ") }

    private func group(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 3) { Text(title).font(.pli(14, 700)).accessibilityAddTraits(.isHeader); Wrap(spacing: 7, lines: 0, stretches: false) { content() } }
    }
    private func field(_ title: String, _ hint: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.pli(14, 700)).accessibilityHidden(true)
            TextField(title, text: text, prompt: Text(hint).foregroundStyle(Theme.muted)).font(.pli(15)).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.done).padding(.horizontal, 14).frame(minHeight: 44).background(Theme.accent, in: .rect(cornerRadius: 14, style: .continuous))
        }
    }
}

/// Ce qui filtre la liste, à retirer d'un toucher.
struct FilterChips: View {
    var box: Mailbox
    var body: some View {
        let parts = box.saved == nil || box.isChanged ? box.criteria.parts(box.labels) : []
        if !parts.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(parts) { part in
                        Button { box.filter(part.without) } label: {
                            HStack(spacing: 7) { Text(part.text).font(.pli(14, 600)); Image(systemName: "xmark").font(.system(size: 11, weight: .bold)) }
                                .foregroundStyle(Theme.foreground).padding(.horizontal, 12).frame(minHeight: 32).background(Theme.selection, in: .capsule).frame(minHeight: 44).contentShape(.rect)
                        }.buttonStyle(.word).accessibilityLabel("Retirer le filtre \(part.text)")
                    }
                    if box.isChanged { Button("Rétablir") { box.restoreView() }.buttonStyle(.word).font(.pli(14, 600)).foregroundStyle(Theme.primary).padding(.horizontal, 6) }
                }.padding(.bottom, 4)
            }.scrollIndicators(.hidden).contentMargins(.horizontal, 16, for: .scrollContent)
        }
    }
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
        return criteria.period == nil ? "line.3.horizontal.decrease" : "calendar"
    }
}
