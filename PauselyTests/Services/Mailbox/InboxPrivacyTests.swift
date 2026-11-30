import XCTest
@testable import Pausely

/// The promises printed on the "Import from email" screens, each held by a test:
///
///   "Your email never leaves your iPhone."                      → the mail code talks only to mail providers
///   "keeps a few facts from each ..., never the email itself"   → the ledger has no field that holds email text
///   "It only reads: it never sends, changes or deletes email."  → read-only sign-in scopes, read-only IMAP commands
///   disconnecting removes an inbox's facts and its password      → `testDisconnectingForgetsTheInbox`
///
/// And on the page that asks for an app password ("Connect Gmail", "Connect iCloud Mail", …):
///   "opens your mailbox read-only, on this iPhone"               → the read-only commands above, and no way out
///   "Nothing from your mailbox is sent to Pausely."              → `testMailCodeHasNoOtherWayOut`
///   "kept in this iPhone's Keychain and goes only to your email provider"
///                                                                 → `testThePasswordIsKeptOnThisIPhoneOnly`, and the hosts above
///   each provider's steps and its own page for app passwords     → `testEachInboxByAppPasswordSaysHowAndWhere`
///
/// And where an Outlook, Hotmail, Live or MSN inbox goes to Microsoft's sign-in:
///   "lets Pausely read your mail and see your address, nothing else" → the scopes in `testOnlyReadOnlyAccessIsAskedFor`
///   "The sign-in is kept in this iPhone's Keychain"              → `testMicrosoftsSignInIsKeptOnThisIPhoneOnly`
///
/// The source-scanning tests fail when someone adds a host, a scope or a command that breaks a promise,
/// which is the moment the wording on screen would become untrue.
@MainActor
final class InboxPrivacyTests: XCTestCase {

    private static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    /// Every Swift file that reads or interprets mail.
    private func mailSources() throws -> [(path: String, text: String)] {
        let root = Self.root
        try XCTSkipUnless(FileManager.default.fileExists(atPath: root.appendingPathComponent("Pausely").path),
                          "Sources aren't readable from this test run")
        var sources: [(String, String)] = []
        for folder in ["Pausely/Services/Mailbox", "Pausely/Services/Intelligence"] {
            guard let files = FileManager.default.enumerator(at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil) else { continue }
            for case let file as URL in files where file.pathExtension == "swift" {
                sources.append((String(file.path.dropFirst(root.path.count + 1)), try String(contentsOf: file, encoding: .utf8)))
            }
        }
        XCTAssertGreaterThan(sources.count, 15, "the mail code should have been found")
        return sources
    }

    private func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.numberOfRanges > 1 ? $0.range(at: 1) : $0.range)
        }
    }

    // MARK: "Your email never leaves your iPhone."

    func testMailCodeOnlyTalksToMailProviders() throws {
        // Sign-in and mail APIs of the two providers Pausely signs in to. IMAP hosts are the person's own
        // mail servers (`IMAPPreset`), reached over TLS by `IMAPClient`.
        let allowed: Set<String> = [
            "gmail.googleapis.com", "accounts.google.com", "oauth2.googleapis.com", "www.googleapis.com",
            "graph.microsoft.com", "login.microsoftonline.com"
        ]
        // Pages opened in the browser for the person to create an app password, and links to documentation.
        let pagesForThePerson: Set<String> = [
            "account.apple.com", "login.yahoo.com", "login.aol.com", "myaccount.google.com", "www.gmx.com", "www.gmx.net",
            "web.de", "accounts.zoho.com", "app.fastmail.com", "schema.org"
        ]
        var seen = Set<String>()
        for source in try mailSources() {
            for line in source.text.components(separatedBy: "\n") where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                // A merchant's cancel page is a link shown to the person, never a request the app makes.
                if line.contains("cancel: \"https://") { continue }
                for host in matches(#"https?://([A-Za-z0-9.\-]+)"#, in: line) {
                    seen.insert(host.lowercased())
                    XCTAssertTrue(allowed.contains(host.lowercased()) || pagesForThePerson.contains(host.lowercased()),
                                  "\(source.path) names \(host): mail code may only reach mail providers")
                }
            }
        }
        XCTAssertTrue(seen.contains("gmail.googleapis.com") && seen.contains("graph.microsoft.com"), "the scan should have found the provider hosts")
    }

    func testMailCodeHasNoOtherWayOut() throws {
        // No analytics, no backend calls, no uploads from anything that touches mail.
        for source in try mailSources() {
            for needle in ["SupabaseManager", ".from(\"", "Analytics", "uploadTask", "httpBody = try? JSONEncoder().encode(signal"] {
                XCTAssertFalse(source.text.contains(needle), "\(source.path) uses \(needle)")
            }
        }
    }

    // MARK: "It keeps a few facts from each (who charged, how much, when, how often), never the email itself."

    func testTheLedgerHasNoFieldForEmailText() throws {
        let email = RawEmail(id: "privacy-1", date: Date(timeIntervalSince1970: 1_790_000_000),
                             from: "Netflix <info@account.netflix.com>", subject: "ZEBRA-SUBJECT-91 Your Netflix receipt",
                             bodyText: "PRIVATE-BODY-SENTENCE-77 Hi Jordan at 44 Elm Street.\nAmount charged: $15.49\nYour membership renews monthly.",
                             bodyHTML: nil, headers: ["message-id": "<abc@netflix.com>"], labelIds: [])
        let signal = try XCTUnwrap(EmailSignalExtractor.extractAll(email).first?.signal)
        XCTAssertEqual(signal.amount, Decimal(string: "15.49"))

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let data = try encoder.encode(signal)
        let stored = try XCTUnwrap(String(data: data, encoding: .utf8))
        for secret in ["ZEBRA-SUBJECT-91", "PRIVATE-BODY-SENTENCE-77", "Jordan", "Elm Street", "Your Netflix receipt"] {
            XCTAssertFalse(stored.contains(secret), "the ledger must not hold \(secret)")
        }

        // A new field has to be added here on purpose, with a look at whether it can carry text.
        let allowed: Set<String> = [
            "id", "date", "senderDomain", "senderName", "merchantHint", "platform", "kind", "amount", "currency", "cadenceHint",
            "trialDays", "renewalLanguage", "oneTimeLanguage", "promotional", "markup", "hasUnsubscribe", "bulkMail", "sources",
            "spoofSuspected", "nextAmount", "introAmount"
        ]
        var everything = signal
        everything.cadenceHint = .monthly; everything.trialDays = 7; everything.markup = .subscription
        everything.hasUnsubscribe = true; everything.bulkMail = false; everything.sources = ["a"]; everything.spoofSuspected = false
        everything.nextAmount = 1; everything.introAmount = 1; everything.currency = "USD"; everything.merchantHint = "Netflix"
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(everything)) as? [String: Any])
        XCTAssertEqual(Set(object.keys), allowed, "ReceiptSignal's stored fields changed")
    }

    // MARK: "It only reads: it never sends, changes or deletes email."

    func testOnlyReadOnlyAccessIsAskedFor() {
        XCTAssertEqual(GmailMailboxProvider.oauth.scopes, ["https://www.googleapis.com/auth/gmail.readonly"])
        XCTAssertEqual(Set(MicrosoftGraphProvider.oauth.scopes), ["offline_access", "User.Read", "Mail.Read"])
    }

    func testIMAPIssuesOnlyCommandsThatCannotChangeAMailbox() throws {
        // EXAMINE opens a folder read-only (SELECT would not); BODY.PEEK reads without marking as read.
        let forbidden = ["SELECT", "STORE", "APPEND", "EXPUNGE", "DELETE", "COPY", "MOVE", "CREATE", "RENAME", "CLOSE"]
        var commands = Set<String>()
        for source in try mailSources() where source.path.contains("/IMAP/") {
            for command in matches(#"\.raw\("([A-Z][A-Z ]*)"#, in: source.text) {
                let verb = command.trimmingCharacters(in: .whitespaces)
                commands.insert(verb)
                XCTAssertFalse(forbidden.contains { verb == $0 || verb.hasPrefix($0 + " ") || verb.hasSuffix(" " + $0) },
                               "\(source.path) sends \(verb)")
            }
            XCTAssertFalse(source.text.contains("BODY[]") && !source.text.contains("BODY.PEEK[]"), "\(source.path) fetches without PEEK")
        }
        XCTAssertTrue(commands.contains("EXAMINE") && commands.contains("UID SEARCH"), "the scan should have found the client's commands: \(commands)")
    }

    func testGmailAndOutlookRequestsOnlyRead() throws {
        // GET everywhere, except the token endpoints (sign-in) and Google's revoke call (sign-out).
        for source in try mailSources() where source.path.hasSuffix("GmailMailboxProvider.swift") || source.path.hasSuffix("MicrosoftGraphProvider.swift") {
            for method in matches(#"httpMethod\s*=\s*"([A-Z]+)""#, in: source.text) {
                XCTAssertTrue(["GET", "POST"].contains(method), "\(source.path) sends \(method)")
            }
            for forbidden in ["/send", "/trash", "/modify", "batchDelete", "batchModify", "/move", "/copy", "sendMail", "PATCH", "\"DELETE\""] {
                XCTAssertFalse(source.text.contains(forbidden), "\(source.path) mentions \(forbidden)")
            }
        }
    }

    /// Outlook is offered only when the build carries Microsoft's client ID (Entra app "Pausely",
    /// registered 2026-11-18 for any Entra directory and personal Microsoft accounts). The sign-in
    /// asks for reading mail and nothing more, and comes back to the address Entra gives an iOS app
    /// with this bundle id.
    func testOutlookSignInMatchesTheMicrosoftRegistration() throws {
        let id = MicrosoftGraphProvider.clientID
        XCTAssertNotNil(UUID(uuidString: id), "MS_CLIENT_ID in Configuration/Info.plist is a GUID, not \"\(id)\"")
        XCTAssertTrue(MicrosoftGraphProvider.isConfigured, "Outlook is hidden from Import from email without it")

        let oauth = MicrosoftGraphProvider.oauth
        XCTAssertEqual(oauth.clientID, id)
        let bundleID = try XCTUnwrap(Bundle.main.bundleIdentifier)
        XCTAssertEqual(bundleID, "com.pausely.app.Pausely")
        XCTAssertEqual(oauth.redirectURI, "msauth.\(bundleID)://auth", "the redirect registered in Entra")
        XCTAssertEqual(oauth.callbackScheme, "msauth.\(bundleID)")
        XCTAssertEqual(Set(oauth.scopes), ["offline_access", "User.Read", "Mail.Read"],
                       "read-only: never Mail.ReadWrite, Mail.Send or a shared mailbox")
        XCTAssertEqual(oauth.authorizeURL.host, "login.microsoftonline.com")
        XCTAssertTrue(oauth.authorizeURL.path.hasPrefix("/common/"), "work, school and personal accounts")
    }

    // MARK: "kept in this iPhone's Keychain and goes only to your email provider"

    /// The password is a Keychain item of this iPhone: readable after the first unlock, never synced to
    /// iCloud Keychain or restored onto another device.
    func testThePasswordIsKeptOnThisIPhoneOnly() throws {
        let id = "privacy-keychain-\(UUID().uuidString)"
        defer { MailboxAccountStore.deleteSecret(.password, for: id) }
        XCTAssertTrue(MailboxAccountStore.setSecret("abcd-efgh-ijkl-mnop", .password, for: id))
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.pausely.app.mailbox",
            kSecAttrAccount as String: "\(id).password",
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny
        ]
        var item: CFTypeRef?
        XCTAssertEqual(SecItemCopyMatching(query as CFDictionary, &item), errSecSuccess)
        let attributes = try XCTUnwrap(item as? [String: Any])
        XCTAssertEqual(attributes[kSecAttrAccessible as String] as? String, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        XCTAssertNotEqual(attributes[kSecAttrSynchronizable as String] as? Bool, true, "never synced to iCloud Keychain")
        XCTAssertEqual(MailboxAccountStore.secret(.password, for: id), "abcd-efgh-ijkl-mnop")
    }

    // MARK: Each provider's page

    /// Without Google's sign-in (every release build until Google approves it), Gmail is offered by app
    /// password, first, then Outlook and Hotmail with Microsoft's own sign-in, then iCloud, Yahoo and AOL.
    /// Each app-password page says how to make one, in a few steps, and opens the provider's own page for
    /// it: the account's security settings.
    func testEachInboxByAppPasswordSaysHowAndWhere() throws {
        XCTAssertEqual(InboxProviderList.rows(googleSignIn: false, microsoftSignIn: true, appPasswords: true),
                       [.appPassword("gmail-imap"), .microsoftSignIn, .appPassword("icloud"), .appPassword("yahoo"),
                        .appPassword("aol"), .other], "a release build's list")
        XCTAssertEqual(InboxProviderList.rows(googleSignIn: true, microsoftSignIn: true, appPasswords: true),
                       [.googleSignIn, .microsoftSignIn, .appPassword("icloud"), .appPassword("yahoo"), .appPassword("aol"), .other],
                       "never two Gmail rows side by side")
        let ownPages = ["gmail-imap": "myaccount.google.com", "icloud": "account.apple.com",
                        "yahoo": "login.yahoo.com", "aol": "login.aol.com"]
        for (id, host) in ownPages {
            let preset = try XCTUnwrap(IMAPPreset.find(id), id)
            XCTAssertEqual(preset.passwordPage?.host, host, id)
            XCTAssertTrue((2...3).contains(preset.steps.count), "\(id): a few steps")
            XCTAssertFalse(preset.takesMainPassword, "\(id) takes an app password")
        }
        let gmail = try XCTUnwrap(IMAPPreset.find("gmail-imap"))
        XCTAssertEqual(gmail.name, "Gmail")
        XCTAssertEqual(gmail.host, "imap.gmail.com")
        XCTAssertTrue(gmail.steps[0].contains("2-Step Verification"), "Gmail makes app passwords only with 2-Step Verification on")
        XCTAssertEqual(gmail.passwordPage?.path, "/apppasswords")
        XCTAssertEqual(IMAPPreset.forAddress("jane@gmail.com")?.id, "gmail-imap", "a Gmail address typed anywhere goes the same way")

        // A release build's switches: Google's sign-in off until Google approves; Microsoft's and app passwords on.
        let flags = try String(contentsOf: Self.root.appendingPathComponent("Pausely/Core/FeatureFlags.swift"), encoding: .utf8)
        XCTAssertTrue(flags.contains("static let gmailImportEnabled = onInDebugBuilds"))
        XCTAssertTrue(flags.contains("static let microsoftImportEnabled = true"))
        XCTAssertTrue(flags.contains("static let imapImportEnabled = true"))
    }

    /// Microsoft's sign-in is two Keychain items of this iPhone (the access token with its expiry, and the
    /// refresh token): readable after the first unlock, never synced or restored onto another device. And
    /// the page that offers the sign-in says what it grants, as the scopes above hold it.
    func testMicrosoftsSignInIsKeptOnThisIPhoneOnly() throws {
        let id = "privacy-oauth-\(UUID().uuidString)"
        defer { MailboxAccountStore.remove(id) }
        let tokens = OAuthSession.Tokens(accessToken: "access", refreshToken: "refresh", expiresAt: Date(timeIntervalSinceReferenceDate: 900_000_000))
        XCTAssertTrue(OAuthSession.store(tokens, for: id))
        for secret in ["accessToken", "refreshToken"] {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "com.pausely.app.mailbox",
                kSecAttrAccount as String: "\(id).\(secret)",
                kSecReturnAttributes as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne,
                kSecAttrSynchronizable as String: kSecAttrSynchronizableAny
            ]
            var item: CFTypeRef?
            XCTAssertEqual(SecItemCopyMatching(query as CFDictionary, &item), errSecSuccess, secret)
            let attributes = try XCTUnwrap(item as? [String: Any])
            XCTAssertEqual(attributes[kSecAttrAccessible as String] as? String, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String, secret)
            XCTAssertNotEqual(attributes[kSecAttrSynchronizable as String] as? Bool, true, "\(secret) is never synced")
        }
        XCTAssertEqual(OAuthSession.load(for: id), tokens)

        let page = try String(contentsOf: Self.root.appendingPathComponent("Pausely/Views/Inbox/IMAPConnectView.swift"), encoding: .utf8)
        XCTAssertTrue(page.contains("Microsoft's sign-in lets Pausely read your mail and see your address, nothing else: it can't send, change or delete anything. The sign-in is kept in this iPhone's Keychain, and nothing from your mailbox is sent to Pausely."))
    }

    /// Choosing an inbox asks nothing of any mail provider's site: the rows and the connect pages draw their
    /// own marks (`ProviderMark`), never a logo fetched from the provider (`ServiceLogoView`, `LogoStore`).
    /// Logos of the subscriptions found are another matter: they come after an inbox was chosen.
    func testChoosingAnInboxAsksNothingOfAnyMailSite() throws {
        for file in ["InboxProviderList.swift", "IMAPConnectView.swift", "OtherWaysIn.swift"] {
            let source = try String(contentsOf: Self.root.appendingPathComponent("Pausely/Views/Inbox/" + file), encoding: .utf8)
            XCTAssertFalse(source.contains("ServiceLogoView") || source.contains("LogoStore"), file)
        }
        let list = try String(contentsOf: Self.root.appendingPathComponent("Pausely/Views/Inbox/InboxProviderList.swift"), encoding: .utf8)
        XCTAssertTrue(list.contains("ProviderMark(name: icon, size: 36)"), "every row's mark is drawn by the app")
    }

    // MARK: Disconnecting

    func testDisconnectingForgetsTheInbox() {
        let saved = ReceiptLedger.load()
        defer { ReceiptLedger.save(saved) }

        let account = MailboxAccount(id: "privacy-test-\(UUID().uuidString)", kind: .imap, address: "jordan@privacy.test",
                                     presetID: nil, host: "imap.privacy.test", port: 993, addedAt: Date())
        MailboxAccountStore.upsert(account)
        XCTAssertTrue(MailboxAccountStore.setSecret("app-password-abcd", .password, for: account.id))
        MailboxAccountStore.setCursor("{\"INBOX\":{\"validity\":1,\"lastUID\":9}}", for: account.id)

        func fact(_ id: String, sources: [String]) -> ReceiptSignal {
            ReceiptSignal(id: id, date: Date(), senderDomain: "netflix.com", senderName: "Netflix", merchantHint: nil, platform: "direct",
                          kind: .charge, amount: 15, currency: "USD", cadenceHint: nil, trialDays: nil, renewalLanguage: true,
                          oneTimeLanguage: false, promotional: false, sources: sources)
        }
        ReceiptLedger.save([fact("only-here", sources: [account.id]), fact("in-both", sources: [account.id, "other-inbox"])])

        // What `InboxScanner.disconnect` does for one inbox.
        MailboxAccountStore.remove(account.id)
        let kept = ReceiptLedger.removeSource(account.id, remainingAccounts: 1)

        XCTAssertNil(MailboxAccountStore.secret(.password, for: account.id), "the app password is gone from the Keychain")
        XCTAssertNil(MailboxAccountStore.cursor(for: account.id))
        XCTAssertFalse(MailboxAccountStore.all().contains { $0.id == account.id })
        XCTAssertEqual(kept.map(\.id), ["in-both"], "facts found only in that inbox are forgotten")
        XCTAssertEqual(kept.first?.sources, ["other-inbox"])
        XCTAssertEqual(ReceiptLedger.load().map(\.id), ["in-both"])
    }
}
