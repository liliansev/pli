import PliKit
import QuickLook
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.controlActiveState) private var activity
    /// Le message bref qui était déjà là quand une carte s'est ouverte.
    @State private var hushed: UUID?

    var body: some View {
        @Bindable var app = app
        Group {
            switch app.session.phase {
            case .starting: ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.background)
            case .welcome(let expired): WelcomeView(expired: expired)
            case .failed(let message): LoadError(message: message) { Task { await app.session.start() } }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.background)
            case .ready(let box): MailboxView(box: box).id(ObjectIdentifier(box))
            }
        }
        .frame(minWidth: 460, minHeight: 480)
        .modifier(ResumeActivity(account: app.session.isPresentation ? nil : app.box))
        .quickLookPreview($app.paletteFile)
        .background { Color.clear.ignoresSafeArea().onGeometryChange(for: CGSize.self) { $0.size } action: { app.windowSize = $0 } }
        .font(.pli(13)).foregroundStyle(Theme.foreground)
        .onAppear {
            (app.openWindow, app.dismissWindow, app.openSettings) = (openWindow, dismissWindow, openSettings)
            app.openWaitingMail()
        }
        .onChange(of: activity, initial: true) { _, now in
            app.isFront = now == .key
            app.box?.isActive = now == .key
        }
        .confirmationDialog(app.question?.title ?? "", isPresented: Binding { app.question != nil } set: { if !$0 { app.question = nil } }, presenting: app.question) { question in
            Button(question.action, role: question.destructive ? .destructive : nil, action: question.run)
            Button("Annuler", role: .cancel) {}
        } message: { Text($0.text) }
        .behind(app.showsCard).holdsColumns(app.isCovered).mindsSheets()
        .overlay { cards.mindsSheets().environment(\.trustsSenders, app.box?.view != "SPAM") }
    }
}

extension RootView {
    /// Tout ce qui s'ouvre par-dessus la fenêtre, une carte à la fois.
    private var cards: some View {
        ZStack {
            if let box = app.box {
                if app.palette { Modal(title: "Rechercher ou agir") { app.palette = false } content: { CommandPalette(box: box) } }
                if let message = app.reading { Modal(title: "E-mail", peeks: true) { app.reading = nil } content: { FullEmail(box: box, message: message) { app.reading = nil } }.id(message.id) }
                if let request = app.labelling { Modal(title: "Libellés") { app.labelling = nil } content: { LabelPicker(threads: request.threads) { app.labelling = nil } }.id(request.id) }
                if let request = app.planning { Modal(title: request.name, holds: true) { app.planning = nil } content: { TodoCard(box: box, request: request) { if app.planning?.id == request.id { app.planning = nil } } }.id(request.id) }
                if let todo = app.deciding { Modal(title: "Tâche") { app.deciding = nil } content: { TodoChoice(box: box, todo: todo) { app.deciding = nil } }.id(todo.id) }
                if let what = app.cleaning {
                    Modal(title: what == .fresh ? "Repartir à neuf" : "Faire le ménage") { app.cleaning = nil } content: {
                        if what == .fresh { FreshCard(box: box) { if app.cleaning == what { app.cleaning = nil } } } else { ClutterCard(box: box) { if app.cleaning == what { app.cleaning = nil } } }
                    }.id(what)
                }
                if let request = app.ruling { Modal(title: "Nouvelle règle", holds: true) { app.ruling = nil } content: { RuleCard(box: box, request: request) { if app.ruling?.id == request.id { app.ruling = nil } } }.id(request.id) }
                if let request = app.viewing { Modal(title: request.isNew ? "Nouvelle vue" : "Modifier la vue", holds: true) { app.viewing = nil } content: { ViewCard(box: box, request: request) { if app.viewing?.id == request.id { app.viewing = nil } } }.id(request.id) }
                if app.showsShortcuts { Modal(title: "Raccourcis clavier") { app.showsShortcuts = false } content: { ShortcutsView { app.showsShortcuts = false } } }
                // Celui d'avant la carte attend dessous, sous le voile. Celui qu'elle provoque se lit par-dessus.
                if app.isCovered, !app.showsDrawer, box.notice?.id != hushed { NoticeBar(box: box).padding(.bottom, 14).frame(maxHeight: .infinity, alignment: .bottom) }
            }
        }.onChange(of: app.isCovered) { hushed = app.box?.notice?.id }.animation(.easeOut(duration: 0.14), value: [app.reading?.id, app.labelling?.id.uuidString, app.planning?.id.uuidString, app.deciding?.id.uuidString, app.cleaning.map { "\($0)" }, app.ruling?.id.uuidString, app.viewing?.id.uuidString, app.showsShortcuts ? "?" : nil])
    }
}

struct MailboxView: View {
    @Environment(AppModel.self) private var app
    @Bindable var box: Mailbox
    // Même durée de vie que la boîte. Une déconnexion ou un changement de compte jette les pages.
    @State private var mailPages = MailPages()
    @AppStorage("showsSidebar") private var showsSidebar = true
    @AppStorage("focusReading") private var focusReading = false
    private var readingHidesSidebar: Bool { focusReading && box.openKey != nil && !app.keepsFolders }
    private var columns: Binding<NavigationSplitViewVisibility> {
        Binding { room == .three && showsSidebar && !readingHidesSidebar ? .all : .doubleColumn } set: { value in
            guard room == .three, !readingHidesSidebar else { return }
            showsSidebar = value != .doubleColumn
        }
    }
    @State private var room = Room.three
    /// La souris est sur le panneau des filtres, posé sur la discussion.
    @State private var filtering = false
    @FocusState private var reading: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.accessibilityVoiceOverEnabled) private var listens
    @Environment(\.accessibilitySwitchControlEnabled) private var switches

    /// Combien de colonnes la fenêtre peut montrer sans les écraser.
    private enum Room: Int {
        case one, two, three
        init(_ width: CGFloat) { self = width < 640 ? .one : width < 980 ? .two : .three }
    }

    /// Le message bref se pose au pied de la liste. Quand elle n'est pas là, au-dessus de ce qui borde la discussion.
    private var showsList: Bool { box.sorting == nil && !box.isHome && (room != .one || !box.showsOne) }
    private var footing: CGFloat {
        guard box.showsOne else { return 14 }
        return app.footing + (box.sorting == nil ? 0 : SortBar.height) + (box.sorting?.sprint?.isOver == true ? SprintOver.height : 0) + 4
    }

    var body: some View {
        Group { if let sorting = box.sorting { sort(sorting) } else if room == .one { single } else { split } }
            .toolbarBackground(.hidden, for: .windowToolbar)
            .environment(\.trustsSenders, box.view != "SPAM")
            // Le temps d'entendre l'avis, puis d'atteindre « Annuler ».
            .onChange(of: listens || switches, initial: true) { _, isSlow in box.noticePace = isSlow ? 5 : 1 }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = Room($0) }
            .onChange(of: room, initial: true) {
                (app.isNarrow, app.isSingle) = (room != .three, room == .one)
                app.showsDrawer = false
            }
            .onChange(of: box.selection) { app.reach.follow($0, $1) }
            .onChange(of: box.pickedDrafts) { app.reach.follow($0, $1) }
            .onChange(of: room == .three && showsSidebar && !readingHidesSidebar, initial: true) { _, visible in app.hasSidebar = visible }
            .onChange(of: [box.isHome ? "" : box.view, box.shelf.rawValue, box.search]) { old, _ in
                app.showsDrawer = false
                // Demandés depuis l'accueil, les filtres s'ouvrent en arrivant dans la liste.
                if old[0] != "" { app.showsFilters = false }
            }
            .onChange(of: box.place, initial: true) { _, place in if let place { app.trail.visit(place, alone: place.isHome || room == .one) } }
            .onChange(of: box.openKey) { app.keepsFolders = false; app.filesTopic = nil; if box.openKey != nil { app.showsFilters = false } }
            .onChange(of: box.sorting) { old, now in
                guard let now, let old else { return }
                // Tant qu'on regarde s'il en reste, ce n'est pas la fin : elle sonne une fois sûre.
                let isEnd = now.at == nil && now.end != .looking, waited = old.at == nil && old.end == .looking && !now.steps.isEmpty
                if now.steps.count > old.steps.count || isEnd && waited { Sounds.play(isEnd: isEnd) }
            }
            .task(id: box.isConfirmed && !box.isOffline) {
                if app.session.isPresentation { await mailPages.preparePhotos(box) }
                else if box.isConfirmed, box.me.demo { await box.prepareDemoFiles() }
            }
            .behind(app.showsDrawer)
            .overlay(alignment: .leading) { drawer }
            .overlay(alignment: .bottom) { if !showsList { NoticeBar(box: box).padding(.bottom, footing) } }
            // La fenêtre d'abord, puis de quoi afficher sans délai le premier e-mail mis en page.
            .task {
                try? await Task.sleep(for: .milliseconds(700))
                if !Task.isCancelled { mailPages.warm() }
            }
    }

    private var split: some View {
        NavigationSplitView(columnVisibility: columns) {
            Sidebar(box: box)
                .toolbar(removing: .sidebarToggle)
                .toolbar { if app.hasSidebar, room == .three { ToolbarItem { sidebarButton.buttonStyle(.pliTouch(7, spread: 5)) } } }
                // La largeur se dit en dernier : enveloppée, macOS ne la lit plus.
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxX } action: { app.sideEnd = $0 }
                .navigationSplitViewColumnWidth(min: 206, ideal: 230, max: 310)
        } content: {
            Group { if box.isHome { Color.clear.navigationTitle(app.showsDrawer || box.openKey != nil ? "" : "Aujourd’hui") } else { ConversationList(box: box) } }
                .background { ListFold(isFolded: box.isHome) }
                .toolbar { if !app.hasSidebar, !box.isHome { ToolbarItem(placement: .navigation) { sidebarButton } } }
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxX } action: { app.listEnd = $0 }
                .navigationSplitViewColumnWidth(min: 310, ideal: 340, max: 480)
        } detail: { Group { if box.isHome { home } else { chat } }.frame(minWidth: 320) }
            .overlay(alignment: .leading) { if app.hasSidebar { Seam(box: box) } }
            .overlay(alignment: .leading) { if !box.isHome { Seam(box: box, afterList: true) } }
    }

    /// L'accueil occupe tout ce que la barre latérale laisse. Une discussion ouverte de là glisse par-dessus, et s'y referme.
    private var home: some View {
        ZStack {
            if box.openKey == nil {
                HomeView(box: box).navigationTitle(app.showsDrawer ? "" : "Aujourd’hui")
                    .toolbar {
                        if !app.hasSidebar { ToolbarItem(placement: .navigation) { sidebarButton } }
                        ToolbarItem(placement: .primaryAction) { Button("Rechercher", systemImage: "magnifyingglass") { app.search() }.tip("Rechercher partout (/)").disabled(app.isCovered).toolCapsule(isAlone: true) }
                    }
            } else { alone(leave: "Revenir à l’accueil (Échap)", "chevron.left") { box.close() } }
        }.slides(at: box.openKey == nil ? "accueil" : "discussion", place: box.openKey == nil ? 0 : 1)
    }

    /// Une seule colonne : la liste, ou la discussion ouverte avec de quoi revenir.
    @ViewBuilder private var single: some View {
        if box.isHome { home } else if !box.showsOne {
            GeometryReader { area in
                VStack(spacing: 0) {
                    ConversationList(box: box)
                    if box.selection.count > 1 || box.pickedDrafts.count > 1 { SelectionBar(box: box) }
                }.overlay(alignment: .top) { filters(area.size.height) }
            }.toolbar { ToolbarItem(placement: .navigation) { sidebarButton } }
        } else if box.openDraft != nil {
            // Le clavier est au texte : les lettres de la liste n'ont rien à y faire.
            chat.navigationTitle("").toolbar { ToolbarItem(placement: .navigation) { exit("Revenir à la liste", "chevron.left") { box.close() } } }
        } else { alone(leave: "Revenir à la liste", "chevron.left") { box.close() } }
    }
    private func exit(_ title: String, _ symbol: String, _ leave: @escaping @MainActor () -> Void) -> some View {
        Button(action: leave) { Image(systemName: symbol) }.tip(title).accessibilityLabel(title).disabled(app.isCovered).toolCapsule(isAlone: true)
    }

    /// La discussion occupe toute la fenêtre, avec les touches de la liste et de quoi en sortir.
    private func alone(leave title: String, _ symbol: String, _ leave: @escaping @MainActor () -> Void) -> some View {
        chat.holdsKeys($reading)
            .modifier(DiscussionKeys(box: box, detail: true))
            // Une carte refermée rend le clavier à la discussion. Une réponse partie aussi : son champ s'en va avec elle.
            .task(id: "\(app.isCovered) \(box.openKey ?? "")") {
                // J ou K peuvent avoir ouvert la discussion pendant le traitement d'une
                // touche par le tableau. Attendre qu'il ait rendu le clavier, comme une carte qui s'efface.
                await Task.yield()
                for _ in 0..<12 where !Task.isCancelled && !app.isCovered {
                    if !(NSApp.keyWindow?.firstResponder is NSText) { return reading = true }
                    try? await Task.sleep(for: .milliseconds(30))
                }
            }
            .onChange(of: app.focusList) { reading = true }
            .navigationTitle("").toolbar { ToolbarItem(placement: .navigation) { exit(title, symbol, leave) } }
    }

    /// « Faire le tri » : ni liste ni dossiers, seulement celle dont on s'occupe.
    private func sort(_ sorting: Sorting) -> some View {
        ZStack {
            if sorting.at == nil { SortEnd(box: box, sorting: sorting) }
            else {
                VStack(spacing: 0) {
                    // Seule la discussion glisse : les boutons restent sous la main.
                    alone(leave: "Quitter le tri (Échap)", "xmark") { box.stopSorting() }.slides(at: sorting.at ?? "", place: sorting.place)
                    if sorting.sprint?.isOver == true { SprintOver(box: box).disabled(app.isCovered) }
                    SortBar(box: box, sorting: sorting).disabled(app.isCovered)
                }
            }
        }.slides(at: sorting.at == nil ? "fin" : "tri", place: sorting.place)
    }

    private var chat: some View {
        GeometryReader { area in
            let panel = box.openKey == nil ? nil : app.panel
            // Fenêtre étroite : le volet passe par-dessus la discussion au lieu de l'écraser.
            let beside = area.size.width >= 600, inset = panel != nil && beside ? SideView.column : 0
            // Il en laisse voir un morceau sous un voile, ou prend toute la colonne plutôt que d'y laisser une bande illisible.
            let wide = beside || area.size.width >= SideView.width + 180 ? SideView.width : area.size.width
            // Les messages prennent leur largeur d'un coup, une seule fois : l'ancienne image s'efface pendant que le volet entre.
            detail(inset).behind(panel != nil && !beside || filtering).padding(.trailing, inset).melts(at: app.panel == nil ? "seule" : "volet")
                .background {
                    if panel != nil, let key = box.openKey { Backdrop.Shared(seed: key) }
                    if app.session.isPresentation, !box.isHome, !app.isSingle {
                        DemoPreviews(box: box, width: Bubble.mailWidth(ChatView.room(for: area.size.width)))
                            .environment(mailPages)
                    }
                }
                .onChange(of: area.size.width >= 680, initial: true) { app.fitsSide = $1 }
                .overlay(alignment: .trailing) {
                    ZStack(alignment: .trailing) {
                        if panel != nil, !beside {
                            Color.black.opacity(0.4).ignoresSafeArea().contentShape(.rect).onTapGesture { app.closePanel() }.accessibilityHidden(true).transition(.opacity)
                        }
                        if let panel {
                            SideView(box: box, panel: panel, covers: !beside).frame(width: wide).overlay(alignment: .leading) { if !beside { Theme.border.frame(width: 1).ignoresSafeArea() } }
                                .afloat(beside, trailing: 8)
                                .background { if !beside { Theme.background.shadow(color: .black.opacity(0.22), radius: 16).ignoresSafeArea() } }
                                .transition(still ? .opacity : .move(edge: .trailing))
                        }
                    }.animation(.snappy(duration: still ? 0.12 : 0.26), value: app.panel == nil)
                        .goesBack(panel != nil && !beside) { app.closePanel() }
                }
                .overlay(alignment: .topLeading) { if room != .one, box.sorting == nil, !box.isHome { filters(area.size.height) } }
        }
    }

    /// À côté de la liste, jamais dessus : on la voit changer pendant qu'on choisit. En une colonne, la place manque.
    private func filters(_ height: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            if app.showsFilters, box.canFilter { FilterPanel(box: box).frame(maxHeight: min(640, height - 24)).covers($filtering).padding(12).transition(.opacity) }
        }.animation(.easeOut(duration: 0.14), value: app.showsFilters)
    }

    private var drawer: some View {
        ZStack(alignment: .leading) {
            if app.showsDrawer { Drawer(box: box) { app.showsDrawer = false } }
        }.animation(.easeOut(duration: 0.16), value: app.showsDrawer)
    }

    private var sidebarButton: some View {
        let title = (room == .three ? app.hasSidebar : app.showsDrawer) ? "Masquer la barre latérale" : "Afficher la barre latérale"
        let onInk = app.showsDrawer || app.hasSidebar
        return Button { app.toggleSidebar() } label: { Image(systemName: "sidebar.left").foregroundStyle(onInk ? Theme.Side.of(scheme).text : Theme.foreground) }.tip("\(title) (⌃⌘S)").accessibilityLabel(title)
    }

    /// La liste est vide et le dit déjà : proposer d'ouvrir quelque chose n'aurait pas de sens.
    private var hasNothing: Bool {
        if box.isTodoList { return box.openTodos.isEmpty && box.doneTodos.isEmpty }
        if box.isDraftList { return box.shownDrafts.isEmpty && box.draftsStatus == .ready }
        return box.shown.isEmpty && box.status == .ready && !box.isDirectory
    }

    @ViewBuilder private func detail(_ inset: CGFloat) -> some View {
        if let key = box.openKey {
            ChatPane(box: box, key: key, inset: inset).environment(mailPages)
        } else if let draft = box.openDraft {
            DraftPane(box: box, open: draft).id(draft.id)
        } else if !box.isSearching, box.view == Folder.inbox.rawValue, box.shelf == .people, box.selection.isEmpty {
            Priorities(box: box)
        } else {
            ZStack {
                Backdrop.Shared(seed: box.ground)
                if !hasNothing { Group {
                    if box.selection.count > 1 || box.pickedDrafts.count > 1 {
                        SelectionCard(box: box)
                    } else if box.isDraftList {
                        EmptyState(title: "Choisis un brouillon", text: "Il s’ouvre ici, là où tu l’as laissé. ⌘A les sélectionne tous.", seed: "pli")
                    } else if box.isTodoList, let todo = box.todos.first(where: { $0.id == box.pickedTodo }), todo.isFree {
                        FreeTodo(box: box, todo: todo)
                    } else if box.isTodoList {
                        EmptyState(title: "Choisis une tâche", text: "L’e-mail qui la demande s’ouvre ici, au bon message.", seed: "pli")
                    } else if box.isDirectory {
                        EmptyState(title: "Choisis un contact", text: "Tous vos échanges s’affichent ici, même ceux que tu as archivés.", seed: "pli")
                    } else {
                        EmptyState(title: "Ouvre une discussion", text: "Ou laisse les mains sur le clavier :", seed: "pli") {
                            VStack(spacing: 6) {
                                hint("Passer d’une discussion à l’autre", "↑ ↓") { box.step(1) }
                                hint("Écrire un message", "N") { app.compose() }
                                hint("Rechercher", "/") { app.search() }
                                hint("Voir tous les raccourcis", "?") { app.showsShortcuts = true }
                            }.frame(width: 270).padding(.top, 14)
                        }
                    }
                }.background(Theme.background, in: .rect(cornerRadius: 22, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.border) } }
            }
            .ignoresSafeArea()
        }
    }
}

/// macOS trace un trait entre les colonnes : le fond passe par-dessus, et la barre latérale et la liste flottent vraiment.
private struct Seam: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var afterList = false
    var body: some View {
        Backdrop.Shared(seed: box.ground, isMisty: box.isHome && box.openKey == nil)
            .frame(width: 1).offset(x: afterList ? app.listEnd : app.sideEnd).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// La barre latérale par-dessus la liste. Un clic à côté, Échap ou un dossier choisi la referme.
private struct Drawer: View {
    @Environment(\.accessibilityReduceMotion) private var still
    var box: Mailbox
    var close: () -> Void
    @State private var guardian = ModalGuard()
    var body: some View {
        ZStack(alignment: .leading) {
            Color.black.opacity(0.4).ignoresSafeArea().contentShape(.rect).onTapGesture(perform: close).accessibilityHidden(true).transition(.opacity)
            Sidebar(box: box, isDrawer: true).frame(width: 246)
                .background { Color.clear.overlay { ModalFrame(guardian: guardian) }.ignoresSafeArea() }
                .transition(still ? .opacity : .move(edge: .leading))
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Barre latérale").accessibilityAddTraits(.isModal).accessibilityAction(.escape, close)
        .onAppear { guardian.start(close) }
        .goesBack { close() }
        .onDisappear { guardian.stop() }
    }
}

/// Même dans la plus petite fenêtre, on garde les lignes sous les yeux pour ajuster la sélection.
private struct SelectionBar: View {
    @Environment(AppModel.self) private var app
    let box: Mailbox

    var body: some View {
        let rows = box.selected, drafts = box.pickedRows
        HStack(spacing: 10) {
            IconButton(title: "Désélectionner tout (Échap)", symbol: "xmark", size: 24) { box.close() }
            Text(drafts.isEmpty ? "\(rows.count) discussions" : "\(app.reach.drafts(in: box).count) brouillons").font(.pli(13, 600)).monospacedDigit().fixedSize()
            ReachLine(box: box, short: true)
            Spacer(minLength: 4)
            Group {
                if !drafts.isEmpty { Button("Supprimer…", systemImage: "trash") { app.askDiscard(drafts) }.buttonStyle(.pli).tip("Supprimer la sélection (⌫)") }
                else if !box.isElsewhere, rows.contains(where: { box.scope($0).contains(where: \.inInbox) }) {
                    Button { app.dismiss(rows, .archive) } label: {
                        HStack(spacing: 7) {
                            Label("Archiver", systemImage: "archivebox")
                            KeyHint("E")
                        }
                    }.buttonStyle(.pli).tip("Archiver la sélection (E)")
                }
                if drafts.isEmpty {
                    Menu { EntryList(groups: app.entries(rows)) } label: { Image(systemName: "ellipsis.circle").font(.system(size: 17)).frame(width: 28, height: 28).contentShape(.rect) }
                        .menuIndicator(.hidden).menuStyle(.button).buttonStyle(.pliTouch(14)).fixedSize().tip("Autres actions").accessibilityLabel("Autres actions")
                }
            }.disabled(app.reach.isReading)
        }
        .padding(.horizontal, 14).frame(height: 54).background(Theme.background)
        .overlay(alignment: .top) { Divider() }
    }
}

/// Plusieurs discussions choisies dans la liste : ce qu'on peut en faire d'un coup.
private struct SelectionCard: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var body: some View {
        let list = box.selected, drafts = box.pickedRows
        let groups = drafts.isEmpty ? app.entries(list) : app.entries(drafts)
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Text(drafts.isEmpty ? "\(list.count) discussions sélectionnées" : "\(app.reach.drafts(in: box).count) brouillons sélectionnés").font(.pli(17, 700)).monospacedDigit().accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                CloseButton(title: "Désélectionner tout") { box.close() }
            }
            .padding(.leading, 10)
            ReachLine(box: box).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 10)
            VStack(spacing: 6) {
                ForEach(groups.indices, id: \.self) { i in
                    if i > 0 { Theme.border.frame(height: 1).padding(.horizontal, 10) }
                    VStack(spacing: 0) { ForEach(groups[i]) { SelectionAction(entry: $0) } }
                }
            }.padding(.top, 6).disabled(app.reach.isReading)
        }.padding(14).frame(width: 350)
    }
}

private struct SelectionAction: View {
    var entry: Entry
    @Environment(\.isEnabled) private var enabled
    @State private var over = false
    var body: some View {
        Button(role: entry.destructive ? .destructive : nil, action: entry.run) {
            HStack(spacing: 10) {
                Image(systemName: entry.symbol).font(.system(size: 13)).frame(width: 20)
                Text(entry.title).font(.pli(13, 550)).lineLimit(1)
                Spacer(minLength: 8)
                if let key = entry.shortcut { KeyHint(key) }
            }
            .foregroundStyle(entry.destructive ? Theme.destructive : Theme.foreground)
            .padding(.horizontal, 10).frame(height: 34)
            .background(over && enabled ? Theme.fill : .clear, in: .rect(cornerRadius: 9, style: .continuous)).opacity(enabled ? 1 : Theme.off).contentShape(.rect)
        }.buttonStyle(.plain).contentShape(.focusEffect, .rect(cornerRadius: 9)).pointed { over = $0 }.accessibilityLabel(entry.title)
            .tip(entry.shortcut.map { "\(entry.title) (\($0))" } ?? entry.title)
    }
}

/// Message bref, avec de quoi revenir en arrière. Il se pose là où l'on ne lit pas : au pied de la liste quand elle est à l'écran.
struct NoticeBar: View {
    /// Sur une ligne, comme presque toujours.
    static let height: CGFloat = 40
    @Environment(\.accessibilityReduceMotion) private var still
    var box: Mailbox
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(spacing: 8) {
            if box.isSlowed {
                Text("Gmail demande une petite pause. La suite arrive toute seule.").fixedSize(horizontal: false, vertical: true).padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Theme.bubble, in: shape).overlay { shape.strokeBorder(Theme.border) }.bubbleShadow()
                    .onAppear { announce("Gmail demande une petite pause.") }
            }
            if let notice = box.notice {
                HStack(spacing: 12) {
                    if notice.isError { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.white.opacity(0.85)).accessibilityLabel("Erreur") }
                    Text(notice.text).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    if let action = notice.action { Button(action) { box.runNoticeAction() }.buttonStyle(.pliWord).font(.pli(13, 700)).foregroundStyle(Theme.signal).fixedSize() }
                }
                .foregroundStyle(.white).environment(\.colorScheme, .dark).padding(.horizontal, 16).padding(.vertical, 10).frame(minHeight: Self.height)
                .background(Theme.deep, in: shape).overlay { shape.strokeBorder(.white.opacity(0.14)) }
                .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
                .transition(still ? .opacity : .move(edge: .bottom).combined(with: .opacity)).id(notice.id)
                .onAppear {
                    // La sélection bouge au même moment : sans priorité, VoiceOver ne finirait pas la phrase.
                    announce((notice.isError ? "Erreur. " : "") + notice.text + (notice.action.map { ". Bouton \($0)." } ?? ""))
                }
            }
        }
        .font(.pli(13, 500)).frame(maxWidth: 460).padding(.horizontal, 12).animation(.snappy(duration: 0.2), value: box.notice?.id)
    }
}
