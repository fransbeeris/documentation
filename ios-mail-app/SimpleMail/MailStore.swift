import Foundation
import Observation

/// One row in the inbox.
struct MessageSummary: Identifiable, Hashable {
    let uid: Int
    let from: String
    let to: String
    let subject: String
    let date: Date?
    let messageID: String?
    var isSeen: Bool

    var id: Int { uid }
    var senderName: String { MIME.displayName(from: from) }
    var senderAddress: String { MIME.address(from: from) }

    init(uid: Int, headers: [String: String], seen: Bool) {
        self.uid = uid
        from = MIME.decodeHeader(headers["from"] ?? "")
        to = MIME.decodeHeader(headers["to"] ?? "")
        let decodedSubject = MIME.decodeHeader(headers["subject"] ?? "")
        subject = decodedSubject.isEmpty ? "(No subject)" : decodedSubject
        date = headers["date"].flatMap(MIME.parseDate)
        messageID = headers["message-id"]
        isSeen = seen
    }
}

/// The readable content of a message.
struct MessageBody {
    var plain: String?
    var html: String?

    /// Text used when quoting this message in a reply.
    var quotable: String { plain ?? html.map(MIME.stripHTML) ?? "" }
}

/// A message being written.
struct Draft: Identifiable {
    let id = UUID()
    var to = ""
    var subject = ""
    var body = ""
    var inReplyTo: String? = nil

    static func reply(to message: MessageSummary, quoting text: String?) -> Draft {
        let subject = message.subject.lowercased().hasPrefix("re:") ? message.subject : "Re: \(message.subject)"
        var body = ""
        if let text, !text.trimmed.isEmpty {
            let when = message.date?.formatted(date: .abbreviated, time: .shortened) ?? ""
            let quoted = text.components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n")
            body = "\n\nOn \(when), \(message.senderName) wrote:\n\(quoted)"
        }
        return Draft(to: message.senderAddress, subject: subject, body: body, inReplyTo: message.messageID)
    }
}

@MainActor
@Observable
final class MailStore {
    private(set) var account: Account? = Account.load()
    var messages: [MessageSummary] = []
    var isLoading = false
    var errorMessage: String?

    var hasPassword: Bool { Keychain.load() != nil }

    private func service() throws -> MailService {
        guard let account, let password = Keychain.load() else { throw MailError.noAccount }
        return MailService(account: account, password: password)
    }

    /// Saves settings. An empty password keeps the one already stored.
    func save(account: Account, password: String) {
        account.save()
        if !password.isEmpty { Keychain.save(password) }
        self.account = account
        messages = []
        Task { await refresh() }
    }

    func signOut() {
        Account.remove()
        Keychain.delete()
        account = nil
        messages = []
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            messages = try await service().fetchInbox()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadBody(for message: MessageSummary) async throws -> MessageBody {
        let body = try await service().fetchBody(uid: message.uid)
        if let index = messages.firstIndex(where: { $0.uid == message.uid }) {
            messages[index].isSeen = true
        }
        return body
    }

    func send(_ draft: Draft) async throws {
        try await service().send(draft)
    }
}
