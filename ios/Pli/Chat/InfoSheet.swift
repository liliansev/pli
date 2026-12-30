import PliKit
import SwiftUI

/// Ce qu'on sait de la personne : ses fichiers, nos sujets, mes libellés. S'ouvre en touchant son nom.
struct InfoSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    var box: Mailbox

    var body: some View {
        NavigationStack {
            ScrollView {
                if let identity = box.identity {
                    VStack(alignment: .leading, spacing: 0) {
                        head(identity.kind, identity.title, identity.people, identity.isService)
                        if let conversation = box.current, !box.isElsewhere {
                            NavigationLink { FilesList(box: box) { jump($0.thread, $0.file.messageId) } } label: { line("Pièces jointes", "paperclip", value: files) }.buttonStyle(.row)
                            NavigationLink { LabelPicker(box: box, list: [conversation]) } label: { line("Libellés", "tag", value: labels(conversation)) }.buttonStyle(.row)
                            if identity.kind == .person || identity.kind == .channel, let sender = identity.people.first {
                                NavigationLink { RuleForm(box: box, draft: RuleDraft(from: sender.email)) } label: { line("Créer une règle", "arrow.triangle.branch") }.buttonStyle(.row)
                            }
                            if box.preferences.splitsInbox, identity.kind != .group, identity.kind != .me { shelf(conversation) }
                        }
                        if identity.kind == .group { title("\(identity.people.count) personnes et toi"); ForEach(identity.people, id: \.email, content: member) }
                        let threads = Array((box.current?.threads ?? []).reversed())
                        if !threads.isEmpty { title(threads.count > 1 ? "\(threads.count) sujets" : "Sujet"); ForEach(threads, content: topic) }
                    }.padding(.bottom, 24)
                }
            }
            .background(Theme.background).navigationBarTitleDisplayMode(.inline).toolbar { CloseItem() }
        }
        .task(id: box.isOffline) { if !box.isOffline { await box.readPieces() } }
    }
    private func jump(_ thread: String, _ message: String? = nil) { dismiss(); app.jump = .init(thread: thread, message: message) }

    private var files: String {
        let count = box.pieces.shown.count, partial = box.pieces.isKnown ? box.pieces.hasMore : true
        return count == 0 ? box.pieces.isKnown && !partial ? "Aucune" : "" : count > 99 ? "99+" : partial ? "\(count)+" : "\(count)"
    }
    private func labels(_ conversation: Conversation) -> String {
        let own = box.labels.filter { $0.isUser && conversation.labelIds.contains($0.id) }
        return own.isEmpty ? "Aucun" : own.count == 1 ? own[0].shortName : "\(own.count)"
    }

    private func head(_ kind: ConversationKind, _ title: String, _ people: [Address], _ isService: Bool) -> some View {
        VStack(spacing: 6) {
            Avatar(kind: kind, people: people, isService: isService, size: 68)
            Text(title).font(.pliDisplay(20)).multilineTextAlignment(.center).padding(.top, 10).accessibilityAddTraits(.isHeader)
            if kind != .group, let email = people.first?.email, !email.isEmpty {
                Text(verbatim: email).font(.pli(15)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                    .padding(.horizontal, 12).padding(.vertical, 8).contentShape(.rect)
                    .contextMenu { Button("Copier") { copy(email) } }
                    .accessibilityAction(named: "Copier") { copy(email) }
                    .padding(.vertical, -8)
            }
            if !people.isEmpty {
                let actions = Group {
                    Button("Écrire", systemImage: "square.and.pencil") { dismiss(); app.after { app.write(to: people) } }
                    if kind != .group, let one = people.first { Button("Rechercher", systemImage: "magnifyingglass") { app.look(for: one) } }
                }
                ViewThatFits(in: .horizontal) { HStack(spacing: 10) { actions }.fixedSize(); VStack(spacing: 10) { actions } }.buttonStyle(.pli(.soft)).padding(.top, 14)
            }
        }.frame(maxWidth: .infinity).padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 22)
    }
    private func copy(_ email: String) {
        UIPasteboard.general.string = email
        box.say("Adresse copiée")
    }

    private func line(_ text: String, _ symbol: String, value: String = "", isMenu: Bool = false) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(Theme.primary).frame(width: 26).accessibilityHidden(true)
            Text(text).font(.pli(15, 500))
            Spacer(minLength: 8)
            Text(value).font(.pli(15)).monospacedDigit().foregroundStyle(Theme.muted).lineLimit(1)
            Image(systemName: isMenu ? "chevron.up.chevron.down" : "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.muted.opacity(0.7)).frame(width: 14).accessibilityHidden(true)
        }.padding(.horizontal, 20).padding(.vertical, 8).frame(minHeight: 46)
    }
    /// De quel côté d'Inbox arrivent ses messages.
    private func shelf(_ conversation: Conversation) -> some View {
        line("Ranger dans", "tray", value: box.shelf(of: conversation).title, isMenu: true).opensMenu("Ranger dans", value: box.shelf(of: conversation).title, inset: 10) {
            ForEach(box.preferences.inboxShelves, id: \.self) { side in
                Toggle(side.title, isOn: Binding { box.shelf(of: conversation) == side } set: { _ in if box.shelf(of: conversation) != side { dismiss(); box.sort(conversation, side) } })
            }
            if box.hasCustomShelf(conversation) { Divider(); Button("Laisser Pli choisir") { dismiss(); box.sort(conversation, nil) } }
        }
    }

    private func title(_ text: String) -> some View { Text(text).font(.pli(17, 700)).padding(.horizontal, 20).padding(.top, 26).padding(.bottom, 6).accessibilityAddTraits(.isHeader) }
    private func member(_ person: Address) -> some View {
        HStack(spacing: 14) {
            Avatar(kind: .person, people: [person], size: 38)
            VStack(alignment: .leading, spacing: 1) { Text(displayName(person)).font(.pli(15, 600)); Text(person.email).font(.pli(14)).foregroundStyle(Theme.muted) }.lineLimit(1)
            Spacer(minLength: 0)
        }.padding(.horizontal, 20).padding(.vertical, 8).opensMenu("\(displayName(person)), \(person.email)", inset: 10) {
            Button("Écrire", systemImage: "square.and.pencil") { dismiss(); app.after { app.write(to: [person]) } }
            Button("Rechercher ses messages", systemImage: "magnifyingglass") { app.look(for: person) }
            Button("Copier l’adresse") { copy(person.email) }
        }
    }
    private func topic(_ thread: ThreadSummary) -> some View {
        Button { jump(thread.id) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Circle().fill(box.hues[thread.id].map(Theme.name) ?? Theme.muted).frame(width: 11, height: 11).frame(width: 26).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(subjectOf(thread)).font(.pli(15, 550)).lineLimit(2).multilineTextAlignment(.leading)
                    Text([plural(thread.messages.count, "message"), thread.messages.last.map { Dates.list($0.date) }, thread.inInbox || box.isElsewhere ? nil : "archivé"].compactMap { $0 }.joined(separator: " · ")).font(.pli(14)).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 20).padding(.vertical, 9)
        }.buttonStyle(.row).accessibilityHint("Aller à ce sujet dans la discussion")
    }
}

/// Toutes les pièces jointes échangées avec cette personne, mois par mois.
struct FilesList: View {
    private struct Month: Identifiable { var id: String; var photos: [Piece] = []; var files: [Piece] = [] }
    var box: Mailbox
    /// Montre le message qui porte ce fichier.
    var go: (Piece) -> Void
    @State private var text = ""
    @State private var preview: URL?
    @State private var showsAside = false
    /// Le fichier qui arrive.
    @State private var opening: String?

    var body: some View {
        let all = box.pieces.shown, months = months(all.filter(fits))
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(months) { month in
                    Text(month.id).font(.pli(15, 700)).padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 10).accessibilityAddTraits(.isHeader)
                    if !month.photos.isEmpty { grid(month.photos).padding(.horizontal, 20).padding(.bottom, month.files.isEmpty ? 0 : 8) }
                    ForEach(month.files, content: row)
                }
                tail(isEmpty: months.isEmpty, hasAny: !all.isEmpty)
                aside
            }.padding(.bottom, 24)
        }
        .background(Theme.background).navigationTitle("Pièces jointes").navigationBarTitleDisplayMode(.inline).attachmentPreview($preview)
        .modifier(Searching(isOn: all.count >= 8 || !text.isEmpty, text: $text))
        .task(id: box.isOffline) { if !box.isOffline { await box.readPieces() } }
    }
    private struct Searching: ViewModifier {
        var isOn: Bool
        @Binding var text: String
        func body(content: Content) -> some View { if isOn { content.searchable(text: $text, prompt: "Nom du fichier ou sujet") } else { content } }
    }

    private func fits(_ piece: Piece) -> Bool {
        let wanted = text.folded.split(separator: " ")
        guard !wanted.isEmpty else { return true }
        let words = "\(piece.file.title) \(box.subject(of: piece.thread)) \(displayName(piece.from))".folded
        return wanted.allSatisfy(words.contains)
    }
    private func months(_ list: [Piece]) -> [Month] {
        list.reduce(into: []) { months, piece in
            let name = Dates.month(piece.date)
            if months.last?.id != name { months.append(Month(id: name)) }
            if piece.file.isPicture { months[months.count - 1].photos.append(piece) } else { months[months.count - 1].files.append(piece) }
        }
    }

    private func row(_ piece: Piece) -> some View {
        Button { open(piece.file) } label: {
            HStack(spacing: 14) {
                FileBadge(name: piece.file.title, mime: piece.file.mime, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(piece.file.title).font(.pli(15, 550)).truncationMode(.middle)
                    Text([box.mine.contains(piece.from.email) ? "Toi" : box.identity?.kind == .group ? firstName(piece.from) : nil, box.subject(of: piece.thread), Dates.list(piece.date)].compactMap { $0 }.joined(separator: " · ")).font(.pli(14)).foregroundStyle(Theme.muted)
                }.lineLimit(1)
                Spacer(minLength: 0)
                if opening == piece.file.stableKey { ProgressView().accessibilityLabel("Ouverture") }
            }.padding(.horizontal, 20).padding(.vertical, 8)
        }.buttonStyle(.row).contextMenu { actions(piece) }
    }
    @ViewBuilder private func actions(_ piece: Piece) -> some View {
        Button("Voir dans la discussion", systemImage: "bubble.left") { go(piece) }
        if piece.file.isPicture { Button("C’est une image de signature", systemImage: "eye.slash") { box.mark(piece.file, asLogo: true) } }
    }
    private func grid(_ pieces: [Piece], asides: Bool = false) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
            ForEach(pieces) { piece in
                Color.clear.aspectRatio(1, contentMode: .fit).overlay { Picture(box: box, file: piece.file, side: 130) { open(piece.file) } }.clipShape(.rect(cornerRadius: 12, style: .continuous))
                    .contextMenu { if asides { Button("Remettre avec les pièces jointes", systemImage: "photo") { box.mark(piece.file, asLogo: false) } } else { actions(piece) } }
            }
        }
    }
    private func open(_ file: Attachment) {
        guard opening == nil else { return }
        opening = file.stableKey
        Task { do { preview = try await box.open(file) } catch { box.say(explain(error)) }; opening = nil }
    }

    @ViewBuilder private func tail(isEmpty: Bool, hasAny: Bool) -> some View {
        let list = box.pieces
        if let failure = list.failure, !list.isReading { EmptyState(title: "Tout n’a pas pu être lu", text: failure, action: "Réessayer", isOnSheet: true) { Task { await box.readPieces() } }.padding(.top, isEmpty ? 90 : 24) }
        else if box.isOffline { if isEmpty { EmptyState(title: hasAny ? "Rien à ce nom" : "Hors connexion", text: "Pli ne montre ici que ce que cet iPhone a déjà reçu.").padding(.top, 90) } }
        else if list.isReading || !list.isKnown { ReadingProgress().frame(maxWidth: .infinity).padding(.top, isEmpty ? 120 : 24).accessibilityLabel("Recherche des pièces jointes") }
        else if list.hasMore {
            // Une recherche ne lit pas des années de courrier sans qu'on le demande.
            if !text.isEmpty || list.barren >= 4 { Button("Chercher plus loin") { more() }.buttonStyle(.pli(.soft)).frame(maxWidth: .infinity).padding(.top, 24) } else { Color.clear.frame(height: 24).onAppear(perform: more) }
        } else if isEmpty { EmptyState(title: hasAny ? "Rien à ce nom" : "Aucune pièce jointe", text: hasAny ? "Essaie un autre mot." : "Les fichiers et les photos que vous échangez se rangeront ici.").padding(.top, 90) }
    }
    /// Sans attendre la vue : elle disparaît dès que la lecture commence.
    private func more() { Task { await box.readPieces(more: true) } }

    /// Rien ne disparaît sans qu'on puisse aller le voir.
    @ViewBuilder private var aside: some View {
        let hidden = box.pieces.aside
        if !hidden.isEmpty, text.isEmpty {
            Button { withMotion { showsAside.toggle() } } label: {
                HStack(spacing: 8) { Text("Invitations et signatures").font(.pli(15, 600)); Text("\(hidden.count)").font(.pli(15)).monospacedDigit(); Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).rotationEffect(.degrees(showsAside ? 90 : 0)); Spacer() }.foregroundStyle(Theme.muted).padding(.horizontal, 20).frame(minHeight: 48).contentShape(.rect)
            }.buttonStyle(.press).padding(.top, 20).accessibilityValue(showsAside ? "Affichées" : "Masquées")
            if showsAside {
                let logos = hidden.filter(\.file.isPicture)
                if !logos.isEmpty { grid(logos, asides: true).padding(.horizontal, 20) }
                ForEach(hidden.filter { !$0.file.isPicture }, content: row)
            }
        }
    }
}

/// Cocher, décocher ou créer un libellé : chaque geste s'applique tout de suite.
struct LabelPicker: View {
    var box: Mailbox
    var list: [Conversation]
    @State private var changed: [String: Bool] = [:]
    @State private var isNaming = false
    @State private var name = ""
    @State private var busy = false
    /// Seule dans sa feuille, la liste se pose sur son verre. Poussée dans une fiche, elle garde le fond de la fiche.
    var isGlass = false

    var body: some View {
        // Dans une discussion ouverte, un sujet arrivé entre-temps compte aussi.
        let threads = list.flatMap { box.scope($0).isEmpty ? $0.threads : box.scope($0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Rangés comme dans la barre latérale.
                ForEach(box.labelRows(matching: "")) { row in
                    let label = row.label, state = box.coverage(label, threads), on = changed[label.id] ?? state.all
                    Button { toggle(label, threads, !on) } label: {
                        HStack(spacing: 14) {
                            LabelDot(label: label).frame(width: 26)
                            Text(row.title).font(.pli(15, on ? 650 : 500)).lineLimit(2).multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            if on || state.some && changed[label.id] == nil { Image(systemName: on ? "checkmark" : "minus").font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.primary) }
                        }.padding(.leading, 20 + CGFloat(min(row.depth, 6)) * Drag.indent).padding(.trailing, 20).frame(minHeight: 46)
                    }.buttonStyle(.row).accessibilityLabel(label.name).accessibilityValue(on ? "ajouté" : state.some ? "ajouté à certains sujets" : "non ajouté")
                }
                Button { name = ""; isNaming = true } label: { HStack(spacing: 14) { Image(systemName: "plus").font(.system(size: 17, weight: .semibold)).frame(width: 26); Text("Nouveau libellé").font(.pli(15, 600)); Spacer() }.foregroundStyle(Theme.primary).padding(.horizontal, 20).frame(minHeight: 46) }.buttonStyle(.row).disabled(busy)
            }.padding(.vertical, 6)
        }
        .background(isGlass ? .clear : Theme.background).navigationTitle("Libellés").navigationBarTitleDisplayMode(.inline).sensoryFeedback(.selection, trigger: changed)
        // Gmail a refusé : la coche redit ce qui est vrai.
        .onChange(of: box.notice?.id) { if box.notice?.isError == true { changed = [:] } }
        .alert("Nouveau libellé", isPresented: $isNaming) {
            TextField("Nom", text: $name)
            Button("Créer") { create(threads) }.disabled(name.allSatisfy(\.isWhitespace))
            Button("Annuler", role: .cancel) {}
        }
    }
    private func toggle(_ label: MailLabel, _ threads: [ThreadSummary], _ on: Bool) {
        changed[label.id] = on
        box.change(threads: threads, add: on ? [label.id] : [], remove: on ? [] : [label.id])
    }
    private func create(_ threads: [ThreadSummary]) {
        let wanted = name.trimmingCharacters(in: .whitespaces)
        if let old = box.labels.first(where: { $0.isUser && $0.name.localizedCaseInsensitiveCompare(wanted) == .orderedSame }) { return toggle(old, threads, true) }
        busy = true
        Task { do { toggle(try await box.createLabel(wanted), threads, true) } catch { box.say(explain(error)) }; busy = false }
    }
}
