import PliKit
import SwiftUI

struct SignaturePage: View {
    var box: Mailbox
    var body: some View { FromGmail(box: box) { Signatures(box: box, drafts: $0.sendAs.map(SignatureDraft.init), first: $0.sendAs.firstIndex { $0.sendAsEmail == box.writesFrom } ?? 0) }.navigationTitle("Signature").navigationBarTitleDisplayMode(.inline) }
}
private struct Signatures: View {
    var box: Mailbox
    @State var drafts: [SignatureDraft]
    @State var first: Int
    @State private var saving = Saving()
    @State private var asksReplace = false

    var body: some View {
        @Bindable var preferences = box.preferences
        SettingsForm(title: "Signature") {
            if drafts.indices.contains(first) {
                let draft = drafts[first]
                if drafts.count > 1 { Section { address } header: { Text("Adresse") } }
                Section {
                    if draft.canEdit { TextField("Signature", text: $drafts[first].text, prompt: Text("Écris ta signature").foregroundStyle(Theme.muted), axis: .vertical).lineLimit(4...12).id(draft.id) }
                    else { Text(draft.text.isEmpty ? "Aucune signature" : draft.text).foregroundStyle(draft.text.isEmpty ? Theme.muted : Theme.foreground); Link("Ouvrir dans Gmail", destination: URL(string: "https://mail.google.com/mail/#settings/general")!) }
                } footer: {
                    if let error = saving.error { Hint(error, isError: true) }
                    else if !draft.canEdit { Hint("Gmail ne laisse changer la signature de cette adresse que sur son site.") }
                    else if draft.formatted { Hint("Ta signature Gmail est mise en forme. Si tu la changes ici, elle sera enregistrée en texte simple.") }
                }
            }
            Section { Toggle("Signer aussi les réponses", isOn: $preferences.signReplies) }
        }
        .disabled(saving.isOn)
        .modifier(Unsaved(isOn: drafts.contains(where: \.changed), isSaving: saving.isOn) {
            // L'adresse qu'on regarde d'abord, puis celle qu'on a laissée en route.
            if !drafts[first].changed, let other = drafts.firstIndex(where: \.changed) { first = other }
            if drafts[first].formatted { asksReplace = true } else { save() }
        } cancel: { for index in drafts.indices { drafts[index].reset() }; saving.error = nil })
        .alert("Remplacer la signature mise en forme ?", isPresented: $asksReplace) { Button("Remplacer", role: .destructive, action: save); Button("Annuler", role: .cancel) {} } message: { Text("Les images, les liens et la mise en forme de ta signature actuelle seront perdus.") }
    }
    /// Un menu à nous : celui du système décale l'adresse par rapport au reste de la page.
    private var address: some View {
        HStack(spacing: 8) {
            Text(drafts[first].id).foregroundStyle(Theme.foreground).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            Image(systemName: "chevron.up.chevron.down").font(.pli(12)).foregroundStyle(Theme.muted)
        }.padding(.vertical, 8).frame(minHeight: 44).opensMenu("Adresse", value: drafts[first].id) { Picker("Adresse", selection: $first) { ForEach(drafts.indices, id: \.self) { Text(drafts[$0].id).tag($0) } }.pickerStyle(.inline).labelsHidden() }
            .listRowInsets(.vertical, 0)
    }
    private func save() {
        let index = first, draft = drafts[index]
        saving.run { try await box.saveSignature(draft.id, draft.html); drafts[index].markSaved(); box.say("Signature enregistrée") }
    }
}
