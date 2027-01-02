# Online ledger and connection loss

A family needs to know whether a transaction has been recorded before someone enters it again on another device. A local save followed by a background upload made that answer depend on the device. The server now decides when a financial change takes effect.

## What may live on a device

The application can render login, connection status and recovery controls before loading finances. A saved session identifies the server to contact. A previous login, onboarding flag or cached PWA shell cannot grant access to household data.

After authentication, the client loads a complete snapshot into a **volatile Drift database**. It uses that database for existing queries, filters, charts and the provisional part of a write. On Web the storage is volatile even when sql.js reopens its image. On native platforms the active database is in memory. The client never resumes an old installed financial database.

Device configuration, session state, translation overrides and an unresolved request ID can survive a restart. Explicit exports and selected backup files are separate from the live view. There is no durable queue of financial edits to replay.

## What the user sees

| State | Required behavior |
|---|---|
| Checking | Show progress while connecting. Keep the finance navigator unmounted. |
| Login | Offer server setup or sign-in, with retry on an unreachable server. |
| Ready | Display the confirmed household and the signed-in person's profile. Submit writes through the [command protocol](04-stage-2-instant-sync.md). |
| Offline | Before the first snapshot show an error page with retry and logout. Later report the failure over the open screen, refuse writes and keep retrying. A socket disconnect alone can be covered by HTTP refresh. |
| Unknown write outcome | Keep the opaque request ID. Reconnect, check the command result and reload the snapshot. Show whether the server confirmed it. If confirmation is absent, review transactions before repeating it. |
| Conflict | Reject a stale change. Reload and review current data before editing again. No automatic merge. |
| Migration required | Stop initialization and direct the operator to [reconcile previous data](10-backups-and-recovery.md#initial-migration). |
| Rejected input | Ordinary invalid writes block the provisional view until reload. A definitively rejected backup command leaves the original view usable and shows the rejection in Settings. |

Logout disposes the projection, stops refresh and clears household-specific in-memory state. A response from an earlier session cannot update the next user's view.

## First connection

For a dataset with neither a ledger nor previous feed state, the first client submits a default wallet and localized categories together at revision zero. Concurrent initializers use the same revision check as any other writer. An existing ledger loads directly. A previous feed blocks initialization even if the snapshot looks empty. A device that never uploaded anything is invisible to this check.

## Acceptance

- [x] [Projection tests](../app/test/online_projection_test.dart) exercise provisional writes and rollback.
- [x] [Session tests](../app/test/online_session_test.dart) cover a saved command after reconnect, switching participants and refusing a write when the test server stops.
- [x] [Ledger tests](../server/test/ledger_test.dart) cover initial migration guards and repeated commands.
- [ ] On an installed PWA and the Android build, verify cold start without a connection, connection loss during editing, resume and account switching. Check that a stale form cannot resubmit a payment.

Implementation entry points are [the app gate](../app/lib/main.dart), [session handling](../app/lib/struct/liveSyncClient.dart) and [the projection](../app/lib/database/onlineProjection.dart).
