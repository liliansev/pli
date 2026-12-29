import PliKit
import SwiftUI

/// Un nouveau message, un transfert ou un brouillon. Fermer le garde en brouillon : rien ne se perd.
struct ComposeView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    var box: Mailbox
    @Bindable var model: ComposeModel
    @State private var copies = false
    @State private var isAttaching = false
    @FocusState private var part: Part?
    enum Part: Hashable { case to, cc, bcc, subject, text }

    var body: some View {
        // On cherche quelqu'un : les noms prennent la place du reste, comme dans un carnet.
        let found = suggestions
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if part != .cc && part != .bcc || found.isEmpty { people("À", $model.to, $model.typedTo, .to) { if !copies { Button("Cc / Cci") { copies = true }.buttonStyle(.word).font(.pli(14, 600)).foregroundStyle(Theme.muted).padding(.vertical, -4) } } }
                    if copies {
                        if part != .bcc || found.isEmpty, part != .to || found.isEmpty { people("Cc", $model.cc, $model.typedCc, .cc) {} }
                        if part == .bcc || found.isEmpty { people("Cci", $model.bcc, $model.typedBcc, .bcc) {} }
                    }
                    if !found.isEmpty { ForEach(found, id: \.email) { suggestion($0) } } else { rest }
                }
            }
            .scrollDismissesKeyboard(.interactively).background(Theme.background)
            .safeAreaBar(edge: .bottom, spacing: 0) { bar }
            .navigationTitle(model.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { dismiss() } label: { TopIcon("Fermer", "xmark") } }
                // Rien d'écrit : la croix suffit. Un brouillon qu'on vient de vider, lui, se supprime.
                if !model.isBlank || !model.isUnchanged { ToolbarItem(placement: .topBarTrailing) { Button { delete() } label: { TopIcon("Supprimer ce message", "trash") } } }
            }
        }
        .onAppear { copies = model.hasCopies; part = model.to.isEmpty ? .to : model.subject.isEmpty ? .subject : .text }
        .task(id: model.from) { await model.loadSignature() }
        .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(5)); model.backUp() } }
        .onChange(of: part) { old, _ in commit(old) }
        .onChange(of: model.isDone) { _, done in if done { dismiss() } }
        .onChange(of: model.error) { _, now in if let now { AccessibilityNotification.Announcement(now).post() } }
        .sensoryFeedback(trigger: model.error) { _, now in now == nil ? nil : .error }
        .onDisappear {
            guard !model.isDone else { return }
            let late = isAttaching
            Task { await model.close(); if late { box.say("Le fichier n’était pas prêt : il n’est pas dans le brouillon.") } }
        }
    }

    private func delete() {
        if model.isUnchanged || model.isBlank { return model.discard() }
        app.ask("Supprimer ce message ?", "Ce que tu as écrit sera perdu.", "Supprimer") { model.discard() }
    }

    /* --- À qui --- */

    private func people(_ title: String, _ list: Binding<[Address]>, _ typed: Binding<String>, _ line: Part, @ViewBuilder _ more: () -> some View) -> some View {
        row {
            Text(title).font(.pli(15)).foregroundStyle(Theme.muted).frame(minWidth: 26, minHeight: 36, alignment: .leading).accessibilityHidden(true)
            Wrap(spacing: 6) {
                ForEach(list.wrappedValue, id: \.email) { person in
                    Button { list.wrappedValue.removeAll { $0.email == person.email } } label: {
                        HStack(spacing: 6) { Text(displayName(person)).font(.pli(15, 550)).lineLimit(1); Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.muted) }
                            .padding(.horizontal, 12).frame(minHeight: 36).background(Theme.accent, in: .capsule).contentShape(Rectangle().inset(by: -4))
                    }.buttonStyle(.press).accessibilityLabel("Retirer \(displayName(person))")
                }
                TextField("", text: typed).font(.pli(15)).focused($part, equals: line).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.next)
                    .frame(minWidth: 120, minHeight: 36).accessibilityLabel(title)
                    .onSubmit { submit(line) }
                    .onChange(of: typed.wrappedValue) { _, text in if text.contains(where: { ",;\n".contains($0) }) { commit(line) } }
            }
            more()
        }.contentShape(.rect).onTapGesture { part = line }
    }
    private var suggestions: [Address] {
        guard let (list, typed) = line(part), !typed.wrappedValue.allSatisfy(\.isWhitespace) else { return [] }
        return Mailbox.suggest(box.contacts, typed.wrappedValue, except: Set(list.wrappedValue.map(\.email)))
    }
    private func line(_ part: Part?) -> (Binding<[Address]>, Binding<String>)? {
        switch part { case .to: ($model.to, $model.typedTo); case .cc: ($model.cc, $model.typedCc); case .bcc: ($model.bcc, $model.typedBcc); default: nil }
    }
    private func suggestion(_ person: Address) -> some View {
        Button { add(person) } label: {
            HStack(spacing: 14) {
                Avatar(kind: .person, people: [person], size: 36)
                VStack(alignment: .leading, spacing: 1) { Text(displayName(person)).font(.pli(15, 600)); Text(person.email).font(.pli(13)).foregroundStyle(Theme.muted) }.lineLimit(1)
                Spacer(minLength: 0)
            }.padding(.horizontal, 16).padding(.vertical, 9)
        }.buttonStyle(.row)
    }
    /// Une adresse tapée en entier est celle qu'on veut, même si une autre lui ressemble. Sinon, la première proposée.
    private func submit(_ part: Part) {
        guard let (_, typed) = line(part) else { return }
        let (valid, rest) = readTypedAddresses(typed.wrappedValue)
        if valid.isEmpty || !rest.isEmpty, let first = suggestions.first { return add(first) }
        commit(part)
        if typed.wrappedValue.isEmpty { self.part = part == .to && model.subject.isEmpty ? .subject : .text }
    }
    private func add(_ person: Address) {
        guard let (list, typed) = line(part) else { return }
        model.error = nil
        if !list.wrappedValue.contains(where: { $0.email == person.email }) { list.wrappedValue.append(person) }
        typed.wrappedValue = ""
    }
    /// Une liste tapée ou collée devient autant de pastilles. Ce qui n'est pas une adresse reste à corriger.
    private func commit(_ part: Part?) {
        guard let (list, typed) = line(part) else { return }
        let (valid, rest) = readTypedAddresses(typed.wrappedValue)
        guard !valid.isEmpty || typed.wrappedValue.contains(where: { ",;\n".contains($0) }) else { return }
        for person in valid where !list.wrappedValue.contains(where: { $0.email == person.email }) { list.wrappedValue.append(box.contacts.first { $0.email == person.email } ?? person) }
        typed.wrappedValue = rest
    }

    /* --- Le message --- */

    @ViewBuilder private var rest: some View {
        if box.me.aliases.count > 1 {
            row {
                Text("De").font(.pli(15)).foregroundStyle(Theme.muted).frame(minWidth: 26, minHeight: 36, alignment: .leading)
                HStack(spacing: 6) { Text(model.sender).font(.pli(15)).lineLimit(1).truncationMode(.middle); Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted) }
                    .foregroundStyle(Theme.foreground).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .opensMenu("Envoyer depuis", value: model.sender) { Picker("Envoyer depuis", selection: $model.sender) { ForEach(box.me.aliases, id: \.self) { Text($0).tag($0) } }.pickerStyle(.inline).labelsHidden() }.padding(.vertical, -4)
            }
        }
        row { TextField("Objet", text: $model.subject, prompt: Text("Objet").foregroundStyle(Theme.muted)).font(.pli(16, 700)).focused($part, equals: .subject).submitLabel(.next).onSubmit { part = .text }.frame(minHeight: 36) }
        TextField("Écris ton message", text: $model.text, prompt: Text("Écris ton message").foregroundStyle(Theme.muted), axis: .vertical).font(.pli(15)).lineSpacing(2.5).lineLimit(6...).focused($part, equals: .text).padding(.horizontal, 16).padding(.top, 14).accessibilityLabel("Message")
        VStack(alignment: .leading, spacing: 16) {
            if !model.signature.isEmpty { Text(model.signature).font(.pli(14)).foregroundStyle(Theme.muted).lineLimit(8) }
            if let below = model.below { carried(below) }
        }.padding(.horizontal, 16).padding(.vertical, 18)
        Color.clear.frame(maxWidth: .infinity, minHeight: 120).contentShape(.rect).onTapGesture { part = .text }.accessibilityHidden(true)
    }
    private func carried(_ below: ComposeModel.Below) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "arrowshape.turn.up.right").foregroundStyle(Theme.muted).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(below.who.isEmpty ? "Message précédent" : "Message de \(below.who)").font(.pli(14, 600))
                if !below.text.isEmpty { Text(below.text).font(.pli(13)).foregroundStyle(Theme.muted).lineLimit(2) }
                if below.files > 0 { Text(plural(below.files, "fichier")).font(.pli(13)).foregroundStyle(Theme.muted) }
            }
            Spacer(minLength: 0)
        }.padding(14).background(Theme.fill, in: .rect(cornerRadius: 16, style: .continuous))
    }

    /* --- Envoyer --- */

    private var bar: some View {
        VStack(spacing: 8) {
            // Près du bouton qu'on vient de toucher : plus haut, un long message ou les suggestions la cacheraient.
            if let error = model.error { Label(error, systemImage: "exclamationmark.circle").font(.pli(14, 500)).foregroundStyle(Theme.destructive).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
            if !model.kept.isEmpty || !model.files.isEmpty {
                FileChips(names: model.kept.map { ($0.stableKey, $0.name, $0.mime, $0.size) } + model.files.map { ($0.id.uuidString, $0.name, $0.mime, $0.data.count) }, local: model.files) { id in
                    model.kept.removeAll { $0.stableKey == id }
                    model.files.removeAll { $0.id.uuidString == id }
                }
            }
            HStack(spacing: 6) {
                AttachButton(busy: $isAttaching) { model.add($0) } fail: { model.error = $0 }.padding(.leading, -6)
                if model.canFollow { FollowButton(box: box, date: $model.follow) }
                Spacer(minLength: 0)
                // Quand les mots ne tiennent plus, l'icône les remplace : d'abord à côté, puis sur le bouton fort.
                ViewThatFits(in: .horizontal) { sending(); sending(isBrief: true); sending(isBrief: true, isShort: true) }
            }.dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }.padding(.horizontal, 14).padding(.vertical, 8)
        // Le message qui défile s'efface avant d'arriver sous les boutons.
        .background { Theme.background.padding(.top, -14).mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 14); Color.black }.padding(.top, -14) }.ignoresSafeArea() }
    }
    private func sending(isBrief: Bool = false, isShort: Bool = false) -> some View {
        let ready = !model.isBusy && !isAttaching && !model.isBlank, answers = model.answered != nil, follows = model.canFollow && model.follow != nil
        let title = model.isBusy ? "Envoi…" : follows ? "Envoyer et suivre" : answers ? "Envoyer et archiver" : "Envoyer"
        return HStack(spacing: 6) {
            if answers, !follows {
                Button { send(archiving: false) } label: { if isBrief { Image(systemName: "paperplane") } else { Text("Envoyer").fixedSize() } }.buttonStyle(.word).font(.pli(15, 600)).padding(.horizontal, isBrief ? 4 : 12).disabled(!ready).accessibilityLabel("Envoyer")
            }
            Button { send(archiving: true) } label: {
                Group { if isShort { Image(systemName: answers && !follows ? "archivebox.fill" : "paperplane.fill") } else { Text(title).fixedSize() } }.font(.pli(15, 700)).padding(.horizontal, 18).frame(minHeight: 40)
                    .foregroundStyle(ready ? Theme.onSignal : Theme.muted).background(ready ? Theme.signal : Theme.fill, in: .capsule).frame(minHeight: 44).contentShape(.rect)
            }.buttonStyle(.press).disabled(!ready).accessibilityLabel(title)
        }
    }
    private func send(archiving: Bool) {
        commit(part)
        Task { _ = await model.send(archiving: archiving) }
    }
    private func row(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 8, content: content).padding(.horizontal, 16).padding(.vertical, 8).overlay(alignment: .bottom) { Theme.border.frame(height: 1).padding(.horizontal, 16) }
    }
}

/// Range à la suite, puis à la ligne. Le dernier élément prend la place qui reste s'il est extensible.
struct Wrap: Layout {
    var spacing: CGFloat
    /// Entre deux lignes, quand ce qu'on range a déjà son air au-dessus et au-dessous.
    var lines: CGFloat?
    var stretches = true
    /// Le dernier se pose au bord droit.
    var spreads = false
    private func rows(_ width: CGFloat, _ views: Subviews) -> (frames: [CGRect], height: CGFloat) {
        var (x, y, tallest): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        var frames: [CGRect] = []
        for (i, view) in views.enumerated() {
            let isLast = stretches && i == views.count - 1
            var size = view.sizeThatFits(isLast ? .zero : .init(width: width, height: nil))
            size.width = min(size.width, width)
            if x > 0, x + size.width > width { (x, y, tallest) = (0, y + tallest + (lines ?? spacing), 0) }
            if isLast { size.width = width - x }
            let left = spreads && i == views.count - 1 && x > 0 ? width - size.width : x
            frames.append(CGRect(origin: CGPoint(x: left, y: y), size: size))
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
