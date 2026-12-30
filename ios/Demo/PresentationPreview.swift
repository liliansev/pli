import PDFKit
import SwiftUI

/// Uniquement les exemples de la démo, sans feuille de partage ni suggestions de contacts.
extension View {
    func attachmentPreview(_ selection: Binding<URL?>, in files: [URL] = []) -> some View {
        sheet(isPresented: Binding { selection.wrappedValue != nil } set: { if !$0 { selection.wrappedValue = nil } }) {
            if let file = selection.wrappedValue {
                NavigationStack {
                    Group {
                        if files.count > 1 {
                            TabView(selection: selection) {
                                ForEach(files, id: \.self) { url in
                                    ExampleFile(url: url).tag(Optional(url))
                                }
                            }.tabViewStyle(.page)
                        } else { ExampleFile(url: file) }
                    }
                    .navigationTitle(file.lastPathComponent).navigationBarTitleDisplayMode(.inline)
                    .toolbar { CloseItem() }
                }.modifier(Dress())
            }
        }
    }
}

private struct ExampleFile: View {
    var url: URL

    var body: some View {
        if url.pathExtension.lowercased() == "pdf" {
            ExamplePDF(url: url)
        } else if let image = UIImage(contentsOfFile: url.path) {
            Image(uiImage: image).resizable().scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(.black)
        } else if let text = try? String(contentsOf: url, encoding: .utf8) {
            if url.pathExtension.lowercased() == "csv", !text.contains("\"") {
                ExampleTable(rows: text.split(whereSeparator: \.isNewline).map {
                    $0.split(separator: ",", omittingEmptySubsequences: false)
                })
            } else {
                ScrollView {
                    Text(text).font(.pli(16)).lineSpacing(4).foregroundStyle(Theme.foreground)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(20)
                }
            }
        } else {
            ContentUnavailableView("Aperçu indisponible", systemImage: "doc")
        }
    }
}

/// Les tableaux d’exemple sont de petits CSV sans guillemets, avec les en-têtes en première ligne.
private struct ExampleTable: View {
    let rows: [[Substring]]

    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 0) {
                ForEach(rows.indices, id: \.self) { i in
                    let row = rows[i]
                    if i > 0 { Divider().gridCellUnsizedAxes(.horizontal) }
                    GridRow {
                        ForEach(row.indices, id: \.self) { j in
                            Text(verbatim: String(row[j]))
                                .font(.pli(15, i == 0 ? 650 : 450)).monospacedDigit()
                                .foregroundStyle(i == 0 ? Theme.primary : Theme.foreground)
                                .padding(.vertical, 14)
                                .gridColumnAlignment(j == row.count - 1 ? .trailing : .leading)
                        }
                    }.accessibilityElement(children: .combine)
                }
            }
            .fixedSize().padding(.horizontal, 18)
            .background(Theme.raised, in: .rect(cornerRadius: Theme.card))
            .padding(16)
        }
        .defaultScrollAnchor(.top, for: .alignment)
        .background(Theme.background)
    }
}

private struct ExamplePDF: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = PDFDocument(url: url)
        view.autoScales = true
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}
}
