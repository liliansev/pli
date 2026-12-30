import PliKit
import SwiftUI

/// « Repartir à neuf » : ce qui dort dans Inbox part dans Archives. On voit ce qui part, et ce qui reste, avant de le faire.
struct FreshSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    var box: Mailbox
    @State private var age = FreshStart.Age.month
    @State private var plan: FreshStart?
    @State private var failed = false
    @State private var attempt = 0
    @State private var isRestoring = false
    private static let french = Locale(identifier: "fr_FR")

    var body: some View {
        GlassSheet(title: "Repartir à neuf") {
            Text("Archiver ce qui n’a pas bougé depuis plus de").font(.pli(14)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            ages
            // La même place, qu'il compte, qu'il ait trouvé ou non : rien ne saute d'une durée à l'autre.
            result.frame(maxWidth: .infinity, minHeight: 96).motion(.easeOut(duration: 0.2), value: plan)
            VStack(alignment: .leading, spacing: 8) {
                Text("Restent dans Inbox").font(.pli(14, 650)).foregroundStyle(Theme.muted).padding(.leading, 14).accessibilityAddTraits(.isHeader)
                SheetCard {
                    stays("questionmark.bubble", "Questions sans réponse", plan?.questions)
                    SheetRule()
                    stays("star", "Favoris", plan?.starred)
                    SheetRule()
                    stays("checklist", "Notés dans À faire", plan?.planned)
                    if let unread = plan?.unread, unread > 0 { SheetRule(); stays("eye.slash", "Pas encore vérifiés", unread) }
                }
            }
            if let record = box.freshRecord { undo(record) }
        } foot: {
            // Le changement de durée invalide le calcul avant même le démarrage de la tâche.
            let current = plan?.age == age ? plan : nil
            Button(failed ? "Réessayer" : "Archiver") {
                if failed { attempt += 1 }
                else if let current { dismiss(); box.start(current) }
            }.buttonStyle(.pli(failed ? .glass : .strong, wide: true))
                .disabled(!failed && (current?.topics ?? 0) == 0 || isRestoring).padding(.horizontal, 16).padding(.top, 14)
        }
        .sensoryFeedback(.selection, trigger: age)
        .task { await box.recallFresh() }
        .task(id: "\(age.rawValue) \(attempt)") {
            (plan, failed) = (nil, false)
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            do { let found = try await box.measure(age); if !Task.isCancelled { plan = found } } catch { if !Task.isCancelled { failed = true } }
        }
    }

    private var ages: some View {
        let isBig = size.isAccessibilitySize, layout = isBig ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return GlassEffectContainer(spacing: 6) {
            layout {
                ForEach(FreshStart.Age.allCases) { one in
                    let isOn = age == one
                    Button { age = one } label: {
                        Text(one.title).font(.pli(15, 650)).lineLimit(1).foregroundStyle(isOn ? Theme.onPrimary : Theme.foreground).frame(maxWidth: .infinity, minHeight: 44)
                            .glassEffect(isOn ? .regular.tint(Theme.primary).interactive() : .regular.interactive(), in: .capsule).contentShape(.capsule)
                    }.buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
    }
    @ViewBuilder private var result: some View {
        VStack(spacing: 2) {
            if failed { say(box.isOffline ? "Hors connexion" : "Gmail ne répond pas", "Je ne peux pas compter ce qui partirait.") }
            else if let plan {
                if plan.topics == 0 { say("Rien à archiver", plan.stays == 0 ? "Rien d’aussi vieux ne traîne dans Inbox." : "Tout ce qui est aussi vieux doit rester.") }
                else {
                    Text(plan.topics, format: .number.locale(Self.french)).font(.pliDisplay(38)).monospacedDigit()
                    Text(plan.topics == 1 ? "sujet quitte Inbox, sans être supprimé" : "sujets quittent Inbox, sans être supprimés").font(.pli(14)).foregroundStyle(Theme.muted)
                }
            } else {
                ReadingProgress(delay: .milliseconds(420), label: "Je compte et je cherche les questions sans réponse")
            }
        }.multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).accessibilityElement(children: .combine)
    }
    @ViewBuilder private func say(_ title: String, _ text: String) -> some View {
        Text(title).font(.pli(17, 700)).padding(.bottom, 2)
        Text(text).font(.pli(14)).foregroundStyle(Theme.muted)
    }
    private func stays(_ symbol: String, _ title: String, _ count: Int?) -> some View {
        SheetLine(symbol: symbol, title: title) { SheetValue(text: count?.formatted(.number.locale(Self.french)) ?? "–", isOn: (count ?? 0) > 0) }.accessibilityElement(children: .combine)
    }
    /// Des jours plus tard, tout se remet encore d'un geste.
    private func undo(_ record: FreshRecord) -> some View {
        let day = Calendar.current.isDate(record.at, inSameDayAs: box.clock()) ? "aujourd’hui" : "le \(record.at.formatted(.dateTime.day().month(.wide).locale(Self.french)))"
        return SheetCard {
            Button { isRestoring = true; Task { await box.restoreFresh(); isRestoring = false; dismiss() } } label: {
                HStack(spacing: 12) {
                    Group { if isRestoring { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.uturn.backward").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.primary) } }.frame(width: 24).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Tout remettre dans Inbox").font(.pli(15, 550))
                        Text("\(plural(record.topics, "sujet archivé", "sujets archivés")) \(day)").font(.pli(14)).foregroundStyle(Theme.muted)
                    }.multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }.padding(.horizontal, 14).padding(.vertical, 10).contentShape(.rect)
            }.buttonStyle(.row).disabled(isRestoring)
        }
    }
}
