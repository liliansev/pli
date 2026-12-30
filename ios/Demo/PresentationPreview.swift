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
            ScrollView { Text(text).padding(20) }
        } else {
            ContentUnavailableView("Aperçu indisponible", systemImage: "doc")
        }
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
