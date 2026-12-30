import PliKit
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack {
            Theme.chat.ignoresSafeArea()
            switch app.session.phase {
            // Au milieu de l'écran entier, comme l'image de lancement : elle ne bouge pas quand l'app prend le relais.
            case .starting: Seal().frame(maxWidth: .infinity, maxHeight: .infinity).ignoresSafeArea().transition(.opacity)
            #if PLI_PRESENTATION
            case .welcome: Seal().task { await app.session.start() }
            #else
            case .welcome(let expired): WelcomeView(expired: expired).transition(.opacity)
            #endif
            case .failed(let text):
                Roomy { VStack(spacing: 20) {
                    Seal()
                    EmptyState(title: "Pli n’a pas pu s’ouvrir", text: text, action: "Réessayer") { Task { await app.session.start() } }
                } }
            case .ready(let box): MainView(box: box).id(ObjectIdentifier(box)).transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: stage)
        .modifier(Dress())
    }
    private var stage: Int { switch app.session.phase { case .starting: 0; case .welcome: 1; case .failed: 2; case .ready: 3 } }
}

#if !PLI_PRESENTATION
struct WelcomeView: View {
    @Environment(AppModel.self) private var app
    var expired: Bool
    @State private var opensDemo = false

    var body: some View {
        let session = app.session
        Roomy { VStack(spacing: 0) {
            Spacer(minLength: 24)
            Seal(width: 112)
            Text("Pli").font(.pliDisplay(34)).padding(.top, 20)
            Text(expired ? "Ta connexion Google a expiré. " + (session.leftBehind.map { "Reconnecte-toi au même compte : cet iPhone garde encore \($0) pour Gmail." } ?? "Reconnecte-toi pour retrouver tes discussions.") : "Tes e-mails Gmail, comme une messagerie. Tu ouvres une personne, pas un fil.")
                .font(.pli(15)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).padding(.top, 8).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 24)
            if let error = session.error { Text(error).font(.pli(14, 500)).foregroundStyle(Theme.destructive).multilineTextAlignment(.center).padding(.bottom, 16).fixedSize(horizontal: false, vertical: true) }
            VStack(spacing: 12) {
                if session.canConnect {
                    Button(session.isConnecting ? "Connexion…" : "Connecter Gmail") { Task { await app.connect() } }.buttonStyle(.pli(.call, wide: true)).disabled(session.isConnecting)
                }
                Button("Essayer la démo") { opensDemo = true; Task { await session.startDemo(); opensDemo = false } }.buttonStyle(.pli(session.canConnect ? .quiet : .call, wide: true)).disabled(opensDemo || session.isConnecting)
            }
            Text(session.canConnect ? "Pli parle directement à Gmail depuis cet iPhone. Rien ne passe par un autre serveur." : "La connexion à Gmail n’est pas branchée dans cette version.")
                .font(.pli(12)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).padding(.top, 16).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 28).padding(.bottom, 16).frame(maxWidth: 460) }
        .onChange(of: session.error) { if let error = session.error { AccessibilityNotification.Announcement(error).post() } }
    }
}
#endif

struct MainView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityVoiceOverEnabled) private var listens
    @Environment(\.accessibilitySwitchControlEnabled) private var switches
    var box: Mailbox

    var body: some View {
        @Bindable var app = app
        Drawer(isOpen: $app.showsSide, canOpen: app.opened == nil && !app.isPicking) { SideBar(box: box) } page: {
            // Deux onglets. Les pages secondaires gardent leur propre pile de lecture.
            TabView(selection: Binding { app.place.tab ?? .inbox } set: { app.place = $0 }) {
                Tab(Place.inbox.title, systemImage: Place.inbox.symbol(), value: Place.inbox) {
                    switch app.place {
                    case .search: Shelfed(place: .search, box: box) { SearchView(box: box) }
                    case .people: Shelfed(place: .people, box: box) { PeopleView(box: box) }
                    default: Shelfed(place: .inbox, box: box) { InboxView(box: box) }
                    }
                }
                Tab(Place.home.title, systemImage: Place.home.symbol(), value: Place.home) {
                    if app.place == .todos { Shelfed(place: .todos, box: box) { TodosView(box: box) } }
                    else { Shelfed(place: .home, box: box) { HomeView(box: box) } }
                }
            }
        }
        .modifier(Desk(box: box, level: .main))
        #if DEBUG && !PLI_PRESENTATION
        .onAppear { AppModel.mark("écran") }
        #endif
        .accessibilityHidden(app.isSorting)
        .fullScreenCover(isPresented: $app.isSorting, onDismiss: { leaveSorting() }) { SortView(box: box).modifier(Desk(box: box, level: .sorting)).modifier(Dress()) }
        .onChange(of: box.openKey) { _, key in app.followed(key) }
        // « Annuler » laisse le temps d'arriver jusqu'à lui.
        .onChange(of: listens || switches, initial: true) { _, isSlow in box.noticePace = isSlow ? 5 : 1 }
        // Une action faite se sent sous le doigt, où qu'on soit ; une erreur autrement.
        .sensoryFeedback(trigger: box.notice?.id) { _, now in now == nil ? nil : box.notice?.isError == true ? .error : .impact(weight: .light) }
    }
    /// La discussion en cours de tri n'est plus à l'écran : restée ouverte, elle lirait toute seule ce qui y arrive.
    private func leaveSorting() {
        box.stopSorting()
        guard app.opened == nil else { return }
        box.close()
        // Le moteur revient à l'accueil au bout du tri : ici, c'est l'onglet qui décide.
        if box.isHome != (app.place == .home) { app.turn() }
    }
}

/// Un onglet et sa discussion ouverte. La barre du bas s'efface pendant qu'on lit : la réponse prend sa place, sous le pouce.
private struct Shelfed<Content: View>: View {
    @Environment(AppModel.self) private var app
    var place: Place
    var box: Mailbox
    @ViewBuilder var content: Content

    var body: some View {
        NavigationStack {
            content.modifier(Footed(box: box, place: place)).navigationDestination(item: Binding { app.place == place ? app.opened.map(Key.init) : nil } set: { app.opened = $0?.id }) { key in
                ChatScreen(box: box, key: key.id).id(key.id).toolbarVisibility(.hidden, for: .tabBar)
            }
        }
    }
    private struct Key: Hashable, Identifiable { var id: String }
}

private struct PanelView: View {
    var box: Mailbox
    var panel: Panel
    /// L'avis d'avant l'ouverture : il attend derrière, au lieu de couvrir la feuille.
    @State private var old: Notice.ID?
    init(box: Mailbox, panel: Panel) { (self.box, self.panel) = (box, panel); _old = State(initialValue: box.notice?.id) }
    var body: some View {
        // Une erreur ou un « Annuler » se dit devant la feuille, pas derrière. Le ménage garde son bouton dégagé.
        page.overlay(alignment: .bottom) { NoticeBar(box: box, hides: old).padding(.bottom, panel == .clutter || panel == .fresh ? 70 : 12) }
    }
    @ViewBuilder private var page: some View {
        switch panel {
        case .filters: FilterSheet(box: box)
        case .clutter: ClutterSheet(box: box)
        case .fresh: FreshSheet(box: box)
        case .info: InfoSheet(box: box)
        case .labels(let list): NavigationStack { LabelPicker(box: box, list: list, isGlass: true).toolbar { CloseItem() } }.presentationDetents([.medium, .large])
        case .rule(let sender): NavigationStack { RuleForm(box: box, draft: RuleDraft(from: sender.email)) }
        }
    }
}

/// La croix d'une feuille, toujours au même coin.
struct CloseItem: ToolbarContent {
    @Environment(\.dismiss) private var dismiss
    var body: some ToolbarContent { ToolbarItem(placement: .topBarTrailing) { Button { dismiss() } label: { TopIcon("Fermer", "xmark") } } }
}

/// Une feuille ou une couverture ne reprend pas tout l'habillage de l'écran d'en dessous.
struct Dress: ViewModifier {
    func body(content: Content) -> some View {
        content.preferredColorScheme(Look.shared.appearance.scheme).tint(Theme.primary).foregroundStyle(Theme.foreground).font(.pli(15))
            // Ce qui défile s'efface sous une barre, au lieu de s'y couper net.
            .scrollEdgeEffectStyle(.soft, for: .all)
    }
}

/// Un formulaire commencé : rien ne le ferme à la place de la personne, ni un geste, ni une notification.
struct Holds: ViewModifier {
    @Environment(AppModel.self) private var app
    var isOn: Bool
    @State private var id = UUID()
    func body(content: Content) -> some View {
        content.interactiveDismissDisabled(isOn).onChange(of: isOn, initial: true) { _, now in app.hold(id, now) }.onDisappear { app.hold(id, false) }
    }
}

/// Ce qui se pose devant : écrire, noter une tâche, lire en grand, confirmer. Le tri est lui-même posé devant tout : il porte les siennes.
struct Desk: ViewModifier {
    enum Level { case main, sorting }
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var level: Level
    private var isTurn: Bool { app.isSorting == (level == .sorting) }

    func body(content: Content) -> some View {
        content
            .background { Color.clear.sheet(item: Binding { isTurn ? app.composing.flatMap { box.composers[$0] } : nil } set: { app.composing = $0?.id }) { ComposeView(box: box, model: $0).modifier(Asks(isTurn: true)).modifier(Dress()) } }
            .background { Color.clear.sheet(item: Binding { isTurn ? app.planning : nil } set: { app.planning = $0 }) { TodoSheet(box: box, request: $0).modifier(Asks(isTurn: true)).modifier(Dress()) } }
            .background { Color.clear.sheet(item: Binding { isTurn ? app.reading : nil } set: { app.reading = $0 }) { FullEmail(box: box, message: $0).modifier(Asks(isTurn: true)).modifier(Dress()) } }
            .background { Color.clear.sheet(isPresented: Binding { isTurn && app.showsSettings } set: { app.showsSettings = $0 }) { SettingsView(box: box).modifier(Asks(isTurn: true)).modifier(Dress()) } }
            .background { Color.clear.sheet(item: Binding { isTurn ? app.panel : nil } set: { app.panel = $0 }) { PanelView(box: box, panel: $0).modifier(Asks(isTurn: true)).modifier(Dress()) } }
            .modifier(Asks(isTurn: isTurn && app.panel == nil && app.reading == nil && !app.showsSettings && app.composing.flatMap { box.composers[$0] } == nil && app.planning == nil))
    }
}

struct Asks: ViewModifier {
    @Environment(AppModel.self) private var app
    var isTurn: Bool
    func body(content: Content) -> some View {
        content.alert(app.question?.title ?? "", isPresented: Binding { isTurn && app.question != nil } set: { if !$0 { app.question = nil } }, presenting: app.question) { question in
            Button(question.action, role: question.destructive ? .destructive : nil, action: question.run)
            Button("Annuler", role: .cancel) {}
        } message: { Text($0.text) }
    }
}
