import PliKit
import SwiftUI

struct VacationPage: View {
    var box: Mailbox
    var body: some View { FromGmail(box: box) { Absence(box: box, draft: VacationDraft($0.vacation)) }.navigationTitle("Réponse d’absence").navigationBarTitleDisplayMode(.inline) }
}
private struct Absence: View {
    var box: Mailbox
    @State var draft: VacationDraft
    @State private var saving = Saving()

    var body: some View {
        let isOn = draft.reply.enableAutoReply
        SettingsForm(title: "Réponse d’absence") {
            Section { Toggle("Répondre automatiquement", isOn: $draft.reply.enableAutoReply) } footer: { if !isOn, let error = saving.error { Hint(error, isError: true) } else { Hint(state) } }
            // Éteinte, elle n'a rien à régler.
            if isOn {
                Section {
                    Toggle("Premier jour", isOn: $draft.hasStart)
                    if draft.hasStart { DatePicker("Commence le", selection: $draft.start, displayedComponents: .date) }
                    Toggle("Dernier jour", isOn: $draft.hasEnd)
                    if draft.hasEnd { DatePicker("Finit le", selection: $draft.end, displayedComponents: .date) }
                }.environment(\.locale, Locale(identifier: "fr_FR"))
                Section {
                    TextField("Objet", text: $draft.reply.responseSubject, prompt: Text("Objet").foregroundStyle(Theme.muted))
                    TextField("Message", text: $draft.reply.responseBodyPlainText, prompt: Text("Indique quand tu seras de retour").foregroundStyle(Theme.muted), axis: .vertical).lineLimit(4...12)
                } footer: {
                    // Rien n'est encore écrit : c'est une indication, pas une erreur.
                    let isBlank = draft.reply.responseSubject.allSatisfy(\.isWhitespace) && draft.reply.responseBodyPlainText.allSatisfy(\.isWhitespace)
                    if let problem = saving.error ?? draft.problem { Hint(problem, isError: saving.error != nil || !isBlank) }
                }
                Section { Toggle("Seulement à mes contacts", isOn: $draft.reply.restrictToContacts) }
            }
        }
        .disabled(saving.isOn).motion(.snappy(duration: 0.2), value: [isOn, draft.hasStart, draft.hasEnd])
        .modifier(Unsaved(isOn: draft.changed, isBlocked: draft.problem != nil, isSaving: saving.isOn, save: save) { draft.reset(); saving.error = nil })
    }
    /// L'interrupteur seul ne suffit pas : rien ne change dans Gmail avant l'enregistrement.
    private var state: String {
        switch (draft.reply.enableAutoReply, draft.isActive) {
        case (true, false): "Elle commencera une fois enregistrée."
        case (false, true): "Encore active. Elle s’arrêtera une fois enregistrée."
        default: "Gmail répond au plus une fois tous les quatre jours par personne, même iPhone éteint."
        }
    }
    private func save() {
        saving.run { try await box.save(draft.value); draft.markSaved(); box.say(draft.isActive ? "Réponse automatique activée" : "Réponse automatique désactivée") }
    }
}
