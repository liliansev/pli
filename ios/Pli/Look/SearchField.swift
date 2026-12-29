import SwiftUI

/// Le champ de recherche, le même dans Contacts et dans Recherche. « Annuler » n'est là que pendant qu'on tape.
struct SearchField: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    var hint: String
    /// Sa marge : 16 points du bord de l'écran, dans une liste comme en dehors.
    var edge: CGFloat = 16
    @Binding var text: String
    var isTyping: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.muted).accessibilityHidden(true)
                TextField(hint, text: $text, prompt: Text(hint).foregroundStyle(Theme.muted)).font(.pli(15)).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search).focused(isTyping)
                if !text.isEmpty { Button { text = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 15)).foregroundStyle(Theme.muted).frame(width: 40, height: 40) }.buttonStyle(.press).accessibilityLabel("Effacer").padding(.trailing, -12) }
            }.padding(.horizontal, 14).frame(minHeight: 40).background(Theme.raised, in: .capsule).contentShape(.capsule).onTapGesture { isTyping.wrappedValue = true }
            if isTyping.wrappedValue { Button("Annuler") { text = ""; isTyping.wrappedValue = false }.buttonStyle(.word).font(.pli(15, 600)).foregroundStyle(Theme.primary).fixedSize().transition(.opacity) }
        }
        // « Annuler » est plus haut que le champ : la place est prise d'avance, rien ne bouge dessous.
        .frame(minHeight: 44).padding(.horizontal, edge).padding(.bottom, 4).dynamicTypeSize(...DynamicTypeSize.accessibility1).animation(still ? nil : .snappy(duration: 0.2), value: isTyping.wrappedValue)
        .onChange(of: isTyping.wrappedValue) { _, now in app.isSeeking = now }.onDisappear { app.isSeeking = false }
    }
}
