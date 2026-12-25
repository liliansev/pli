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
        .frame(minWidth: 460, minHeight: 360).background { Theme.background.ignoresSafeArea() }.font(.pli(13)).foregroundStyle(Theme.foreground)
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
    @State private var field: NSTextView?
    @State private var dropping = false
    @State private var focus = 0
    @FocusState private var onSubject: Bool

    var body: some View {
        let contacts = model.box?.contacts ?? []
        VStack(spacing: 0) {
            line("À", rank: 3) {
                RecipientField(list: $model.to, typed: $model.typedTo, contacts: contacts, label: "Destinataires", startsFocused: model.to.isEmpty)
                if !copies { Button("Cc / Cci") { copies = true }.buttonStyle(.plain).foregroundStyle(Theme.muted).font(.pli(12, 500)).frame(height: 24) }
            }
            if copies {
                line("Cc", rank: 2) { RecipientField(list: $model.cc, typed: $model.typedCc, contacts: contacts, label: "Copie") }
                line("Cci", rank: 1) { RecipientField(list: $model.bcc, typed: $model.typedBcc, contacts: contacts, label: "Copie cachée") }
            }
            line("Objet") { TextField("", text: $model.subject).textFieldStyle(.plain).font(.pli(13.5, 600)).focused($onSubject).frame(height: 24).accessibilityLabel("Objet") }
            if let error = model.error { Label(error, systemImage: "exclamationmark.circle").font(.pli(12.5, 500)).foregroundStyle(Theme.destructive).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.top, 9) }
            WritingField(text: $model.text, placeholder: "Écris ton message", inset: NSSize(width: 18, height: 14), focus: focus, label: "Message") { add($0) } onSend: { send() } onReady: { ready in Task { field = ready; if !model.to.isEmpty { focus += 1 } } }
            if !model.signature.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Signature").font(.pli(11.5, 600))
                    Text(model.signature).font(.pli(12.5)).lineLimit(3)
                }
                .foregroundStyle(Theme.muted).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 10)
                .overlay(alignment: .top) { Theme.border.frame(height: 1) }.padding(.horizontal, 18)
                .accessibilityElement(children: .ignore).accessibilityLabel("Ta signature sera ajoutée : \(model.signature)")
            }
            if let forward = model.forward { transferred(forward) }
            if !model.kept.isEmpty || !model.files.isEmpty { chips }
            HStack(spacing: 4) {
                IconButton(title: "Joindre des fichiers", symbol: "paperclip", size: 32) { Task { model.add(await LocalFile.choose()) } }
                EmojiButton { field }
                IconButton(title: "Supprimer ce message", symbol: "trash", size: 32) { model.discard() }
                Spacer()
                Button(action: send) {
                    Label(model.isBusy ? "Envoi…" : "Envoyer", systemImage: "paperplane.fill").font(.pli(13, 700)).padding(.horizontal, 16).frame(height: 32)
                        .foregroundStyle(model.isBlank ? Theme.muted : Theme.onSignal).background(model.isBlank ? Theme.fill : Theme.signal, in: .capsule).contentShape(.capsule)
                }.buttonStyle(.plain).disabled(model.isBusy || model.isBlank).keyboardShortcut(.return, modifiers: .command).help("Envoyer (⌘↩)")
            }.padding(.horizontal, 12).padding(.vertical, 10).overlay(alignment: .top) { Theme.border.frame(height: 1) }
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
    private func send() { Task { if await model.send(), app.box?.openKey != nil { app.showMain() } } }

    /// Les suggestions d'un champ passent par-dessus les lignes du dessous.
    private func line(_ title: String, rank: Double = 0, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(title).font(.pli(12.5)).foregroundStyle(Theme.muted).frame(width: 40, height: 24, alignment: .leading).accessibilityHidden(true)
            content()
        }.padding(.horizontal, 18).padding(.vertical, 7).frame(minHeight: 38).overlay(alignment: .bottom) { Theme.border.frame(height: 1) }.zIndex(rank)
    }
    private func transferred(_ message: Message) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrowshape.turn.up.right").foregroundStyle(Theme.muted)
            VStack(alignment: .leading, spacing: 1) {
                Text("Message de \(displayName(message.from))").font(.pli(12.5, 600))
                Text(message.snippet.isEmpty ? message.subject : message.snippet).font(.pli(12)).foregroundStyle(Theme.muted)
            }.lineLimit(1)
            Spacer()
            let count = message.attachments.count { !$0.inline }
            if count > 0 { Label(plural(count, "fichier"), systemImage: "paperclip").font(.pli(12)).foregroundStyle(Theme.muted) }
        }.padding(10).background(Theme.fill, in: .rect(cornerRadius: 10)).padding(.horizontal, 14).padding(.bottom, 10)
    }
    private var chips: some View {
        let names = model.kept.map { (id: $0.stableKey, name: $0.name, mime: $0.mime, size: $0.size) } + model.files.map { (id: $0.id.uuidString, name: $0.name, mime: $0.mime, size: $0.data.count) }
        return FileChips(names: names) { id in
            model.kept.removeAll { $0.stableKey == id }
            model.files.removeAll { $0.id.uuidString == id }
        }.padding(.horizontal, 14).padding(.bottom, 10)
    }
}
