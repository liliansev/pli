import PliKit
import SwiftUI

/// Une discussion ouverte : qui en haut, les messages, et la réponse sous le pouce.
struct ChatScreen: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var key: String
    @State private var scroll = ChatScroll()
    @State private var focus = 0
    @State private var isWriting = false

    private var kind: ConversationKind { box.identity?.kind ?? .person }
    private var canWrite: Bool { !box.isElsewhere }
    /// Une newsletter ne se lit pas comme une conversation : le champ ne vient que si on le demande.
    private var showsField: Bool { canWrite && (kind != .channel || isWriting || box.hasReplyText(key) || !box.reply(key).files.isEmpty) }

    var body: some View {
        ChatMessages(box: box, key: key, isOpen: box.openKey == key, scroll: scroll, canWrite: canWrite, write: write).fadesUnderTop(Theme.chat)
            .safeAreaBar(edge: .bottom, spacing: 0) { bottom.chatFloor() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.chat, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    if box.current == nil || box.openKey != key { heading } else { Button { app.panel = .info } label: { heading }.buttonStyle(.press).accessibilityHint("Fichiers, sujets et libellés") }
                }
                if let conversation = box.current, box.openKey == key { ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        // Ce qu'on fait rarement d'une newsletter : répondre, et la quitter. Un seul « … » par écran.
                        if kind == .channel, canWrite { Section {
                            if !showsField { Button("Répondre", systemImage: "arrowshape.turn.up.left") { write() } }
                            if let found = unsubscribe, let leave = found.unsubscribe { Button("Se désabonner…", systemImage: "bell.slash") { app.askLeave(leave, box.identity?.title ?? "ce canal", from: box.sender(of: found.meta)) } }
                        } }
                        ConversationMenu(box: box, conversation: conversation, isOpen: true)
                    } label: { TopIcon("Autres actions", "ellipsis") }
                } }
            }
            .onChange(of: app.focusReply) { write() }
            // « Répondre » touché sur une notification : le clavier s'ouvre quand la discussion est là. Demandé plus tôt, il se perdait : le champ est refait à ce moment-là.
            .onChange(of: app.answering == key && box.openKey == key && box.current != nil, initial: true) { _, now in if now { app.answering = nil; write() } }
            // « Un message n'est pas parti. Voir » : on y est, le message le dit déjà. Si un autre a échoué ailleurs, l'avis parle peut-être de lui.
            .onChange(of: box.openKey == key, initial: true) { _, isOpen in
                guard isOpen, box.notice?.action == "Voir" else { return }
                let failed = box.outbox.filter { $0.failure != nil }
                if !failed.isEmpty, failed.allSatisfy({ $0.key == key }) { box.hideNotice() }
            }
            .onDisappear { app.closed(key) }
    }

    private func write() {
        guard canWrite else { return }
        isWriting = true
        Task { focus += 1 }
    }

    private var heading: some View {
        HStack(spacing: 9) {
            Avatar(kind: kind, people: box.identity?.people ?? [], isService: box.identity?.isService ?? false, size: 34)
            VStack(alignment: .leading, spacing: 0) {
                Text(box.identity?.title ?? "").font(.pli(15, 700))
                if kind == .group { Text("\((box.identity?.people.count ?? 0) + 1) participants").font(.pli(12)).foregroundStyle(Theme.muted) }
            }.lineLimit(1)
        }.padding(.leading, 4).padding(.trailing, 16).frame(height: 44).glassEffect(.overChat.interactive(), in: .capsule).dynamicTypeSize(...DynamicTypeSize.xxLarge).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var bottom: some View {
        VStack(spacing: 0) {
            NoticeBar(box: box).padding(.top, box.notice == nil ? 0 : 8)
            if let conversation = box.current, box.openKey == key {
                if box.isElsewhere { elsewhere(conversation) } else {
                    if box.isOffline { offline }
                    let todos = box.todos(of: conversation)
                    if !todos.isEmpty { TodoStrip(box: box, list: todos) }
                    if showsField {
                        ReplyBar(box: box, key: key, scroll: scroll, focus: focus, onSent: sent,
                                 onArchive: { app.file(conversation, .archive) }, onRest: { isWriting = false })
                    }
                    else { channel(conversation, hasTodo: !todos.isEmpty) }
                }
            } else if showsField { ReplyBar(box: box, key: key, scroll: scroll, focus: focus, onSent: sent) }
        }
    }
    /// Rangée avec sa réponse : on revient à la liste. Sinon, on reste pour voir partir le message.
    private func sent(_ archived: Bool) {
        isWriting = false
        if !archived { scroll.toBottom() } else if app.opened == key { app.opened = nil }
    }

    /// Écrire reste possible : ce qu'on envoie attend sur l'iPhone. Mais il faut y avoir le message auquel on répond.
    private var offline: some View {
        let isHere = box.timeline.last?.message != nil
        return Label(isHere ? "Hors connexion. Ta réponse partira dès que Pli retrouvera le réseau." : "Hors connexion. Tu pourras répondre dès que Pli retrouvera le réseau.", systemImage: "wifi.slash").font(.pli(13)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 10)
    }

    /// Les gestes utiles, à la place du clavier.
    private func channel(_ conversation: Conversation, hasTodo: Bool) -> some View {
        HStack(spacing: 10) {
            if box.canArchive { Button("Archiver", systemImage: "archivebox") { app.file(conversation, .archive) }.buttonStyle(.pli(.chat, wide: true)) }
            if !hasTodo { Button("À faire", systemImage: "checklist") { app.plan(conversation) }.buttonStyle(.pli(.chat, wide: true)) }
        }.padding(.horizontal, 16).padding(.vertical, 10).dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
    private var unsubscribe: Message? {
        let sender = box.identity?.people.first?.email
        return box.timeline.last { $0.message?.unsubscribe != nil && $0.meta.from.email == sender }?.message
    }

    private func elsewhere(_ conversation: Conversation) -> some View {
        HStack(spacing: 10) {
            Button(box.rescueTitle) { let threads = box.scope(conversation); app.opened = nil; box.close(); box.rescue(threads) }.buttonStyle(.pli(.chat, wide: true))
            Button("Supprimer") {
                app.ask("Supprimer définitivement ?", app.session.isPresentation ? "« \(conversation.title) » sera effacé de la démo." : "« \(conversation.title) » sera effacé de Gmail. On ne pourra pas revenir en arrière.", "Supprimer") { let threads = box.scope(conversation); app.opened = nil; box.close(); box.destroy(threads) }
            }.buttonStyle(.pli(.chatDanger, wide: true))
        }.padding(.horizontal, 16).padding(.vertical, 10).dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

extension View {
    /// Le bas d'une discussion. Le texte s'efface avant lui : flou derrière le champ, il se lisait comme un défaut.
    func chatFloor() -> some View {
        background { Theme.chat.mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 26); Color.black } }.padding(.top, -8).ignoresSafeArea().allowsHitTesting(false) }
    }
}

extension Mailbox {
    /// La discussion ouverte est encore dans Inbox : on peut la ranger.
    var canArchive: Bool { current.map { !isElsewhere && scope($0).contains(where: \.inInbox) } == true }
}
