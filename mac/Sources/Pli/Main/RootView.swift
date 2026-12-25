import PliKit
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.controlActiveState) private var activity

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
        .frame(minWidth: 780, minHeight: 480)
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
        .overlay { cards }
    }
}

extension RootView {
    /// Tout ce qui s'ouvre par-dessus la fenêtre, une carte à la fois.
    private var cards: some View {
        ZStack {
            if let box = app.box {
                if let message = app.reading { Modal(title: "E-mail") { app.reading = nil } content: { FullEmail(box: box, message: message) { app.reading = nil } }.id(message.id) }
                if let request = app.labelling { Modal(title: "Libellés") { app.labelling = nil } content: { LabelPicker(threads: request.threads) { app.labelling = nil } }.id(request.id) }
                if let request = app.ruling { Modal(title: "Nouvelle règle") { app.ruling = nil } content: { RuleCard(box: box, request: request) { app.ruling = nil } }.id(request.id) }
                if let request = app.viewing { Modal(title: request.isNew ? "Nouvelle vue" : "Modifier la vue") { app.viewing = nil } content: { ViewCard(box: box, request: request) { app.viewing = nil } }.id(request.id) }
                if app.showsShortcuts { Modal(title: "Raccourcis clavier") { app.showsShortcuts = false } content: { ShortcutsView { app.showsShortcuts = false } } }
            }
        }.animation(.easeOut(duration: 0.14), value: [app.reading?.id, app.labelling?.id.uuidString, app.ruling?.id.uuidString, app.viewing?.id.uuidString, app.showsShortcuts ? "?" : nil])
    }
}

struct MailboxView: View {
    @Environment(AppModel.self) private var app
    @Bindable var box: Mailbox
    @AppStorage("showsSidebar") private var showsSidebar = true
    @State private var columns = UserDefaults.standard.object(forKey: "showsSidebar") as? Bool == false ? NavigationSplitViewVisibility.doubleColumn : .all
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            Sidebar(box: box)
                .toolbar(removing: .sidebarToggle)
                .toolbar { if showsSidebar { ToolbarItem { sidebarButton.buttonStyle(.plain).foregroundStyle(Theme.Side.of(scheme).text) } } }
                .navigationSplitViewColumnWidth(min: 190, ideal: 216, max: 300)
        } content: {
            ConversationList(box: box)
                .toolbar { if !showsSidebar { ToolbarItem(placement: .navigation) { sidebarButton } } }
                .navigationSplitViewColumnWidth(min: 270, ideal: 330, max: 460)
        } detail: {
            GeometryReader { area in
                let open = app.showsInfo && box.openKey != nil
                // Fenêtre étroite : le volet passe par-dessus la discussion au lieu de l'écraser.
                let beside = area.size.width >= 600
                detail.padding(.trailing, open && beside ? InfoPanel.width : 0)
                    .overlay(alignment: .trailing) {
                        if open {
                            InfoPanel(box: box).frame(width: InfoPanel.width).overlay(alignment: .leading) { Theme.border.frame(width: 1).ignoresSafeArea() }
                                .background { Theme.background.shadow(color: .black.opacity(beside ? 0 : 0.22), radius: 16).ignoresSafeArea() }
                        }
                    }
            }.frame(minWidth: 320)
        }
        .toolbarBackground(.hidden, for: .windowToolbar)
        .onChange(of: showsSidebar) { columns = showsSidebar ? .all : .doubleColumn }
        .onChange(of: columns) { showsSidebar = columns != .doubleColumn }
        .overlay(alignment: .bottom) { NoticeBar(box: box) }
    }

    private var sidebarButton: some View {
        let title = showsSidebar ? "Masquer la barre latérale" : "Afficher la barre latérale"
        return Button { showsSidebar.toggle() } label: { Image(systemName: "sidebar.left") }.help("\(title) (⌃⌘S)").accessibilityLabel(title)
    }

    @ViewBuilder private var detail: some View {
        if let key = box.openKey {
            // Une discussion neuve à chaque fois : ni son défilement ni son champ ne passent à la suivante.
            ChatView(box: box, conversationKey: key).id(key)
        } else {
            ZStack {
                Theme.chat
                if Look.shared.density != .zen { Lining(seed: "pli") }
                Group {
                    if box.selection.count > 1 {
                        SelectionCard(box: box)
                    } else if box.view == Folder.draft.rawValue {
                        EmptyState(title: "Reprends un brouillon", text: "Clique sur un brouillon : il se rouvre dans sa fenêtre, là où tu l'as laissé.", seed: "pli")
                    } else {
                        EmptyState(title: "Ouvre une discussion", text: "Flèches haut et bas pour passer d'une discussion à l'autre, N pour écrire, / pour chercher, ? pour tout voir.", seed: "pli")
                    }
                }.background(Theme.background, in: .rect(cornerRadius: 22))
            }
            .ignoresSafeArea()
        }
    }
}

/// Plusieurs discussions choisies dans la liste : ce qu'on peut en faire d'un coup.
private struct SelectionCard: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var body: some View {
        let list = box.selected
        VStack(spacing: 14) {
            Text("\(list.count) discussions sélectionnées").font(.pli(15, 700))
            VStack(alignment: .leading, spacing: 2) {
                ForEach(app.entries(list).joined().map { $0 }) { entry in
                    Button(role: entry.destructive ? .destructive : nil, action: entry.run) {
                        Label(entry.title, systemImage: entry.symbol).frame(maxWidth: .infinity, alignment: .leading)
                    }.controlSize(.large)
                }
            }.fixedSize()
        }.padding(26)
    }
}

/// Message bref en bas de la fenêtre, avec de quoi revenir en arrière.
private struct NoticeBar: View {
    @Environment(\.accessibilityReduceMotion) private var still
    var box: Mailbox
    var body: some View {
        VStack(spacing: 8) {
            if box.isSlowed {
                Text("Gmail demande une petite pause. La suite arrive toute seule.").padding(.horizontal, 14).frame(height: 34).background(Theme.bubble, in: .capsule).bubbleShadow()
            }
            if let notice = box.notice {
                HStack(spacing: 10) {
                    if notice.isError { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.signal) }
                    Text(notice.text).lineLimit(2)
                    if let action = notice.action { Button(action) { box.runNoticeAction() }.buttonStyle(.plain).font(.pli(13, 700)).foregroundStyle(Theme.signal) }
                }
                .foregroundStyle(.white).padding(.horizontal, 16).frame(minHeight: 38)
                .background(Theme.deep, in: .capsule)
                .overlay { Capsule().strokeBorder(.white.opacity(0.14)) }
                .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
                .transition(still ? .opacity : .move(edge: .bottom).combined(with: .opacity)).id(notice.id)
                .onAppear { AccessibilityNotification.Announcement(notice.text).post() }
            }
        }
        .font(.pli(13, 500)).padding(.bottom, 84).animation(.snappy(duration: 0.2), value: box.notice?.id)
    }
}
