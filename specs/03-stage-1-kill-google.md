# Self-hosted services

The operator can run the app without a Google account or a third-party financial data store. Removing Drive originally moved files onto the home server. The current design also moves responsibility for accepting and ordering financial changes to that server.

## Service boundaries

| Capability | Current decision |
|---|---|
| Identity | A local account on the instance, a server session and an administrator for provisioning. See [accounts](05-accounts-and-admin.md). |
| Household finances | Authenticated [ledger commands and snapshots](04-stage-2-instant-sync.md). There is no alternate sync destination. |
| Receipts and files | Store under `attachments/<datasetId>/`. Transaction notes can refer to those files. Members of the same household need access to the same receipts. |
| Portable backups | Store under `backup/<userId>/`. Keep the file list private even when its financial contents describe a shared household. |
| Exchange rates | The instance distributes the effective rates and administrator overrides. Clients of the same server should use the same table for conversions. |
| Distribution | Serve Flutter Web and the API from the same origin. Offer a sideloaded Android APK. See [releases](09-releases.md). |

## Product boundaries

The fork has removed Firebase Auth, Firestore sharing, Google Sign-In, Drive, the Google Sheets URL importer, Gmail scanning, Play Billing and the former upstream feedback service. Local CSV file selection and Android notification parsing remain separate features. Any resulting financial change requires an authenticated server command. [IMAP scanning](backlog/BL-005-imap-receipt-scanning.md) remains a proposal.

Retain the eight project-owned translation files. User-visible changes apply to all eight locales. In-app translation overrides stay on the device.

## Acceptance

- [x] The [server API](../docs/server/api.md) exposes authenticated accounts, backup files, attachments, exchange rates and ledger routes.
- [x] [API tests](../server/test/api_test.dart) cover private backup listings and shared household attachments.
- [x] The [settings page](../app/lib/pages/settingsPage.dart) contains the backup controls. The [account page](../app/lib/pages/accountsPage.dart) handles account and administrator actions.
The [Stage 1 record](history/03-stage-1-kill-google.md) preserves the removal inventory and the former snapshot-based transport.
