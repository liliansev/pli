import PliKit
import SwiftUI

/// Champ d'adresses : pastilles, suggestions au fil de la frappe, collage de listes.
///
/// Celui du Mac (NSTokenField) bloque toute l'app tant que ses suggestions sont ouvertes.
struct RecipientField: View {
    @Binding var list: [Address]
    @Binding var typed: String
    var contacts: [Address]
    var label: String
    var startsFocused = false
    /// Chaque changement demande le clavier.
    var focus = 0
    var onFocus: (Bool) -> Void = { _ in }
    var onEscape: () -> Void
    @FocusState private var focused: Bool
    @State private var picked = 0
    @State private var hushed = false

    private var suggestions: [Address] {
        focused && !hushed && !typed.trimmingCharacters(in: .whitespaces).isEmpty ? Mailbox.suggest(contacts, typed, except: Set(list.map(\.email))) : []
    }

    var body: some View {
        let found = suggestions
        Flow(spacing: 5) {
            ForEach(list, id: \.email) { chip($0) }
            TextField("", text: $typed).textFieldStyle(.plain).font(.pli(13)).focused($focused).frame(minWidth: 130).frame(height: 24).accessibilityLabel(label)
                .onKeyPress(.downArrow) { move(1, found) }
                .onKeyPress(.upArrow) { move(-1, found) }
                .onKeyPress(.escape, phases: .down) { _ in
                    if found.isEmpty { onEscape() } else { hushed = true }
                    return .handled
                }
                .onKeyPress(.tab) { found.isEmpty && typed.isEmpty ? .ignored : take(found) }
                .onKeyPress(keys: [.delete, .deleteForward]) { _ in if typed.isEmpty, !list.isEmpty { list.removeLast(); return .handled }; return .ignored }
                .onSubmit { _ = take(found); focused = true }
                .onChange(of: typed) { _, text in
                    (picked, hushed) = (0, false)
                    if text.contains(where: { ",;\n".contains($0) }) { commit() }
                }
                .onChange(of: focused) { _, on in if !on { commit() }; onFocus(on) }
        }
        .contentShape(.rect).onTapGesture { focused = true }
        .overlay(alignment: .bottomLeading) { if !found.isEmpty { menu(found).fixedSize().frame(height: 0, alignment: .top).offset(y: 5) } }
        .onAppear { if startsFocused { focused = true } }
        .onChange(of: focus) { focused = true }
    }

    private func chip(_ person: Address) -> some View {
        HStack(spacing: 5) {
            Avatar(kind: .person, people: [person], size: 18)
            Text(displayName(person)).font(.pli(12.5, 500)).lineLimit(1)
            Button { list.removeAll { $0.email == person.email } } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.muted).frame(width: 24, height: 24).contentShape(.rect) }
                .buttonStyle(.pliTouch(12)).padding(.horizontal, -5).tip("Retirer").focusable(false).accessibilityLabel("Retirer \(displayName(person))")
        }
        .padding(.leading, 3).padding(.trailing, 5).frame(height: 24).background(Theme.accent, in: .capsule).tip(person.email)
        .contextMenu {
            Button("Copier \(person.email)") {
                NSPasteboard.copy(person.email)
            }
        }
    }

    private func menu(_ found: [Address]) -> some View {
        VStack(spacing: 1) {
            ForEach(Array(found.enumerated()), id: \.element.email) { i, person in
                Button { add([person]) } label: {
                    HStack(spacing: 9) {
                        Avatar(kind: .person, people: [person], size: 28)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(displayName(person)).font(.pli(13, 600))
                            Text(person.email).font(.pli(11.5)).foregroundStyle(Theme.muted)
                        }.lineLimit(1)
                        Spacer(minLength: 0)
                    }.padding(.horizontal, 7).frame(height: 40).background(i == picked ? Theme.accent : .clear, in: .rect(cornerRadius: 8)).contentShape(.rect)
                }.buttonStyle(.plain).focusable(false).pointed { if $0 { picked = i } }.accessibilityAddTraits(i == picked ? .isSelected : [])
            }
        }
        .padding(5).frame(width: 300).background(Theme.bubble, in: .rect(cornerRadius: 12)).overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border) }
        .shadow(color: .black.opacity(0.2), radius: 14, y: 6)
        .onChange(of: picked, initial: true) { if found.indices.contains(picked) { AccessibilityNotification.Announcement(displayName(found[picked])).post() } }
    }

    private func move(_ step: Int, _ found: [Address]) -> KeyPress.Result {
        guard !found.isEmpty else { return .ignored }
        picked = (picked + step + found.count) % found.count
        return .handled
    }
    private func take(_ found: [Address]) -> KeyPress.Result {
        // Une adresse tapée en entier est celle qu'on veut, même si celle d'un contact la contient. Une flèche choisit la proposition.
        let (valid, rest) = readTypedAddresses(typed)
        if picked == 0, rest.isEmpty, let exact = valid.first, found.first?.email != exact.email { commit(); return .handled }
        if found.indices.contains(picked) { add([found[picked]]); return .handled }
        // Rien à en tirer : Tab passe au champ suivant, l'adresse se corrigera après.
        let before = list.count
        commit()
        return list.count > before ? .handled : .ignored
    }
    private func add(_ people: [Address]) {
        for person in people where !list.contains(where: { $0.email == person.email }) { list.append(person) }
        typed = ""
        focused = true
    }
    /// Une liste tapée ou collée devient autant de pastilles. Ce qui n'est pas une adresse reste à corriger.
    private func commit() {
        let (valid, rest) = readTypedAddresses(typed)
        guard !valid.isEmpty || typed.contains(where: { ",;\n".contains($0) }) else { return }
        for person in valid where !list.contains(where: { $0.email == person.email }) { list.append(contacts.first { $0.email == person.email } ?? person) }
        typed = rest
    }
}

/// Range à la suite, puis à la ligne. Le dernier élément prend la place qui reste.
private struct Flow: Layout {
    var spacing: CGFloat
    private func rows(_ width: CGFloat, _ views: Subviews) -> (frames: [CGRect], height: CGFloat) {
        var (x, y, tallest): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        var frames: [CGRect] = []
        for (i, view) in views.enumerated() {
            var size = view.sizeThatFits(i == views.count - 1 ? .zero : .init(width: width, height: nil))
            size.width = min(size.width, width)
            if x > 0, x + size.width > width { (x, y, tallest) = (0, y + tallest + spacing, 0) }
            if i == views.count - 1 { size.width = width - x }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            tallest = max(tallest, size.height)
        }
        return (frames, y + tallest)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 300, height: 0)).width
        return CGSize(width: width, height: rows(width, subviews).height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, rows(bounds.width, subviews).frames) { view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .init(frame.size)) }
    }
}
