# App Store Connect: "App Privacy" answers for Pausely

Written 2026-11-17 (updated 2026-11-26, and 2026-11-30 for email import by app password) from the code (what the app sends to the server), not from marketing text. These
are the answers for App Store Connect → the app → App Privacy. They say what
`Pausely/PrivacyInfo.xcprivacy` declares and what the policy at https://pausely.pro/privacy.html
says; `PrivacyManifestTests` fails when this table and the manifest list different types.

**Tracking:** No. Pausely does not track anyone across other companies' apps or websites, has no
advertising or analytics software in it, and does not use the advertising identifier. No tracking
domains.

**Entering them.** The same answers, in the form the `asc` tool takes, are in
`docs/app_privacy_declaration.json` (`PrivacyManifestTests` holds that file to the manifest too). They
are entered with the Apple account's own web sign-in, which only the account's owner can give:

    asc web auth login --apple-id <the Apple Account email>
    asc web privacy plan --app 6759973158 --file docs/app_privacy_declaration.json --pretty
    asc web privacy apply --app 6759973158 --file docs/app_privacy_declaration.json --allow-deletes --confirm
    asc web privacy publish --app 6759973158 --confirm

On 2026-11-28 the public App Store page for 1.0.4 read "Data Not Collected": the answers below had
been written down and never entered. Until they are published the page understates what the app keeps.

## Data collected (each linked to the account, each for App Functionality only, none for tracking)

| Apple category → type | What it is in Pausely | Purpose |
|---|---|---|
| Contact Info → **Email Address** | The address the account is made with and signed in by | App Functionality |
| Identifiers → **User ID** | The account's identifier | App Functionality |
| Financial Info → **Other Financial Info** | What each subscription costs, its currency, how often it charges and its next renewal or trial end | App Functionality |
| User Content → **Other User Content** | Each subscription's name, category, status, optional notes or payment method, reminder lead time, synced decision history (Savings Receipt), synced Pause Plan schedule, and optional anonymous cancellation-difficulty ratings | App Functionality |
| Other Data → **Other Data Types** | That the person confirmed they are old enough, and when (the date of birth is not stored), with the policy and app version in use | App Functionality |

**Where each is sent, in the code:** the account is made by Supabase sign-in (`AuthManager`); the
list is the `subscriptions` table (`Subscription.CodingKeys`, sent by `Sync/SyncQueue`); decision
history and Pause Plan sync to `lifecycle_events` and `pause_plans` (`LifecycleSync` and `PausePlanSync`, signed-in accounts
only — never in local guest mode); optional difficulty scores go to `cancel_difficulty_ratings`
(`CancelDifficultyService`); the age confirmation is five fields on the `profiles` row (`AgeConsentManager`).

## Not collected

- **A name.** Sign in with Apple can hand over a name; it is kept on the iPhone only
  (`AccountMemory`) and never sent.
- **How long a subscription was used.** The hours are typed in by the person and stay on the iPhone
  (`UsageLog`). Pausely does not read Screen Time.
- Location, contacts, photos, audio, health, browsing or search history, device or advertising
  identifiers, purchase history (payments are Apple's), diagnostics, crash data, performance data.

## Things that look like collection but are not

- **Import from screenshots (optional):** Screenshots selected from Photos are read purely in memory on
  the device using Apple's Vision framework and are never saved to disk or sent to Pausely's servers.

- **Import from email (optional; in release builds from the version after 1.0.6).** The person
  connects their own inbox in one of two ways. Gmail, iCloud Mail, Yahoo Mail, AOL Mail or any IMAP
  server: with an app password they make in that account's own security settings. Outlook, Hotmail,
  Live, MSN and Microsoft 365: with Microsoft's own sign-in, because Microsoft takes no passwords from
  other apps for these inboxes (Entra app "Pausely", client 856a7218-9a16-4f20-91d9-2529e3b6f9d2).
  "Sign in with Google" stays off in release builds until Google approves it (`FeatureFlags`).
  - **What is read:** messages that look like receipts, fetched from the person's own mail provider
    straight to the iPhone over TLS, and read on the iPhone. By app password: read-only IMAP (`EXAMINE`
    and `BODY.PEEK`: nothing is sent, moved, deleted or marked as read). By Microsoft's sign-in: Microsoft
    Graph with the permissions `Mail.Read` (read mail), `User.Read` (the account's address) and
    `offline_access` (stay signed in), and nothing that can send, change or delete mail
    (`InboxPrivacyTests.testOutlookSignInMatchesTheMicrosoftRegistration`).
  - **What is kept, and where, all on the iPhone:** the inbox's address and server (the app's
    preferences, `mailbox_accounts_v1`); the app password, or Microsoft's access and refresh tokens (the
    Keychain, this device only: never synced to iCloud Keychain or restored to another device); for each
    folder, how far the last search read; and a few facts of each receipt (who charged, how much, in
    which currency, when, how often) in `receipt_ledger.json` (complete file protection, excluded from
    backups), never the email itself.
  - **What leaves the iPhone:** the address and app password go only to the person's own mail
    provider, to sign in. Microsoft's sign-in happens on Microsoft's own page; its tokens go only to
    Microsoft (login.microsoftonline.com, graph.microsoft.com). Nothing from the mailbox, and no password
    or token, reaches Pausely's servers (`InboxPrivacyTests` reads the mail code for any other way out).
    A subscription found there reaches the account only when the person adds it to their list; it is
    then the list's data in the table above (Other Financial Info, Other User Content), already declared.
  - **So no answer changes.** Apple counts data as collected when it is sent off the device to the
    developer or its partners; the mail provider (Microsoft included) is the person's own, chosen by
    them, and receives only what lets them sign in to their own inbox. The manifest and
    `docs/app_privacy_declaration.json` stay as they are. If mail or its facts ever reach Pausely's
    servers, these answers change first.
  - **A sign-in that connects nothing** (closed, declined, or a work or school account its organization
    hasn't approved) leaves no inbox and no token behind (`MicrosoftSignInTests`).
  - **Disconnecting** (Import from email → the inbox's menu → Disconnect) removes the address, the
    password or tokens, the folder positions and the facts found only in that inbox. Microsoft offers no
    way for an app to withdraw its own access; the person can remove it at account.live.com/consent/Manage
    (a work or school account: its organization's My Apps page).
- **Logos** are fetched from each service's own website (Duolingo's from the Amazon CloudFront address
  its site uses), and **exchange rates** from a public rates service. Neither request carries the
  account or the list.
- **Cancel help** for a service with no guide opens a Google search for its name, only when tapped.

## Other companies

- Supabase: the database and sign-in (stores the data in the table above, and the website's waitlist).
- Resend: sends the sign-in and reset codes and the waitlist's welcome email (receives the email address).
- Apple: payments and Sign in with Apple.
- Proton: the support inbox, pausely@proton.me (receives what people write to it).
- GitHub Pages: hosts pausely.pro (receives visitors' IP addresses).
- ExchangeRate-API, each service's website and Google Search: contacted as above, sent nothing about
  the person.

## Age rating

Answer Apple's questionnaire as it stands (no mature content, no gambling, no public user content).
The in-app age check is a data-consent rule, not the store rating; the questionnaire decides the rating.
