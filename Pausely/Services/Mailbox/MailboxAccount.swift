import Foundation
import Security

/// How Pausely reaches an inbox.
enum MailboxKind: String, Codable, CaseIterable {
    case gmail       // Gmail API (Google sign-in)
    case microsoft   // Microsoft Graph (Outlook, Hotmail, Live, MSN, Microsoft 365)
    case imap        // IMAP over TLS with an app password (iCloud, Yahoo, AOL and others)
}

/// A connected inbox. Only the address and server live here; passwords and tokens live in the Keychain.
struct MailboxAccount: Codable, Identifiable, Hashable {
    var id: String
    var kind: MailboxKind
    var address: String
    var presetID: String?
    var host: String?
    var port: Int?
    var addedAt: Date
    var lastScan: Date?

    var providerName: String {
        switch kind {
        case .gmail: return "Gmail"
        case .microsoft: return "Outlook"
        case .imap: return IMAPPreset.find(presetID)?.name ?? host ?? L10n.string("Email")
        }
    }

    /// What a running search calls this inbox: its provider, or its address where the provider would only be
    /// a server's name ("Read 41 of 111 in 127.0.0.1", the rating of 2026-11-23).
    var searchName: String {
        kind == .imap && IMAPPreset.find(presetID) == nil ? address : providerName
    }
}

// MARK: - IMAP presets

/// Servers for providers that only offer IMAP to other apps. All use implicit TLS on port 993.
struct IMAPPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let host: String
    let domains: [String]
    /// Where the person creates an app password.
    let passwordPage: URL?
    /// Short, ordered steps shown while connecting.
    let steps: [String]

    /// GMX and WEB.DE take the account's own password (an app password only with two-factor sign-in),
    /// so the form must not tell their users they need an app password (the rating of 2026-11-22).
    var takesMainPassword: Bool { ["gmx", "gmx-de", "webde"].contains(id) }

    /// Computed each time so the steps follow the app's language.
    static var all: [IMAPPreset] { [
        IMAPPreset(id: "icloud", name: "iCloud Mail", host: "imap.mail.me.com",
                   domains: ["icloud.com", "me.com", "mac.com"],
                   passwordPage: URL(string: "https://account.apple.com/account/manage"),
                   steps: [L10n.string("Open account.apple.com and sign in."),
                           L10n.string("Go to Sign-In and Security, then App-Specific Passwords."),
                           L10n.string("Create one named Pausely and paste it here.")]),
        IMAPPreset(id: "yahoo", name: "Yahoo Mail", host: "imap.mail.yahoo.com",
                   domains: ["yahoo.com", "ymail.com", "rocketmail.com", "yahoo.ca", "yahoo.co.uk", "yahoo.fr",
                             "yahoo.de", "yahoo.es", "yahoo.it", "yahoo.com.au", "yahoo.co.in", "yahoo.com.br"],
                   passwordPage: URL(string: "https://login.yahoo.com/account/security"),
                   steps: [L10n.string("Open Yahoo Account Security."), L10n.string("Choose Generate app password and name it Pausely."),
                           L10n.string("Paste the password here.")]),
        IMAPPreset(id: "aol", name: "AOL Mail", host: "imap.aol.com",
                   domains: ["aol.com", "aim.com", "verizon.net", "love.com", "wow.com", "games.com"],
                   passwordPage: URL(string: "https://login.aol.com/account/security"),
                   steps: [L10n.string("Open AOL Account Security."), L10n.string("Choose Generate app password and name it Pausely."),
                           L10n.string("Paste the password here.")]),
        // Named "Gmail": where it is listed, Google's own sign-in is not (`InboxProviderList`).
        IMAPPreset(id: "gmail-imap", name: "Gmail", host: "imap.gmail.com",
                   domains: [],
                   passwordPage: URL(string: "https://myaccount.google.com/apppasswords"),
                   steps: [L10n.string("Turn on 2-Step Verification for your Google Account if it isn't on."),
                           L10n.string("Open myaccount.google.com/apppasswords and create one named Pausely."),
                           L10n.string("Paste the 16-letter password here.")]),
        IMAPPreset(id: "gmx", name: "GMX", host: "imap.gmx.com",
                   domains: ["gmx.com", "gmx.us", "gmx.co.uk"],
                   passwordPage: URL(string: "https://www.gmx.com"),
                   steps: [L10n.string("In GMX settings, allow access through POP3 and IMAP.")]),
        IMAPPreset(id: "gmx-de", name: "GMX (gmx.net)", host: "imap.gmx.net",
                   domains: ["gmx.net", "gmx.de", "gmx.at", "gmx.ch"],
                   passwordPage: URL(string: "https://www.gmx.net"),
                   steps: [L10n.string("In GMX settings, allow access through POP3 and IMAP.")]),
        IMAPPreset(id: "webde", name: "WEB.DE", host: "imap.web.de",
                   domains: ["web.de"],
                   passwordPage: URL(string: "https://web.de"),
                   steps: [L10n.string("In WEB.DE settings, allow access through POP3 and IMAP.")]),
        IMAPPreset(id: "zoho", name: "Zoho Mail", host: "imap.zoho.com",
                   domains: ["zoho.com", "zohomail.com"],
                   passwordPage: URL(string: "https://accounts.zoho.com/home#security/app_password"),
                   steps: [L10n.string("In Zoho, turn on IMAP access in Mail settings."),
                           L10n.string("Create an app-specific password and paste it here.")]),
        IMAPPreset(id: "fastmail", name: "Fastmail", host: "imap.fastmail.com",
                   domains: ["fastmail.com", "fastmail.fm"],
                   passwordPage: URL(string: "https://app.fastmail.com/settings/security/integrations"),
                   steps: [L10n.string("In Fastmail, open Settings, Privacy & Security, Integrations."),
                           L10n.string("Create a new app password with IMAP access and paste it here.")]),
        // No Xfinity preset: nobody could test one (INBOX_PLAN, the matrix). "Other email" still reaches
        // imap.comcast.net with the server typed in.
    ] }

    /// App passwords from these providers never contain spaces, but they're shown in groups of four
    /// ("abcd efgh ijkl mnop"), so a pasted copy often does.
    static func cleanPassword(_ password: String, for preset: IMAPPreset?) -> String {
        let trimmed = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let id = preset?.id, ["icloud", "yahoo", "aol", "gmail-imap"].contains(id) else { return trimmed }
        return trimmed.filter { !$0.isWhitespace }
    }

    static func find(_ id: String?) -> IMAPPreset? {
        guard let id else { return nil }
        return all.first { $0.id == id }
    }

    /// The preset for an address, by its domain ("jane@me.com" → iCloud).
    static func forAddress(_ address: String) -> IMAPPreset? {
        guard let domain = address.split(separator: "@").last?.lowercased() else { return nil }
        if domain == "gmail.com" || domain == "googlemail.com" { return find("gmail-imap") }
        return all.first { $0.domains.contains(domain) }
    }
}

// MARK: - Storage

/// Connected inboxes (metadata in UserDefaults) and their secrets (Keychain, this device only, readable
/// after the first unlock so background checks can run while the phone is locked).
enum MailboxAccountStore {
    private static let accountsKey = "mailbox_accounts_v1"
    private static let cursorPrefix = "mailbox_cursor_"
    private static let service = "com.pausely.app.mailbox"

    enum Secret: String {
        case password, accessToken, refreshToken
    }

    static func all() -> [MailboxAccount] {
        guard let data = UserDefaults.standard.data(forKey: accountsKey) else { return [] }
        return (try? JSONDecoder().decode([MailboxAccount].self, from: data)) ?? []
    }

    static func upsert(_ account: MailboxAccount) {
        var accounts = all().filter { $0.id != account.id }
        accounts.append(account)
        accounts.sort { $0.addedAt < $1.addedAt }
        if let data = try? JSONEncoder().encode(accounts) { UserDefaults.standard.set(data, forKey: accountsKey) }
    }

    /// Saves changes to an account that is still connected. A scan that finishes after its inbox was
    /// disconnected must not bring it back.
    @discardableResult
    static func update(_ account: MailboxAccount) -> Bool {
        guard all().contains(where: { $0.id == account.id }) else { return false }
        upsert(account)
        return true
    }

    /// Removes the account, its secrets and its sync position.
    static func remove(_ id: String) {
        let accounts = all().filter { $0.id != id }
        if let data = try? JSONEncoder().encode(accounts) { UserDefaults.standard.set(data, forKey: accountsKey) }
        for secret in [Secret.password, .accessToken, .refreshToken] { deleteSecret(secret, for: id) }
        UserDefaults.standard.removeObject(forKey: cursorPrefix + id)
    }

    static func removeAll() {
        for account in all() { remove(account.id) }
        UserDefaults.standard.removeObject(forKey: accountsKey)
    }

    /// Removes every mail password and token, including ones whose inbox is no longer listed. After a
    /// reinstall the list of inboxes is gone but the Keychain still holds their secrets.
    static func deleteAllSecrets() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]
        SecItemDelete(query as CFDictionary)
    }

    // MARK: Sync position (Gmail history id, Graph delta link, IMAP uidvalidity:uid)

    static func cursor(for id: String) -> String? { UserDefaults.standard.string(forKey: cursorPrefix + id) }
    static func setCursor(_ value: String?, for id: String) {
        if let value { UserDefaults.standard.set(value, forKey: cursorPrefix + id) }
        else { UserDefaults.standard.removeObject(forKey: cursorPrefix + id) }
    }

    // MARK: Keychain

    static func secret(_ secret: Secret, for id: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "\(id).\(secret.rawValue)",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func setSecret(_ value: String, _ secret: Secret, for id: String) -> Bool {
        let account = "\(id).\(secret.rawValue)"
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        if SecItemUpdate(base as CFDictionary, attributes as CFDictionary) == errSecSuccess { return true }
        let status = SecItemAdd(base.merging(attributes) { $1 } as CFDictionary, nil)
        return status == errSecSuccess
    }

    static func deleteSecret(_ secret: Secret, for id: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "\(id).\(secret.rawValue)"
        ]
        SecItemDelete(query as CFDictionary)
    }
}
