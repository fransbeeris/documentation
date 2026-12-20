import Foundation
import Security

/// Server settings for the single mail account. The password lives in the Keychain, not here.
struct Account: Codable, Equatable {
    var email: String
    /// Login name for IMAP/SMTP. Empty means "use the email address".
    var username: String
    var imapHost: String
    var imapPort: Int
    var smtpHost: String
    var smtpPort: Int

    var loginName: String { username.isEmpty ? email : username }

    private static let defaultsKey = "account"

    static func load() -> Account? {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey) else { return nil }
        return try? JSONDecoder().decode(Account.self, from: data)
    }

    func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.defaultsKey)
    }

    static func remove() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
    }
}

/// Common providers, so most people only type an address and a password.
enum Provider: String, CaseIterable, Identifiable {
    case icloud, gmail, yahoo, custom

    var id: String { rawValue }

    var name: String {
        switch self {
        case .icloud: "iCloud"
        case .gmail: "Gmail"
        case .yahoo: "Yahoo"
        case .custom: "Other"
        }
    }

    var servers: (imap: String, imapPort: Int, smtp: String, smtpPort: Int)? {
        switch self {
        case .icloud: ("imap.mail.me.com", 993, "smtp.mail.me.com", 587)
        case .gmail: ("imap.gmail.com", 993, "smtp.gmail.com", 465)
        case .yahoo: ("imap.mail.yahoo.com", 993, "smtp.mail.yahoo.com", 465)
        case .custom: nil
        }
    }

    var passwordHint: String {
        switch self {
        case .icloud:
            "Use an app-specific password: account.apple.com → Sign-In and Security → App-Specific Passwords."
        case .gmail:
            "Use an app password (needs 2-Step Verification): myaccount.google.com/apppasswords."
        case .yahoo:
            "Use an app password from Yahoo Account Security → Generate app password."
        case .custom:
            "Enter your mail server details from your provider."
        }
    }

    static func detect(imapHost: String) -> Provider {
        allCases.first { $0.servers?.imap == imapHost.lowercased() } ?? .custom
    }
}

/// Minimal Keychain wrapper holding the one account password.
enum Keychain {
    private static let service = "SimpleMail"
    private static let account = "password"

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    static func save(_ password: String) {
        delete()
        var query = baseQuery
        query[kSecValueData as String] = Data(password.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        _ = SecItemAdd(query as CFDictionary, nil)
    }

    static func load() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete() {
        _ = SecItemDelete(baseQuery as CFDictionary)
    }
}
