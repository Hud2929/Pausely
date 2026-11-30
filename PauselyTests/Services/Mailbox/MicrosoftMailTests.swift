import XCTest
@testable import Pausely

/// Outlook, Hotmail, Live and MSN inboxes connect only through Microsoft's own sign-in (Microsoft switched
/// off passwords for other apps in September 2024). Their addresses and servers are known before a
/// password is asked for, and go to that sign-in; everyone else's are not mistaken for them.
final class MicrosoftMailTests: XCTestCase {

    func testEachOfMicrosoftsDomains() {
        for address in ["jane@outlook.com", "jane@hotmail.com", "jane@live.com", "jane@msn.com",
                        "jane@outlook.fr", "jane@hotmail.co.uk", "jane@live.com.au", "jane@outlook.com.br",
                        "jane@hotmail.de", "jane@live.jp", "jane@passport.com", "jane@windowslive.com",
                        "jane@contoso.onmicrosoft.com"] {
            XCTAssertTrue(MicrosoftMail.isMicrosoft(address: address), address)
        }
    }

    func testCasingAndSpacesDoNotMatter() {
        XCTAssertTrue(MicrosoftMail.isMicrosoft(address: "Jane.Doe@Outlook.COM"))
        XCTAssertTrue(MicrosoftMail.isMicrosoft(address: "  jane@HOTMAIL.co.UK "))
        XCTAssertTrue(MicrosoftMail.isMicrosoft(host: "Outlook.Office365.com"))
    }

    func testOtherPeoplesDomainsAreNotTakenForMicrosofts() {
        for address in ["jane@gmail.com", "jane@icloud.com", "jane@yahoo.com", "jane@liveoak.com", "jane@mylive.com",
                        "jane@outlookfarms.net", "jane@outlook.mycompany.com", "jane@live-music.org", "jane@hotmailer.io",
                        "jane@live.example.org", "jane@outlook.example.com",
                        "not an address", "jane@", "@outlook.com", ""] {
            XCTAssertFalse(MicrosoftMail.isMicrosoft(address: address), address)
        }
    }

    /// The servers a person might type for them, and the one the form would suggest from the address.
    func testTheirServers() {
        for host in ["outlook.office365.com", "imap-mail.outlook.com", "imap.outlook.com", "imap.hotmail.com",
                     "imap.live.com", "outlook.office.com", "imap.hotmail.co.uk", "imap.outlook.fr"] {
            XCTAssertTrue(MicrosoftMail.isMicrosoft(host: host), host)
        }
        for host in ["imap.gmail.com", "imap.mail.me.com", "imap.fastmail.com", "imap.mycompany.com",
                     "outlook.mycompany.com", "imap.liveoak.com", ""] {
            XCTAssertFalse(MicrosoftMail.isMicrosoft(host: host), host)
        }
    }

    /// A personal address has no organization between it and Microsoft's sign-in; a Microsoft 365
    /// organization's own address may (the page then says so).
    func testPersonalAndWorkAddresses() {
        XCTAssertTrue(MicrosoftMail.isPersonal(address: "jane@hotmail.com"))
        XCTAssertTrue(MicrosoftMail.isPersonal(address: "Jane@Outlook.fr"))
        XCTAssertFalse(MicrosoftMail.isPersonal(address: "jane@contoso.onmicrosoft.com"))
        XCTAssertFalse(MicrosoftMail.isPersonal(address: "jane@contoso.com"))
    }

    /// This build has Microsoft's sign-in, as a release build does: such an inbox is led to it, never refused.
    @MainActor func testTheseInboxesAreLedToMicrosoftsSignIn() {
        XCTAssertTrue(FeatureFlags.microsoftImportEnabled)
        XCTAssertTrue(MicrosoftMail.signInAvailable)
    }

    /// No preset of the app-password list leads to them: "Other email" is the only way an address of
    /// theirs can be typed, and that is where it is answered.
    func testNoAppPasswordPresetIsMicrosofts() {
        for preset in IMAPPreset.all {
            XCTAssertFalse(MicrosoftMail.isMicrosoft(host: preset.host), preset.id)
            for domain in preset.domains { XCTAssertFalse(MicrosoftMail.isMicrosoft(domain: domain), domain) }
        }
        XCTAssertNil(IMAPPreset.forAddress("jane@outlook.com"))
        XCTAssertNil(IMAPPreset.forAddress("jane@hotmail.com"))
    }
}
