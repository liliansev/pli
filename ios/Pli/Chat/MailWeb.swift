import PliKit
import SwiftUI

/// Les aperçus dont la page a donné sa première mesure, dans cette discussion seulement.
struct RenderedMail: PreferenceKey {
    static let defaultValue: Set<String> = []
    static func reduce(value: inout Set<String>, nextValue: () -> Set<String>) { value.formUnion(nextValue()) }
}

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
    /// Le dépliage révèle la suite de la même page, sans recharger le mail.
    var crop = Crop.small
    var expanded = false
    @Binding var isTall: Bool
    /// Le fond de l'e-mail, quand ce n'est pas celui de la bulle : elle le prolonge jusqu'à son pied.
    @Binding var sheet: Color?
    var rounding: CGFloat = 0
    var isTarget = false
    var preparing = false
    var open: () -> Void = {}
    @State private var size = MailSize()
    @State private var pictures: [Int: String] = [:]
    /// Près de l'écran : une page par e-mail coûte cher, celles qu'on ne voit pas attendent.
    @State private var near: Bool?
    private var isNear: Bool { near ?? isTarget }
    @State private var fallback = false

    /// Un premier lancement de WebKit peut prendre quelques centaines de
    /// millisecondes. Réserver le texte de secours aux pages vraiment bloquées.
    static let previewTimeout: Duration = .milliseconds(1600)

    /// Du bord de la carte à son texte.
    static let inset: CGFloat = 14
    static let control: CGFloat = 44

    private var showsImages: Bool { app.shownImages.contains(message.id) }
    private var images: Bool { !preparing && ShowImages.isAllowed(for: message, box, app) }
    private var paint: MailPaint? {
        guard scheme == .dark, Look.shared.darkensMail, !app.plainMails.contains(message.id) else { return nil }
        return MailPaint(paper: UIColor(isFull ? Theme.background : Theme.bubble), ink: UIColor(Theme.foreground), link: UIColor(Theme.link))
    }

    private var page: String {
        // Les images glissées dans l'e-mail voyagent en pièces jointes. Leur place est marquée : le texte n'attend pas leur arrivée.
        let html = Reader.placing(message.embedded.map { ($0.file.cid ?? "", "\(Reader.blank)#pli-\($0.place)-") }, in: Reader.page(message, images: images, own: !isFull).html)
        // Dans la discussion, l'appui long ouvre le menu de la bulle : le texte ne se sélectionne qu'en grand.
        let zoom = isFull ? "maximum-scale=5" : "maximum-scale=1"
        // Le texte suit le réglage de l'iPhone. Au-delà, les colonnes d'une newsletter éclatent : la page s'agrandit à deux doigts.
        let scale = type == .large ? 100 : Int(min(max(UIFontMetrics(forTextStyle: .body).scaledValue(for: 100), 90), 170))
        return """
            <!doctype html><html data-pli-mail style="opacity:0!important"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, minimum-scale=1, \(zoom), shrink-to-fit=no"><meta http-equiv="Content-Security-Policy" content="\(Reader.policy(images: images))"><meta name="referrer" content="no-referrer">
            <style>html{\(isFull ? "" : "overflow:hidden;-webkit-user-select:none;")-webkit-text-size-adjust:\(scale)%}body{margin:0;background:#fff;color:#1a2036;font:16px/1.5 -apple-system,sans-serif;overflow-wrap:anywhere}img{max-width:100%}</style></head>\(html)</html>
            """
    }
    private func readPictures() async {
        await withTaskGroup(of: (Int, String)?.self) { group in
            for (place, file) in message.embedded where pictures[place] == nil {
                group.addTask { await box.picture(file).map { (place, "data:\(file.mime);base64,\($0.base64EncodedString())") } }
            }
            for await case let (place, picture)? in group { pictures[place] = picture }
        }
    }

    var body: some View {
        if preparing {
            WebPage(id: message.id, cache: pages, html: page, pictures: [:], paint: paint, hidesBlanks: true, size: $size, follow: app.follow)
                .preference(key: RenderedMail.self, value: size.height > 0 ? [message.id] : [])
        } else if isFull { full } else { preview }
    }
    private var full: some View {
        VStack(spacing: 0) {
            if !app.session.isPresentation, !images, Reader.page(message, images: false, own: false).hasRemote { blocked }
            WebPage(id: message.id, cache: pages, html: page, pictures: pictures, paint: paint, hidesBlanks: !images, isFree: true, size: $size, follow: app.follow)
                .animation(.easeOut(duration: 0.13)) { $0.opacity(size.height > 0 ? 1 : 0) }
                .ignoresSafeArea(edges: .bottom)
        }
        .background(size.height == 0 || paint != nil ? Theme.background : .white)
        .overlay { if size.height == 0 { ReadingProgress() } }
        .task(id: box.isOffline) { await readPictures() }
    }
    /// La suite et la page changent de hauteur dans le même tracé. Sinon
    /// l’arrivée du chevron remonte tout le texte d’un cran.
    private var measurement: Binding<MailSize> {
        Binding(get: { size }, set: { value in
            size = value
            let tall = value.shown > crop.most
            if isTall != tall { isTall = tall }
        })
    }

    private var preview: some View {
        let known = size.height > 0 ? size : pages.size(message.id, width: width)
        var layout = known ?? size
        let drawn = size.height > 0 || (known != nil && !showsImages && pages.hasPage(message.id))
        let plain = fallback && !drawn
        let height = known?.shown ?? crop.kept
        let isLong = height > crop.most
        let cropped = isLong && !expanded
        // Si un lien affleure à droite, prolonger le papier de la bulle jusqu'au
        // premier élément du mail, sans remettre la marge colorée de l'expéditeur.
        let clearance = Self.control + 3
        let head: CGFloat
        if isLong, layout.corner - layout.top < clearance {
            layout.top = max(layout.top, min(layout.first, layout.corner))
            head = clearance - max(0, layout.corner - layout.top)
        } else { head = 0 }
        let paper = paint == nil ? sheet ?? .white : Theme.bubble
        // Une page blanche posée dans la bulle a ses coins ; une page de la couleur de la bulle n'en montre pas.
        let foot: CGFloat = paint == nil && sheet == nil ? 12 : 0
        // Un moteur très lent peut finir après l’apparition du texte simple.
        // Dans ce cas, garder la hauteur déjà visible pour la longue newsletter.
        let limit = crop.kept - head
        let cut = layout.cut(limit)
        let shown = cropped ? (fallback ? limit : cut.height.rounded()) : max(known == nil ? height : layout.shown, 40)
        return ZStack(alignment: .top) {
            plain ? Theme.bubble : paper
            if isNear {
                WebPage(id: message.id, cache: showsImages ? nil : pages, html: page, pictures: pictures, paint: paint, hidesBlanks: !images, shown: layout.top..<(layout.top + shown), size: measurement, follow: app.follow)
                    // WebKit dessine dès le début toute la zone visible. À 60 points,
                    // il ne restait que l’en-tête le temps de repeindre le reste.
                    .frame(height: max(layout.height, shown, 60)).offset(y: -layout.top)
                    .opacity(drawn ? 1 : 0)
                    .allowsHitTesting(drawn).accessibilityHidden(!drawn)
            }
            if plain, isNear || expanded {
                let text = Reader.plain(message)
                let body = text.isEmpty ? message.snippet : text
                Text(expanded ? body : String(body.prefix(1800)))
                    .font(.pli(16)).foregroundStyle(Theme.foreground)
                    .fixedSize(horizontal: false, vertical: expanded)
                    .padding(Self.inset).padding(.top, Self.control - Self.inset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(height: plain && expanded ? nil : shown, alignment: .top).clipped()
        .padding(.top, head).background(paper)
        .overlay(alignment: .bottom) { if cropped, size.height > 0, !cut.isClean || fallback { Veil(color: paper).contentShape(.rect).onTapGesture(perform: open) } }
        .clipShape(.rect(topLeadingRadius: rounding, bottomLeadingRadius: foot, bottomTrailingRadius: foot, topTrailingRadius: rounding, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if isTall {
                Button { app.reading = message } label: {
                    Label("Lire en grand", systemImage: "arrow.up.left.and.arrow.down.right")
                        .labelStyle(.iconOnly).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.foreground)
                        .frame(width: 30, height: 30).glassEffect(.overChat.interactive(), in: .circle)
                        .frame(width: Self.control, height: Self.control).contentShape(.rect)
                }.buttonStyle(.plain)
            }
        }
        .preference(key: RenderedMail.self, value: size.height > 0 || plain ? [message.id] : [])
        .onNearness { near = $0 }
        // Si le rendu tarde, le texte de secours se déplie lui aussi.
        .task(id: isNear && !drawn) {
            guard isNear, !drawn else { return }
            do { try await Task.sleep(for: Self.previewTimeout) } catch { return }
            if size.height == 0, !drawn { fallback = true }
        }
        .onChange(of: images) { fallback = false }
        .onChange(of: plain || (isLong && known != nil), initial: true) { _, now in if isTall != now { isTall = now } }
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
        !app.session.isPresentation && (app.shownImages.contains(message.id) || box.loadsImages(of: message))
    }
    /// Cet e-mail a des images, et elles attendent.
    static func isNeeded(for message: Message, _ box: Mailbox, _ app: AppModel) -> Bool {
        !app.session.isPresentation && !isAllowed(for: message, box, app) && Reader.page(message, images: false, own: true).hasRemote
    }

    var body: some View {
        Menu {
            Button("Cette fois") { app.shownImages.insert(message.id) }
            // Un indésirable, ou qui écrit sous mon adresse : l'accord se donne à chaque fois.
            if !box.isDoubtful(message) { Button("Toujours pour cet expéditeur") { box.trustImages(message.from.email) } }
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
