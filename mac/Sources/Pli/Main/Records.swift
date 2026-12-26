import AppKit
import PliKit
import SwiftUI
import UniformTypeIdentifiers

struct RecordRequest: Identifiable {
    let id = UUID()
    /// Ouverte depuis la fin d'un tri : directement sur la carte à partager.
    var sitting: Journal.Sitting?
}

/// Ma semaine et mes records. On ne s'y compare qu'à soi, et seulement en bien : une petite semaine n'est pas une faute.
struct RecordsCard: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var request: RecordRequest
    var close: () -> Void
    @State private var shown: Journal.Sitting?

    init(box: Mailbox, request: RecordRequest, close: @escaping () -> Void) {
        (self.box, self.request, self.close) = (box, request, close)
        _shown = State(initialValue: request.sitting)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                if shown != nil, request.sitting == nil { IconButton(title: "Revenir aux records", symbol: "chevron.left") { shown = nil } }
                VStack(alignment: .leading, spacing: 2) {
                    Text(shown == nil ? "Tes records" : "Partager").font(.pli(17, 700)).accessibilityAddTraits(.isHeader)
                    Text(shown == nil ? "Comparés à toi seul, et gardés sur ce Mac" : "Rien que ces chiffres : ni nom, ni adresse").font(.pli(12.5)).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 0)
                CloseButton(close: close)
            }.padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 14)
            if let shown { BoastPreview(box: box, sitting: shown) } else if box.journal.isEmpty { nothing } else { all }
        }
        .frame(width: 420).animation(.easeOut(duration: 0.12), value: shown)
    }

    private var nothing: some View {
        VStack(spacing: 16) {
            Text("Rien encore. Fais le tri une première fois, et tes chiffres arriveront ici.").font(.pli(13.5)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Button("Faire le tri") { app.sort() }.buttonStyle(.pliPrimary)
        }.padding(.horizontal, 40).padding(.top, 14).padding(.bottom, 28).frame(maxWidth: .infinity)
    }

    @ViewBuilder private var all: some View {
        let journal = box.journal, now = box.clock(), week = journal.week(now), before = journal.week(now, ago: 1)
        VStack(alignment: .leading, spacing: 8) {
            Text("Cette semaine").font(.pli(12.5, 700)).accessibilityAddTraits(.isHeader)
            HStack(spacing: 0) {
                number(week.replies, week.replies > 1 ? "réponses" : "réponse")
                number(week.treated, week.treated > 1 ? "discussions réglées" : "discussion réglée")
                number(week.quick, "en moins de 2 min")
            }.padding(.vertical, 13).background(Theme.fill, in: .rect(cornerRadius: 12, style: .continuous))
            if let gain = gain(week, before) { Label(gain, systemImage: "arrow.up.right").font(.pli(12.5, 550)).foregroundStyle(Theme.primary).padding(.top, 2) }
        }.padding(.horizontal, 20)
        VStack(alignment: .leading, spacing: 2) {
            Text("Records").font(.pli(12.5, 700)).accessibilityAddTraits(.isHeader).padding(.horizontal, 10).padding(.bottom, 3)
            line("envelope.open", "Inbox vidée le plus vite", journal.fastest.map { (Sorting.duration($0.seconds), "\($0.count) discussions, \(Dates.dueDay($0.date, now: now))") }, "Vide Inbox en une fois pour poser le premier")
            line("rectangle.stack", "Le plus grand tri", journal.biggest.map { ("\($0.count) discussions", "en \(Sorting.duration($0.seconds)), \(Dates.dueDay($0.date, now: now))") }, "À partir de 5 discussions d’affilée")
            line("arrowshape.turn.up.left", "La meilleure semaine", journal.bestWeek().map { (plural($0.replies, "réponse"), "semaine du \(day($0.monday))") }, "Elle se compte dès ta première réponse")
        }.padding(.horizontal, 10).padding(.top, 20)
        HStack {
            Button("Effacer…", action: clear).buttonStyle(.pliQuiet)
            Spacer()
            if let best = journal.fastest { Button("Partager…") { shown = best }.buttonStyle(.pli) }
        }.padding(.leading, 10).padding(.trailing, 20).padding(.top, 14).padding(.bottom, 18)
    }

    private func number(_ count: Int, _ name: String) -> some View {
        VStack(spacing: 2) {
            Text("\(count)").font(.pli(22, 700)).monospacedDigit()
            Text(name).font(.pli(11.5)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.85)
        }.padding(.horizontal, 4).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
    /// Seulement si c'est mieux. Sinon, on n'en dit rien.
    private func gain(_ week: Journal.Week, _ before: Journal.Week) -> String? {
        if before.replies > 0, week.replies > before.replies { return "\(plural(week.replies - before.replies, "réponse")) de plus que la semaine dernière au même jour" }
        if before.treated > 0, week.treated > before.treated { return "\(plural(week.treated - before.treated, "discussion réglée", "discussions réglées")) de plus que la semaine dernière au même jour" }
        return nil
    }
    private func line(_ symbol: String, _ title: String, _ best: (value: String, detail: String)?, _ hint: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(best == nil ? Theme.muted : Theme.primary).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.pli(13.5, 600))
                Text(best?.detail ?? hint).font(.pli(12)).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 8)
            if let best { Text(best.value).font(.pli(13.5, 700)).monospacedDigit().fixedSize() }
        }.padding(.horizontal, 10).frame(height: 48).accessibilityElement(children: .combine)
    }
    private func day(_ date: Date) -> String { date.formatted(.dateTime.locale(.init(identifier: "fr_FR")).day().month(.wide)) }
    private func clear() {
        app.ask("Effacer tes records ?", "Tes chiffres repartiront de zéro. Tes e-mails ne changent pas.", "Effacer") { box.clearJournal() }
    }
}

/* --- La carte à partager --- */

/// Ce qu'on verra, puis de quoi l'envoyer ou le garder. L'image se fait ici : rien ne passe par un serveur.
private struct BoastPreview: View {
    var box: Mailbox
    var sitting: Journal.Sitting
    @State private var image: NSImage?
    @State private var file: URL?

    var body: some View {
        VStack(spacing: 16) {
            Group { if let image { Image(nsImage: image).resizable() } else { Theme.fill } }
                .aspectRatio(16 / 9, contentMode: .fit).clipShape(.rect(cornerRadius: 12, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.border) }
                .accessibilityLabel("Tout est traité en \(Sorting.duration(sitting.seconds)) avec Pli")
            HStack(spacing: 8) {
                Spacer()
                Button("Enregistrer…", action: save).buttonStyle(.pli)
                if let file, let image { ShareLink(item: file, preview: SharePreview("Tout est traité avec Pli", image: Image(nsImage: image))) { Text("Partager…") }.buttonStyle(.pliPrimary) }
            }.disabled(image == nil)
        }
        .padding(.horizontal, 20).padding(.bottom, 18)
        .task { if let made = Boast.make(sitting) { (image, file) = (made.image, Boast.write(made.png)) } }
    }

    private func save() {
        guard let file else { return }
        Task {
            let panel = NSSavePanel()
            (panel.nameFieldStringValue, panel.directoryURL, panel.allowedContentTypes) = (file.lastPathComponent, .picturesDirectory, [.png])
            guard await panel.ask(), let url = panel.url else { return }
            do { try Data(contentsOf: file).write(to: url, options: .atomic); box.say("Enregistré : \(url.lastPathComponent)") }
            catch { box.say("L’image n’a pas pu être enregistrée. Choisis un autre dossier.") }
        }
    }
}

/// L'image : 1200 × 675, le format que tous les réseaux affichent en entier.
@MainActor enum Boast {
    static func make(_ sitting: Journal.Sitting) -> (image: NSImage, png: Data)? {
        let renderer = ImageRenderer(content: Card(sitting: sitting).environment(\.colorScheme, .dark))
        renderer.scale = 2
        guard let drawn = renderer.cgImage, let png = NSBitmapImageRep(cgImage: drawn).representation(using: .png, properties: [:]) else { return nil }
        return (NSImage(cgImage: drawn, size: NSSize(width: 600, height: 337.5)), png)
    }
    static func write(_ png: Data) -> URL? {
        let folder = FileManager.default.temporaryDirectory.appending(path: "partage")
        let file = folder.appending(path: "Tout est traité avec Pli.png")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try png.write(to: file, options: .atomic)
            return file
        } catch { return nil }
    }

    private struct Card: View {
        var sitting: Journal.Sitting
        var body: some View {
            let side = Theme.Side.of(.dark)
            ZStack {
                side.background
                Lining(motif: .of("pli"), color: side.lining)
                HStack(spacing: 34) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Tout est traité").font(.pliDisplay(46)).tracking(-1.4).foregroundStyle(.white)
                        Text("en \(Sorting.duration(sitting.seconds))").font(.pliDisplay(sitting.seconds < 30 || sitting.seconds >= 5400 ? 31 : 46)).tracking(-1.2).foregroundStyle(Theme.signal).lineLimit(1).minimumScaleFactor(0.6)
                        Text("\(sitting.count) discussions réglées, une à la fois").font(.pli(15, 500)).foregroundStyle(.white.opacity(0.74)).padding(.top, 14)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    ClosingEnvelope.closed.frame(width: 168, height: 135)
                }.padding(.horizontal, 46).padding(.bottom, 34)
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Text("Pli").font(.pliDisplay(20)).tracking(-0.5).foregroundStyle(.white)
                    Text("Tes e-mails Gmail plus vite, et avec plaisir").font(.pli(12.5, 500)).foregroundStyle(.white.opacity(0.62))
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(.horizontal, 46).padding(.bottom, 30)
            }.frame(width: 600, height: 337.5).clipped()
        }
    }
}
