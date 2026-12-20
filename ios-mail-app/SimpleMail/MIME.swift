import Foundation

extension StringProtocol {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Just enough MIME handling to show the text of real-world emails.
enum MIME {
    /// Byte-preserving conversion: every byte becomes one character, so it can be turned back exactly.
    static func latin1(_ data: Data) -> String {
        String(data: data, encoding: .isoLatin1) ?? ""
    }

    // MARK: Headers

    /// Parses a header block into lowercase-keyed values, unfolding continuation lines.
    static func parseHeaders(_ block: String) -> [String: String] {
        var result: [String: String] = [:]
        var currentKey: String?
        for line in block.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            if let first = line.first, first == " " || first == "\t" {
                if let key = currentKey { result[key, default: ""] += " " + line.trimmed }
                continue
            }
            guard let colon = line.firstIndex(of: ":") else {
                currentKey = nil
                continue
            }
            let key = line[..<colon].trimmed.lowercased()
            let value = line[line.index(after: colon)...].trimmed
            if result[key] == nil {
                result[key] = value
                currentKey = key
            } else {
                currentKey = nil
            }
        }
        return result
    }

    /// Splits `text/plain; charset="utf-8"` into `text/plain` and `["charset": "utf-8"]`.
    static func parseParameterized(_ value: String?) -> (value: String, params: [String: String]) {
        guard let value else { return ("", [:]) }
        var segments: [String] = []
        var current = ""
        var inQuotes = false
        for ch in value {
            if ch == "\"" {
                inQuotes.toggle()
                current.append(ch)
            } else if ch == ";" && !inQuotes {
                segments.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        segments.append(current)

        let main = segments.removeFirst().trimmed.lowercased()
        var params: [String: String] = [:]
        for segment in segments {
            guard let eq = segment.firstIndex(of: "=") else { continue }
            let key = segment[..<eq].trimmed.lowercased()
            var val = segment[segment.index(after: eq)...].trimmed
            if val.count >= 2, val.hasPrefix("\""), val.hasSuffix("\"") {
                val = String(val.dropFirst().dropLast())
            }
            params[key] = val
        }
        return (main, params)
    }

    private static let encodedWord = try! NSRegularExpression(pattern: #"=\?([^?]+)\?([BbQq])\?([^?]*)\?="#)

    /// Decodes RFC 2047 encoded words such as `=?UTF-8?B?SGVsbG8=?=`.
    static func decodeHeader(_ raw: String) -> String {
        let ns = raw as NSString
        var out = ""
        var last = 0
        var previousWasEncoded = false
        for match in encodedWord.matches(in: raw, range: NSRange(location: 0, length: ns.length)) {
            let gap = ns.substring(with: NSRange(location: last, length: match.range.location - last))
            // Whitespace between two encoded words is dropped.
            if !(previousWasEncoded && gap.trimmed.isEmpty) { out += gap }

            var charset = ns.substring(with: match.range(at: 1))
            if let star = charset.firstIndex(of: "*") { charset = String(charset[..<star]) }
            let mode = ns.substring(with: match.range(at: 2)).uppercased()
            let text = ns.substring(with: match.range(at: 3))

            let data: Data
            if mode == "B" {
                var padded = text
                while padded.count % 4 != 0 { padded += "=" }
                data = Data(base64Encoded: padded) ?? Data()
            } else {
                data = quotedPrintable(text, underscoreIsSpace: true)
            }
            out += string(from: data, charset: charset)
            last = match.range.location + match.range.length
            previousWasEncoded = true
        }
        out += ns.substring(from: last)
        return out
    }

    static func address(from header: String) -> String {
        if let start = header.firstIndex(of: "<"), let end = header.lastIndex(of: ">"), start < end {
            return header[header.index(after: start)..<end].trimmed
        }
        return header.trimmed
    }

    static func displayName(from header: String) -> String {
        if let start = header.firstIndex(of: "<") {
            let name = header[..<start].trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            if !name.isEmpty { return name }
        }
        return address(from: header)
    }

    static func parseDate(_ raw: String) -> Date? {
        var value = raw
        if let paren = value.firstIndex(of: "(") { value = String(value[..<paren]) }
        value = value.trimmed
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, d MMM yyyy HH:mm:ss Z", "d MMM yyyy HH:mm:ss Z",
                       "EEE, d MMM yyyy HH:mm Z", "EEE, d MMM yyyy HH:mm:ss zzz"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: value) { return date }
        }
        return nil
    }

    // MARK: Bodies

    /// Finds the first text/plain and text/html parts, skipping attachments.
    static func extractBody(_ raw: Data) -> MessageBody {
        var result = MessageBody()
        walk(latin1(raw).replacingOccurrences(of: "\r\n", with: "\n"), into: &result, depth: 0)
        return result
    }

    private static func walk(_ entity: String, into result: inout MessageBody, depth: Int) {
        guard depth < 10 else { return }
        let (headerBlock, body) = splitHeaderBody(entity)
        let headers = parseHeaders(headerBlock)
        let (type, params) = parseParameterized(headers["content-type"])

        if type.hasPrefix("multipart/"), let boundary = params["boundary"] {
            for part in multipartParts(body, boundary: boundary) {
                walk(part, into: &result, depth: depth + 1)
            }
            return
        }
        if headers["content-disposition"]?.lowercased().hasPrefix("attachment") == true { return }

        let isPlain = type.isEmpty || type == "text/plain"
        let isHTML = type == "text/html"
        guard (isPlain && result.plain == nil) || (isHTML && result.html == nil) else { return }

        let data = decodeTransfer(body, encoding: headers["content-transfer-encoding"])
        let text = string(from: data, charset: params["charset"]).replacingOccurrences(of: "\r\n", with: "\n")
        if isPlain { result.plain = text } else { result.html = text }
    }

    private static func splitHeaderBody(_ entity: String) -> (String, String) {
        if entity.hasPrefix("\n") { return ("", String(entity.dropFirst())) }
        guard let range = entity.range(of: "\n\n") else { return (entity, "") }
        return (String(entity[..<range.lowerBound]), String(entity[range.upperBound...]))
    }

    private static func multipartParts(_ body: String, boundary: String) -> [String] {
        var parts: [String] = []
        for piece in body.components(separatedBy: "--" + boundary).dropFirst() {
            if piece.hasPrefix("--") { break } // closing boundary
            guard let newline = piece.firstIndex(of: "\n") else { continue }
            var part = String(piece[piece.index(after: newline)...])
            if part.hasSuffix("\n") { part.removeLast() }
            parts.append(part)
        }
        return parts
    }

    private static func decodeTransfer(_ body: String, encoding: String?) -> Data {
        switch encoding?.trimmed.lowercased() {
        case "base64":
            return Data(base64Encoded: body, options: .ignoreUnknownCharacters) ?? Data()
        case "quoted-printable":
            return quotedPrintable(body)
        default:
            return body.data(using: .isoLatin1) ?? Data(body.utf8)
        }
    }

    static func quotedPrintable(_ text: String, underscoreIsSpace: Bool = false) -> Data {
        let bytes = [UInt8](text.data(using: .isoLatin1) ?? Data(text.utf8))
        var out = Data()
        var i = 0
        while i < bytes.count {
            let byte = bytes[i]
            if byte == UInt8(ascii: "=") {
                if i + 2 < bytes.count, bytes[i + 1] == 13, bytes[i + 2] == 10 { i += 3; continue } // soft break
                if i + 1 < bytes.count, bytes[i + 1] == 10 { i += 2; continue } // soft break
                if i + 2 < bytes.count,
                   let hex = String(bytes: bytes[(i + 1)...(i + 2)], encoding: .ascii),
                   let value = UInt8(hex, radix: 16) {
                    out.append(value)
                    i += 3
                    continue
                }
                out.append(byte)
            } else if underscoreIsSpace && byte == UInt8(ascii: "_") {
                out.append(32)
            } else {
                out.append(byte)
            }
            i += 1
        }
        return out
    }

    static func string(from data: Data, charset: String?) -> String {
        if let charset {
            let cfEncoding = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
            if cfEncoding != kCFStringEncodingInvalidId {
                let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding))
                if let text = String(data: data, encoding: encoding) { return text }
            }
        }
        return String(data: data, encoding: .utf8) ?? latin1(data)
    }

    /// Rough HTML-to-text, only used for quoting HTML-only mail in replies.
    static func stripHTML(_ html: String) -> String {
        html
            .replacingOccurrences(of: #"<(style|script)[\s\S]*?</\1>"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"<br\s*/?>|</p>|</div>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmed
    }
}
