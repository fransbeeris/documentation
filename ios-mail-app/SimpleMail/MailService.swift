import Foundation

enum MailError: LocalizedError {
    case connectionClosed
    case server(String)
    case noAccount

    var errorDescription: String? {
        switch self {
        case .connectionClosed: "The mail server closed the connection."
        case .server(let message): "Server said: \(message)"
        case .noAccount: "No account is set up."
        }
    }
}

/// High-level operations. Each call opens a fresh connection and closes it again.
struct MailService {
    let account: Account
    let password: String

    func fetchFolders() async throws -> [ListedFolder] {
        try await withIMAP { try await $0.listFolders() }
    }

    func fetchMessages(in mailbox: String, limit: Int = 50) async throws -> [MessageSummary] {
        try await withIMAP { try await $0.fetchRecent(mailbox: mailbox, limit: limit) }
    }

    func fetchBody(uid: Int, mailbox: String) async throws -> MessageBody {
        let raw = try await withIMAP { try await $0.fetchRaw(uid: uid, mailbox: mailbox) }
        return MIME.extractBody(raw)
    }

    func move(uid: Int, from mailbox: String, to destination: String) async throws {
        try await withIMAP { try await $0.move(uid: uid, from: mailbox, to: destination) }
    }

    /// Opens and logs in, runs `work`, then always logs out.
    private func withIMAP<T>(_ work: (IMAPClient) async throws -> T) async throws -> T {
        let client = try await IMAPClient.open(account, password: password)
        do {
            let result = try await work(client)
            await client.logout()
            return result
        } catch {
            await client.logout()
            throw error
        }
    }

    func send(_ draft: Draft) async throws {
        let recipients = draft.to
            .split(whereSeparator: { $0 == "," || $0 == ";" })
            .map { MIME.address(from: String($0)) }
            .filter { !$0.isEmpty }
        guard !recipients.isEmpty else { throw MailError.server("Add at least one recipient.") }

        let message = Self.buildMessage(
            from: account.email, to: recipients, subject: draft.subject,
            body: draft.body, inReplyTo: draft.inReplyTo
        )
        try await SMTPClient.send(message, from: account.email, to: recipients,
                                  account: account, password: password)
    }

    static func buildMessage(from: String, to: [String], subject: String, body: String, inReplyTo: String?) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        let domain = from.split(separator: "@").last.map(String.init) ?? "localhost"

        var headers = [
            "From: \(from)",
            "To: \(to.joined(separator: ", "))",
            "Subject: \(encodeHeader(subject))",
            "Date: \(formatter.string(from: Date()))",
            "Message-ID: <\(UUID().uuidString)@\(domain)>",
            "MIME-Version: 1.0",
            "Content-Type: text/plain; charset=utf-8",
            "Content-Transfer-Encoding: base64",
        ]
        if let inReplyTo, !inReplyTo.isEmpty {
            headers.append("In-Reply-To: \(inReplyTo)")
            headers.append("References: \(inReplyTo)")
        }

        let crlfBody = body
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n", with: "\r\n")
        let encodedBody = Data(crlfBody.utf8)
            .base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturnLineFeed])
        return headers.joined(separator: "\r\n") + "\r\n\r\n" + encodedBody + "\r\n"
    }

    /// RFC 2047 encoding for non-ASCII header text.
    static func encodeHeader(_ text: String) -> String {
        text.allSatisfy(\.isASCII) ? text : "=?UTF-8?B?\(Data(text.utf8).base64EncodedString())?="
    }
}

// MARK: - Line-oriented TCP/TLS connection

/// A thin wrapper over URLSessionStreamTask that can read lines and fixed-size chunks,
/// and upgrade to TLS (needed for SMTP STARTTLS).
final class LineConnection {
    private let session: URLSession
    private let task: URLSessionStreamTask
    private var buffer = Data()
    private static let crlf = Data([13, 10])

    init(host: String, port: Int) {
        session = URLSession(configuration: .ephemeral)
        task = session.streamTask(withHostName: host, port: port)
        task.resume()
    }

    func startTLS() {
        task.startSecureConnection()
    }

    func close() {
        task.cancel()
        session.invalidateAndCancel()
    }

    func write(_ string: String) async throws {
        try await task.write(Data(string.utf8), timeout: 30)
    }

    /// Reads one line, without the trailing CRLF.
    func readLine() async throws -> Data {
        while true {
            if let range = buffer.range(of: Self.crlf) {
                let line = buffer.subdata(in: buffer.startIndex..<range.lowerBound)
                buffer.removeSubrange(buffer.startIndex..<range.upperBound)
                return line
            }
            try await fill()
        }
    }

    func readBytes(_ count: Int) async throws -> Data {
        while buffer.count < count { try await fill() }
        let chunk = buffer.prefix(count)
        buffer.removeFirst(count)
        return Data(chunk)
    }

    private func fill() async throws {
        let (data, atEOF) = try await task.readData(ofMinLength: 1, maxLength: 65_536, timeout: 30)
        if let data, !data.isEmpty {
            buffer.append(data)
        } else if atEOF {
            throw MailError.connectionClosed
        }
    }
}

// MARK: - IMAP

/// One logical IMAP response line, with any {n} literals pulled out.
struct IMAPLine {
    var text: String
    var literals: [Data]
}

final class IMAPClient {
    private let conn: LineConnection
    private var tagCounter = 0

    private init(conn: LineConnection) {
        self.conn = conn
    }

    static func open(_ account: Account, password: String) async throws -> IMAPClient {
        let conn = LineConnection(host: account.imapHost, port: account.imapPort)
        conn.startTLS()
        let client = IMAPClient(conn: conn)
        do {
            let greeting = try await client.readResponseLine()
            guard greeting.text.hasPrefix("* OK") || greeting.text.hasPrefix("* PREAUTH") else {
                throw MailError.server(greeting.text)
            }
            try await client.command("LOGIN \(quoted(account.loginName)) \(quoted(password))")
        } catch {
            conn.close()
            throw error
        }
        return client
    }

    func logout() async {
        _ = try? await command("LOGOUT")
        conn.close()
    }

    /// Every folder on the server, as reported by LIST.
    func listFolders() async throws -> [ListedFolder] {
        try await command("LIST \"\" \"*\"").compactMap(Self.parseList)
    }

    /// Parses `* LIST (\HasNoChildren \Sent) "/" "Sent Messages"`. The name may also be
    /// an unquoted atom (INBOX) or a {n} literal.
    private static func parseList(_ line: IMAPLine) -> ListedFolder? {
        guard line.text.uppercased().hasPrefix("* LIST ") else { return nil }
        var rest = line.text.dropFirst(7)
        guard rest.first == "(", let close = rest.firstIndex(of: ")") else { return nil }
        let flags = Set(rest[rest.index(after: rest.startIndex)..<close]
            .split(separator: " ").map { $0.lowercased() })
        rest = rest[rest.index(after: close)...].drop(while: { $0 == " " })

        let delimiter: String?
        if rest.uppercased().hasPrefix("NIL") {
            delimiter = nil
            rest = rest.dropFirst(3)
        } else if let parsed = readQuoted(rest) {
            delimiter = parsed.value
            rest = parsed.rest
        } else {
            return nil
        }
        rest = rest.drop(while: { $0 == " " })

        let path: String
        if let literal = line.literals.first {
            path = MIME.latin1(literal)
        } else if let parsed = readQuoted(rest) {
            path = parsed.value
        } else {
            path = rest.trimmed
        }
        guard !path.isEmpty else { return nil }
        return ListedFolder(path: path, delimiter: delimiter, flags: flags)
    }

    private static func readQuoted(_ text: Substring) -> (value: String, rest: Substring)? {
        guard text.first == "\"" else { return nil }
        var value = ""
        var escaped = false
        var i = text.index(after: text.startIndex)
        while i < text.endIndex {
            let ch = text[i]
            if escaped {
                value.append(ch)
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else if ch == "\"" {
                return (value, text[text.index(after: i)...])
            } else {
                value.append(ch)
            }
            i = text.index(after: i)
        }
        return nil
    }

    /// Headers and flags of the newest `limit` messages in a folder, newest first.
    func fetchRecent(mailbox: String, limit: Int) async throws -> [MessageSummary] {
        let selectLines = try await command("SELECT \(Self.quoted(mailbox))")
        let exists = selectLines.compactMap { line -> Int? in
            let parts = line.text.split(separator: " ")
            guard parts.count >= 3, parts[2].uppercased() == "EXISTS" else { return nil }
            return Int(parts[1])
        }.last ?? 0
        guard exists > 0 else { return [] }

        let start = max(1, exists - limit + 1)
        let lines = try await command(
            "FETCH \(start):\(exists) (UID FLAGS BODY.PEEK[HEADER.FIELDS (FROM TO SUBJECT DATE MESSAGE-ID)])"
        )
        return lines.compactMap { line -> MessageSummary? in
            guard line.text.contains("FETCH"),
                  let uid = Self.uid(in: line.text),
                  let raw = line.literals.first else { return nil }
            let headerText = String(data: raw, encoding: .utf8) ?? MIME.latin1(raw)
            return MessageSummary(uid: uid, mailbox: mailbox, headers: MIME.parseHeaders(headerText),
                                  seen: line.text.contains("\\Seen"))
        }
        .sorted { $0.uid > $1.uid }
    }

    /// Moves one message to another folder. Uses MOVE where the server has it; otherwise
    /// copies, marks the original deleted and expunges only that message.
    func move(uid: Int, from mailbox: String, to destination: String) async throws {
        try await command("SELECT \(Self.quoted(mailbox))")
        do {
            try await command("UID MOVE \(uid) \(Self.quoted(destination))")
        } catch {
            try await command("UID COPY \(uid) \(Self.quoted(destination))")
            try await command("UID STORE \(uid) +FLAGS.SILENT (\\Deleted)")
            _ = try? await command("UID EXPUNGE \(uid)")
        }
    }

    /// The full raw message. Uses BODY[] (not PEEK) so the server marks it as read.
    func fetchRaw(uid: Int, mailbox: String) async throws -> Data {
        try await command("SELECT \(Self.quoted(mailbox))")
        let lines = try await command("UID FETCH \(uid) BODY[]")
        guard let raw = lines.first(where: { $0.text.contains("FETCH") && !$0.literals.isEmpty })?.literals.first else {
            throw MailError.server("Message not found.")
        }
        return raw
    }

    // MARK: Protocol plumbing

    @discardableResult
    private func command(_ command: String) async throws -> [IMAPLine] {
        tagCounter += 1
        let tag = "A\(tagCounter)"
        try await conn.write("\(tag) \(command)\r\n")
        var lines: [IMAPLine] = []
        while true {
            let line = try await readResponseLine()
            if line.text.hasPrefix(tag + " ") {
                let status = String(line.text.dropFirst(tag.count + 1))
                if status.uppercased().hasPrefix("OK") { return lines }
                throw MailError.server(status)
            }
            lines.append(line)
        }
    }

    private func readResponseLine() async throws -> IMAPLine {
        var text = ""
        var literals: [Data] = []
        while true {
            let line = MIME.latin1(try await conn.readLine())
            text += line
            if let length = Self.literalLength(at: line) {
                literals.append(try await conn.readBytes(length))
                continue
            }
            return IMAPLine(text: text, literals: literals)
        }
    }

    /// If a line ends with `{123}`, a literal of that many bytes follows.
    private static func literalLength(at line: String) -> Int? {
        guard line.hasSuffix("}"), let open = line.lastIndex(of: "{") else { return nil }
        return Int(line[line.index(after: open)..<line.index(before: line.endIndex)])
    }

    private static func uid(in text: String) -> Int? {
        guard let range = text.range(of: #"UID (\d+)"#, options: .regularExpression) else { return nil }
        return Int(text[range].dropFirst(4))
    }

    private static func quoted(_ value: String) -> String {
        let escaped = value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}

// MARK: - SMTP

enum SMTPClient {
    static func send(_ message: String, from: String, to recipients: [String],
                     account: Account, password: String) async throws {
        let conn = LineConnection(host: account.smtpHost, port: account.smtpPort)
        defer { conn.close() }

        // Port 465 is TLS from the start; anything else (usually 587) upgrades with STARTTLS.
        let implicitTLS = account.smtpPort == 465
        if implicitTLS { conn.startTLS() }

        try await expect(conn, nil, 220)
        try await expect(conn, "EHLO localhost", 250)
        if !implicitTLS {
            try await expect(conn, "STARTTLS", 220)
            conn.startTLS()
            try await expect(conn, "EHLO localhost", 250)
        }

        let credentials = Data("\0\(account.loginName)\0\(password)".utf8).base64EncodedString()
        try await expect(conn, "AUTH PLAIN \(credentials)", 235)
        try await expect(conn, "MAIL FROM:<\(from)>", 250)
        for recipient in recipients {
            try await expect(conn, "RCPT TO:<\(recipient)>", 250, 251)
        }
        try await expect(conn, "DATA", 354)

        let dotStuffed = message
            .components(separatedBy: "\r\n")
            .map { $0.hasPrefix(".") ? "." + $0 : $0 }
            .joined(separator: "\r\n")
        try await conn.write(dotStuffed + "\r\n.\r\n")
        try await expect(conn, nil, 250)
        try? await expect(conn, "QUIT", 221)
    }

    /// Optionally sends a command, then reads a (possibly multi-line) reply and checks its code.
    private static func expect(_ conn: LineConnection, _ command: String?, _ codes: Int...) async throws {
        if let command { try await conn.write(command + "\r\n") }
        var line: String
        repeat {
            line = MIME.latin1(try await conn.readLine())
        } while line.count > 3 && line[line.index(line.startIndex, offsetBy: 3)] == "-"
        guard let code = Int(line.prefix(3)), codes.contains(code) else {
            throw MailError.server(line)
        }
    }
}
