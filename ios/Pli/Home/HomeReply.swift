import PliKit
import SwiftUI

struct CatchUpView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var box: Mailbox
    @State private var days = 3

    var body: some View {
        let start = Calendar.current.date(byAdding: .day, value: -days, to: box.now) ?? box.now
        let items = box.catchUp.filter { $0.message.date >= start || $0.todo != nil }
        let chases = items.count { box.mine.wrote($0.message) }
        let counted = Set(items.compactMap(\.todo?.id))
        let tasks = box.dueTodos.filter { !counted.contains($0.id) }
        NavigationStack {
            FloatingList {
                Section {
                    Picker("Période", selection: $days) {
                        Text("24 h").tag(1)
                        Text("3 jours").tag(3)
                        Text("7 jours").tag(7)
                        Text("30 jours").tag(30)
                    }.pickerStyle(.segmented).padding(.horizontal, 10).plainRow()
                    VStack(alignment: .leading, spacing: 5) {
                        Text("\(plural(items.count - chases, "demande")) depuis le \(Dates.plainDay(start))")
                            .font(.pli(16, 650))
                        Text("\(plural(chases, "relance")) et \(plural(tasks.count, "tâche")) à traiter")
                            .font(.pli(14, 500)).foregroundStyle(Theme.muted)
                        if !box.home.isReady { Text("Bilan provisoire, lecture en cours.").font(.pli(13)).foregroundStyle(Theme.muted) }
                    }.padding(.horizontal, 14).padding(.vertical, 8).plainRow()
                }
                Section {
                    ForEach(items) { item in
                        Button {
                            dismiss()
                            app.open(item.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(box.mine.wrote(item.message) ? "À relancer" : "À répondre")
                                    .font(.pli(12, 650)).foregroundStyle(Theme.primary)
                                    .padding(.leading, 14).padding(.top, 12)
                                HomeRow(box: box, item: item)
                            }
                        }.buttonStyle(.row).cardRow(isLast: item.id == items.last?.id)
                    }
                }
                if !tasks.isEmpty {
                    Section {
                        ForEach(tasks) { todo in
                            Button {
                                dismiss()
                                app.place = .todos
                            } label: {
                                Label(todo.title, systemImage: "checklist").font(.pli(15, 550))
                                    .multilineTextAlignment(.leading).padding(14).frame(maxWidth: .infinity, alignment: .leading)
                            }.buttonStyle(.row).cardRow(isLast: todo.id == tasks.last?.id)
                        }
                    }
                }
                if items.isEmpty && tasks.isEmpty && box.home.isReady {
                    EmptyState(title: "Tu es à jour", text: "Aucune demande sur cette période, aucune échéance à traiter.").plainRow()
                }
            }
            .navigationTitle("Résumé d’absence").navigationBarTitleDisplayMode(.inline).toolbar { CloseItem() }
        }
    }
}

/// Répond au sujet de la demande sans ouvrir ni déplacer la discussion.
struct HomeReply: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var box: Mailbox
    var item: Home.Item
    @State private var question: Mailbox.Question?
    @State private var loaded = false
    @State private var sending = false
    @State private var error: String?
    @FocusState private var writing: Bool

    private var current: Bool {
        (box.home.answers + box.home.chases).contains { $0.id == item.id && $0.message.id == item.message.id }
    }
    private var text: Binding<String> {
        Binding { box.replyText(item.id) } set: { value in
            var reply = box.reply(item.id)
            reply.topic = value.isEmpty || item.message.threadId == item.conversation.last.threadId ? .latest : .thread(item.message.threadId)
            box.setReply(reply, item.id)
            box.setReplyText(value, item.id)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HomeRow(box: box, item: item).padding(.vertical, 6).background(Theme.raised, in: .rect(cornerRadius: 22))
                    if !loaded { ReadingProgress().frame(maxWidth: .infinity) }
                    else if let question, !question.readers.isEmpty, !box.isBegunElsewhere(item), current {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(question.readers.map(\.email).joined(separator: ", ")).font(.pli(14, 600))
                            Text(item.message.subject).font(.pli(14)).foregroundStyle(Theme.muted)
                            if !question.detour.isEmpty { Text("L’adresse de réponse diffère de celle de l’expéditeur.").foregroundStyle(Theme.destructive) }
                            if question.files > 0 { Label(plural(question.files, "pièce jointe"), systemImage: "paperclip") }
                        }.padding(.horizontal, 6)
                        TextField("Ta réponse", text: text, axis: .vertical)
                            .font(.pli(16)).lineLimit(3...9).focused($writing).disabled(sending)
                            .padding(14).background(Theme.raised, in: .rect(cornerRadius: 18))
                        PromiseHint(box: box, text: text.wrappedValue)
                        if let error { Hint(error, isError: true) }
                        HStack(spacing: 4) {
                            PhraseButton(box: box, text: text) { writing = true }
                            Spacer(minLength: 0)
                            SendButton(ready: !sending && box.hasAnswer(item), alternative: box.canArchive(answering: item), send: send)
                        }
                    } else if !sending {
                        Text(box.isBegunElsewhere(item) ? "Une réponse est déjà en cours dans cette discussion." : "Ouvre la discussion pour vérifier le dernier message et les destinataires.")
                            .foregroundStyle(Theme.muted)
                    }
                    Button("Ouvrir la discussion") { dismiss(); app.open(item.id) }
                        .buttonStyle(.word).font(.pli(14, 600)).foregroundStyle(Theme.primary)
                        .disabled(sending).frame(maxWidth: .infinity)
                }.padding(16)
            }
            .background(Theme.chat).scrollDismissesKeyboard(.interactively)
            .navigationTitle("Réponse rapide").navigationBarTitleDisplayMode(.inline).toolbar { CloseItem() }
        }
        .interactiveDismissDisabled(sending)
        .task {
            question = await box.question(item)
            loaded = true
            writing = true
        }
    }

    private func send(archiving: Bool) {
        guard !sending, current, !box.isBegunElsewhere(item), box.hasAnswer(item) else { return }
        sending = true
        Task {
            await box.answer(item, archiving: archiving)
            sending = false
            if !box.hasAnswer(item) { dismiss() }
            else { error = box.notice?.text ?? "Ta réponse est restée en brouillon." }
        }
    }
}
