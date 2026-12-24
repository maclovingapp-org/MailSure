# Changelog

## 1.2.1 — 2026-12-24

- One damaged entry no longer wipes your whole history.
- Stopping a bulk check no longer marks unfinished addresses as Unknown.
- A bad reply from a mail server can no longer crash MailSure.
- Bulk checks do far less writing to disk.
- Fly.io server details are no longer kept in a disk cache.

## 1.2.0 — 2026-12-19

- Verify risky and unknown results: MailSure checks the address again, then offers to send one test email from your own mailbox.
- You can read and edit the test email first. Nothing goes out until you press Send.
- A bounce makes the address Undeliverable. No bounce after an hour makes it Deliverable, marked "Verified by test email".
- MailSure keeps looking for late bounces for three days while it's open.
- Connect Gmail, iCloud, Yahoo, Fastmail or another mailbox in Settings › Mailbox with an app password. Outlook.com and Microsoft 365 aren't supported yet.

## 1.1.1 — 2026-12-19

- A simpler sidebar: the logo is gone and New Check is at the top.

## 1.1.0 — 2026-12-19

- A new look: white cards on soft gray, clearer colors and icons, in light and dark mode.
- Results now explain themselves in a colored card that matches the verdict.
- New Check (⌘N) and your recent checks are in the sidebar.
- Click a verdict count in Bulk or History to show only those addresses.
- Drop a CSV file on Bulk to import it.
- Check an address again or copy it straight from its result.

## 1.0.1 — 2026-12-17

First public release.

- Check one address or a whole CSV and see whether it will bounce, before you send.
- Typos, throwaway and role addresses are caught right on your Mac.
- Mailbox checks run on a Reacher server MailSure starts in your own Fly.io account, or on one you run.
- Every result says why it is deliverable, risky or undeliverable, and what to do.
- History keeps past checks, with search, filters and CSV export.

## 1.0.0 — 2026-12-17

- Check one address or a whole CSV and see whether it will bounce, before you send.
- Typos, throwaway and role addresses are caught right on your Mac.
- Mailbox checks run on a Reacher server MailSure starts in your own Fly.io account, or on one you run.
- Every result says why it is deliverable, risky or undeliverable, and what to do.
- History keeps past checks, with search, filters and CSV export.
