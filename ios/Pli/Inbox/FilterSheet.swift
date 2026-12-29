import PliKit
import SwiftUI

/// Filtrer la liste : elle change derrière le verre pendant qu'on choisit. Ce qui se prend d'un toucher est en ronds, le reste tient en une carte.
struct FilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    var box: Mailbox
    @State private var criteria: Criteria
    /// D'où vient ce filtre : si la liste a changé entre-temps, il ne s'y applique plus.
    @State private var origin: Mailbox.FilterContext
    @State private var picksLabels = false
    @State private var isNaming = false
    @State private var isRenaming = false
    @State private var name = ""
    @FocusState private var typed: Typed?
    private enum Typed { case who, words, without }

    init(box: Mailbox) {
        self.box = box
        _criteria = State(initialValue: box.criteria)
        _origin = State(initialValue: box.filterContext)
    }
    private func settle() { box.filter(criteria.tidy, from: origin) }

    var body: some View {
        GlassSheet(title: "Filtrer", showsPage: $picksLabels) {
            RoundMarks(marks: marks).padding(.bottom, 4)
                .toolbar { if let undo { ToolbarItem(placement: .topBarLeading) { Button(undo.title) { typed = nil; criteria = undo.criteria }.font(.pli(15, 600)) } } }
            lines
            keep
        } page: { LabelChoices(box: box, chosen: $criteria.labels) }
        .sensoryFeedback(.selection, trigger: criteria.with { ($0.who, $0.words, $0.without) = ("", "", "") })
        .onChange(of: box.criteria) { origin = box.filterContext; if criteria.tidy != box.criteria { criteria = box.criteria } }
        // Un rond agit tout de suite. Un mot attend qu'on ait fini de le taper.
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
    /// Tout enlever d'un coup ; dans une vue gardée, revenir à ce qu'elle était.
    private var undo: (title: String, criteria: Criteria)? {
        if let saved = box.saved { return criteria.tidy == saved.criteria.tidy ? nil : ("Rétablir", saved.criteria) }
        return criteria.isEmpty ? nil : ("Effacer", Criteria())
    }
    private var suggestion: String { criteria.parts(box.labels).prefix(2).map(\.short).joined(separator: ", ") }

    /* --- Les ronds --- */

    private var marks: [RoundMarks.Mark] {
        func mark(_ title: String, _ symbol: String, _ isOn: Bool, _ flip: @escaping (inout Criteria) -> Void) -> RoundMarks.Mark { .init(title: title, symbol: symbol, isOn: isOn) { flip(&criteria) } }
        func turn(_ turn: Criteria.Turn, _ title: String, _ symbol: String) -> RoundMarks.Mark { mark(title, symbol, criteria.turn == turn) { $0.turn = $0.turn == turn ? nil : turn } }
        return [
            mark("Non lus", "envelope.badge", criteria.unread) { $0.unread.toggle() },
            mark("Favoris", "star", criteria.starred) { $0.starred.toggle() },
            mark("Pièce jointe", "paperclip", criteria.files) { $0.files.toggle() },
            turn(.answer, "À répondre", "arrowshape.turn.up.left"), turn(.waiting, "En attente", "hourglass"),
        ]
    }

    /* --- La carte --- */

    private var lines: some View {
        SheetCard {
            Menu {
                Picker("Date", selection: $criteria.period) {
                    Text("Toutes").tag(Criteria.Period?.none)
                    Section { ForEach([Criteria.Period.day, .week, .month, .quarter], id: \.self) { Text($0.title).tag(Optional($0)) } }
                    Section { ForEach([Criteria.Period.overMonth, .overYear], id: \.self) { Text($0.title).tag(Optional($0)) } }
                }.pickerStyle(.inline).labelsHidden()
            } label: { SheetLine(symbol: "calendar", title: "Date") { SheetValue(text: criteria.period?.title ?? "Toutes", isOn: criteria.period != nil, mark: "chevron.up.chevron.down") } }
                .buttonStyle(.row).accessibilityElement(children: .ignore).accessibilityLabel("Date").accessibilityValue(criteria.period?.title ?? "Toutes").accessibilityAddTraits(.isButton)
            if box.labels.contains(where: \.isUser) {
                SheetRule()
                Button { typed = nil; picksLabels = true } label: { SheetLine(symbol: "tag", title: "Libellés") { SheetValue(text: labels, isOn: !criteria.labels.isEmpty, mark: "chevron.right") } }.buttonStyle(.row).accessibilityLabel("Libellés").accessibilityValue(labels)
            }
            SheetRule()
            field("person", "De ou à", "Nom ou adresse", $criteria.who, .who)
            SheetRule()
            field("text.magnifyingglass", "Contient", "Un mot", $criteria.words, .words)
            SheetRule()
            field("minus.magnifyingglass", "Ne contient pas", "Un mot", $criteria.without, .without)
        }
    }
    private var labels: String {
        guard criteria.labels.count < 2 else { return "\(criteria.labels.count) choisis" }
        return criteria.parts(box.labels).first { $0.id.hasPrefix("label-") }?.short ?? "Tous"
    }
    /// Garder ce filtre sous un nom, ou changer la vue où l'on est.
    @ViewBuilder private var keep: some View {
        if let saved = box.saved {
            SheetCard {
                act("bookmark", "Garder dans la vue", isOff: criteria.isEmpty || criteria.tidy == saved.criteria.tidy) { settle(); box.save(SavedView(id: saved.id, name: saved.name, scope: saved.scope, criteria: criteria)); dismiss() }
                SheetRule()
                act("pencil", "Renommer la vue…") { name = saved.name; isRenaming = true }
                SheetRule()
                act("trash", "Supprimer la vue", ink: Theme.destructive) { box.remove(saved); dismiss() }
            }
        } else {
            Button("Garder ce filtre…", systemImage: "bookmark") { typed = nil; name = ""; isNaming = true }.buttonStyle(.pli(.glass)).disabled(criteria.isEmpty)
        }
    }

    /* --- Ses lignes --- */

    private func field(_ symbol: String, _ title: String, _ hint: String, _ text: Binding<String>, _ one: Typed) -> some View {
        SheetLine(symbol: symbol, title: title) {
            HStack(spacing: 8) {
                TextField(title, text: text, prompt: Text(hint).foregroundStyle(Theme.muted)).font(.pli(15, text.wrappedValue.isEmpty ? 400 : 650)).foregroundStyle(Theme.primary).multilineTextAlignment(size.isAccessibilitySize ? .leading : .trailing)
                    .autocorrectionDisabled().textInputAutocapitalization(.never).keyboardType(one == .who ? .emailAddress : .default).submitLabel(.done).focused($typed, equals: one)
                if typed == one, !text.wrappedValue.isEmpty { Button { text.wrappedValue = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 15)).foregroundStyle(Theme.muted).frame(width: 32, height: 44) }.buttonStyle(.plain).padding(.trailing, -8).accessibilityLabel("Effacer") }
            }
        }.onTapGesture { typed = one }
    }
    private func act(_ symbol: String, _ title: String, ink: Color? = nil, isOff: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { SheetLine(symbol: symbol, title: title, ink: ink) }.buttonStyle(.row).disabled(isOff).opacity(isOff ? Theme.off : 1)
    }
}

/// Les libellés rangés comme dans la barre latérale. Un mail qui porte l'un de ceux qu'on coche reste dans la liste.
private struct LabelChoices: View {
    var box: Mailbox
    @Binding var chosen: Set<String>

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(box.labelRows(matching: "")) { row in
                    let isOn = chosen.contains(row.id)
                    Button { if chosen.remove(row.id) == nil { chosen.insert(row.id) } } label: {
                        HStack(spacing: 12) {
                            LabelDot(label: row.label).frame(width: 24)
                            Text(row.title).font(.pli(15, isOn ? 700 : 500)).lineLimit(2).multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.primary).opacity(isOn ? 1 : 0)
                        }.padding(.leading, 14 + CGFloat(min(row.depth, 6)) * Drag.indent).padding(.trailing, 16).frame(minHeight: 44).contentShape(.rect)
                    }.buttonStyle(.row).accessibilityElement(children: .combine).accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }.padding(.vertical, 4).background(Theme.frost).clipShape(.rect(cornerRadius: 22, style: .continuous)).padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 16)
        }
        .navigationTitle("Libellés")
    }
}
