import PliKit
import SwiftUI
import UniformTypeIdentifiers

struct ComposeWindow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.cover) private var cover
    var id: UUID?
    /// Gardé ici : la fenêtre se referme avec un message qu'on vient de retirer de la boîte.
    @State private var model: ComposeModel?

    var body: some View {
        Group {
            if let model { ComposeForm(model: model).navigationTitle(model.title) } else { Color.clear }
        }
        .frame(minWidth: 460, minHeight: 360).toolbarBackground(.hidden, for: .windowToolbar).background { Theme.background.ignoresSafeArea() }.font(.pli(13)).foregroundStyle(Theme.foreground)
        .onAppear {
            model = id.flatMap { app.box?.composers[$0] }
            // Fenêtre rouverte par le système après un redémarrage : son message est déjà dans les brouillons.
            if model == nil { dismiss() }
        }
        .onDisappear { if let model, !model.isDone { Task { await model.close() } } }
        // Une confirmation de suppression doit avoir fini de se fermer avant sa fenêtre.
        .onChange(of: model?.isDone == true && cover?.isBehind != true) { _, finished in
            if finished { dismiss() }
        }
    }
}

/// Ce qu'on écrit : dans sa fenêtre, ou à droite de la liste des brouillons.
struct ComposeForm: View {
    /// À côté d'une liste, le clavier reste à elle tant qu'on n'a pas demandé à écrire.
    struct Beside {
        /// On a demandé à écrire avant même que le texte soit là.
        var writes = false
        /// Montré le temps qu'il s'enregistre : rien ne s'y tape encore.
        var waits = false
        var delete: () -> Void
        /// Échap, ou un message parti : le clavier revient à la liste.
        var leave: () -> Void
    }
    @Environment(AppModel.self) private var app
    @Environment(\.cover) private var cover
    @Environment(\.controlActiveState) private var activity
    @Bindable var model: ComposeModel
    var beside: Beside?
    @State private var copies = false
    @State private var copyFocus = 0
    @State private var blindFocus = 0
    @State private var asksDiscard = false
    @State private var field: WritingField.Field?
    @State private var formats: Set<Format> = []
    @State private var scrolled = false
    @State private var dropping = false
    @State private var picksDay = false
    @State private var focus = 0
    @State private var peopleFocus = 0
    /// Le champ d'adresses où l'on tape.
    @State private var onPeople: String?
    @FocusState private var onSubject: Bool

    private var takesKeys: Bool { beside?.writes ?? true }
    private var waits: Bool { beside?.waits == true }
    /// À côté de la liste, ⌘↩ n'envoie que ce qu'on est en train d'écrire. Le texte, lui, répond déjà seul à cette touche.
    private var canSendByKey: Bool { beside == nil || onSubject || onPeople != nil }
    private func track(_ name: String) -> (Bool) -> Void { { on in if on { onPeople = name } else if onPeople == name { onPeople = nil } } }

    var body: some View {
        let contacts = model.box?.contacts ?? [], answers = model.answered != nil, follows = model.canFollow && model.follow != nil
        VStack(spacing: 0) {
            line("À", rank: 3) {
                RecipientField(list: $model.to, typed: $model.typedTo, contacts: contacts, label: "Destinataires", startsFocused: takesKeys && model.to.isEmpty, focus: peopleFocus, onFocus: track("À"), onEscape: leave)
                if !copies { Button("Cc / Cci") { copies = true }.buttonStyle(.pliWord).foregroundStyle(Theme.muted).font(.pli(12, 500)).tip("Ajouter des personnes en copie") }
            }
            if copies {
                line("Cc", rank: 2) { RecipientField(list: $model.cc, typed: $model.typedCc, contacts: contacts, label: "Copie", startsFocused: copyFocus > 0, focus: copyFocus, onFocus: track("Cc"), onEscape: leave) }
                line("Cci", rank: 1) { RecipientField(list: $model.bcc, typed: $model.typedBcc, contacts: contacts, label: "Copie cachée", startsFocused: blindFocus > 0, focus: blindFocus, onFocus: track("Cci"), onEscape: leave) }
            }
            if let mine = model.box?.me.aliases, mine.count > 1 {
                line("De") {
                    PliMenu("Envoyer depuis", selection: $model.sender, isQuiet: true, mine.map { ($0, $0) })
                    Spacer(minLength: 0)
                }
            }
            TextField("", text: $model.subject).textFieldStyle(.plain).font(.pli(17, 700)).focused($onSubject)
                .prompt("Objet", when: model.subject.isEmpty).font(.pli(17, 700)).accessibilityLabel("Objet")
                .onSubmit { focus += 1 }.padding(.horizontal, margin).padding(.top, 16).padding(.bottom, 6)
            if let error = model.error { Label(error, systemImage: "exclamationmark.circle").font(.pli(12.5, 500)).foregroundStyle(Theme.destructive).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, margin).padding(.top, 3).padding(.bottom, 6) }
            WritingField(text: $model.text, placeholder: "Écris ton message", size: Look.shared.textSize, inset: NSSize(width: margin, height: 8), maxLine: 54 * Look.shared.textSize, focus: focus, label: "Message", owner: owner, tail: tail) { add($0) } onSend: { other in send(archiving: other) } onEscape: { leave() } onReady: { ready in Task { field = ready; if takesKeys, !model.to.isEmpty { focus += 1 } } } onFormats: { formats = $0 } onScrolled: { scrolled = $0 }
                // Le texte qui défile s'arrête à un filet, au lieu de buter contre l'objet.
                .overlay(alignment: .top) { Theme.border.frame(height: 1).opacity(scrolled ? 1 : 0) }
            if let box = model.box, !model.text.isEmpty {
                CommitmentHint(box: box, text: model.text, separateWindow: beside == nil).padding(.bottom, 6)
            }
            if !model.kept.isEmpty || !model.files.isEmpty { chips }
            HStack(spacing: 2) {
                FormatBar(active: formats) { field?.perform($0) }
                Theme.border.frame(width: 1, height: 16).padding(.horizontal, 6)
                IconButton(title: "Joindre des fichiers", symbol: "paperclip", size: 30, action: attach)
                if let box = model.box { PhraseMenu(box: box, text: $model.text) }
                if follows, let box = model.box {
                    FollowButton(box: box, date: $model.follow, picks: $picksDay, size: 30, isBare: true)
                } else { EmojiButton(size: 30) { field } }
                Spacer(minLength: 8)
                IconButton(title: "Supprimer ce message", symbol: "trash", size: 30) { if let beside { beside.delete() } else { model.discard() } }.padding(.trailing, 6)
                let ready = !model.isBusy && !model.isBlank
                SendButton(enabled: ready, follows: follows, room: .title, key: "⌘↩") { send(archiving: false) }
                .withOptions(when: answers || model.canFollow) {
                    if answers { Button(follows ? "Envoyer, archiver et suivre" : "Envoyer et archiver") { send(archiving: true) } }
                    if model.canFollow {
                        Button(follows ? "Changer le suivi…" : "Envoyer et suivre…") { picksDay = true }
                        if follows { Button("Ne pas suivre") { model.follow = nil } }
                    }
                }
            }.padding(.leading, 12).padding(.trailing, 14).padding(.vertical, 10).overlay(alignment: .top) { Theme.border.frame(height: 1) }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if beside != nil { app.footing = $0 } }
        }
        .background { SendKeys(isOn: canSendByKey && !waits && !model.isBusy && !model.isBlank && cover?.isBehind != true) { other in send(archiving: other) } }
        .onChange(of: handlesCommands, initial: true) {
            if handlesCommands {
                app.composition = ComposeActions(id: model.id, focus: move, attach: attach, close: leave, discard: { asksDiscard = true })
            } else { releaseCommands() }
        }
        .onDisappear { releaseCommands() }
        .onKeyPress(.escape, phases: .down) { _ in
            guard takesKeys, onPeople == nil, cover?.isBehind != true else { return .ignored }
            leave()
            return .handled
        }
        .confirmationDialog("Supprimer ce brouillon ?", isPresented: $asksDiscard, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { model.discard() }
            Button("Annuler", role: .cancel) {}
        } message: { Text("Pour le reprendre plus tard, ferme simplement la fenêtre avec Échap.") }
        .onChange(of: app.focusReply) { if beside != nil, !waits { write() } }
        .disabled(waits)
        .onAppear { copies = model.hasCopies }
        .task(id: model.from) { await model.loadSignature() }
        .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(5)); model.backUp() } }
        .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
            guard !waits, cover?.isBehind != true else { return false }
            LocalFile.drop(providers, for: owner) { add($0) }
            return true
        }
        .overlay { if dropping, !waits, cover?.isBehind != true { DropVeil() } }
        .announces(model.error)
        .picksFollow(model.box, $picksDay, $model.follow) { focus += 1 }
    }

    private var handlesCommands: Bool {
        beside == nil && activity == .key && cover?.isBehind != true && !picksDay && !asksDiscard && !model.isBusy && !model.isDone
    }
    private func releaseCommands() {
        // Une autre fenêtre peut déjà avoir pris le clavier.
        if app.composition?.id == model.id { app.composition = nil }
    }

    private func move(to destination: ComposeActions.Destination) {
        switch destination {
        case .to: peopleFocus += 1
        case .cc: copies = true; copyFocus += 1
        case .bcc: copies = true; blindFocus += 1
        case .subject: onSubject = true
        case .body: focus += 1
        }
    }

    private func attach() { Task { add(await LocalFile.choose(for: owner)) } }

    /// La fermeture passe par le même enregistrement que le bouton rouge de la fenêtre.
    private func leave() {
        guard !asksDiscard, !picksDay, cover?.isBehind != true else { return }
        if let beside { return beside.leave() }
        // Plusieurs messages peuvent être ouverts. Fermer uniquement la fenêtre qui a le clavier.
        guard let window = NSApp.keyWindow, app.isInComposer, window.attachedSheet == nil,
              NSApp.currentEvent?.type != .keyDown || NSApp.currentEvent?.isARepeat != true else { return }
        window.performClose(nil)
    }

    private var owner: String { model.id.uuidString }
    private func add(_ read: LocalFile.Read) {
        if !read.files.isEmpty { model.add(read.files) }
        if let problem = read.problem { model.error = problem } else if model.error == LocalFile.early { model.error = nil }
    }
    private func send(archiving: Bool) {
        if let early = LocalFile.stillReading(for: owner) { model.error = early; return }
        Task {
            guard await model.send(archiving: archiving) else { return }
            // On écrit peut-être déjà le suivant : le clavier n'est plus à prendre.
            if let beside { if let box = app.box, box.isDraftList, box.pickedDrafts.isEmpty { beside.leave() } } else if app.box?.openKey != nil, !app.isCovered { app.showMain() }
        }
    }
    /// Là où il manque quelque chose : à qui, ou la suite du texte.
    private func write() { if model.to.isEmpty { peopleFocus += 1 } else { focus += 1 } }

    private let margin: CGFloat = 20

    /// Ce que l'e-mail portera sous le texte, là où son destinataire le verra.
    private var tail: AnyView? {
        guard !model.signature.isEmpty || model.below != nil else { return nil }
        return AnyView(VStack(alignment: .leading, spacing: 14) {
            if !model.signature.isEmpty { Text(model.signature).font(.pli(13)).lineSpacing(2).lineLimit(8).foregroundStyle(Theme.muted) }
            if let below = model.below { carried(below) }
        }.frame(maxWidth: .infinity, alignment: .leading))
    }

    /// Les suggestions d'un champ passent par-dessus les lignes du dessous.
    private func line(_ title: String, rank: Double = 0, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(title).font(.pli(12.5)).foregroundStyle(Theme.muted).frame(minWidth: 20, minHeight: 24, alignment: .leading).accessibilityHidden(true)
            content()
        }.padding(.horizontal, margin).padding(.vertical, 7).frame(minHeight: 38).overlay(alignment: .bottom) { Theme.border.frame(height: 1) }.zIndex(rank)
    }
    private func carried(_ below: ComposeModel.Below) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrowshape.turn.up.right").foregroundStyle(Theme.muted)
            VStack(alignment: .leading, spacing: 1) {
                Text(below.who.isEmpty ? "Message précédent" : "Message de \(below.who)").font(.pli(12.5, 600))
                if !below.text.isEmpty { Text(below.text).font(.pli(12)).foregroundStyle(Theme.muted) }
            }.lineLimit(1)
            Spacer()
            if below.files > 0 { Label(plural(below.files, "fichier"), systemImage: "paperclip").font(.pli(12)).foregroundStyle(Theme.muted) }
        }.padding(10).background(Theme.fill, in: .rect(cornerRadius: 10)).font(.pli(13)).foregroundStyle(Theme.foreground)
    }
    private var chips: some View {
        let names = model.kept.map { (id: $0.stableKey, name: $0.name, mime: $0.mime, size: $0.size) } + model.files.map { (id: $0.id.uuidString, name: $0.name, mime: $0.mime, size: $0.data.count) }
        return FileChips(names: names) { id in
            model.kept.removeAll { $0.stableKey == id }
            model.files.removeAll { $0.id.uuidString == id }
        }.padding(.horizontal, margin - 4).padding(.bottom, 10)
    }
}

/// ⌘↩ et ⇧⌘↩, lus sur la touche elle-même : déclarés sur deux boutons voisins, SwiftUI prend parfois l'un pour l'autre.
private struct SendKeys: NSViewRepresentable {
    var isOn: Bool
    /// Vrai avec Maj : envoyer, et rien d'autre.
    var send: (_ other: Bool) -> Void

    final class Catcher: NSView {
        var isOn = false
        var send: (Bool) -> Void = { _ in }
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard isOn, event.keyCode == 36, event.modifierFlags.contains(.command) else { return super.performKeyEquivalent(with: event) }
            if !event.isARepeat { send(event.modifierFlags.contains(.shift)) }
            return true
        }
    }
    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) { (view.isOn, view.send) = (isOn, send) }
}
