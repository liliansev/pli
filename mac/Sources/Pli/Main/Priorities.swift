import PliKit
import SwiftUI

/// La liste conserve le clavier. Seuls les clics explicites ouvrent un message.
struct Priorities: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox

    var body: some View {
        let home = box.home
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Aujourd’hui").font(.pli(25, 750))
                    Spacer()
                    Button("Tout voir", systemImage: "arrow.up.right") { box.goHome() }.buttonStyle(.pliInlineAction)
                }
                if !home.answers.isEmpty { group("À répondre", home.answers) }
                if !home.chases.isEmpty { group("À relancer", home.chases) }
                if !box.urgentTodos.isEmpty {
                    let urgent = Set(box.urgentTodos.map(\.id))
                    HomeTasks(box: box, days: box.todoDays.compactMap { day in
                        var section = day
                        section.todos.removeAll { !urgent.contains($0.id) }
                        return section.todos.isEmpty ? nil : section
                    })
                }
                if home.isEmpty && box.urgentTodos.isEmpty {
                    VStack(spacing: 12) {
                        OpenEnvelope(seed: "pli", width: 88)
                        Text(home.isReady ? "Rien ne presse" : box.isOffline ? "Hors connexion" : "Recherche des priorités…").font(.pli(16, 650))
                        Button("Nouvelle tâche", action: app.newTodo).buttonStyle(.pli)
                    }.padding(.vertical, 30).frame(maxWidth: .infinity)
                }
                Button { app.palette = true } label: {
                    HStack { Image(systemName: "magnifyingglass"); Text("Rechercher ou agir"); Spacer(); KeyHint("⌘ K") }
                        .padding(.horizontal, 16).frame(height: 40).background(Theme.fill, in: .rect(cornerRadius: 7))
                }.buttonStyle(.plain).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 20).padding(.vertical, 12).frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }.background(Theme.background.ignoresSafeArea())
        .onAppear { box.lookHome(true) }.onDisappear { box.lookHome(false) }
    }

    private func group(_ title: String, _ items: [Home.Item]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider().padding(.horizontal, 10).padding(.bottom, 10)
            DayTitle(title, items.count)
            ForEach(items.prefix(3)) { item in
                HomeRow(box: box, item: item) { box.goHome(); box.open(item.id) }
            }
        }
    }
}

/// Un bilan daté et vérifiable. Les extraits restent ceux de l'expéditeur.
struct ReturnSummary: View {
    var box: Mailbox
    @State private var days = 3

    var body: some View {
        let start = Calendar.current.date(byAdding: .day, value: -days, to: box.now) ?? box.now
        let items = box.catchUp.filter { $0.message.date >= start || $0.todo != nil }
        let tasks = box.dueTodos.filter { task in !items.contains { $0.todo?.id == task.id } }
        VStack(spacing: 14) {
            HomeCard {
                HomeTitle(text: "Depuis le \(Dates.plainDay(start))") {
                    Picker("Période", selection: $days) {
                        Text("24 heures").tag(1)
                        Text("3 jours").tag(3)
                        Text("7 jours").tag(7)
                        Text("30 jours").tag(30)
                    }.labelsHidden().fixedSize()
                }
                Text("Demandes reçues depuis ton départ et relances arrivées à échéance.")
                    .foregroundStyle(Theme.muted).padding(.horizontal, 10).padding(.bottom, 6)
                ForEach(items) { item in HomeRow(box: box, item: item, lines: 4) }
                if !box.home.isReady || items.isEmpty {
                    Text(!box.home.isReady ? "Bilan partiel, certains e-mails restent à lire." : "Aucune demande en attente sur cette période.")
                        .padding(10).foregroundStyle(Theme.muted)
                }
            }
            if !tasks.isEmpty { DueCard(box: box, todos: tasks) }
        }
    }
}
