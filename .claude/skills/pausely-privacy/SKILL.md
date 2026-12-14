---
name: pausely-privacy
description: The privacy and encryption checklist for Pausely. Use whenever a change stores, shows, logs, copies, syncs or sends anything about a person (their list, names, amounts, email, receipts, account); when adding a file, a UserDefaults key, a Keychain item, a log line, a widget field, a Spotlight field, a notification, a Shortcut, a clipboard write, a server column or an Edge Function; when the privacy policy, the App Privacy label or an Info.plist permission text could stop being true; and before saying a feature is private.
---

# Privacy in Pausely

Pausely keeps a list of what someone pays for, and can read their email to find it. Every rule here
exists because one of those can leak somewhere the person did not expect. The checks below were the
ones used in the 2026-12-13 audit; each names the code and the test that holds it.

## 1. Where it is kept on the iPhone

| What | Where | Protection |
|---|---|---|
| The list, history, Pause Plan, settings blobs | `DeviceFile`, `ProtectedBlobStore` (`AppSettings`) | until first unlock, not backed up |
| Receipt facts from email (never the mail) | `ReceiptLedger` | complete (readable only while unlocked), not backed up |
| "Keep it" pressed before the first unlock | `LockedKeeps` | none on purpose: written when nothing else can be; holds an id, a day and a time, no name or amount |
| Exports | `SubscriptionExporter` (temporary folder, earlier ones removed) | until first unlock |
| Service logos | `ServiceLogoView` cache | default; public pictures |

- A new file goes through `DeviceFile` (or states its protection class and why) and is excluded from backup.
- A new `UserDefaults` key is either personal (wiped with `LocalUserData`) or listed in
  `LocalDataGuardTests.deviceSettings` with the reason it is not about the person.
- Keychain items use `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` (never synced, never in a backup).

## 2. What leaves the app on the iPhone itself

Each of these is outside the app, so Lock Pausely (`AppLock`) does not cover it. Its row in Privacy &
security says so in words; keep that sentence true if one of them changes.

- **Widgets**: `WidgetDataStore` writes the feed without account details when nobody is signed in.
- **Spotlight**: `SpotlightManager.index` replaces everything each time and is emptied on sign-out and
  account deletion. "Show in Spotlight" (Privacy & security, `spotlight_hidden`, on unless turned off)
  empties it at once and keeps it empty. Every path goes through `index(subscriptions:)`, so a new
  caller cannot skip the switch; `SpotlightManagerTests` holds it.
- **Notifications**: a reminder names the service and the amount. On the lock screen iOS's own
  "Show Previews" decides; never put an email address, a card number or a note in one.
- **Shortcuts and App Intents**: anything they return is readable without opening the app.
- **App switcher**: `PrivacyCover` covers the app while it is in the background.
- **Clipboard**: the app's own code copies only through `PrivateClipboard` (this device only, gone after
  10 minutes). `PrivateClipboardTests` fails if any other app code writes to `UIPasteboard`. Text the
  person selects, and the share sheet's own Copy, go to the ordinary clipboard: those are the system's.
- **Calendar file and other exports**: made only when asked, sent only where the share sheet sends them.

## 3. Logs

- `PauselyLogger.info` and `.error` keep interpolated text private (the system redacts it). Never write
  `privacy: .public` next to a name, an address, an amount, a subject or a sender.
- `PauselyLogger.diagnostic` is public and DEBUG only: counts and the servers' own wording, never mail.
- No `print(` outside `#if DEBUG`.
- Edge Functions log a status or an error's name, never a body, an address or a token.

## 4. What reaches the server

- The fields sent are `SubscriptionRecord`'s. The privacy policy names each one
  (`WebsiteTruthTests.testThePolicySaysWhatGoesToTheAccountWithEachSubscription`). A new field means a new
  sentence in `pausely.pro/privacy.html` in the same commit, and `SubscriptionFieldTests` needs it read
  somewhere outside the model.
- Google user data (Limited Use): a subscription that rests on mail read through the Gmail API carries
  `googleUserData` / `google_user_data` (`GoogleUserData.marks`). Both ways a finding reaches the list
  set it: an import (`GoogleUserData.lines`) and "Use $X on your list" (`GoogleUserData.listed`). A new
  path that copies anything from a finding onto the list must go through one of them. The mark only
  ever goes from false to true: on the phone in `SubscriptionSyncMerge`, which also sends it up again
  when the server's copy lacks it, and on the server by a BEFORE UPDATE trigger. `spend_benchmark()`
  leaves such rows out, and anything new that combines people's data must leave them out too. The rows
  still sync to the person's own account: "never pooled" is the promise, not "never on the server".
- Email itself never reaches the server; `ReceiptLedger` keeps facts, not messages.
- Database rules are proven on the rig (`bash scripts/dbtest/run.sh`), never against the live project.

## 5. What we say

A privacy claim the build does not keep is a bug. When behaviour changes, change these with it:

- `pausely.pro/privacy.html` (held by `WebsiteTruthTests`; publishing it is the owner's step).
- The App Privacy label (`docs/app_privacy_declaration.json`, `docs/APP_PRIVACY_ANSWERS.md`) and
  `Pausely/PrivacyInfo.xcprivacy`: a new required-reason API or collected type goes in the manifest of
  the target that uses it, the widget's included.
- Permission texts in `Configuration/Info.plist`, translated in `Pausely/InfoPlist.xcstrings` (all seven
  languages).
- In-app privacy sentences: `InboxPrivacyTests` holds the email-import ones word for word.

## 6. Transport and sign-in

- No `NSAllowsArbitraryLoads`. Mail over IMAP uses TLS 1.2 or later; mail API reads use a session with
  no disk cache.
- `python3 scripts/auth_settings.py security` reads the live sign-in switches (read-only). Changing them
  (`harden`) is the owner's step; see the `pausely-owner-steps` skill.

## Before saying it is private

1. Every surface in section 2 that shows the new data is named, and the Lock Pausely sentence is still true.
2. `LocalDataGuardTests`, `PrivateClipboardTests`, `WebsiteTruthTests`, `InboxPrivacyTests` and
   `SubscriptionFieldTests` pass.
3. If the server changed: the database rig passes, and the APPLY file and the migration match.
