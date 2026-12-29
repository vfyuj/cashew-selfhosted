> **Archived design, before server schema 6.** The checklists and operating instructions here apply only to the former client. See the [current specification](../03-stage-1-kill-google.md) and [migration guide](../../docs/server/ledger.md).

# Stage 1 — Kill Google

First real, polished release. Every Google/Firebase touchpoint for auth, sync, and backup is replaced. Read `01-local-first-invariant.md` before touching any of this.

## Status (last updated 2026-08-08)

Check items off as they're completed. Notes are kept short — see git history / code comments for detail, not this list.

### Server (`/server`)
- [x] Auth: `bin/create_user.dart` CLI, `users`/`sessions` tables (sqlite3), bcrypt hashing, opaque sha256-hashed-at-rest session tokens, sliding-expiry `/auth/refresh`. `POST /auth/login`, `/auth/refresh`, `/auth/logout`.
- [x] Sync: `GET /sync/files`, `PUT/GET/DELETE /sync/files/:filename`, scoped server-side to the authenticated user. **Removed in 1.3.x** — Stage 2's change feed replaced this transport and keeping both proved to be the expensive option; see `04-stage-2-instant-sync.md`. Everything below about these routes is a record of what Stage 1 shipped, not of what runs now.
- [x] Backup: `GET /backup/list`, `PUT/GET/DELETE /backup/:filename`, separate namespace from sync.
- [x] End-to-end tested via curl (login → sync upload/list/download → backup upload/list/download → refresh → logout, path-traversal rejection) against both the local binary and the built Docker image.
- Note: password hashing uses **bcrypt**, not argon2id (spec allows either) — avoids native/FFI deps in the Docker image.

### App (`/app`)
- [x] `lib/struct/selfHostedClient.dart`: session model (persisted via `sharedPreferences`, no network call at startup — local-first invariant preserved), `SelfHostedClient`, login/refresh/logout.
- [x] `lib/struct/syncClient.dart`: Drive `appDataFolder` calls replaced by `SelfHostedClient` calls; `SyncLog`/`processSyncLogs`/`DeleteLog` merge logic **untouched**. The file was deleted in 1.3.x with the transport; the merge logic it was careful not to touch is still untouched, now in `struct/syncLog.dart` plus `processSyncLogs`.
- [x] `lib/widgets/accountAndBackup.dart` + `lib/pages/accountsPage.dart`: sign-in UI (email/password/server-URL), own-server backup create/list/restore/delete.
- [x] WebDAV/Nextcloud backup target (client-side, optional, alternative to own-server backup — sync is unaffected and always uses the self-hosted server). `BackupTransport` interface (`lib/struct/selfHostedClient.dart`) abstracts "own server" vs "WebDAV" so the backup UI/functions in `accountAndBackup.dart` don't branch on which is active. `lib/struct/webdavClient.dart`: hand-rolled PROPFIND/GET/PUT/DELETE/MKCOL client (no new dependency). `accountsPage.dart`: `BackupDestinationSettings` widget — dropdown + WebDAV URL/username/password/folder fields, shown once signed in. `flutter analyze` clean, `flutter build web --release` and `flutter build apk --debug` both succeed. **Not yet tested against a real WebDAV/Nextcloud server** — no server reachable in this session. Known caveat: PROPFIND/MKCOL are non-simple CORS requests; Nextcloud needs CORS configured for the *web* build to reach it directly (Android is unaffected, no CORS there).
  - [ ] Verify against a real Nextcloud (or other WebDAV) instance once the operator's server is reachable.
- [x] Translations: new strings added to **English only** (`assets/translations/generated/en.json`); other 46 languages need the CSV pipeline re-run (needs maintainer's Google Sheet access) and will show English fallback until then.
- [x] Restore/import safety and cross-device propagation fix, found via real multi-window testing: restoring a backup or importing a `.sqlite` file now (1) takes a best-effort backup of the current state first, under its own `pre-restore-<device>-<timestamp>.sqlite` filename, so a wrong pick or change of mind isn't unrecoverable (`createSafetyBackupBeforeOverwrite` in `accountAndBackup.dart`), and (2) stamps every row's `dateTimeModified` to now on next launch (`FinanceDatabase.bumpAllModifiedTimestampsForResync` in `tables.dart`, invoked from the existing `databaseJustImported` handling in `initializeSettings()`). (2) fixes a real bug, not a Stage 2 gap: restored rows kept their original (often old) `dateTimeModified`, so peers' timestamp-diff pull (`getAllNew*(lastSynced)`) silently skipped them as "not new" -- the restore would never reach other devices, only writes made after it would. This is a gap in the diff/merge logic itself, inherited unchanged from upstream (see "Sync transport" below). Because the fix works by making the diff/merge logic see restored rows as ordinary new writes, it is inherited for free by Stage 2's incremental path too (both paths query the same `getAllNew*(lastSynced)`-style functions) — see `04-stage-2-instant-sync.md`.
- [x] **Full Google removal (2026-08-10).** The earlier "deliberate scope decision" to keep `signInGoogle`/`googleUser`/Drive OAuth and the Firestore shared budgets, and the lazy-`Firebase.initializeApp()` fix that followed it, are both superseded: the owner asked for the fork to be de-Googled completely. Nothing Google-backed remains at build or run time. See "What was removed" below.

### What was removed

**Dependencies** (`pubspec.yaml`): `firebase_core`, `firebase_auth`, `cloud_firestore`, `firebase_core_web`, `firebase_auth_web`, `recaptcha_enterprise_flutter`, `google_sign_in`, `googleapis`, `in_app_purchase`, `in_app_review`. `pubspec.lock` now resolves no package with `google`, `firebase`, `firestore`, `gms` or `play` in its name — that grep is the cheapest regression check.

**Build config**: `android/app/google-services.json`, the `com.google.gms.google-services` Gradle plugin and its classpath, the `firebase-bom`/`firebase-auth`/`firebase-firestore` and `com.google.android.play:review*` Android dependencies, and the `google-signin-client_id` meta tag in `web/index.html`. The `google()` Maven *repository* stays in `android/build.gradle` — that is where the Android Gradle Plugin and AndroidX artifacts live, it is build-time only, and Android cannot be built without it.

**Features deleted**:
- *Shared budgets* (Firestore). `shareBudget.dart`, `sharedBudgetSettings.dart`, `firebaseAuthGlobal.dart`, `firebase_options.dart`, plus the shared-budget UI in `addBudgetPage.dart`/`budgetPage.dart`/`pastBudgetsPage.dart` and the `sharedBudgets` debug flag. The replacement is Stage 4 (`06-shared-household-data.md`), which was always designed to supersede it.
- *Gmail receipt scanning*. `autoTransactionsPageEmail.dart` was **split**, not deleted: it also held the Android notification-scanning feature, which is not Google-backed. The Gmail half is gone and the file is now `autoTransactionsPageNotifications.dart`. Replacement path: `specs/backlog/BL-005-imap-receipt-scanning.md`.
- *Feedback / store rating*. `ratingPopup.dart` posted the user's feedback into **upstream's** Firestore project; the icon-suggestion popup did the same. Both gone, along with the home-screen "enjoying Cashew?" rating box.
- *Play Billing paywall*. `premiumPage.dart` and every `premiumPopup*`/`LockedFeature`/`FadeOutAndLockFeature` call site. Budgets, objectives, past budgets and custom colours are now unconditionally available — a paywall is meaningless in a fork you build yourself, and on Android it was gating features behind a purchase the owner could not complete.
- *Google Sheets CSV import*. `importCSV.dart` could fetch a user's Google Sheet as CSV via `docs.google.com/.../gviz/tq`. The existing "import a CSV file" path covers the same need with no Google involvement, so this was removed rather than replaced.

**Feature replaced, not deleted — attachments.** Receipt photos and picked files used to upload to the user's Google Drive. They now go to this server, in a third `UserFileStore` namespace alongside sync and backup:
- Server: `server/lib/src/attachments/attachment_routes.dart`, mounted at `/attachments` behind the same auth middleware. `GET /attachments/list`, `PUT/GET/DELETE /attachments/:filename`. Deliberately the same shape as the backup router so it reuses `UserFileStore` unchanged (per-user scoping, filename validation, path-traversal rejection).
- A separate namespace matters: the sync snapshot path lists every file in *its* namespace and would otherwise treat a receipt photo as a peer device's database.
- Account deletion in `admin_routes.dart` clears the attachments namespace too — otherwise a deleted user's files linger and a later user allocated the same numeric id inherits them.
- App: `uploadAttachment.dart` rewritten against `SelfHostedClient`. The stored note link is `<serverUrl>/attachments/<filename>`; it needs a session to fetch, exactly as the Drive link it replaces needed a Google login, so the in-app preview reads it back through the authenticated client (`getServerAttachmentData`) instead of handing the URL to the browser.
- Uploading is the one action in this app that genuinely requires the server. It throws `SelfHostedSignedOutException` when signed out rather than failing silently — there is no local meaning for "put this file where the other device can see it". This does not weaken `01-local-first-invariant.md`: it is a new optional action, and nothing about existing data or app startup depends on it.

**A Google request that had nothing to do with Firebase**, found by grepping the built `main.dart.js` for external hosts rather than by reading Dart source — worth repeating as a technique, since it was invisible in the dependency list. Flutter's default `auto` web renderer picks CanvasKit on desktop browsers and fetches `canvaskit.js` plus its several-MB wasm from `www.gstatic.com` at launch. Fixed in the `Dockerfile` with `--dart-define=FLUTTER_WEB_CANVASKIT_URL=/canvaskit/`, pointing at the copy Flutter already writes into `build/web/canvaskit/`.

The bundle also still contains a `fonts.gstatic.com` Roboto URL — CanvasKit's glyph fallback. `--web-renderer html` was briefly pinned to avoid it, then **reverted: the owner disliked the resulting rendering, and measurement showed the flag bought nothing.**

~~Loading the CanvasKit build with the network panel open shows CanvasKit served from the app's own origin and **no request to `fonts.gstatic.com`** — the app registers a full `FontManifest.json` of its own seven families, so the engine never needs the fallback. The URL is dead string data on the untaken path.~~ **Wrong, corrected 2026-08-12.** The request was real and had been firing on every CanvasKit launch. The engine's rule has nothing to do with how many families are registered: `canvaskit/fonts.dart` sets `loadedRoboto` only when a family is named *literally* `Roboto`, and downloads `_robotoUrl` otherwise. This fork shipped `RobotoCondensed`, which does not match. Fixed by declaring a `Roboto` family in `app/pubspec.yaml` pointing at the already-bundled `Inter-Regular.ttf` / `Inter-Bold.ttf` — Inter is this app's declared fallback family already, and the entry is only ever consulted for text asking for an unregistered font. Verified with `performance.getEntriesByType('resource')` on a freshly-loaded release build: zero non-same-origin entries except the currency-rates API. This mattered enough to chase because pinning the renderer to `canvaskit` moved every client, phones included, onto the path that made the request.

The lesson worth keeping: that paragraph was written from a plausible mechanism, not from a reading of the engine source, and it then justified itself for months. Re-check runtime Google requests against the network panel on the actual client, and confirm the *mechanism* in `flutter_web_sdk/lib/_engine/` before writing down why something doesn't happen.

**The renderer is now pinned to `canvaskit`, 2026-08-12.** Leaving it at the default `auto` was a mistake that hid for months, because `auto` does not mean "pick the best one" — in the pinned 3.19.6 SDK it is literally `useCanvasKit = isDesktop` (`flutter_web_sdk/lib/_engine/engine/renderer.dart`), and `isDesktop` is false for iOS and Android. So one deploy was shipping **two different rendering engines**: CanvasKit to the desktop browser the owner tested in, and the html renderer — the one rejected on looks in the paragraph above — to every phone. iPhone Safari on the html renderer took a repeatable WebContent crash ("на странице … повторно возникла проблема") on the budgets tab after a real database import. Verified by driving the release build under a mobile user agent: `window.flutterCanvasKit` is `undefined` before the change and set after it, and the budgets tab renders correctly under CanvasKit at a 375×812 viewport. Caveat for whoever revisits this: the crash itself was **not** reproduced locally — generated demo data is far smaller than a real import — so the renderer is the strongly-indicated cause, not a proven one. If it recurs under CanvasKit, the next suspect is raw memory: the web build keeps the whole SQLite file in the JS heap via drift's legacy `WebDatabase` (sql.js) and re-serialises all of it on every write (`app/lib/database/platform/web.dart`), and CanvasKit's own heap use measured ~25% above the html renderer's on the same page.

**Left in place deliberately**: outbound help links to upstream's site (`cashewapp.web.app`, which is Firebase Hosting) in the About/FAQ rows. Nothing is fetched unless a user taps them, and they are upstream attribution for a GPL fork. Note the linked *privacy policy* is upstream's and describes Google data handling that no longer applies here — worth replacing when the owner has one to point at.

**Schema untouched.** Every `shared*` column (`sharedKey`, `sharedOwnerMember`, `sharedMembers`, `sharedAllMembersEver`, `sharedStatus`, `sharedDateUpdated`, `sharedReferenceBudgetPk`, `transactionOwnerEmail`, ...) stays exactly as upstream defines it — see CLAUDE.md's upstream compatibility goal, which this keeps free. Nothing writes them now. The `updateSharedEntry` parameter that threaded through 60+ database call sites *was* removed, since with Firestore gone it controlled nothing; the compiler verified every site.

### Remaining for this stage
- [ ] Manual migration procedure (last Google backup → verify → switch → restore → verify) — inherently a manual user action, not code. See "Migration" section below.
- [ ] Acceptance criteria verification: two-device test, airplane-mode test, network inspection for zero Google calls, web-reload-while-signed-in test, plus an attachment round-trip (upload a receipt on one device, preview it on another). This is the owner's to run against a locally-started instance (see "Testing & verification workflow" in `CLAUDE.md`) — not something the agent should attempt to simulate itself.
- [x] Icon/app-name finalized (tracked in Stage 0 status).

## Scope clarification (do not over-build)

Each person gets their own private multi-device sync — this mirrors today's one-Google-account-per-person model exactly. There is **no shared/merged household data in this stage**. Two accounts on the same server are fully isolated from each other. Shared data is Stage 4, deliberately deferred.

## Auth

> **Superseded in part by `05-accounts-and-admin.md`.** CLI-only provisioning was replaced by a first-run setup wizard plus in-app administration. The session model, hashing choice and endpoint shapes below are unchanged and still authoritative; the provisioning story is not. `bin/create_user.dart` survives as the operator's rescue path for a forgotten administrator password.

No open public registration. This is a household server with a known, small set of users — an endpoint letting anyone create an account on a running instance is unnecessary attack surface for something meant to be publicly forkable and self-hosted by non-experts.

- Sessions use **opaque random tokens stored server-side** (session table: token hash, userId, createdAt, expiresAt), not JWTs — simpler to revoke and audit at this scale, no signing-key management.
- Password hashing: a vetted algorithm via a maintained package (argon2id or bcrypt) — never hand-rolled.

### Endpoints
- `POST /auth/login` `{email, password}` → `{sessionToken, expiresAt, user}`
- `POST /auth/refresh` `{sessionToken}` → `{sessionToken, expiresAt}` (sliding expiry)
- `POST /auth/logout` `{sessionToken}` → `200`

See `05-accounts-and-admin.md` for the setup, profile and administration endpoints added on top of these.

### App-side behavior
- Sign-in uses email/password plus a **server URL field** on native builds (not hardcoded — required for the public-fork goal, and for the owner's own multi-environment testing). On web the app is served from its own API's origin, so the field is hidden behind an "advanced" disclosure.
- Per `01-local-first-invariant.md`: failed/expired session never blocks the UI. Silent background re-auth using the refresh token, same non-blocking pattern as today's `signInGoogle(silentSignIn: true, waitForCompletion: false)`.

## Sync transport (still snapshot-diff — only the transport changes)

Deliberately mirrors today's Google Drive appDataFolder calls closely, so the existing diff/merge logic (`SyncLog`, `processSyncLogs`, `DeleteLog`) needs minimal changes — only the code that currently constructs a `drive.DriveApi` and calls `.files.list/.get/.create/.delete` against `appDataFolder` gets swapped for calls to these endpoints. The per-table "new since timestamp" queries, the tombstone handling, and the last-write-wins merge stay exactly as they are today.

### Endpoints (all scoped server-side to the authenticated user — never trust a client-supplied user id)
- `GET /sync/files` → `[{deviceId, filename, modifiedTime, size}]` (equivalent to `driveApi.files.list(spaces: 'appDataFolder')`)

**`modifiedTime` must be UTC with a `Z`** (`stat.modified.toUtc().toIso8601String()` in
`storage.dart`). `FileStat.modified` is a *local* `DateTime`, and `toIso8601String()` on a local
`DateTime` emits no timezone designator at all — which `DateTime.parse` on the client then reads
as *client*-local. Shipping it bare made every backup timestamp display off by the client's UTC
offset (2h for CEST against a UTC container) while the home screen's own "last synced" stayed
correct, because that one is written locally and never round-trips through the server. It also
skewed `syncClient.dart`'s "has this peer changed since last sync" comparison by the same amount.
The app's display sites already call `.toLocal()`, so emitting a correct `Z` is the whole fix.
- `PUT /sync/files/:filename` (binary body, the device's SQLite snapshot) → `200`
- `GET /sync/files/:filename` → binary stream
- `DELETE /sync/files/:filename` → `200`

## Backup

- **Own server (default)**: same shape as sync storage, separate namespace — `GET/PUT/GET/DELETE /backup/:filename`, plus `GET /backup/list`.
- **Nextcloud/WebDAV (optional, alternative target)**: configured entirely client-side (WebDAV URL + credentials, stored in app settings). The Flutter app speaks WebDAV directly to Nextcloud for this — **the new server does not proxy or need to know about this path at all**. Keep this separation; do not add WebDAV client code to the server.

## Migration (existing Google-backed data → new system)

No special migration API. The path is:
1. On the current install, do one last Google Drive backup (existing flow, untouched).
2. Confirm the backup restores correctly (test this on a copy of the data, not live, before trusting it).
3. Switch the app's sign-in/server settings to the new self-hosted system.
4. Use the app's existing restore-from-backup flow to bring that last Google-based backup into the now-self-hosted install.
5. Perform a first sync/backup against the new server to confirm the new path works.

Do not remove or disable the Google-based path until step 5 is verified working — this is the fallback described in `01-local-first-invariant.md`'s spirit: never leave the owner without working data access during a transition.

## Non-goals for this stage

- No incremental sync yet — every pull still downloads a full peer snapshot when that peer has any new row (Stage 2).
- No shared/multi-user data (Stage 4 — see `06-shared-household-data.md`).
- ~~No admin UI — CLI only.~~ Delivered in `05-accounts-and-admin.md`.
- ~~No password reset flow.~~ Delivered in `05-accounts-and-admin.md`: users change their own password, administrators issue temporary ones. There is still no self-service *forgotten*-password flow (no email sending) — an administrator resets it, or the operator uses the CLI.

## Acceptance criteria

- Two independent accounts (owner + spouse) can each sign in through the self-hosted server.
- Each account syncs correctly across that person's own Android (APK) and iPhone (web, added to home screen) — changes on one device appear on the other after the normal manual trigger (pull-to-refresh/relaunch), same UX as today.
- A backup lands in the owner's own storage and, when configured, in Nextcloud — and is restorable from either.
- Zero Google/Firebase network calls occur anywhere in the auth/sync/backup path (verify via network inspection, not just "it looks right").
- The `01-local-first-invariant.md` airplane-mode test passes.
- The web-reload auth bug is gone (implied by Firebase Auth Web's removal — verify explicitly by reloading the web app repeatedly while signed in).
