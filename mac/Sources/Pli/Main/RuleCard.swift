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
    /// La règle d'avant, lue à l'ouverture. Celle qu'on crée ne doit pas changer la forme d'une carte qui se ferme : elle resterait posée, invisible, sur la fenêtre.
    @State private var old: FilterRule?

    /// « @boutique.fr », si l'adresse appartient à une entreprise et non à une messagerie grand public.
    private var domain: String? { Shelf.company(request.sender.email).map { "@\($0)" } }
    private var sender: String { wide ? domain ?? request.sender.email : request.sender.email }
    private var own: [MailLabel] { box.labels.filter(\.isUser) }
    private var isReady: Bool { !steps.isEmpty && (!steps.contains(.label) || !label.isEmpty) && !busy }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nouvelle règle").font(.pli(17, 700)).accessibilityAddTraits(.isHeader)
                    Text(wide ? "Pour toutes les adresses en \(sender)" : "Quand \(displayName(request.sender)) t’écrit").font(.pli(12.5)).foregroundStyle(Theme.muted).lineLimit(2)
                }
                Spacer(minLength: 12)
                CloseButton(close: close)
            }
            // Petite fenêtre : le milieu défile, le titre et le bouton restent.
            ViewThatFits(in: .vertical) { choices; ScrollView { choices } }
            if let error { Text(error).font(.pli(12.5)).foregroundStyle(Theme.destructive) }
            HStack {
                Button("Plus d’options…") { close(); app.settings(.filters, rule: .sender(request.sender.email)) }.buttonStyle(.pliQuiet).padding(.leading, -10)
                Spacer()
                Button("Créer la règle", action: create).buttonStyle(.pliPrimary).keyboardShortcut(.defaultAction).disabled(!isReady)
            }
        }.disabled(busy).announces(error).padding(20).frame(width: 400).task {
            find()
            try? await box.loadRules()
            find()
        }
    }

    private func find() { if !busy { old = box.rules.first { $0.aims(at: request.sender.email) } } }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let domain {
                PliRadios(title: "Expéditeur", selection: $wide, choices: [(request.sender.email, false), ("Toutes les adresses \(domain)", true)])
            } else { Text(request.sender.email).font(.pli(13, 600)) }
            if let old {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Déjà en place : \(old.words(box.labels).then).").font(.pli(12.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("Modifier…") { close(); app.settings(.filters, rule: .edit(old)) }.buttonStyle(.pliWord).font(.pli(12.5, 600)).foregroundStyle(Theme.primary)
                }
            }
            VStack(spacing: 2) { ForEach(Step.allCases) { step in row(step) } }.padding(4).background(Theme.fill, in: .rect(cornerRadius: 12, style: .continuous))
            if !request.threads.isEmpty {
                Toggle(wide ? "Inclure les e-mails de ce domaine dans cette discussion" : "Inclure ses e-mails dans cette discussion", isOn: $now)
                    .toggleStyle(.pli).font(.pli(13)).fixedSize(horizontal: false, vertical: true)
                    .onChange(of: wide) { now = false }
            }
        }
    }

    private func row(_ step: Step) -> some View {
        let on = steps.contains(step)
        // Sans libellé, la ligne le dit et mène là où on en crée.
        let isMissing = step == .label && own.isEmpty
        return HStack(spacing: 0) {
            Button { if isMissing { close(); app.settings(.labels) } else { toggle(step) } } label: {
                HStack(spacing: 10) {
                    Image(systemName: step.symbol).font(.system(size: 13)).foregroundStyle(on ? Theme.primary : Theme.muted).frame(width: 20)
                    Text(isMissing ? "Créer un libellé…" : step.title).font(.pli(13, on ? 600 : 500)).lineLimit(1)
                    Spacer(minLength: 8)
                    if isMissing { Text("Aucun libellé pour l’instant").font(.pli(12)).foregroundStyle(Theme.muted) } else if step != .label || !on { Tick(on: on) }
                }.padding(.horizontal, 10).frame(height: 34).contentShape(.rect)
            }.buttonStyle(.pliTouch(9)).accessibilityValue(isMissing ? "" : on ? "coché" : "décoché")
            if step == .label, on {
                PliMenu("Libellé", selection: $label, [("Choisir…", "")] + own.map { ($0.name, $0.id) }).frame(maxWidth: 190, alignment: .trailing).padding(.trailing, 5)
            }
        }
        .background(on ? Theme.selection : .clear, in: .rect(cornerRadius: 9, style: .continuous))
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
        let from = sender, threads = now ? request.threads : []
        let title = "Règle créée pour \(wide ? from : displayName(request.sender))"
        (busy, error) = (true, nil)
        Task {
            do {
                try await box.addRule(FilterCriteria(from: from), FilterAction(addLabelIds: add.isEmpty ? nil : add, removeLabelIds: remove.isEmpty ? nil : remove), title: title, also: threads)
                close()
            } catch { (self.error, busy) = (explain(error), false) }
        }
    }
}
