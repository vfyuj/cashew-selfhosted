# Cashew Selfhosted (fork)

A permanently-diverging fork of [jameskokoska/Cashew](https://github.com/jameskokoska/Cashew) (GPL-3.0) that replaces Google Sign-In / Firebase Auth / Google Drive (auth, sync, backup) with self-hosted equivalents.

## Before changing anything

1. Read `specs/00-overview.md` — principles, tech stack, settled decisions, explicit non-goals.
2. **How something works today: `docs/README.md`** (per-module, read from code). **Why it was decided that way: `specs/README.md`.** Open the one page you need; don't read either set.
3. Open the stage doc when your change touches that stage — not up front. Its acceptance criteria decide when the work is done, and its `- [x]` checkboxes are the status of record; check items off instead of re-describing status in prose.
4. **Near sync, prefer small surgical diffs.** A previous Stage 2 attempt landed ~4,300 lines, broke unrelated UI and reintroduced a data-loss race; it was reverted. See the [current command contract](specs/04-stage-2-instant-sync.md) and [historical postmortem](specs/history/04-stage-2-instant-sync.md). Large diffs *there* are a warning sign, not thoroughness. This is about the blast radius of sync changes specifically — it is not a general discouragement from refactoring, and it is not a reason to write a second copy of something rather than reuse what exists.

## Invariants

Break one of these and it usually fails silently. One line each; the reasoning is on the linked page.

- **Require an authenticated online ledger.** Only server-confirmed commands change household finances. Flutter uses a volatile view and blocks access on connection failure. See `docs/server/ledger.md`.
- **`is_admin` is a role; dataset membership is what data you see.** Independent axes — never use one as a proxy for the other. `docs/server/auth.md`
- **Ledger archives cover the instance.** Portable backups belong to the user. Attachments belong to the dataset. See [backups and recovery](specs/10-backups-and-recovery.md).
- **Personal preferences use `/me/preferences`.** The server versions each field per user and dataset. Only allowlisted settings may be imported.
- **Export Drift v49 and support v46–49 in the app.** Multi-source migration takes v48 and v49. A file without the `attachments` table has notes: they become titles on the way in (`app/lib/database/titles.dart`, kept identical to the server's copy). Update the server schema and migration tests alongside any projection changes.
- **An envelope's income/expense comes from `Categories.income`, never from the envelope row.** Storing a second copy is what the previous implementation spent its life reconciling. `docs/app/envelopes.md`

## Checks

Fast and cheap; run them yourself before handing anything off.

**Flutter 3.44.0 is required** — `app/pubspec.yaml` declares it, `/Dockerfile` builds on it, and all three
workflows pin it. An older SDK fails at `flutter pub get`, not at compile time, so the error names a
dependency rather than the SDK. 3.19.6 will not resolve this project any more.

```bash
cd app && flutter analyze --no-fatal-infos --no-fatal-warnings && flutter test
cd server && dart analyze && dart test
```

`--no-fatal-infos/--no-fatal-warnings` because the fork carries ~670 pre-existing warning/info issues, zero errors — real errors still fail. (It was ~260 before the Flutter 3.44 upgrade; most of the rest are deprecations that 3.44 only warns about — `WillPopScope`, `textScaleFactor`, `MaterialState`, `ColorScheme.onBackground`. None is removed yet, and the removal waves stopped after 3.22, but Flutter 3.50 moves Material into standalone `material_ui`/`cupertino_ui` packages, which is when this debt stops being free.)

```bash
# Upstream's tables still identical? Empty output = yes. (The sed drops the
# fork's own tables; every difference but the longer transaction name is a finding.)
diff <(sed -E '/^@DataClassName..(CategoryEnvelope|ArchivedCategory|Attachment|ArchivedWallet)../,/^}/d' app/lib/database/tables.dart | grep -E "^class [A-Za-z]+ extends Table|^  [A-Za-z]+Column") <(grep -E "^class [A-Za-z]+ extends Table|^  [A-Za-z]+Column" upstream/budget/lib/database/tables.dart)

# Still de-Googled? The only expected hit is `flutter_displaymode` -- "dis-play-mode"
# matches `play`. Any other match, and especially a `google*`/`firebase*` package
# name, is a finding.
grep -iE "google|firebase|firestore|gms|play" app/pubspec.lock

# Every server route documented? (also runs in CI as api_docs_test.dart)
grep -rnoE "\.(get|post|put|delete|patch)\(\s*'[^']*'" server/lib
```

`upstream/` is not checked in — from a `.claude/worktrees/` worktree, point the diff's second path at the main checkout.

## Versioning

Full contract in `specs/07-versioning.md`.

- `app/pubspec.yaml` holds the release name and build number in the form `major.minor.patch+build`.
- The hook increments the build number on ordinary commits. Choose the stable release name explicitly. Enable once per clone, before your first commit:

```bash
git config core.hooksPath .githooks
```

- The sidebar and `GET /health` show the release name. About also shows the build number and Drift file version.
- The changelog (`app/lib/widgets/showChangelog.dart`) is the fork's own. **Only add a section when a change is worth interrupting someone for** — most betas get none, and a version with no section shows no popup.
- **Changelog title and bullet text must be `.tr()` keys, translated into all 8 locales**, like any other user-facing text. Older sections predate this rule and are raw English; `.tr()` falls back to the string itself, so they render unchanged — no backfill needed. The in-app translation editor's own chrome stays raw English on purpose: it's the tool for fixing a broken translation, so it can't depend on the system it repairs.
- **When a version's section covers more than one feature, give each its own short bold title** (a `## Title` line above its paragraph — see the format comment above `getChangelogString()`), so the popup is scannable. Skip it on a single-bug-fix version.

## Translations

Every change that adds, edits or removes user-facing text must translate it into all 8 locales in the same change — `en, ru, de, es, fr, pt, uk, zh`, in `app/assets/translations/generated/<locale>.json` (flat `key: string`, two-space indent, no trailing newline).

`app/test/translation_keys_test.dart` only enforces that a `.tr()` key exists in `en.json`; the other 7 falling back to English is a safety net for a missed key, not a substitute for translating one. Provenance and the in-app editor: `app/assets/translations/README.md`.

## Testing & verification workflow

The owner has time to test and wants to do it themselves — **do not spend agent time simulating multi-device scenarios, airplane mode, or long manual QA passes.**

- Build and start the app locally yourself (`docker compose up --build`, or `flutter run -d chrome` for faster iteration).
- Report the URL and any credentials needed (e.g. from `bin/create_user.dart`) so the owner can log in and test.
- Let the owner drive acceptance testing — multi-device updates, connection loss and recovery. Slow for an agent, fast for a human.
- Run the checks above first. Don't hand off code that doesn't compile.
- If the owner reports a bug, reproduce it by reading and tracing code first; drive the UI only if asked or if it's genuinely fastest.

## Repo layout

- `app/` — the Flutter fork (package `cashew_selfhosted`, applicationId `com.selfhosted.cashew`).
- `server/` — the Dart backend (auth, sync, backup, attachments, admin).
- `docs/` — **how it works now**, per module, read from code. Start at `docs/README.md`.
- `specs/` — **why it was decided**, plus what's planned and the acceptance criteria. Start at `specs/README.md`. Update a spec when a decision changes; don't let code and specs drift.
- `upstream/` — pristine shallow clone of upstream Cashew, **read-only** reference for checking the table schema and for the occasional deliberate port. Not checked in. **Not a baseline the fork's files are expected to match** — reuse beats a near-duplicate, upstream files included; see `specs/00-overview.md`, "On not treating `upstream/` as an authority".
- `app/assets/translations/` — the fork's own 8 languages, no longer generated from upstream's spreadsheet.
- `.github/workflows/` — `ci.yml` (analyze + tests for both packages, plus a Dockerfile build), `build-apk.yml` (debug APK per push/PR; debug because PR builds deliberately have no signing secrets), `release.yml` (on a `v*` tag: signed APK + multi-arch GHCR image + GitHub Release). See `specs/09-releases.md`.

## Upstream database compatibility

An original-Cashew backup should stay importable for as long as reasonably possible. Upstream's tables are unchanged, column for column, and must stay that way; the fork owns four tables of its own (`CategoryEnvelopes`, `ArchivedCategories`, `Attachments`, `ArchivedWallets`), which an upstream backup simply doesn't have. Adding a table is the cheap kind of divergence, changing an existing one is not. *Incidental* drift is what to avoid.

Mechanics, the dead-column convention, and why the diff pattern is narrowed: `docs/app/database.md`.

The server database owns the household ledger from migration 6. See `docs/server/ledger.md`.

## Status

Stage docs carry the authoritative checkboxes; this is the map.

| Area | State | Where |
|---|---|---|
| Stage 0/1 foundations — app, server, Docker, repointed sign-in/sync/backup | built | `specs/02-*`, `specs/03-*` |
| De-Googling — Firebase, Sign-In, Drive, Play all gone; attachments replaced server-side | complete | `specs/03-*`; the one gap with no replacement is `backlog/BL-005` |
| Currency rates — served per deployment so a household's figures agree | implemented | [commands and rates](specs/04-stage-2-instant-sync.md) |
| Accounts, first-run setup wizard, admin provisioning | shipped | `specs/05-*` |
| Online ledger and personal profiles | implemented, production migration pending | [online ledger](specs/01-online-ledger.md), [personal views](specs/06-shared-household-data.md) |
| Stage 4 shared household data — datasets, per-user views | shipped; personal budgets withdrawn in 1.2.0 | `specs/06-*` |
| Releases — signed APK, multi-arch GHCR image, tag workflow | working | `specs/09-*` |
| Per-period budget amounts | withdrawn in 1.2.0 — envelopes store one row per month instead | `backlog/BL-006` |
| Envelopes (monthly plan per category), Planned vs Actual | shipped; replaced the budget-shaped version in 1.2.0 | `backlog/BL-001`, `docs/app/envelopes.md` |
| First connection | Authenticated setup replaces the older onboarding flow | [accounts](specs/05-accounts-and-admin.md) |
| Fork-owned translations + in-app editor | shipped | `backlog/BL-007` |
| Real home-server deployment, and every acceptance pass | the owner's, not an agent task | `DEPLOYMENT.md` |

Stage 3 (public-fork readiness) is intentionally unwritten.
