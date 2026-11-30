import Foundation

/// Outlook.com, Hotmail, Live and MSN mail, and Microsoft 365. Microsoft switched off passwords and app
/// passwords for these inboxes in other apps in September 2024: they connect only through Microsoft's own
/// sign-in (`MicrosoftGraphProvider`). An address or a server of theirs typed for "Other email" goes there
/// before any password is asked for, so nobody types one only to be refused.
enum MicrosoftMail {

    /// Microsoft's consumer mail domains, by their name: "outlook", "hotmail" or "live" followed by a
    /// country's ending ("outlook.com", "hotmail.co.uk", "live.com.au"), and the few others it hands out.
    static func isMicrosoft(address: String) -> Bool {
        let parts = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty else { return false }
        return isMicrosoft(domain: String(parts[1]))
    }

    static func isMicrosoft(domain raw: String) -> Bool {
        let domain = raw.trimmingCharacters(in: CharacterSet(charactersIn: " .")).lowercased()
        if ["msn.com", "passport.com", "windowslive.com"].contains(domain) { return true }
        if domain.hasSuffix(".onmicrosoft.com") { return true }   // a Microsoft 365 organisation's own address
        let labels = domain.split(separator: ".").map(String.init)
        guard let name = labels.first, ["outlook", "hotmail", "live"].contains(name) else { return false }
        // Then ".com", a country's ending, or both ("com.au", "co.uk"), and nothing else:
        // "outlook.mycompany.com" is someone's own server.
        let ending = Array(labels.dropFirst())
        let isCountry = { (label: String) in label.count == 2 && label.allSatisfy(\.isLetter) }
        switch ending.count {
        case 1: return ending[0] == "com" || isCountry(ending[0])
        case 2: return ["com", "co"].contains(ending[0]) && isCountry(ending[1])
        default: return false
        }
    }

    /// A mail server of theirs, typed or suggested: "outlook.office365.com", "imap-mail.outlook.com",
    /// "imap.hotmail.com", "imap.live.com".
    static func isMicrosoft(host raw: String) -> Bool {
        let host = raw.trimmingCharacters(in: CharacterSet(charactersIn: " .")).lowercased()
        guard !host.isEmpty else { return false }
        if host.hasSuffix(".onmicrosoft.com") || host == "live.com" || host.hasSuffix(".live.com") { return true }
        let labels = host.split(separator: ".").map(String.init)
        guard labels.count >= 2 else { return false }
        let domain = labels.suffix(labels.count >= 3 && labels[labels.count - 2].count <= 3 ? 3 : 2).joined(separator: ".")
        return ["outlook.com", "hotmail.com", "office365.com", "office.com"].contains(domain) || isMicrosoft(domain: domain)
    }

    /// A personal Microsoft address (Outlook.com, Hotmail, Live, MSN): no organization stands between it and
    /// Microsoft's sign-in. A Microsoft 365 organization's own address is not one.
    static func isPersonal(address: String) -> Bool {
        isMicrosoft(address: address) && !address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasSuffix(".onmicrosoft.com")
    }

    /// Whether this build connects these inboxes at all: only through Microsoft's own sign-in.
    @MainActor static var signInAvailable: Bool {
        FeatureFlags.microsoftImportEnabled && MicrosoftGraphProvider.isConfigured
    }
}
