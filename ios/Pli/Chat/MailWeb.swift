import PliKit
import SwiftUI

/// Un e-mail mis en page, dans sa bulle ou en grand.
struct MailWeb: View {
    @Environment(AppModel.self) private var app
    @Environment(MailPages.self) private var pages
    @Environment(\.colorScheme) private var scheme
    /// La page écrit son texte à cette taille.
    @Environment(\.dynamicTypeSize) private var type
    var box: Mailbox
    var message: Message
    var isFull = false
    var width: CGFloat = 0
    /// Dans la discussion, un e-mail long n'est qu'un aperçu : la suite se lit en grand.
    var crop = Crop.small
    @Binding var isTall: Bool
    /// Le fond de l'e-mail, quand ce n'est pas celui de la bulle : elle le prolonge jusqu'à son pied.
    @Binding var sheet: Color?
    var rounding: CGFloat = 0
    var open: () -> Void = {}
    @State private var size = MailSize()
    @State private var pictures: [Int: String] = [:]
    /// Près de l'écran : une page par e-mail coûte cher, celles qu'on ne voit pas attendent.
    @State private var isNear = false

    /// Du bord de la carte à son texte.
    static let inset: CGFloat = 14

    private var showsImages: Bool { app.shownImages.contains(message.id) }
    private var images: Bool { ShowImages.isAllowed(for: message, box, app) }
    private var paint: MailPaint? {
        guard scheme == .dark, Look.shared.darkensMail, !app.plainMails.contains(message.id) else { return nil }
        return MailPaint(paper: UIColor(isFull ? Theme.background : Theme.bubble), ink: UIColor(Theme.foreground), link: UIColor(Theme.link))
    }

    /// Les images glissées dans l'e-mail voyagent en pièces jointes. Leur place est marquée : le texte n'attend pas leur arrivée.
    private var embedded: [(place: Int, file: Attachment, name: String)] {
        message.attachments.enumerated().compactMap { index, file in
            guard let cid = file.cid else { return nil }
            // L'e-mail écrit parfois l'identifiant autrement : « %40 » pour « @ ».
            let names = [cid, cid.replacing("@", with: "%40"), cid.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed) ?? cid]
            return names.first { message.html.range(of: "cid:\($0)", options: .caseInsensitive) != nil }.map { (index, file, $0) }
        }.sorted { $0.name.count > $1.name.count } // « image1 » est aussi le début de « image10 ».
    }
    private var page: String {
        var html = Reader.page(message, images: images, own: !isFull).html
        for (place, _, name) in embedded { html = html.replacingOccurrences(of: "cid:\(name)", with: "\(Reader.blank)#pli-\(place)-", options: .caseInsensitive) }
        // Dans la discussion, l'appui long ouvre le menu de la bulle : le texte ne se sélectionne qu'en grand.
        let zoom = isFull ? "maximum-scale=5" : "maximum-scale=1"
        // Le texte suit le réglage de l'iPhone. Au-delà, les colonnes d'une newsletter éclatent : la page s'agrandit à deux doigts.
        let scale = type == .large ? 100 : Int(min(max(UIFontMetrics(forTextStyle: .body).scaledValue(for: 100), 90), 170))
        return """
            <!doctype html><html data-pli-mail><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, minimum-scale=1, \(zoom), shrink-to-fit=no"><meta http-equiv="Content-Security-Policy" content="\(Reader.policy(images: images))"><meta name="referrer" content="no-referrer">
            <style>html{\(isFull ? "" : "overflow:hidden;-webkit-user-select:none;")-webkit-text-size-adjust:\(scale)%}body{margin:0;background:#fff;color:#1a2036;font:16px/1.5 -apple-system,sans-serif;overflow-wrap:anywhere}img{max-width:100%}</style></head>\(html)</html>
            """
    }
    private func readPictures() async {
        await withTaskGroup(of: (Int, String)?.self) { group in
            for (place, file, _) in embedded where pictures[place] == nil {
                group.addTask { await box.picture(file).map { (place, "data:\(file.mime);base64,\($0.base64EncodedString())") } }
            }
            for await case let (place, picture)? in group { pictures[place] = picture }
        }
    }

    var body: some View {
        if isFull { full } else { preview }
    }
    private var full: some View {
        VStack(spacing: 0) {
            if !images, Reader.page(message, images: false, own: false).hasRemote { blocked }
            WebPage(id: message.id, html: page, pictures: pictures, paint: paint, hidesBlanks: !images, isFree: true, size: $size, follow: app.follow)
                .opacity(size.height > 0 ? 1 : 0).ignoresSafeArea(edges: .bottom)
        }
        .background(paint == nil ? .white : Theme.background).overlay { if size.height == 0 { ProgressView() } }.task(id: box.isOffline) { await readPictures() }
    }
    private var preview: some View {
        let estimate = pages.height(message.id, width: width) ?? crop.kept
        let height = size.height > 0 ? size.shown : estimate
        let isLong = height > crop.most
        let paper = paint == nil ? sheet ?? .white : Theme.bubble
        // Une page blanche posée dans la bulle a ses coins ; une page de la couleur de la bulle n'en montre pas.
        let foot: CGFloat = paint == nil && sheet == nil ? 12 : 0
        let cut = size.cut(crop.kept), shown = isLong ? cut.height.rounded() : max(height, 40)
        return ZStack(alignment: .top) {
            size.height > 0 ? paper : Theme.bubble
            if isNear {
                WebPage(id: message.id, cache: showsImages ? nil : pages, html: page, pictures: pictures, paint: paint, hidesBlanks: !images, size: $size, follow: app.follow)
                    .frame(height: max(size.height, 60)).offset(y: -size.top).opacity(size.height > 0 ? 1 : 0).animation(.easeOut(duration: 0.12), value: size.height > 0)
            }
        }
        .frame(height: shown, alignment: .top).clipped()
        .overlay(alignment: .bottom) { if isLong, size.height > 0 { Veil(color: paper).opacity(cut.isClean ? 0 : 1).contentShape(.rect).onTapGesture(perform: open) } }
        .clipShape(.rect(topLeadingRadius: rounding, bottomLeadingRadius: foot, bottomTrailingRadius: foot, topTrailingRadius: rounding, style: .continuous))
        .onNearness { isNear = $0 }
        .onChange(of: isLong && size.height > 0, initial: true) { _, now in if isTall != now { isTall = now } }
        .onChange(of: tone, initial: true) { _, now in sheet = now }
        // Le réseau est revenu : celles qui manquaient se redemandent.
        .task(id: [isNear, box.isOffline]) { if isNear { await readPictures() } }
        .accessibilityElement(children: .contain).accessibilityLabel("E-mail : \(message.subject.isEmpty ? "sans objet" : message.subject)")
    }

    /// Seulement un fond très clair : l'heure, écrite par-dessus, garde un contraste de 4,5.
    private var tone: Color? {
        guard scheme == .light, size.paper.count == 3, let low = size.paper.min(), let high = size.paper.max(), low >= 218, high - low <= 24, low < 255 else { return nil }
        return Color(.sRGB, red: size.paper[0] / 255, green: size.paper[1] / 255, blue: size.paper[2] / 255)
    }

    private var blocked: some View {
        HStack(spacing: 14) {
            Label("Images bloquées", systemImage: "photo").foregroundStyle(Theme.muted)
            Spacer(minLength: 0)
            ShowImages(box: box, message: message, name: "Afficher").frame(minHeight: 44)
        }
        .font(.pli(13, 600)).lineLimit(1).padding(.horizontal, 14).foregroundStyle(Theme.primary).overlay(alignment: .bottom) { Theme.border.frame(height: 1) }
    }
}

/// Montrer les images d'un e-mail : cette fois, ou toujours pour cet expéditeur.
struct ShowImages: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var message: Message
    var name = "Afficher les images"
    /// Faute de place, l'image suffit.
    var isShort = false

    static func isAllowed(for message: Message, _ box: Mailbox, _ app: AppModel) -> Bool {
        app.shownImages.contains(message.id) || !isDoubtful(message, box) && (!box.preferences.blockImages || box.preferences.imageSenders.contains(message.from.email))
    }
    /// Un spam, ou un message qui se fait passer pour moi : ses images diraient à l'expéditeur que l'adresse est lue. Aucun réglage ne vaut accord, il se donne à chaque fois.
    private static func isDoubtful(_ message: Message, _ box: Mailbox) -> Bool { box.view == "SPAM" && !box.isSearching || box.mine.usurped(message.meta) }
    /// Cet e-mail a des images, et elles attendent.
    static func isNeeded(for message: Message, _ box: Mailbox, _ app: AppModel) -> Bool {
        !isAllowed(for: message, box, app) && Reader.page(message, images: false, own: true).hasRemote
    }

    var body: some View {
        Menu {
            Button("Cette fois") { app.shownImages.insert(message.id) }
            if !Self.isDoubtful(message, box) { Button("Toujours pour cet expéditeur") { box.trustImages(message.from.email) } }
        } label: {
            if isShort { Image(systemName: "photo").font(.system(size: 17, weight: .medium)).frame(minWidth: 44, minHeight: 44) } else { Text(name) }
        }.accessibilityLabel("Afficher les images")
    }
}

/// En sombre, un e-mail mis en page prend nos couleurs. Il peut garder les siennes.
struct OwnColors: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    var id: String
    var body: some View {
        if scheme == .dark, Look.shared.darkensMail {
            Button(app.plainMails.contains(id) ? "Adapter les couleurs au mode sombre" : "Voir les couleurs d’origine", systemImage: "circle.lefthalf.filled") { app.plainMails.formSymmetricDifference([id]) }
        }
    }
}

/// La suite se devine sous un voile court : il ne cache pas ce qu'on peut déjà lire.
struct Veil: View {
    var color: Color
    var body: some View { LinearGradient(colors: [color.opacity(0), color], startPoint: .top, endPoint: .bottom).frame(height: 44).accessibilityHidden(true) }
}
