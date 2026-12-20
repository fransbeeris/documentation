import Foundation

/// What a folder is for, from the server's special-use flags or its name.
enum FolderKind: Int {
    case inbox, drafts, sent, archive, junk, trash, regular

    var icon: String {
        switch self {
        case .inbox: "tray"
        case .drafts: "doc"
        case .sent: "paperplane"
        case .archive: "archivebox"
        case .junk: "xmark.bin"
        case .trash: "trash"
        case .regular: "folder"
        }
    }

    /// In Sent and Drafts, the list shows who a message went to instead of who sent it.
    var showsRecipient: Bool { self == .sent || self == .drafts }

    static func detect(path: String, name: String, flags: Set<String>) -> FolderKind {
        if path.uppercased() == "INBOX" { return .inbox }
        if flags.contains("\\drafts") { return .drafts }
        if flags.contains("\\sent") { return .sent }
        if flags.contains("\\archive") || flags.contains("\\all") { return .archive }
        if flags.contains("\\junk") { return .junk }
        if flags.contains("\\trash") { return .trash }
        switch name.lowercased() {
        case "drafts": return .drafts
        case "sent", "sent messages", "sent items", "sent mail": return .sent
        case "archive", "all mail": return .archive
        case "junk", "spam", "junk e-mail", "bulk mail": return .junk
        case "trash", "deleted messages", "deleted items", "bin": return .trash
        default: return .regular
        }
    }
}

/// One row in the folder tree. `path` is the server's name for it, used in IMAP commands.
struct MailFolder: Identifiable, Hashable {
    let path: String
    let name: String
    let kind: FolderKind
    let depth: Int
    /// Paths of the folders above this one, outermost first.
    let ancestors: [String]
    /// False for containers like Gmail's "[Gmail]" that hold folders but no mail.
    let selectable: Bool
    let hasChildren: Bool

    var id: String { path }
    var icon: String { kind.icon }

    static let inbox = MailFolder(path: "INBOX", name: "Inbox", kind: .inbox, depth: 0,
                                  ancestors: [], selectable: true, hasChildren: false)

    // A folder is identified by its path alone.
    static func == (lhs: MailFolder, rhs: MailFolder) -> Bool { lhs.path == rhs.path }
    func hash(into hasher: inout Hasher) { hasher.combine(path) }
}

/// A folder as the IMAP LIST command reports it.
struct ListedFolder {
    let path: String
    let delimiter: String?
    /// Lowercased attributes, such as `\noselect` or `\sent`.
    let flags: Set<String>
}

enum FolderTree {
    /// Turns the flat LIST output into a depth-first list, with parents before children.
    /// Inbox comes first, then Drafts, Sent, Archive, Junk, Trash, then the rest alphabetically.
    static func build(_ listed: [ListedFolder]) -> [MailFolder] {
        final class Node {
            let path: String
            let name: String
            var selectable = false
            var flags: Set<String> = []
            var children: [String: Node] = [:]
            init(path: String, name: String) {
                self.path = path
                self.name = name
            }
            var kind: FolderKind { FolderKind.detect(path: path, name: name, flags: flags) }
        }

        let root = Node(path: "", name: "")
        for folder in listed {
            let parts: [String]
            if let delimiter = folder.delimiter, !delimiter.isEmpty {
                parts = folder.path.components(separatedBy: delimiter)
            } else {
                parts = [folder.path]
            }

            var node = root
            var prefix = ""
            for (index, part) in parts.enumerated() {
                prefix = index == 0 ? part : prefix + (folder.delimiter ?? "") + part
                if node.children[part] == nil {
                    // Parents the server didn't list get a non-selectable placeholder.
                    node.children[part] = Node(path: prefix, name: decodeModifiedUTF7(part))
                }
                node = node.children[part]!
            }
            node.selectable = !folder.flags.contains("\\noselect") && !folder.flags.contains("\\nonexistent")
            node.flags = folder.flags
        }

        var result: [MailFolder] = []
        func visit(_ node: Node, depth: Int, ancestors: [String]) {
            let sorted = node.children.values.sorted { a, b in
                if a.kind != b.kind { return a.kind.rawValue < b.kind.rawValue }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
            for child in sorted {
                let kind = child.kind
                result.append(MailFolder(
                    path: child.path,
                    name: kind == .inbox ? "Inbox" : child.name,
                    kind: kind,
                    depth: depth,
                    ancestors: ancestors,
                    selectable: child.selectable,
                    hasChildren: !child.children.isEmpty
                ))
                visit(child, depth: depth + 1, ancestors: ancestors + [child.path])
            }
        }
        visit(root, depth: 0, ancestors: [])
        return result
    }

    /// IMAP folder names use "modified UTF-7" for non-ASCII text, e.g. `Entw&APw-rfe` is "Entwürfe".
    static func decodeModifiedUTF7(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = ""
        var i = text.startIndex
        while i < text.endIndex {
            if text[i] == "&", let end = text[i...].firstIndex(of: "-") {
                let chunk = text[text.index(after: i)..<end]
                if chunk.isEmpty {
                    out += "&"
                } else {
                    var base64 = chunk.replacingOccurrences(of: ",", with: "/")
                    while base64.count % 4 != 0 { base64 += "=" }
                    if let data = Data(base64Encoded: base64),
                       let decoded = String(data: data, encoding: .utf16BigEndian) {
                        out += decoded
                    } else {
                        out += "&" + chunk + "-"
                    }
                }
                i = text.index(after: end)
            } else {
                out.append(text[i])
                i = text.index(after: i)
            }
        }
        return out
    }
}
