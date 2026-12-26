import PliKit
import SwiftUI
import UniformTypeIdentifiers

struct ComposeWindow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var id: UUID?
    /// Gardé ici : la fenêtre se referme avec un message qu'on vient de retirer de la boîte.
    @State private var model: ComposeModel?

    var body: some View {
        Group {
            if let model { ComposeForm(model: model) } else { Color.clear }
        }
        .frame(minWidth: 460, minHeight: 360).toolbarBackground(.hidden, for: .windowToolbar).background { Theme.background.ignoresSafeArea() }.font(.pli(13)).foregroundStyle(Theme.foreground)
        .onAppear {
            model = id.flatMap { app.box?.composers[$0] }
            // Fenêtre rouverte par le système après un redémarrage : son message est déjà dans les brouillons.
            if model == nil { dismiss() }
        }
        .onDisappear { if let model, !model.isDone { Task { await model.close() } } }
        .onChange(of: model?.isDone) { _, done in if done == true { dismiss() } }
    }
}

private struct ComposeForm: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: ComposeModel
    @State private var copies = false
    @State private var field: WritingField.Field?
    @State private var formats: Set<Format> = []
    @State private var scrolled = false
    @State private var dropping = false
    @State private var focus = 0
    @FocusState private var onSubject: Bool

    var body: some View {
        let contacts = model.box?.contacts ?? []
        VStack(spacing: 0) {
            line("À", rank: 3) {
                RecipientField(list: $model.to, typed: $model.typedTo, contacts: contacts, label: "Destinataires", startsFocused: model.to.isEmpty)
                if !copies { Button("Cc / Cci") { copies = true }.buttonStyle(.plain).foregroundStyle(Theme.muted).font(.pli(12, 500)).frame(height: 24).padding(.horizontal, 6).contentShape(.rect).padding(.trailing, -6).help("Ajouter des personnes en copie") }
            }
            if copies {
                line("Cc", rank: 2) { RecipientField(list: $model.cc, typed: $model.typedCc, contacts: contacts, label: "Copie") }
                line("Cci", rank: 1) { RecipientField(list: $model.bcc, typed: $model.typedBcc, contacts: contacts, label: "Copie cachée") }
            }
            TextField("", text: $model.subject).textFieldStyle(.plain).font(.pli(17, 700)).focused($onSubject)
                .prompt("Objet", when: model.subject.isEmpty).font(.pli(17, 700)).accessibilityLabel("Objet")
                .onSubmit { focus += 1 }.padding(.horizontal, margin).padding(.top, 16).padding(.bottom, 6)
            if let error = model.error { Label(error, systemImage: "exclamationmark.circle").font(.pli(12.5, 500)).foregroundStyle(Theme.destructive).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, margin).padding(.top, 3).padding(.bottom, 6) }
            WritingField(text: $model.text, placeholder: "Écris ton message", size: Look.shared.textSize, inset: NSSize(width: margin, height: 8), focus: focus, label: "Message", tail: tail) { add($0) } onSend: { send() } onReady: { ready in Task { field = ready; if !model.to.isEmpty { focus += 1 } } } onFormats: { formats = $0 } onScrolled: { scrolled = $0 }
                // Le texte qui défile s'arrête à un filet, au lieu de buter contre l'objet.
                .overlay(alignment: .top) { Theme.border.frame(height: 1).opacity(scrolled ? 1 : 0) }
            if !model.kept.isEmpty || !model.files.isEmpty { chips }
            HStack(spacing: 2) {
                FormatBar(active: formats) { field?.perform($0) }
                Theme.border.frame(width: 1, height: 16).padding(.horizontal, 6)
                IconButton(title: "Joindre des fichiers", symbol: "paperclip", size: 30) { Task { let (files, problem) = await LocalFile.choose(); model.add(files); if let problem { model.error = problem } } }
                EmojiButton(size: 30) { field }
                Spacer(minLength: 8)
                IconButton(title: "Supprimer ce message", symbol: "trash", size: 30) { model.discard() }.padding(.trailing, 6)
                Button(action: send) {
                    Label(model.isBusy ? "Envoi…" : "Envoyer", systemImage: "paperplane.fill").font(.pli(13, 700)).padding(.horizontal, 16).frame(height: 32)
                        .foregroundStyle(model.isBlank ? Theme.muted : Theme.onSignal).background(model.isBlank ? Theme.fill : Theme.signal, in: .capsule).contentShape(.capsule)
                }.buttonStyle(.plain).disabled(model.isBusy || model.isBlank).keyboardShortcut(.return, modifiers: .command).help("Envoyer (⌘↩)").fixedSize()
            }.padding(.leading, 12).padding(.trailing, 14).padding(.vertical, 10).overlay(alignment: .top) { Theme.border.frame(height: 1) }
        }
        .navigationTitle(model.title)
        .onAppear { copies = model.hasCopies }
        .task { await model.loadSignature() }
        .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    let files = LocalFile.read([url])
                    Task { @MainActor in add(files) }
                }
            }
            return true
        }
        .overlay { if dropping { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.primary, style: StrokeStyle(lineWidth: 2, dash: [7, 5])).padding(6).allowsHitTesting(false) } }
    }

    private func add(_ files: [LocalFile]) { if files.isEmpty { model.error = LocalFile.refused } else { model.add(files) } }
    private func send() { Task { if await model.send(), app.box?.openKey != nil, !app.isCovered { app.showMain() } } }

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
