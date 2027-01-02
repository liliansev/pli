import PliKit
import SwiftUI

enum ReplyField: Hashable { case to, cc, bcc, subject, text }

/// L'en-tête du même brouillon. Le champ du message et ses outils restent en place.
struct ReplyHeading: View {
    var box: Mailbox
    @Binding var fields: ReplyHeaders
    @FocusState.Binding var part: ReplyField?
    var hasFiles: Bool
    @State private var copies = false
    @State private var height: CGFloat?

    private var hasCopies: Bool { !fields.cc.isEmpty || !fields.bcc.isEmpty }
    private var sender: String { fields.from ?? box.me.usual ?? box.me.email }

    var body: some View {
        // Priorité au texte et aux boutons. Si le clavier laisse peu de place,
        // seuls les champs défilent, avec la suggestion sous l'adresse en cours.
        ScrollViewReader { reader in
            ScrollView {
                rows.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .containerRelativeFrame(.vertical) { available, _ in
                let count = 2 + (hasCopies ? 2 : 0) + (box.me.aliases.count > 1 ? 1 : 0)
                return min(height ?? CGFloat(count * 42 + 4), max(88, available * (hasFiles ? 0.30 : 0.34)))
            }
            .onChange(of: part) { _, field in
                if let field, field != .text { reader.scrollTo(field) }
            }
            .onChange(of: height) { if let part, part != .text { reader.scrollTo(part) } }
        }
    }

    private var rows: some View {
        VStack(spacing: 0) {
            address("À", $fields.to, .to)
            if copies || hasCopies {
                address("Cc", $fields.cc, .cc)
                address("Cci", $fields.bcc, .bcc)
            }
            if box.me.aliases.count > 1 {
                line("De") {
                    HStack(spacing: 5) {
                        Text(sender).lineLimit(1).truncationMode(.middle)
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    .opensMenu("Envoyer depuis", value: sender) {
                        Picker("Envoyer depuis", selection: Binding { sender } set: { fields.from = $0 }) {
                            ForEach(box.me.aliases, id: \.self) { Text($0).tag($0) }
                        }.pickerStyle(.inline).labelsHidden()
                    }
                }
            }
            line("Objet") {
                TextField("Sans objet", text: $fields.subject).font(.pli(15, 600)).focused($part, equals: .subject)
                    .accessibilityLabel("Objet").submitLabel(.next).onSubmit { part = .text }
                if fields.changesSubject { Text("Nouveau sujet").font(.pli(12, 550)).foregroundStyle(Theme.muted).fixedSize() }
            }.id(ReplyField.subject)
        }
        .font(.pli(15)).foregroundStyle(Theme.foreground)
        .padding(.horizontal, 10).padding(.bottom, 4)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func line(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 8) {
            Text(label).foregroundStyle(Theme.muted).frame(minWidth: 42, alignment: .leading).accessibilityHidden(true)
            content()
        }
        .frame(minHeight: 42)
        .overlay(alignment: .bottom) { Theme.border.frame(height: 0.5) }
    }

    private func address(_ title: String, _ text: Binding<String>, _ field: ReplyField) -> some View {
        VStack(spacing: 0) {
            line(title) {
                TextField("", text: text).accessibilityLabel(title).focused($part, equals: field)
                    .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.next).onSubmit { part = .subject }
                if field == .to && !copies && !hasCopies {
                    Button("Cc / Cci") { copies = true; part = .cc }
                        .buttonStyle(.word).font(.pli(14, 600)).foregroundStyle(Theme.primary).fixedSize()
                }
            }
            if part == field { suggestions(text) }
        }.id(field)
    }

    /// Si on colle plusieurs adresses, la suggestion ne remplace que la dernière.
    @ViewBuilder private func suggestions(_ field: Binding<String>) -> some View {
        let text = field.wrappedValue
        let start = text.lastIndex(where: { ",;\n".contains($0) }).map { text.index(after: $0) } ?? text.startIndex
        let typed = String(text[start...]).trimmingCharacters(in: .whitespaces)
        if !typed.isEmpty && !isEmail(typed) {
            let taken = [fields.to, fields.cc, fields.bcc].flatMap { readTypedAddresses($0).valid.map(\.email) }
            let matches = Mailbox.suggest(box.contacts, typed, except: Set(taken))
            if !matches.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 20) {
                        ForEach(matches, id: \.email) { person in
                            Button {
                                field.wrappedValue = (start == text.startIndex ? "" : String(text[..<start]) + " ") + person.email
                            } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(displayName(person)).font(.pli(14, 600))
                                    Text(person.email).font(.pli(12)).foregroundStyle(Theme.muted)
                                }.frame(minHeight: 46)
                            }.buttonStyle(.press)
                        }
                    }
                }.scrollIndicators(.hidden)
            }
        }
    }
}
