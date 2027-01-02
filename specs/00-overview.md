# Cashew Selfhosted

Cashew Selfhosted is a GPL-3.0 fork of Cashew for a family running its own server. The design goal is that two people can work on the same finances, each with a personal interface, and one person can change devices without deciding which copy to trust.

## Settled decisions

1. **One authoritative ledger per dataset.** The server owns financial records, paid balances and the command history. A signed-in Flutter client works on a temporary view of a confirmed snapshot. Opening the app, editing records and restoring a file all follow the [online rule](01-online-ledger.md).
2. **Self-hosted services.** The fork replaces Google authentication, Firestore and Drive with the [household server](03-stage-1-kill-google.md). The operator controls accounts, storage, deployment and recovery.
3. **Membership and administration are independent.** The server derives the dataset from the session. A new account can join its creator's dataset or start with its own. Changing a role preserves membership. See [accounts](05-accounts-and-admin.md).
4. **Conflicts are explicit.** A financial command names the revision it was based on. A stale change requires review. Device clocks and legacy deletion logs do not decide a live conflict. See [commands and refresh](04-stage-2-instant-sync.md).
5. **Views follow a person.** Shared transactions and personal choices have different owners and different version checks. A hidden account still contributes to unfiltered household balances. See [personal views](06-shared-household-data.md).
6. **Recovery has three scopes.** A portable Cashew file restores one household's financial rows. Initial migration reconciles old devices and their feed. An operator archive protects the entire instance, including attachments. See [backups and recovery](10-backups-and-recovery.md).

## Runtime and compatibility

| Component | Responsibility |
|---|---|
| Dart Shelf server and SQLite, schema 7 | Authenticate requests, validate and commit commands, calculate wallet balances, run schedules and store profiles |
| Flutter Web / PWA and Android APK | Show a volatile Drift view, collect edits, filter rows and calculate reports |
| Cashew SQLite format | Write schema 49 and read compatible device copies from schemas 46–49 in the app. The multi-source migration tool takes v48 and v49 |
| Deployment | One Dart process per data directory. The container serves the Web build and API from one origin. Use HTTPS and WebSocket forwarding for remote access |

The two schema numbers have separate meanings. Upgrading server tables alone cannot recover changes that stayed on an older phone. **Collect all old exports before replacing the clients.** Follow the [cutover guide](../docs/server/ledger.md#moving-an-existing-household) on a copy first.

### On not treating `upstream/` as an authority

This fork diverges permanently. Keep the upstream licence and attribution, distinct application identity and source availability. Use the read-only upstream checkout to check file compatibility or port a specific improvement. Reuse widgets and data helpers where they fit. The portable table layout, including the fork's additional `category_envelopes` and `archived_categories` tables, is the compatibility boundary. Check server validation, projection, import and export together when changing it.

## Scope

The deployment serves one family and can host isolated datasets. Public registration after bootstrap, a hosted multi-tenant service, private transactions within a shared ledger, autonomous financial entry, peer-to-peer database merging and native iOS distribution are outside the design. iOS uses the Web app.

See the [spec index](README.md) for verification, release policy and the historical transport designs.
