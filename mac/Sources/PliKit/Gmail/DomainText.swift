import dnssd
import Foundation

/// Lit un texte publié dans un nom de domaine, en le demandant au système comme n'importe quelle adresse web.
enum DomainText {
    /// Une réponse, une seule fois : le système, le délai et l'abandon peuvent se croiser.
    private final class Question: @unchecked Sendable {
        private let lock = NSLock()
        private var answer: CheckedContinuation<String?, Never>?
        private var service: DNSServiceRef?
        static let line = DispatchQueue(label: "pli.domaines")

        init(_ answer: CheckedContinuation<String?, Never>) { self.answer = answer }

        func ask(_ name: String) {
            let me = Unmanaged.passUnretained(self).toOpaque()
            // Sans « intermédiaires », un nom qui n'existe pas ne répond jamais.
            let error = DNSServiceQueryRecord(&service, DNSServiceFlags(kDNSServiceFlagsReturnIntermediates), 0, name, UInt16(kDNSServiceType_TXT), UInt16(kDNSServiceClass_IN), { _, _, _, error, _, kind, _, size, data, _, me in
                guard let me else { return }
                let question = Unmanaged<Question>.fromOpaque(me).takeUnretainedValue()
                // Un renvoi vers un autre nom : la vraie réponse suit.
                if error == kDNSServiceErr_NoError, kind != UInt16(kDNSServiceType_TXT) { return }
                question.end(error == kDNSServiceErr_NoError ? data.map { DomainText.join(Data(bytes: $0, count: Int(size))) } : nil)
            }, me)
            guard error == kDNSServiceErr_NoError, let service else { return end(nil) }
            DNSServiceSetDispatchQueue(service, Self.line)
            // Garde aussi la question en vie jusqu'au bout.
            Self.line.asyncAfter(deadline: .now() + 4) { self.end(nil) }
        }
        private func end(_ text: String?) {
            let (answer, service) = lock.withLock { defer { (self.answer, self.service) = (nil, nil) }; return (self.answer, self.service) }
            answer?.resume(returning: text)
            if let service { DNSServiceRefDeallocate(service) }
        }
    }

    static func read(_ name: String) async -> String? {
        await withCheckedContinuation { answer in
            let question = Question(answer)
            Question.line.async { question.ask(name) }
        }
    }

    /// Un texte long y est coupé en morceaux, chacun précédé de sa longueur.
    static func join(_ data: Data) -> String {
        var (text, rest) = (Data(), data[...])
        while let size = rest.first { text += rest.dropFirst().prefix(Int(size)); rest = rest.dropFirst(1 + Int(size)) }
        return String(decoding: text, as: UTF8.self)
    }
}
