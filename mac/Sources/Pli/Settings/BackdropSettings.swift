import PliKit
import SwiftUI

/// Le fond des discussions : un motif, sa couleur, ou une photo.
struct BackdropSettings: View {
    @Bindable private var look = Look.shared
    @State private var refused = false
    @State private var reading = false

    var body: some View {
        SettingsGroup(title: "Fond des discussions") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                ForEach(Motif.allCases) { motif in
                    BackdropTile(motif: motif, selected: look.motif == motif) {
                        if motif == .photo, look.photo == nil { choose() } else { look.motif = motif }
                    }
                }
            }.padding(.top, 13)
            HStack(spacing: 6) {
                Text(look.motif.title).font(.pli(13, 700)).foregroundStyle(Theme.primary)
                Text(detail).settingsHint()
                Spacer(minLength: 0)
                if reading { ProgressView().controlSize(.small) }
            }.frame(minHeight: 20).padding(.top, 8).padding(.bottom, 11).accessibilityElement(children: .combine)
            Divider()
            if look.motif == .photo {
                SettingsRow(title: "Photo", detail: "Une copie reste sur ce Mac, nulle part ailleurs.") {
                    HStack(spacing: 8) {
                        Button("Retirer") { look.removePhoto() }.buttonStyle(.pliQuiet)
                        Button("Changer…", action: choose).buttonStyle(.pli)
                    }.disabled(reading)
                }
                Divider()
                SettingsToggle(title: "Estomper la photo", detail: "Un voile, pour que les messages ressortent mieux.", isOn: $look.softensPhoto)
            } else {
                SettingsRow(title: "Couleur", detail: look.paper.title) {
                    HStack(spacing: 7) { ForEach(Paper.allCases) { paper in PaperDot(paper: paper, selected: look.paper == paper) { look.paper = paper } } }
                }
            }
        }
        .onAppear { look.loadPhoto() }
        .alert("Cette image ne s’ouvre pas", isPresented: $refused) { Button("OK", role: .cancel) {} } message: { Text("Choisis une photo au format JPEG, PNG ou HEIC.") }
    }

    private var detail: String {
        switch look.motif {
        case .varied: look.density == .zen ? "Chaque personne a le sien. En Zen, le fond reste uni." : "Chaque personne garde le sien."
        case .plain: "Une couleur, sans motif."
        case .photo: "Derrière toutes tes discussions."
        default: "Le même dans toutes tes discussions."
        }
    }

    private func choose() {
        Task {
            guard let url = await LocalFile.choosePhoto() else { return }
            reading = true
            refused = !(await look.usePhoto(url))
            reading = false
        }
    }
}

private struct BackdropTile: View {
    let motif: Motif
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            picture.frame(maxWidth: .infinity).frame(height: 52)
                .clipShape(.rect(cornerRadius: 9, style: .continuous))
                .padding(3)
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(selected ? Theme.primary : hovering ? Theme.muted : Theme.border, lineWidth: selected ? 2 : 1)
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { hovering = $0 }.help(motif.title)
        .accessibilityLabel("Fond \(motif.title)").accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var picture: some View {
        let ground = Look.shared.paper.ground(Look.shared.palette)
        switch motif {
        case .varied:
            HStack(spacing: 0) { ForEach([Motif.waves, .cross, .rings]) { tile($0, ground) } }
        case .photo:
            if let photo = Look.shared.photo {
                ZStack { Backdrop.Photo(image: photo); if Look.shared.softensPhoto { Backdrop.veil(scheme) } }
            } else {
                ZStack {
                    ground.chat
                    Image(systemName: "photo.badge.plus").font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.muted)
                }
            }
        default: tile(motif, ground)
        }
    }

    /// Le motif un peu réduit et repassé deux fois : on le reconnaît d'un coup d'œil.
    private func tile(_ motif: Motif, _ ground: Ground) -> some View {
        ground.chat.overlay {
            GeometryReader { area in
                ZStack { Lining(motif: motif, color: ground.lining); Lining(motif: motif, color: ground.lining) }.frame(width: area.size.width / 0.7, height: area.size.height / 0.7).scaleEffect(0.7, anchor: .topLeading)
            }
        }.clipped()
    }
}

private struct PaperDot: View {
    let paper: Paper
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Circle().fill(paper.swatch(Look.shared.theme)).frame(width: 22, height: 22)
                .overlay { Circle().strokeBorder(.black.opacity(0.08)) }
                .padding(3)
                .overlay { Circle().strokeBorder(selected ? Theme.primary : hovering ? Theme.muted : .clear, lineWidth: 2) }
                .contentShape(.circle)
        }
        .buttonStyle(.plain).onHover { hovering = $0 }.help(paper.title)
        .accessibilityLabel("Couleur \(paper.title)").accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}
