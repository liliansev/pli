import SwiftUI

/// La fenêtre des réglages garde la même taille en changeant d’onglet.
/// Le défilement sert aux textes longs et aux messages d’erreur.
struct SettingsPage<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

struct SettingsGroup<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).settingsHeading() }
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .background(Theme.background, in: .rect(cornerRadius: 14, style: .continuous))
        }
    }
}

extension Text {
    func settingsHeading() -> some View {
        font(.pli(14, 700)).accessibilityAddTraits(.isHeader)
    }
}

extension View {
    func settingsHint() -> some View {
        font(.pli(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
    }
}

struct SettingsRow<Control: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.pli(13.5, 550)).fixedSize(horizontal: false, vertical: true)
                if let detail { Text(detail).settingsHint() }
            }
            Spacer(minLength: 0)
            control.labelsHidden()
        }
        .padding(.vertical, 9).frame(minHeight: 42)
    }
}

struct SettingsToggle: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool

    var body: some View {
        SettingsRow(title: title, detail: detail) {
            Toggle(title, isOn: $isOn).toggleStyle(.switch)
        }
    }
}

extension View {
    func settingsPrompt(_ prompt: String, when empty: Bool) -> some View {
        overlay(alignment: .leading) {
            if empty {
                Text(prompt).foregroundStyle(Theme.muted).lineLimit(1)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }

    func settingsField(focused: Bool) -> some View {
        padding(.horizontal, 11).frame(height: 32)
            .background(Theme.background, in: .rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(focused ? Theme.primary.opacity(0.55) : .clear) }
    }
}
