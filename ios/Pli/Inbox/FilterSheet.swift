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
    /// La feuille a la hauteur de ce qu'elle porte : rien ne défile, rien ne manque.
    @State private var tall: CGFloat = 420
    @State private var bar: CGFloat = 68
    @FocusState private var typed: Typed?
    private enum Typed { case who, words, without }

    init(box: Mailbox) {
        self.box = box
        _criteria = State(initialValue: box.criteria)
        _origin = State(initialValue: box.filterContext)
    }
    private func settle() { box.filter(criteria.tidy, from: origin) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) { marks.padding(.bottom, 4); lines; keep }
                    .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 2).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
            }
            .scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively).scrollIndicators(.hidden)
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { bar = $0 }
            .navigationTitle("Filtrer").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let undo { ToolbarItem(placement: .topBarLeading) { Button(undo.title) { typed = nil; criteria = undo.criteria }.font(.pli(15, 600)) } }
                CloseItem()
            }
            .navigationDestination(isPresented: $picksLabels) { LabelChoices(box: box, chosen: $criteria.labels) }
        }
        // Pas de fond : c'est le verre du système qu'on voit. Une longue liste de libellés peut prendre tout l'écran.
        .presentationDetents(picksLabels ? [.height(bar + tall), .large] : [.height(bar + tall)]).presentationDragIndicator(.visible)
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

    private struct Mark: Identifiable {
        var title, symbol: String
        var isOn: Bool
        var flip: (inout Criteria) -> Void
        var id: String { title }
    }
    private var all: [Mark] {
        func turn(_ turn: Criteria.Turn, _ title: String, _ symbol: String) -> Mark { Mark(title: title, symbol: symbol, isOn: criteria.turn == turn) { $0.turn = $0.turn == turn ? nil : turn } }
        return [
            Mark(title: "Non lus", symbol: "envelope.badge", isOn: criteria.unread) { $0.unread.toggle() },
            Mark(title: "Favoris", symbol: "star", isOn: criteria.starred) { $0.starred.toggle() },
            Mark(title: "Pièce jointe", symbol: "paperclip", isOn: criteria.files) { $0.files.toggle() },
            turn(.answer, "À répondre", "arrowshape.turn.up.left"), turn(.waiting, "En attente", "hourglass"),
        ]
    }
    /// Cinq ronds côte à côte. En très grand texte, cinq lignes : un nom ne tient plus sous un rond.
    @ViewBuilder private var marks: some View {
        if size.isAccessibilitySize {
            card { ForEach(all) { mark in
                if mark.id != all.first?.id { rule }
                Button { mark.flip(&criteria) } label: { line(mark.symbol, mark.title, isShort: true) { Image(systemName: "checkmark").font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.primary).opacity(mark.isOn ? 1 : 0) } }.buttonStyle(.row).accessibilityAddTraits(mark.isOn ? .isSelected : [])
            } }
        } else {
            GlassEffectContainer(spacing: 6) {
                HStack(alignment: .top, spacing: 0) { ForEach(all) { mark in
                    Button { mark.flip(&criteria) } label: {
                        VStack(spacing: 7) {
                            Image(systemName: mark.symbol).symbolVariant(mark.isOn ? .fill : .none).font(.system(size: 19, weight: mark.isOn ? .semibold : .medium)).foregroundStyle(mark.isOn ? Theme.onPrimary : Theme.foreground)
                                .frame(width: Dock.side, height: Dock.side).glassEffect(mark.isOn ? .regular.tint(Theme.primary).interactive() : .regular.interactive(), in: .circle)
                            Text(mark.title).font(.pli(12, mark.isOn ? 700 : 500)).foregroundStyle(mark.isOn ? Theme.primary : Theme.foreground).lineLimit(1).minimumScaleFactor(0.8)
                        }.frame(maxWidth: .infinity).contentShape(.rect)
                    }.buttonStyle(.plain).accessibilityElement(children: .ignore).accessibilityLabel(mark.title).accessibilityAddTraits(mark.isOn ? [.isButton, .isSelected] : .isButton).accessibilityAction { mark.flip(&criteria) }
                } }
            }.dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
    }

    /* --- La carte --- */

    private var lines: some View {
        card {
            Menu {
                Picker("Date", selection: $criteria.period) {
                    Text("Toutes").tag(Criteria.Period?.none)
                    Section { ForEach([Criteria.Period.day, .week, .month, .quarter], id: \.self) { Text($0.title).tag(Optional($0)) } }
                    Section { ForEach([Criteria.Period.overMonth, .overYear], id: \.self) { Text($0.title).tag(Optional($0)) } }
                }.pickerStyle(.inline).labelsHidden()
            } label: { line("calendar", "Date") { value(criteria.period?.title ?? "Toutes", isOn: criteria.period != nil, "chevron.up.chevron.down") } }
                .buttonStyle(.row).accessibilityElement(children: .ignore).accessibilityLabel("Date").accessibilityValue(criteria.period?.title ?? "Toutes").accessibilityAddTraits(.isButton)
            if box.labels.contains(where: \.isUser) {
                rule
                Button { typed = nil; picksLabels = true } label: { line("tag", "Libellés") { value(labels, isOn: !criteria.labels.isEmpty, "chevron.right") } }.buttonStyle(.row).accessibilityElement(children: .ignore).accessibilityLabel("Libellés").accessibilityValue(labels).accessibilityAddTraits(.isButton)
            }
            rule
            field("person", "De ou à", "Nom ou adresse", $criteria.who, .who)
            rule
            field("text.magnifyingglass", "Contient", "Un mot", $criteria.words, .words)
            rule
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
            card {
                act("bookmark", "Garder dans la vue", isOff: criteria.isEmpty || criteria.tidy == saved.criteria.tidy) { settle(); box.save(SavedView(id: saved.id, name: saved.name, scope: saved.scope, criteria: criteria)); dismiss() }
                rule
                act("pencil", "Renommer la vue…") { name = saved.name; isRenaming = true }
                rule
                act("trash", "Supprimer la vue", ink: Theme.destructive) { box.remove(saved); dismiss() }
            }
        } else {
            Button("Garder ce filtre…", systemImage: "bookmark") { typed = nil; name = ""; isNaming = true }.buttonStyle(.pli(.glass)).disabled(criteria.isEmpty)
        }
    }

    /* --- Ses lignes --- */

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 0) { content() }.background(Theme.frost).clipShape(.rect(cornerRadius: 22, style: .continuous))
    }
    private var rule: some View { Rectangle().fill(Theme.foreground.opacity(0.08)).frame(height: 1).padding(.leading, 50) }
    /// Une icône, un nom, sa valeur à droite ; dessous en très grand texte.
    private func line(_ symbol: String, _ title: String, ink: Color? = nil, isShort: Bool = false, @ViewBuilder value: () -> some View) -> some View {
        let isBig = size.isAccessibilitySize && !isShort, layout = isBig ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        return HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(ink ?? Theme.primary).frame(width: 24).accessibilityHidden(true)
            layout { Text(title).font(.pli(15, 550)).foregroundStyle(ink ?? Theme.foreground).fixedSize(horizontal: !size.isAccessibilitySize, vertical: size.isAccessibilitySize).layoutPriority(isShort ? 1 : 0); value().frame(maxWidth: .infinity, alignment: isBig ? .leading : .trailing) }
        }.padding(.horizontal, 14).padding(.vertical, size.isAccessibilitySize ? 10 : 0).frame(minHeight: 46).contentShape(.rect)
    }
    private func value(_ text: String, isOn: Bool, _ mark: String) -> some View {
        HStack(spacing: 7) {
            Text(text).font(.pli(15, isOn ? 650 : 400)).foregroundStyle(isOn ? Theme.primary : Theme.muted).lineLimit(1)
            Image(systemName: mark).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted)
        }
    }
    private func field(_ symbol: String, _ title: String, _ hint: String, _ text: Binding<String>, _ one: Typed) -> some View {
        line(symbol, title) {
            HStack(spacing: 8) {
                TextField(title, text: text, prompt: Text(hint).foregroundStyle(Theme.muted)).font(.pli(15, text.wrappedValue.isEmpty ? 400 : 650)).foregroundStyle(Theme.primary).multilineTextAlignment(size.isAccessibilitySize ? .leading : .trailing)
                    .autocorrectionDisabled().textInputAutocapitalization(.never).keyboardType(one == .who ? .emailAddress : .default).submitLabel(.done).focused($typed, equals: one)
                if typed == one, !text.wrappedValue.isEmpty { Button { text.wrappedValue = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 15)).foregroundStyle(Theme.muted).frame(width: 32, height: 44) }.buttonStyle(.plain).padding(.trailing, -8).accessibilityLabel("Effacer") }
            }
        }.onTapGesture { typed = one }
    }
    private func act(_ symbol: String, _ title: String, ink: Color? = nil, isOff: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { line(symbol, title, ink: ink) { Color.clear.frame(height: 0) } }.buttonStyle(.row).disabled(isOff).opacity(isOff ? Theme.off : 1)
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
        // La page poussée apporte un fond plein : sans lui, le verre de la feuille reste.
        .containerBackground(.clear, for: .navigation)
        .scrollIndicators(.hidden).navigationTitle("Libellés").navigationBarTitleDisplayMode(.inline).toolbar { CloseItem() }
    }
}
