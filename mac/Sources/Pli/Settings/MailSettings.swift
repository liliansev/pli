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

    /// Rien d'écrit ni en route : une nouvelle lecture n'effacerait rien.
    var isUntouched: Bool { !vacation.changed && !signatures.contains(where: \.changed) && !signatureSave.busy && !vacationSave.busy }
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
            } else if changed {
                Text("Modifications pas encore enregistrées").font(.pli(12.5, 550)).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
            if state.busy { ProgressView().controlSize(.small) }
            if changed { Button("Rétablir", action: reset).buttonStyle(.pli).fixedSize() }
            Button("Enregistrer", action: save)
                .buttonStyle(.pliPrimary).keyboardShortcut("s").fixedSize()
                .disabled(!changed || problem != nil)
        }.disabled(state.busy).announces(state.error ?? problem ?? state.done)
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
            .background(Theme.fill, in: .rect(cornerRadius: 14, style: .continuous))
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(prompt).font(.pli(13.5)).foregroundStyle(Theme.muted)
                        .padding(.leading, 15).padding(.top, 12).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(focused ? Theme.primary.opacity(0.6) : Theme.border)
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
                    PliMenu("Adresse d’envoi", selection: $edits.selected, edits.signatures.indices.map { (edits.signatures[$0].id, $0) })
                        .onChange(of: edits.selected) { edits.signatureSave.clear() }
                } else {
                    Text(draft.id).font(.pli(12.5)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
                }
            }
            if draft.canEdit { writing(draft) } else { reading(draft) }
        }
        .alert("Remplacer la signature mise en forme ?", isPresented: $askReplace) {
            Button("Annuler", role: .cancel) {}
            Button("Remplacer", action: save)
        } message: {
            Text("Gmail utilisera le texte saisi ici. Les images, les liens enrichis et la mise en forme de la signature actuelle seront perdus.")
        }
    }

    @ViewBuilder private func writing(_ draft: SignatureDraft) -> some View {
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

    /// Une autre de mes adresses : on montre ce que Gmail ajoutera, et où le changer.
    @ViewBuilder private func reading(_ draft: SignatureDraft) -> some View {
        if !draft.text.isEmpty {
            Text(draft.text).font(.pli(13.5)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }
        Text((draft.text.isEmpty ? "Cette adresse n’a pas de signature. " : "") + "Gmail ne laisse la changer que sur son site.").settingsHint()
        if !Start.isPresentation {
            Link("Ouvrir dans Gmail…", destination: URL(string: "https://mail.google.com/mail/#settings/general")!)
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
    @State private var dates: VacationCalendar?

    var body: some View {
        SettingsPage {
            SettingsGroup {
                SettingsToggle(title: "Réponse automatique", detail: state,
                               isOn: $edits.vacation.reply.enableAutoReply)
                Divider()
                VacationDates(draft: $edits.vacation, editing: $dates)
            }
            if let current = dates {
                // SwiftUI peut encore lire la sélection pendant la fermeture du calendrier.
                VacationMonth(selection: Binding(get: { dates ?? current }, set: { dates = $0 })) { result in
                    if let result { edits.vacation.apply(result) }
                    dates = nil
                }
            } else {
                message
            }
        }
        .disabled(edits.vacationSave.busy)
        .onChange(of: edits.vacation.value) {
            if !edits.vacationSave.busy && edits.vacation.changed { edits.vacationSave.clear() }
        }
    }

    /// L'interrupteur seul ne suffit pas : rien ne change dans Gmail avant l'enregistrement.
    private var state: String {
        switch (edits.vacation.reply.enableAutoReply, edits.vacation.isActive) {
        case (true, false): "Elle commencera une fois enregistrée."
        case (false, true): "Encore active. Elle s’arrêtera une fois enregistrée."
        case (true, true): "Active. Gmail répond au plus une fois tous les quatre jours par personne."
        case (false, false): "Gmail répond au plus une fois tous les quatre jours par personne."
        }
    }

    private var message: some View {
        let draft = edits.vacation
        return Group {
            VStack(alignment: .leading, spacing: 9) {
                Text("Message d’absence").settingsHeading()
                SubjectField(text: $edits.vacation.reply.responseSubject)
                MailText(title: "Message d’absence", prompt: "Indique quand tu seras de retour…", height: 106,
                         text: $edits.vacation.reply.responseBodyPlainText)
            }
            SettingsGroup { SettingsToggle(title: "Répondre seulement à mes contacts", isOn: $edits.vacation.reply.restrictToContacts) }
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
    }
}

private struct SubjectField: View {
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text("Objet").font(.pli(13.5, 600))
            TextField("", text: $text)
                .textFieldStyle(.plain).focused($focused).accessibilityLabel("Objet")
                .prompt("Ex. Absence jusqu’à lundi", when: text.isEmpty)
        }.padding(.horizontal, 4).fieldFrame(focused: focused)
    }
}
