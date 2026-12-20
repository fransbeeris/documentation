import Foundation
import Observation

/// One row in the inbox.
struct MessageSummary: Identifiable, Hashable {
    let uid: Int
    /// The folder this message lives in.
    let mailbox: String
    let from: String
    let to: String
    let subject: String
    let date: Date?
    let messageID: String?
    var isSeen: Bool

    var id: String { "\(mailbox)/\(uid)" }
    var senderName: String { MIME.displayName(from: from) }
    var senderAddress: String { MIME.address(from: from) }

    init(uid: Int, mailbox: String, headers: [String: String], seen: Bool) {
        self.uid = uid
        self.mailbox = mailbox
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
    /// The folder tree, flattened depth-first.
    var folders: [MailFolder] = []
    /// Loaded messages, keyed by folder path. A missing key means "not loaded yet".
    var messagesByFolder: [String: [MessageSummary]] = [:]
    var loadingFolders: Set<String> = []
    var isLoadingFolderList = false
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
        folders = []
        messagesByFolder = [:]
        Task {
            await refresh(folder: MailFolder.inbox.path)
            await refreshFolders()
        }
    }

    func signOut() {
        Account.remove()
        Keychain.delete()
        account = nil
        folders = []
        messagesByFolder = [:]
    }

    func refreshFolders() async {
        guard !isLoadingFolderList else { return }
        isLoadingFolderList = true
        defer { isLoadingFolderList = false }
        do {
            folders = FolderTree.build(try await service().fetchFolders())
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func refresh(folder path: String) async {
        guard !loadingFolders.contains(path) else { return }
        loadingFolders.insert(path)
        defer { loadingFolders.remove(path) }
        do {
            messagesByFolder[path] = try await service().fetchMessages(in: path)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadBody(for message: MessageSummary) async throws -> MessageBody {
        let body = try await service().fetchBody(uid: message.uid, mailbox: message.mailbox)
        if let index = messagesByFolder[message.mailbox]?.firstIndex(where: { $0.uid == message.uid }) {
            messagesByFolder[message.mailbox]?[index].isSeen = true
        }
        return body
    }

    func send(_ draft: Draft) async throws {
        try await service().send(draft)
    }

    /// The server's Trash folder ("Trash", "Deleted Messages", "[Gmail]/Trash", ...).
    var trashFolder: MailFolder? {
        folders.first { $0.kind == .trash && $0.selectable }
    }

    /// Moves a message to Trash. It leaves the list right away and comes back if the move fails.
    /// Returns whether it moved.
    @discardableResult
    func moveToTrash(_ message: MessageSummary) async -> Bool {
        let original = messagesByFolder[message.mailbox]
        messagesByFolder[message.mailbox]?.removeAll { $0.uid == message.uid }

        if trashFolder == nil { await refreshFolders() }
        guard let trash = trashFolder, trash.path != message.mailbox else {
            messagesByFolder[message.mailbox] = original
            if trashFolder == nil { errorMessage = "No Trash folder was found on the server." }
            return false
        }

        do {
            try await service().move(uid: message.uid, from: message.mailbox, to: trash.path)
            messagesByFolder[trash.path] = nil // reload Trash next time it's opened
            return true
        } catch {
            messagesByFolder[message.mailbox] = original
            errorMessage = "Couldn't move to Trash. \(error.localizedDescription)"
            return false
        }
    }
}
