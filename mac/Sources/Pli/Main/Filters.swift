import PliKit
import SwiftUI

/// Une pastille : prise ou non, ou un filtre en cours qu'on retire d'un clic.
struct Pill<Mark: View>: View {
    var title: String
    var on = false
    var removes = false
    /// Sur le fond d'une carte, le gris ne suffit pas à dessiner une pastille : elle prend un contour.
    var outlined = false
    var action: () -> Void
    @ViewBuilder var mark: Mark

    var body: some View {
        let lit = on || removes
        Button(action: action) {
            HStack(spacing: 5) {
                mark
                Text(title).lineLimit(1).truncationMode(.tail)
                if removes { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).opacity(0.8) }
            }
            .font(.pli(12, lit || outlined ? 600 : 500)).padding(.horizontal, outlined ? 10 : 8.5).frame(height: outlined ? 26 : 24).frame(maxWidth: 220)
            .fixedSize(horizontal: true, vertical: false)
            // Au-dessus de la liste, un état ne crie pas. Dans un formulaire, un choix pris doit sauter aux yeux.
            .foregroundStyle(lit && outlined ? Theme.onPrimary : lit || outlined ? Theme.foreground : Theme.muted)
            .background(lit ? (outlined ? Theme.primary : Theme.selection) : outlined ? .clear : Theme.fill, in: .capsule(style: .circular))
            .overlay { if outlined, !lit { Capsule(style: .circular).strokeBorder(Theme.border) } }
            .contentShape(.capsule)
        }
        .buttonStyle(.pliTouch(13)).accessibilityLabel(removes ? "Retirer le filtre \(title)" : title).accessibilityAddTraits(on ? .isSelected : []).tip(removes ? "Retirer ce filtre" : "")
    }
}
extension Pill where Mark == EmptyView {
    init(_ title: String, on: Bool = false, removes: Bool = false, outlined: Bool = false, action: @escaping () -> Void) {
        self.init(title: title, on: on, removes: removes, outlined: outlined, action: action) { EmptyView() }
    }
}

/// Sous la recherche, une seule ligne. Les flèches permettent aussi de la parcourir sans trackpad.
struct PillStrip<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var target = ScrollTarget()
    @State private var overflow: Edge.Set = []

    var body: some View {
        GeometryReader { area in
            let width = area.size.width
            ScrollView(.horizontal) {
                content.background { target.allowsHitTesting(false) }
                    .onGeometryChange(for: Edge.Set.self) { proxy in
                        let frame = proxy.frame(in: .scrollView(axis: .horizontal))
                        var edges: Edge.Set = []
                        if frame.minX < -1 { edges.insert(.leading) }
                        if frame.maxX > width + 1 { edges.insert(.trailing) }
                        return edges
                    } action: { overflow = $0 }
            }
            .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .overlay(alignment: .leading) { if overflow.contains(.leading) { arrow(false) } }
            .overlay(alignment: .trailing) { if overflow.contains(.trailing) { arrow(true) } }
        }.frame(height: 24)
    }

    private func arrow(_ forward: Bool) -> some View {
        let title = forward ? "Voir les filtres suivants" : "Voir les filtres précédents"
        return Button {
            // Garder un morceau de la rangée précédente pour ne pas perdre sa place.
            let step = max(1, target.size.width - 72)
            target.move(x: forward ? step : -step)
        } label: {
            Image(systemName: forward ? "chevron.right" : "chevron.left")
                .font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.muted)
                .frame(width: 22, height: 24).contentShape(.rect)
        }
        .buttonStyle(.pliTouch).accessibilityLabel(title).tip(title)
        .background {
            LinearGradient(colors: [Theme.background.opacity(0), Theme.background, Theme.background],
                           startPoint: forward ? .leading : .trailing, endPoint: forward ? .trailing : .leading)
                .padding(forward ? .leading : .trailing, -16).allowsHitTesting(false)
        }
    }
}

/// Des pastilles à la suite, qui passent à la ligne quand la place manque.
struct PillFlow: Layout {
    var gap: CGFloat = 6
    private func place(_ width: CGFloat, _ views: Subviews) -> (spots: [CGPoint], size: CGSize) {
        var (x, y, tall, wide): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var spots: [CGPoint] = []
        for view in views {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { (x, y, tall) = (0, y + tall + gap, 0) }
            spots.append(CGPoint(x: x, y: y))
            x += size.width + gap
            (tall, wide) = (max(tall, size.height), max(wide, x - gap))
        }
        return (spots, CGSize(width: wide, height: y + tall))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let found = place(proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? found.size.width, height: found.size.height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, spot) in zip(subviews, place(bounds.width, subviews).spots) { view.place(at: CGPoint(x: bounds.minX + spot.x, y: bounds.minY + spot.y), proposal: .unspecified) }
    }
}

struct FormGroup<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.pli(12, 600)).foregroundStyle(Theme.muted).accessibilityAddTraits(.isHeader)
            content
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}

/// Tous les critères. Les mêmes pour filtrer la liste et pour composer une vue.
struct CriteriaForm: View {
    /// Dans l'ordre et l'arbre de la barre latérale, tout déplié.
    var labels: [LabelRow]
    @Binding var criteria: Criteria
    var shelf: Shelf?
    /// Les critères rares attendent derrière un bouton, sauf s'ils servent déjà.
    var folds = false
    @State private var unfolded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            field("Nom, adresse ou domaine", "Léa, studio-lumen.fr", $criteria.who)
            field("Contient les mots", "devis", $criteria.words)
            FormGroup(title: "État") { PillFlow {
                Pill("Non lus", on: criteria.unread, outlined: true) { criteria.unread.toggle() }
                Pill("Favoris", on: criteria.starred, outlined: true) { criteria.starred.toggle() }
                Pill("Pièce jointe", on: criteria.files, outlined: true) { criteria.files.toggle() }
            } }
            oneOf("Réponse", Criteria.Turn.allCases, \.turn) { $0.title }
            if shelf == nil || shelf == .people {
                oneOf("De qui", shelf == nil ? Criteria.Kind.allCases : [.group], \.kind) {
                    switch $0 { case .people: "Contacts et groupes"; case .group: "Groupes seulement"; default: $0.title }
                }
            }
            if !folds || unfolded || criteria.period != nil || !criteria.labels.isEmpty || !criteria.without.isEmpty { rare }
            else {
                Button { unfolded = true } label: { Label("Plus de critères", systemImage: "chevron.down").font(.pli(13, 600)).foregroundStyle(Theme.primary).frame(height: 24).contentShape(.rect) }
                    .buttonStyle(.pliTouch(7, spread: 7)).tip("Date, libellés et mots à exclure")
            }
        }
    }

    @ViewBuilder private var rare: some View {
        Group {
            oneOf("Date", Criteria.Period.allCases, \.period) { $0.title }
            if !labels.isEmpty {
                FormGroup(title: "Libellés") { VStack(alignment: .leading, spacing: 6) { ForEach(shelves) { shelf in
                    PillFlow { ForEach(shelf.rows) { pill($0) } }.padding(.leading, CGFloat(min(shelf.depth, 4)) * 16)
                } } }
            }
            field("Sans les mots", "facture, bon de commande", $criteria.without)
        }
    }

    private struct LabelShelf: Identifiable { var depth: Int; var rows: [LabelRow]; var id: String { rows[0].id } }
    /// Un libellé qui en contient d'autres a sa ligne, les siens suivent en retrait. Les autres restent côte à côte.
    private var shelves: [LabelShelf] {
        labels.reduce(into: []) { shelves, row in
            if let last = shelves.last, last.depth == row.depth, !row.hasChildren, !last.rows[0].hasChildren { shelves[shelves.count - 1].rows.append(row) }
            else { shelves.append(LabelShelf(depth: row.depth, rows: [row])) }
        }
    }
    private func pill(_ row: LabelRow) -> some View {
        let on = criteria.labels.contains(row.id)
        return Pill(title: row.title, on: on, outlined: true) { if on { criteria.labels.remove(row.id) } else { criteria.labels.insert(row.id) } } mark: { LabelDot(label: row.label) }
            .accessibilityLabel(row.label.name)
    }

    /// Des choix qui s'excluent : cliquer celui qui est pris le retire.
    private func oneOf<T: Hashable>(_ title: String, _ all: [T], _ path: WritableKeyPath<Criteria, T?>, name: @escaping (T) -> String) -> some View {
        FormGroup(title: title) { PillFlow { ForEach(all, id: \.self) { choice in
            let on = criteria[keyPath: path] == choice
            Pill(name(choice), on: on, outlined: true) { criteria[keyPath: path] = on ? nil : choice }
        } } }
    }
    private func field(_ title: String, _ hint: String, _ text: Binding<String>) -> some View {
        FormGroup(title: title) { PliField(title: title, hint: "Ex. \(hint)", text: text) }
    }
}

/// « 12 discussions », ou « 12+ discussions » tant que Gmail n'a pas tout donné. « Rien » ne se dit qu'après avoir tout lu.
func foundText(_ count: Int, more: Bool) -> String {
    if count == 0 { return more ? "Pas encore trouvé." : "Rien pour l’instant." }
    return more ? "\(count)+ discussions" : plural(count, "discussion")
}

/// Filtrer sans quitter la liste, qui change à côté pendant qu'on choisit.
struct FilterPanel: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    @State private var criteria: Criteria
    @State private var origin: Mailbox.FilterContext
    @State private var escape: Any?
    init(box: Mailbox) {
        self.box = box
        _criteria = State(initialValue: box.criteria)
        _origin = State(initialValue: box.filterContext)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Filtres").font(.pli(17, 700)).accessibilityAddTraits(.isHeader)
                Spacer()
                CloseButton { app.showsFilters = false }
            }.padding(.horizontal, 16).padding(.top, 12)
            ScrollView { CriteriaForm(labels: box.labelRows(matching: ""), criteria: $criteria, shelf: box.splits ? box.shelf : nil).padding(16) }.scrollBounceBehavior(.basedOnSize)
            Theme.border.frame(height: 1)
            VStack(alignment: .leading, spacing: 10) {
                Text(status).font(.pli(12.5)).foregroundStyle(Theme.muted)
                HStack {
                    if let saved = box.saved {
                        Button("Rétablir") { criteria = saved.criteria }.buttonStyle(.pli).disabled(criteria.tidy == saved.criteria.tidy)
                        Spacer()
                        Button("Garder dans la vue") { settle(); app.showsFilters = false; box.save(SavedView(id: saved.id, name: saved.name, scope: saved.scope, criteria: criteria)) }
                            .buttonStyle(.pliPrimary).disabled(criteria.isEmpty || criteria.tidy == saved.criteria.tidy)
                    } else {
                        Button("Effacer") { criteria = Criteria() }.buttonStyle(.pli).disabled(criteria.isEmpty)
                        Spacer()
                        Button("Nouvelle vue…") { settle(); app.showsFilters = false; app.newView(box.draftView) }.buttonStyle(.pliPrimary).disabled(criteria.isEmpty && !box.isSearching)
                    }
                }
            }.padding(16)
        }
        .frame(maxWidth: 372).background(Theme.background, in: .rect(cornerRadius: 16, style: .continuous)).clipShape(.rect(cornerRadius: 16, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.border, lineWidth: 1) }
        .shadow(color: .black.opacity(0.22), radius: 22, y: 8)
        .accessibilityElement(children: .contain).accessibilityLabel("Filtres")
        .font(.pli(13)).foregroundStyle(Theme.foreground).tint(Theme.primary)
        .onChange(of: box.criteria) {
            // Une pastille sous la recherche reste utilisable pendant que le panneau est ouvert.
            origin = box.filterContext
            if criteria.tidy != box.criteria { criteria = box.criteria }
        }
        // Cocher des lignes n'arrête pas le filtre. Ouvrir une discussion, si : le panneau se ferme, et ne doit pas la refermer.
        .onChange(of: box.selection) { if box.openKey == nil { origin = box.filterContext } }
        .onChange(of: criteria) { old, now in
            // Une pastille agit tout de suite. Un mot attend qu'on ait fini de le taper.
            if (old.who, old.words, old.without) == (now.who, now.words, now.without) { settle() }
        }
        .task(id: criteria) {
            do { try await Task.sleep(for: .seconds(0.4)); settle() } catch {}
        }
        .onAppear {
            // Échap ferme, où que soit le curseur : dans la liste, dans un champ ou dans la réponse.
            escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard event.keyCode == 53, MainActor.assumeIsolated({ !app.isCovered && app.isFront }) else { return event }
                MainActor.assumeIsolated { app.showsFilters = false }
                return nil
            }
        }
        .goesBack { app.showsFilters = false }
        .onDisappear {
            escape.map(NSEvent.removeMonitor)
            escape = nil
            settle()
        }
    }
    private var status: String {
        switch box.status {
        case .loading: "Recherche…"
        case .failed where box.shown.isEmpty: "Gmail n’a pas répondu."
        default: foundText(box.shown.count, more: box.hasMore)
        }
    }
    private func settle() { box.filter(criteria.tidy, from: origin) }
}

/// L’état est porté par le soulignement. La croix signale un critère ponctuel qu'on peut retirer.
struct FilterTab: View {
    let title: String
    var on = false
    var removes = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title).font(.pli(13, on || removes ? 600 : 500)).lineLimit(1)
                if removes { Image(systemName: "xmark").font(.system(size: 9, weight: .medium)) }
            }
            .padding(.bottom, 6).frame(height: 24).frame(maxWidth: 220).fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(on || removes ? Theme.foreground : Theme.muted)
            .overlay(alignment: .bottom) { if on || removes { Theme.foreground.frame(height: 2) } }
            .contentShape(.rect)
        }
        .buttonStyle(.pliTouch(5)).accessibilityLabel(removes ? "Retirer le filtre \(title)" : title)
        .accessibilityAddTraits(on ? .isSelected : []).tip(removes ? "Retirer ce filtre" : "")
    }
}

/// Les filtres courants restent visibles et les critères supplémentaires se retirent en un clic.
struct FilterBar: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox

    var body: some View {
        let criteria = box.criteria
        let parts = criteria.parts(box.labels)
        // Dans une vue, tout ce qui filtre vient en tête. Ailleurs, les filtres courants gardent leur place.
        // Dans Inbox, les notifications ont déjà leur ligne dans la barre latérale.
        let kinds: [Criteria.Kind] = box.splits ? [] : box.view == Folder.inbox.rawValue && box.preferences.splitsInbox && !box.isSearching ? [.people] : [.people, .channel]
        let usual = { (id: String) in box.saved == nil && (id == "unread" || (id == "kind" && criteria.kind.map(kinds.contains) == true)) }
        HStack(spacing: 6) {
            // La rangée défile au lieu d'élargir la colonne.
            PillStrip { HStack(spacing: 17) {
                if box.isChanged {
                    FilterTab(title: "Rétablir") { box.restoreView() }.tip("Revenir aux filtres de la vue")
                }
                ForEach(parts.filter { !usual($0.id) }) { part in FilterTab(title: part.text, removes: true) { box.filter(part.without) } }
                if box.saved == nil { FilterTab(title: "Tout", on: criteria.isEmpty) { box.filter(Criteria()) } }
                // Ce que j'envoie est toujours lu.
                if box.view != Folder.sent.rawValue, box.saved == nil || !criteria.unread { FilterTab(title: "Non lus", on: criteria.unread) { box.filter(criteria.with { $0.unread.toggle() }) } }
                if box.saved == nil { ForEach(kinds, id: \.self) { kind in
                    FilterTab(title: kind.title, on: criteria.kind == kind) { box.filter(criteria.with { $0.kind = $0.kind == kind ? nil : kind }) }
                } }
            }.padding(.trailing, 6) }
            Button { app.showsFilters.toggle() } label: {
                HStack(spacing: 4) {
                    Image(systemName: "line.3.horizontal.decrease").font(.system(size: 13, weight: .medium))
                    if !parts.isEmpty { Text("\(parts.count)").font(.pli(11.5, 600)).monospacedDigit() }
                }.padding(.horizontal, 6).padding(.bottom, 5).frame(height: 24).foregroundStyle(parts.isEmpty && !app.showsFilters ? Theme.muted : Theme.foreground)
                    .background(app.showsFilters ? Theme.selection : .clear, in: .rect(cornerRadius: 5)).contentShape(.rect)
            }
            .buttonStyle(.pliTouch(5)).tip("Filtres (⌥⌘F)").accessibilityLabel(parts.isEmpty ? "Filtres" : "Filtres, \(parts.count) en cours").accessibilityAddTraits(app.showsFilters ? .isSelected : [])
        }
        .frame(height: 24).background(alignment: .bottom) { Theme.border.frame(height: 1) }
        .padding(.leading, 10).padding(.trailing, 3).accessibilityElement(children: .contain).accessibilityLabel("Filtrer les discussions")
    }
}
