import Foundation

/// Compile-time switches for features that are built but must not reach customers yet.
enum FeatureFlags {
    /// Gmail through "Sign in with Google" needs Google's approval of the restricted `gmail.readonly` scope,
    /// which has not been given. Until it is, release builds hide that sign-in (an App Review tester would hit
    /// Google's "unverified app" wall) and Gmail is reached with an app password over IMAP instead
    /// (`imapImportEnabled`). Debug builds keep it on for development and the demo launch flags.
    /// To ship it: set this to `true` once Google has approved the app.
    static let gmailImportEnabled = onInDebugBuilds

    /// Outlook, Hotmail, Live, MSN and Microsoft 365 through Microsoft Graph, with Microsoft's own sign-in:
    /// since September 2024 Microsoft takes no passwords or app passwords from other apps for these inboxes.
    /// The Entra app "Pausely" is registered (Info.plist MS_CLIENT_ID) and a real sign-in passed on
    /// 2026-11-18. Microsoft's consent page says "unverified" until the publisher is verified, and a work or
    /// school account may need its organization's approval (`MailboxError.notApproved`).
    static let microsoftImportEnabled = true

    /// Gmail, iCloud, Yahoo, AOL, GMX, WEB.DE, Zoho, Fastmail and any other IMAP inbox, with an app password
    /// the person makes in their own mail account. No provider has to approve it, so it ships: read-only
    /// (EXAMINE and BODY.PEEK), on the iPhone, the password in this iPhone's Keychain (`InboxPrivacyTests`).
    static let imapImportEnabled = true

    /// On in debug builds, for development and the demo launch flags; off in release. Off in a
    /// debug build too while App Store captures are taken (`--screenshots`), so a capture shows what
    /// the release build shows and nothing it lacks, and with `--release-flags`, which runs a debug
    /// build with exactly the release build's switches (the mail rig's walk through the screens).
    private static var onInDebugBuilds: Bool {
        #if DEBUG
        return !LaunchFlag.screenshots.isSet && !LaunchFlag.isSet("--release-flags")
        #else
        return false
        #endif
    }

    /// Insights' "Compared with others": the person's monthly total placed, on the iPhone, among anonymous
    /// totals from people who keep their list in a Pausely account (`SpendBenchmarkService`). It shows
    /// nothing until the server's function is installed (`supabase/APPLY_2026-12-06.sql`) and 50 accounts
    /// qualify, so it ships on: until then the once-a-day question gets nothing to show.
    static let spendBenchmarkEnabled = true

    /// Any way of finding subscriptions in email is available.
    static var inboxImportEnabled: Bool { gmailImportEnabled || microsoftImportEnabled || imapImportEnabled }
}
