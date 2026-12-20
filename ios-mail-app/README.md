# SimpleMail (iOS)

A bare-bones iPhone/iPad mail app written in SwiftUI. It can:

- show all your mail folders as a tree (Inbox, Drafts, Sent, Archive, Junk, Trash, then your own folders and subfolders, which you can collapse)
- list the newest 50 messages in any folder, with unread dots and pull to refresh
- open a message (plain text, or HTML when that's all there is)
- reply
- move a message to Trash: swipe left on it in a list, or tap the trash button while reading it
- write and send new messages

It connects straight to your provider over IMAP (reading) and SMTP (sending), using only Apple frameworks: no third-party libraries and no server in between. Your password stays in the iOS Keychain on the device.

## Requirements

- A Mac with **Xcode 16 or later**
- iOS 17 or later on your device or simulator

## Run it

1. Open `SimpleMail.xcodeproj` in Xcode.
2. Select the **SimpleMail** target → **Signing & Capabilities**, choose your **Team** (a free Apple ID works), and change the **Bundle Identifier** to something unique, such as `com.yourname.SimpleMail`.
3. Pick your iPhone or a simulator, then press **Run** (⌘R).

## Sign in

On first launch, choose your provider, enter your address and an **app password**. Your normal password won't work with IMAP/SMTP:

| Provider | Where to get an app password | Servers (prefilled) |
|---|---|---|
| iCloud | account.apple.com → Sign-In and Security → App-Specific Passwords | imap.mail.me.com:993 / smtp.mail.me.com:587 |
| Gmail | myaccount.google.com/apppasswords (needs 2-Step Verification) | imap.gmail.com:993 / smtp.gmail.com:465 |
| Yahoo | Account Security → Generate app password | imap.mail.yahoo.com:993 / smtp.mail.yahoo.com:465 |
| Other | Ask your provider | enter manually |

For iCloud, if signing in with your full address fails, put just the part before `@icloud.com` in **Username**.

## Known limits (on purpose, to keep it basic)

- One account; you can browse every folder and move mail to Trash, but there's no search, permanent delete or moving to other folders
- No attachments (incoming attachments are skipped; you can't attach files)
- Sent mail is not copied to your Sent folder. Gmail does this automatically; iCloud does not.
- Outlook.com / Microsoft 365 are not supported: they require OAuth sign-in instead of passwords.

## Code map

| File | What it does |
|---|---|
| `SimpleMailApp.swift` | App entry point; shows setup, or Mailboxes opened at the Inbox |
| `FoldersView.swift` | Mailboxes screen: the folder tree |
| `MailboxView.swift` | Message list for one folder |
| `MailFolder.swift` | Turning the server's folder list into a sorted tree |
| `MessageView.swift` | Reading a message, plus the HTML viewer |
| `ComposeView.swift` | New message / reply |
| `SettingsView.swift` | Account setup |
| `MailStore.swift` | App state and data models |
| `MailService.swift` | Minimal IMAP and SMTP clients over TLS |
| `MIME.swift` | Decoding headers, multipart bodies, base64 / quoted-printable |
| `Account.swift` | Saved settings, provider presets, Keychain |
