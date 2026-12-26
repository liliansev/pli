import PliKit
import SwiftUI

/// Ce qu'on range tout seul à partir d'un e-mail : l'expéditeur est déjà rempli, il reste à dire quoi faire.
struct RuleRequest: Identifiable {
    let id = UUID()
    var sender: Address
    var threads: [ThreadSummary]
}

struct RuleCard: View {
    private enum Step: String, CaseIterable, Identifiable {
        case archive, read, star, label, trash
        var id: String { rawValue }
        var title: String {
            switch self {
            case .archive: "Archiver directement"
            case .read: "Marquer comme lu"
            case .star: "Ajouter aux favoris"
            case .label: "Ajouter un libellé"
            case .trash: "Mettre à la corbeille"
            }
        }
        var symbol: String {
            switch self {
            case .archive: "archivebox"
            case .read: "envelope.open"
            case .star: "star"
            case .label: "tag"
            case .trash: "trash"
            }
        }
    }

    @Environment(AppModel.self) private var app
    var box: Mailbox
    var request: RuleRequest
    var close: () -> Void
    @State private var steps: Set<Step> = []
    @State private var label = ""
    @State private var wide = false
    /// Les e-mails déjà reçus ne bougent que si on le demande.
    @State private var now = false
    @State private var busy = false
    @State private var error: String?

    /// « @boutique.fr », si l'adresse appartient à une entreprise et non à une messagerie grand public.
    private var domain: String? { Shelf.company(request.sender.email).map { "@\($0)" } }
    private var own: [MailLabel] { box.labels.filter(\.isUser) }
    private var isReady: Bool { !steps.isEmpty && (!steps.contains(.label) || !label.isEmpty) && !busy }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nouvelle règle").font(.pli(17, 700)).accessibilityAddTraits(.isHeader)
                    Text("Pour chaque nouvel e-mail de \(displayName(request.sender))").font(.pli(12.5)).foregroundStyle(Theme.muted).lineLimit(2)
                }
                Spacer(minLength: 12)
                CloseButton(close: close)
            }
            if let domain {
                Picker("Expéditeur", selection: $wide) { Text(request.sender.email).tag(false); Text("Toutes les adresses \(domain)").tag(true) }.pickerStyle(.radioGroup).labelsHidden()
            } else { Text(request.sender.email).font(.pli(13, 600)) }
            if let old = box.rules.first(where: { $0.aims(at: request.sender.email) }) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Déjà en place : \(old.words(box.labels).then).").font(.pli(12.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("Modifier…") { close(); app.settings(.filters, rule: .edit(old)) }.buttonStyle(.plain).font(.pli(12.5, 600)).foregroundStyle(Theme.primary)
                }
            }
            VStack(spacing: 2) { ForEach(Step.allCases) { step in row(step) } }.padding(4).background(Theme.fill, in: .rect(cornerRadius: 12, style: .continuous))
            if !request.threads.isEmpty { Toggle("Appliquer aussi aux e-mails de cette discussion", isOn: $now).toggleStyle(.checkbox).font(.pli(13)) }
            if let error { Text(error).font(.pli(12.5)).foregroundStyle(Theme.destructive) }
            HStack {
                Button("Plus d’options…") { close(); app.settings(.filters, rule: .sender(request.sender.email)) }.buttonStyle(.pliQuiet).padding(.leading, -10)
                Spacer()
                Button("Créer la règle", action: create).buttonStyle(.pliPrimary).keyboardShortcut(.defaultAction).disabled(!isReady)
            }
        }.padding(20).frame(width: 400).task { try? await box.loadRules() }
    }

    private func row(_ step: Step) -> some View {
        let on = steps.contains(step)
        return HStack(spacing: 0) {
            Button { toggle(step) } label: {
                HStack(spacing: 10) {
                    Image(systemName: step.symbol).font(.system(size: 13)).foregroundStyle(on ? Theme.primary : Theme.muted).frame(width: 20)
                    Text(step.title).font(.pli(13, on ? 600 : 500)).lineLimit(1)
                    Spacer(minLength: 8)
                    if step != .label || !on { Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: 15)).foregroundStyle(on ? Theme.primary : Theme.muted) }
                }.padding(.horizontal, 10).frame(height: 34).contentShape(.rect)
            }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            if step == .label, on {
                Picker("Libellé", selection: $label) { Text("Choisir…").tag(""); ForEach(own) { Text($0.name).tag($0.id) } }.labelsHidden().fixedSize().padding(.trailing, 8)
            }
        }
        .background(on ? Theme.selection : .clear, in: .rect(cornerRadius: 9, style: .continuous))
        .disabled(step == .label && own.isEmpty).opacity(step == .label && own.isEmpty ? 0.5 : 1)
        .help(step == .label && own.isEmpty ? "Crée d’abord un libellé dans Réglages > Libellés." : "")
    }

    /// La corbeille se suffit : le reste n'a plus de sens avec elle.
    private func toggle(_ step: Step) {
        if steps.remove(step) != nil { return }
        if step == .trash { steps = [.trash] } else { steps.remove(.trash); steps.insert(step) }
    }

    private func create() {
        var (add, remove): ([String], [String]) = ([], [])
        if steps.contains(.archive) { remove.append("INBOX") }
        if steps.contains(.read) { remove.append("UNREAD") }
        if steps.contains(.star) { add.append("STARRED") }
        if steps.contains(.label) { add.append(label) }
        if steps.contains(.trash) { add.append("TRASH") }
        let from = wide ? domain ?? request.sender.email : request.sender.email
        (busy, error) = (true, nil)
        Task {
            do {
                try await box.addRule(FilterCriteria(from: from), FilterAction(addLabelIds: add.isEmpty ? nil : add, removeLabelIds: remove.isEmpty ? nil : remove), title: "Règle créée pour \(wide ? from : displayName(request.sender))", also: now ? request.threads : [])
                close()
            } catch { (self.error, busy) = (explain(error), false) }
        }
    }
}
