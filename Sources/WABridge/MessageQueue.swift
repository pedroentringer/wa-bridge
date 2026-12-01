import Foundation

enum MessageStatus: String, Codable {
    case pending, sending, sent, rejected, failed, cancelled
}

struct OutgoingMessage: Codable {
    var id: String
    var createdAt: Date
    var leadId: Int?
    var leadName: String?
    var company: String?
    var contactName: String?
    var phone: String
    var text: String
    var context: String?
    var link: String?
    var kind: String?
    var status: MessageStatus
    var finalText: String?
    var edited: Bool
    var decidedAt: Date?
    var sentAt: Date?
    var error: String?
    var rejectReason: String?
    var acked: Bool
}

struct NewMessage: Decodable {
    var leadId: Int?
    var leadName: String?
    var company: String?
    var contactName: String?
    var phone: String
    var text: String
    var context: String?
    var link: String?
    var kind: String?
}

struct ValidationError: Error {
    let message: String
}

/// Fila persistida em JSON. Todo acesso acontece na thread principal.
final class MessageQueue {
    private(set) var messages: [OutgoingMessage] = []
    var onChange: (() -> Void)?

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    init() {
        load()
        // Um envio interrompido (app fechado no meio) não é confirmado: volta como falha.
        for index in messages.indices where messages[index].status == .sending {
            messages[index].status = .failed
            messages[index].error = "App fechado durante o envio; confira no WhatsApp"
        }
        prune()
        save()
    }

    var pending: [OutgoingMessage] {
        messages.filter { $0.status == .pending }.sorted { $0.createdAt < $1.createdAt }
    }

    func get(_ id: String) -> OutgoingMessage? {
        messages.first { $0.id == id }
    }

    func add(_ new: NewMessage) throws -> OutgoingMessage {
        let phone = new.phone.filter(\.isNumber)
        guard (10...15).contains(phone.count) else {
            throw ValidationError(message: "phone inválido: use DDI + DDD + número")
        }
        let text = new.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ValidationError(message: "text vazio") }
        guard text.count <= Config.maxTextLength else { throw ValidationError(message: "text maior que \(Config.maxTextLength)") }
        let message = OutgoingMessage(
            id: UUID().uuidString.lowercased(), createdAt: Date(), leadId: new.leadId, leadName: new.leadName,
            company: new.company, contactName: new.contactName, phone: phone, text: text, context: new.context,
            link: new.link, kind: new.kind, status: .pending, finalText: nil, edited: false, decidedAt: nil,
            sentAt: nil, error: nil, rejectReason: nil, acked: false)
        messages.append(message)
        changed()
        return message
    }

    @discardableResult
    func update(_ id: String, _ mutate: (inout OutgoingMessage) -> Void) -> OutgoingMessage? {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return nil }
        mutate(&messages[index])
        changed()
        return messages[index]
    }

    func list(status: MessageStatus?, unacked: Bool, leadId: Int?) -> [OutgoingMessage] {
        messages.filter { message in
            (status == nil || message.status == status)
                && (!unacked || !message.acked)
                && (leadId == nil || message.leadId == leadId)
        }
    }

    private func changed() {
        save()
        onChange?()
    }

    /// Mantém só o que tem menos de 60 dias ou ainda não foi conferido pelo script.
    private func prune() {
        let limit = Calendar.current.date(byAdding: .day, value: -60, to: Date()) ?? Date.distantPast
        messages.removeAll { $0.acked && $0.createdAt < limit }
    }

    private func load() {
        guard let data = try? Data(contentsOf: Config.queueFile) else { return }
        messages = (try? Self.decoder.decode([OutgoingMessage].self, from: data)) ?? []
    }

    private func save() {
        try? FileManager.default.createDirectory(at: Config.supportDir, withIntermediateDirectories: true)
        guard let data = try? Self.encoder.encode(messages) else { return }
        try? data.write(to: Config.queueFile, options: .atomic)
    }
}
