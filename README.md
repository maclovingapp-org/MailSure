<p align="center">
  <a href="https://macloving.app/apps/mailsure"><img src="docs/icon.png" width="128" height="128" alt="MailSure app icon"></a>
</p>

<h1 align="center">MailSure for Mac</h1>

<p align="center"><strong>Find out whether an email address will bounce before you send to it.</strong></p>

<p align="center">
  <img alt="macOS: 26+" src="https://img.shields.io/badge/macOS-26%2B-1f6feb">
  <img alt="Mac: Apple silicon" src="https://img.shields.io/badge/Mac-Apple%20silicon-444">
  <img alt="License: GPL-3.0" src="https://img.shields.io/badge/License-GPL--3.0-2ea043">
  <img alt="Price: Free" src="https://img.shields.io/badge/Price-Free-8957e5">
</p>

<p align="center">
  <a href="https://macloving.app/download/mailsure"><strong>Download</strong></a> ·
  <a href="https://macloving.app/apps/mailsure">Website</a> ·
  <a href="#features">Features</a> ·
  <a href="#questions">Questions</a> ·
  <a href="https://macloving.app/support">Support</a>
</p>

Check one address or a whole list and see which will bounce. MailSure asks each mail server whether the mailbox exists, without sending an email.

<!-- screenshot: docs/screenshot-light.png and docs/screenshot-dark.png go here once they exist -->

## What it does

Type an address, or import a CSV, and MailSure tells you whether it is deliverable, risky or undeliverable. Typos, throwaway domains and role addresses like info@ are caught on your Mac straight away, with a suggestion when a domain looks mistyped.

For the mailbox itself, MailSure uses Reacher, an open-source checker that asks the address's mail server whether the mailbox exists. Paste a Fly.io token and MailSure starts a Reacher server in your own Fly.io account. It sleeps when idle, and you can delete it from Settings. You can also point MailSure at a Reacher server you run yourself.

Every result explains its verdict in plain words and says what to do, for example when a domain accepts every address and can't be confirmed. Past checks stay in History, where you can search, filter, check again and export.

When a result stays risky or unknown, Verify checks the address again and then offers to send one test email from your own mailbox. You can edit the email, and it goes out only when you press Send. If it bounces, the address becomes undeliverable. If nothing has bounced after an hour, it becomes deliverable, marked as verified by test email.

Use it to:

- Clean a mailing list before a send
- Catch a mistyped address before it bounces
- See which addresses on a list are throwaway or shared role inboxes

## Features

- **Will it bounce?:** Deliverable, risky or undeliverable, with the reason and what to do next.
- **Whole lists:** Import a CSV or paste a list. Checks run a few at a time, spaced out per domain, and export back to CSV.
- **Instant pre-checks:** Syntax, typo suggestions, throwaway domains, role addresses and free providers are checked on your Mac.
- **Your own server:** MailSure starts Reacher in your Fly.io account with one token, or uses a Reacher server you run.
- **Catch-all aware:** Domains that accept every address are spotted and marked risky instead of falsely confirmed.
- **History:** Every check is saved on your Mac. Search, filter by verdict, check again or export.
- **Verify by test email:** Send one test email from your own mailbox to a risky or unknown address. MailSure watches for a bounce and updates the verdict.

## Install

1. [Download MailSure](https://macloving.app/download/mailsure) from macloving.app.
2. Open the disk image and drag MailSure to Applications.
3. Open it. MailSure checks macloving.app for updates and installs them when you agree.

The download is signed and notarized by Apple. It's free, with no Macloving account.

## Requirements

- macOS 26 or later
- A Mac with Apple silicon
- Mailbox checks need a Reacher server: either one MailSure starts in your own Fly.io account, or one you run yourself.
- Fly.io bills your account for that server: about $6.70 a month if it ran all month. It sleeps when idle, so checking a few thousand addresses a month usually costs well under $1.
- Some hosts block outbound port 25, which mailbox checks need. MailSure tests this after setup and supports a SOCKS5 proxy.
- Verifying by test email needs a mailbox with an app password: Gmail, iCloud, Yahoo, Fastmail or another provider with SMTP and IMAP. Outlook.com and Microsoft 365 aren't supported yet.

## Privacy

- **Network:** The addresses you check go to your own Reacher server (on your Fly.io account, or one you run), which contacts each address's mail server. MailSure uses the Fly.io API with your token only to create, check and delete that server, and checks macloving.app for updates. If you connect a mailbox, MailSure signs in to your mail provider to send the test emails you approve and to look for bounces. It reads the mailbox without changing anything in it. Macloving never receives the addresses you check.
- **Your data:** History is saved on your Mac and can be cleared in Settings. Your Fly.io token, your server's secret, any proxy password and your mailbox app password are stored in your Mac's keychain. Checking sends no email to the addresses you check; only a test email you send yourself does.

Read the full [privacy policy](https://macloving.app/privacy).

## Questions

### Does MailSure send an email to the address?

Checking doesn't. Reacher asks the mail server whether the mailbox exists and hangs up before any message is sent. For a risky or unknown result you can choose to send one test email from your own mailbox, and it goes out only when you press Send.

### Why is an address marked risky?

Usually because its domain accepts every address, even made-up ones, so the mailbox can't be confirmed. Throwaway addresses are also marked risky.

### Does a test email prove the address works?

It's strong evidence, not proof. Most bad addresses bounce within an hour, and MailSure keeps looking for late bounces for three days while it's open. A few servers accept mail and drop it without a bounce.

### Do I need a Fly.io account?

For mailbox checks, yes, unless you already run a Reacher server. Typo, throwaway and role checks work without one.

### What does the server cost?

Fly.io bills your account by the second while it runs. It sleeps when idle, so light use costs cents a month. Running all month would be about $6.70.

### Why do some checks come back Unknown?

Some providers, like Yahoo, accept every address during the check, and some networks block port 25. Settings tests port 25 and supports a SOCKS5 proxy.

## Build from source

You need Xcode 27 or later.

```bash
git clone https://github.com/maclovingapp-org/MailSure.git
cd MailSure
open MailSure.xcodeproj
```

Pick the **MailSure** scheme, choose your own team under Signing & Capabilities, and press Run.

## Help and contributing

- Found a bug or have an idea? [Open an issue](https://github.com/maclovingapp-org/MailSure/issues).
- Want to send a change? Read [CONTRIBUTING.md](CONTRIBUTING.md) first.
- Found a security problem? Please report it privately. [SECURITY.md](SECURITY.md) explains how.

## More free Mac apps from Macloving

- [Capture Duo](https://macloving.app/apps/captureduo): Record your screen and yourself, then edit or share it.
- [ChatBase](https://macloving.app/apps/chatbase): Messenger and Instagram messages in one Mac window.
- [ClipboardPop](https://github.com/maclovingapp-org/ClipboardPop): A fast, private clipboard history in your menu bar.
- [Laterly](https://github.com/maclovingapp-org/Laterly): Save links to read later, and keep a clean copy of every article on your Mac.

See [all apps](https://macloving.app/apps).

## License

MailSure is released under the [GPL-3.0 license](LICENSE). Third-party parts keep their own licenses.

The Macloving and MailSure names, logos and icons are not covered by that license. Please use your own if you publish a changed version.

© 2026 Macloving, a Space Cherries LLC product.
