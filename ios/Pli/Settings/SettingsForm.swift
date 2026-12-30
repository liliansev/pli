import PliKit
import SwiftUI

/// Une page de réglages : le fond, la police et les cartes, les mêmes partout.
struct SettingsForm<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content
    var body: some View {
        Form { content.listRowInsets(.vertical, 8) }.font(.pli(15)).environment(\.defaultMinListRowHeight, 44).listSectionSpacing(18).contentMargins(.top, 10, for: .scrollContent).scrollContentBackground(.hidden).background(Theme.chat).tint(Theme.primary).scrollDismissesKeyboard(.interactively)
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}
/// Une page commencée ne se quitte pas par mégarde : on enregistre, ou on annule.
struct Unsaved: ViewModifier {
    var isOn: Bool
    /// Rien d'enregistrable pour l'instant.
    var isBlocked = false
    /// Gmail enregistre : annuler maintenant ferait croire que rien n'a changé.
    var isSaving: Bool
    var save: () -> Void
    var cancel: () -> Void
    func body(content: Content) -> some View {
        content.navigationBarBackButtonHidden(isOn).modifier(Holds(isOn: isOn)).toolbar { if isOn {
            CancelItem(isOff: isSaving, run: cancel)
            SaveItem(isOff: isBlocked || isSaving, run: save)
        } }
    }
}

/// Une croix à gauche, une coche à droite : écrits en toutes lettres, « Annuler » et « Enregistrer » coupaient le titre.
struct CancelItem: ToolbarContent {
    var isOff = false
    var run: () -> Void
    var body: some ToolbarContent { ToolbarItem(placement: .cancellationAction) { Button(action: run) { TopIcon("Annuler", "xmark").opacity(isOff ? 0.3 : 1) }.disabled(isOff) } }
}
/// La coche qui enregistre, en haut à droite. Éteinte, elle pâlit : celle du système vire au gris foncé, et se voit plus qu'allumée.
struct SaveItem: ToolbarContent {
    var title = "Enregistrer"
    var isOff: Bool
    var run: () -> Void
    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if isOff { Button(action: run) { TopIcon(title, "checkmark").opacity(0.3) }.disabled(true) }
            else { Button(title, systemImage: "checkmark", action: run).buttonStyle(.glassProminent).tint(Theme.primary) }
        }
    }
}

/// Une action dans une carte : elle a la couleur de ce qui se touche.
struct FormAction: View {
    var title: String
    var isDanger = false
    var run: () -> Void
    init(_ title: String, isDanger: Bool = false, _ run: @escaping () -> Void) { (self.title, self.isDanger, self.run) = (title, isDanger, run) }
    var body: some View { Button(action: run) { Text(title).foregroundStyle(isDanger ? Theme.destructive : Theme.primary) } }
}
/// Un choix dans une carte : son nom, et ce qui est pris. Le menu du système l'écrirait dans une autre police.
struct FormPicker<Value: Hashable>: View {
    @Environment(\.dynamicTypeSize) private var size
    var title: String
    @Binding var value: Value
    var choices: [(value: Value, title: String)]
    init(_ title: String, _ value: Binding<Value>, _ choices: [(Value, String)]) { (self.title, self._value, self.choices) = (title, value, choices.map { ($0.0, $0.1) }) }
    var body: some View {
        let now = choices.first { $0.value == value }?.title ?? "", layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text(title).foregroundStyle(Theme.foreground)
            if !size.isAccessibilitySize { Spacer(minLength: 0) }
            HStack(spacing: 6) { Text(now).multilineTextAlignment(.trailing).lineLimit(2); Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold)) }.foregroundStyle(Theme.primary)
        }.font(.pli(15)).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .opensMenu(title, value: now) { Picker(title, selection: $value) { ForEach(choices, id: \.value) { Text($0.title).tag($0.value) } }.pickerStyle(.inline).labelsHidden() }
            .listRowInsets(.vertical, 0)
    }
}
/// Une explication sous une carte, ou ce qui n'a pas marché.
struct Hint: View {
    var text: String
    var isError = false
    init(_ text: String, isError: Bool = false) { (self.text, self.isError) = (text, isError) }
    var body: some View { Text(text).font(.pli(13)).foregroundStyle(isError ? Theme.destructive : Theme.muted) }
}
/// Une ligne qui mène plus loin.
struct Chevron: View { var body: some View { Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.muted.opacity(0.7)).accessibilityHidden(true) } }

/// Ce que Gmail est en train d'enregistrer, et ce qu'il en dit s'il refuse.
@MainActor @Observable final class Saving {
    private(set) var isOn = false
    var error: String?
    /// - Parameter dismiss: la feuille part une fois l'action faite, et reste éteinte jusque-là : une seconde touche recommencerait.
    func run(closing dismiss: DismissAction? = nil, _ action: @escaping @MainActor () async throws -> Void) {
        (isOn, error) = (true, nil)
        Task {
            do { try await action(); if let dismiss { return dismiss() } } catch { self.error = explain(error) }
            isOn = false
        }
    }
}

/// Ce que Gmail garde lui-même se lit d'abord, et se redemande si Gmail se tait.
struct FromGmail<Content: View>: View {
    var box: Mailbox
    /// Les règles se lisent à part : illisibles, elles ne ferment que leur page.
    var needsRules = false
    @ViewBuilder var content: (MailSettings) -> Content
    @State private var settings: MailSettings?
    @State private var failure: String?
    @State private var attempt = 0
    var body: some View {
        Group {
            if let settings { content(settings) }
            else if let failure { EmptyState(title: "Cette page ne s’ouvre pas", text: failure, action: "Réessayer") { attempt += 1 }.frame(maxHeight: .infinity) }
            else { ReadingProgress().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .background(Theme.chat).task(id: attempt) { failure = nil; do { let read = try await box.settings(); if needsRules, let error = read.rulesFailure { throw error }; settings = read } catch { if !Task.isCancelled { failure = explain(error) } } }
    }
}
