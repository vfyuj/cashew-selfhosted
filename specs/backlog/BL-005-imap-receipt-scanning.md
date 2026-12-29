# BL-005 — Receipt scanning over IMAP (replacement for Gmail scanning)

**Status:** Not started. Written 2026-08-10, when the Gmail-backed version was deleted as part of the
full Google removal (`specs/03-stage-1-kill-google.md`).

**Origin:** owner asked for the fork to be de-Googled completely. Gmail receipt scanning was the one
removed feature with no equivalent left in the app, so this records what it did and what a
provider-neutral replacement would need.

---

## 1. What was removed

Upstream Cashew could read the user's Gmail and turn matching messages into transactions:

- OAuth to Google with `gmailReadonlyScope` + `gmailModifyScope` (the latter only to mark messages read).
- `GmailApiScreen` listed recent messages; the user picked one and built a **scanner template** from it
  by marking the text immediately before and after the title and the amount.
- Templates were stored in the `scannerTemplates` Drift table (still present — the schema is unchanged).
- `parseEmailsInBackground` re-ran on pull-to-refresh and at launch, matching new mail against templates
  and queueing transactions.

## 2. What survived

Everything that isn't Google-specific, because the same template mechanism also drives Android
notification scanning:

- `scannerTemplates` table and all its columns.
- `lib/pages/autoTransactionsPageNotifications.dart` — the notification listener, the template editor
  entry points, `ScannerTemplateEntry`, `EmailsList` (despite the name it renders captured message
  bodies, not mail), and the two parsers `getTransactionTitleFromEmail` /
  `getTransactionAmountFromEmail`.
- `lib/pages/addEmailTemplate.dart` — the template editor itself.

So a replacement only needs a **message source**. The parsing, storage, editing and
transaction editor can be reused. Every resulting financial write must use the [online ledger](../01-online-ledger.md).

## 3. What a replacement needs

Speak IMAP directly to whatever mail server the user already has, with no third party in the middle.

- Settings: host, port, TLS on/off, username, password, folder (default `INBOX`), and a sender/subject
  filter so the app fetches a narrow slice rather than all mail.
- Fetch: `SEARCH` for unseen messages matching the filter, `FETCH` body text, hand each to the existing
  template matcher. Never delete; marking read should be opt-in, as it was with Gmail.
- Keep mail credentials separate from the shared scanner templates and personal display preferences. Store connection credentials locally and independently of shared financial data.

## 4. Constraints and open questions

- **Mail connection.** Scanning is a background, best-effort action.
  An unreachable mail server pauses scanning; it never blocks launch or any user flow.
- **The server stays out of it.** The app talks to the mail host directly. Do not add a mail client
  to `/server`.
- **Web builds cannot do this.** IMAP is a raw TCP protocol and a browser cannot open one. Either the
  feature is Android-only (the same platform restriction notification scanning already has), or it
  needs a server-side fetcher — which contradicts the point above. Decide before building.
  This is the main reason the work wasn't attempted inline with the Google removal.
- **Dependency question.** IMAP is stateful and its grammar is awkward. Using `enough_mail` is the
  realistic alternative and
  would be the first non-trivial new dependency in a while — worth an explicit decision rather than a
  drive-by `pub add`.
- **Password storage.** Mail passwords are sensitive credentials. Consider app-specific passwords /
  OAuth-less providers only, and say so in the UI.

## 5. Acceptance criteria

- A template built from a real receipt email creates the right transaction, with the same editor flow
  the notification path uses today.
- Only the configured mail host receives mail credentials. The ledger receives confirmed financial changes and shared template settings.
- A failed mail connection leaves an available ledger usable. A failed ledger connection blocks financial writes, including scanned entries.
- Turning the feature off leaves the `scannerTemplates` rows intact, so notification scanning is
  unaffected.
