import PliKit
import SwiftUI

/// Signature, absence et règles proviennent d’une même lecture de Gmail. Garder les
/// brouillons en mémoire dans la fenêtre permet de changer d’onglet sans les perdre.
@MainActor @Observable final class MailEdits {
    var signatures: [SignatureDraft]
    var selected: Int
    var vacation: VacationDraft
    let forwards: [String]
    let signatureSave = SaveState()
    let vacationSave = SaveState()

    init(_ settings: MailSettings) {
        signatures = settings.sendAs.map(SignatureDraft.init)
        selected = settings.sendAs.firstIndex { $0.isDefault == true } ?? 0
        vacation = VacationDraft(settings.vacation)
        forwards = settings.forwards
    }
}

@MainActor @Observable final class SaveState {
    private(set) var busy = false
    private(set) var error: String?
    private(set) var done: String?

    func clear() { error = nil; done = nil }

    func run(_ message: String, action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        clear()
        Task {
            defer { busy = false }
            do { try await action(); done = message }
            catch { self.error = explain(error) }
        }
    }
}

private struct SaveControls: View {
    let state: SaveState
    let changed: Bool
    var problem: String?
    let reset: () -> Void
    let save: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if let error = state.error {
                Text(error).font(.pli(12)).foregroundStyle(Theme.destructive)
            } else if let problem {
                Text(problem).font(.pli(12)).foregroundStyle(Theme.destructive)
            } else if let done = state.done, !changed {
                Label(done, systemImage: "checkmark").font(.pli(12.5, 550)).foregroundStyle(Theme.primary)
            }
            Spacer(minLength: 0)
            if state.busy { ProgressView().controlSize(.small) }
            if changed { Button("Rétablir", action: reset).fixedSize() }
            Button("Enregistrer", action: save)
                .buttonStyle(.borderedProminent).keyboardShortcut("s").fixedSize()
                .disabled(!changed || problem != nil)
        }.controlSize(.large).disabled(state.busy)
    }
}

private struct MailText: View {
    let title: String
    let prompt: String
    let height: CGFloat
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        TextEditor(text: $text)
            .focused($focused).focusEffectDisabled().font(.pli(13.5))
            .scrollContentBackground(.hidden).scrollIndicators(.never)
            .frame(height: height).padding(.horizontal, 10).padding(.vertical, 12)
            .background(Theme.background, in: .rect(cornerRadius: 14))
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(prompt).font(.pli(13.5)).foregroundStyle(Theme.muted)
                        .padding(.leading, 15).padding(.top, 12).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .overlay {
                if focused { RoundedRectangle(cornerRadius: 13).strokeBorder(Theme.primary.opacity(0.55), lineWidth: 1.5).padding(1) }
            }
            .accessibilityLabel(title)
    }
}

struct SignatureSettings: View {
    let box: Mailbox
    @Bindable var edits: MailEdits
    @State private var askReplace = false

    var body: some View {
        @Bindable var preferences = box.preferences
        SettingsPage {
            if edits.signatures.indices.contains(edits.selected) {
                editor(edits.signatures[edits.selected])
                    .disabled(edits.signatureSave.busy)
            } else {
                Text("Aucune adresse d’envoi disponible.").settingsHint()
            }
            SettingsGroup {
                SettingsToggle(title: "Signer aussi les réponses", detail: "Pli ajoute déjà ta signature aux nouveaux messages.",
                               isOn: $preferences.signReplies)
            }
        }
    }

    private func editor(_ draft: SignatureDraft) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Signature").settingsHeading()
                Spacer()
                if edits.signatures.count > 1 {
                    Picker("Adresse d’envoi", selection: $edits.selected) {
                        ForEach(edits.signatures.indices, id: \.self) { i in Text(edits.signatures[i].id).tag(i) }
                    }.labelsHidden().frame(maxWidth: 350).onChange(of: edits.selected) { edits.signatureSave.clear() }
                } else {
                    Text(draft.id).font(.pli(12.5)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
                }
            }
            MailText(title: "Signature", prompt: "Écris ta signature…", height: 155, text: $edits.signatures[edits.selected].text)
                .id(draft.id)
                .onChange(of: draft.text) { if !edits.signatureSave.busy && draft.changed { edits.signatureSave.clear() } }
            if draft.formatted {
                Text("Ta signature Gmail est mise en forme. Si tu la modifies ici, elle sera enregistrée en texte simple.").settingsHint()
            }
            SaveControls(state: edits.signatureSave, changed: draft.changed) {
                edits.signatures[edits.selected].reset()
                edits.signatureSave.clear()
            } save: {
                if draft.formatted { askReplace = true } else { save() }
            }
        }
        .alert("Remplacer la signature mise en forme ?", isPresented: $askReplace) {
            Button("Annuler", role: .cancel) {}
            Button("Remplacer", action: save)
        } message: {
            Text("Gmail utilisera le texte saisi ici. Les images, les liens enrichis et la mise en forme de la signature actuelle seront perdus.")
        }
    }

    private func save() {
        let index = edits.selected
        let draft = edits.signatures[index]
        edits.signatureSave.run("Signature enregistrée") {
            try await box.saveSignature(draft.id, draft.html)
            edits.signatures[index].markSaved()
        }
    }
}

struct VacationSettings: View {
    let box: Mailbox
    @Bindable var edits: MailEdits

    var body: some View {
        let draft = edits.vacation
        SettingsPage {
            SettingsGroup {
                SettingsToggle(title: "Réponse automatique", detail: "Gmail répond au plus une fois tous les quatre jours par personne.",
                               isOn: $edits.vacation.reply.enableAutoReply)
                Divider()
                HStack(spacing: 16) {
                    date("Premier jour", use: $edits.vacation.hasStart, date: $edits.vacation.start)
                    Divider().frame(height: 22)
                    date("Dernier jour", use: $edits.vacation.hasEnd, date: $edits.vacation.end)
                }.padding(.vertical, 12)
            }
            VStack(alignment: .leading, spacing: 9) {
                Text("Message d’absence").settingsHeading()
                SubjectField(text: $edits.vacation.reply.responseSubject)
                MailText(title: "Message d’absence", prompt: "Indique quand tu seras de retour…", height: 106,
                         text: $edits.vacation.reply.responseBodyPlainText)
                Toggle("Répondre seulement à mes contacts", isOn: $edits.vacation.reply.restrictToContacts)
                    .toggleStyle(.checkbox).padding(.top, 4)
            }
            SaveControls(state: edits.vacationSave, changed: draft.changed, problem: draft.problem) {
                edits.vacation.reset()
                edits.vacationSave.clear()
            } save: {
                edits.vacationSave.run(draft.reply.enableAutoReply ? "Réponse automatique activée" : "Réponse automatique désactivée") {
                    try await box.save(draft.value)
                    edits.vacation.markSaved()
                }
            }
        }
        .disabled(edits.vacationSave.busy)
        .onChange(of: draft.value) { if !edits.vacationSave.busy && draft.changed { edits.vacationSave.clear() } }
    }

    private func date(_ title: String, use: Binding<Bool>, date: Binding<Date>) -> some View {
        HStack(spacing: 6) {
            Toggle(title, isOn: use).toggleStyle(.checkbox)
            Spacer(minLength: 0)
            DatePicker(title, selection: date, displayedComponents: .date)
                .labelsHidden().datePickerStyle(.field).disabled(!use.wrappedValue)
        }.frame(maxWidth: .infinity)
    }
}

private struct SubjectField: View {
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 14) {
            Text("Objet").font(.pli(13.5, 600))
            TextField("", text: $text)
                .textFieldStyle(.plain).focused($focused).accessibilityLabel("Objet")
                .settingsPrompt("Absence jusqu’à lundi", when: text.isEmpty)
        }.padding(.horizontal, 4).settingsField(focused: focused)
    }
}
