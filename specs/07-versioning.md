# Versioning

## Release and build numbers

[app/pubspec.yaml](../app/pubspec.yaml) is the source of the release name and build number. Stable builds use `major.minor.patch+build`. The release name is chosen deliberately. The [commit hook](../.githooks/pre-commit) increments the build number on ordinary commits when enabled. For historical `-beta.N` versions it also increments the beta suffix. The fork restarted at 1.0.0-beta.1 after branching from Cashew 5.4.3.

A single release name can cover several local builds. Web and API ship together, but a cached PWA or an APK installed earlier can lag behind. Match clients to the server during [cutover](10-backups-and-recovery.md#initial-migration).

## Where the version shows up

| Surface | Example | Meaning |
|---|---|---|
| About | `v2.0.0+76, db-v49` | App release, build and Drift file format |
| `GET /health` | `{"status":"ok","version":"2.0.0"}` | Web release read from the served build at startup. Omitted for API-only operation. |
| SQLite `PRAGMA user_version` on the server | `8` | Server schema migration level, independent of the Cashew file format |

The health endpoint cannot distinguish two builds of the same release. Check the full build number in About or compare served assets when verifying an unpublished Web update.

## The bump hook

`.githooks/pre-commit`, enabled once per clone:

```bash
git config core.hooksPath .githooks
```

It increments the counter and stages `app/pubspec.yaml` into the commit being made. It deliberately stands down in four cases:

| Situation | Why |
|---|---|
| Merge, rebase, cherry-pick, revert in progress | These replay existing commits; bumping would conflict, or inflate the counter once per replayed commit |
| The commit already changes the `version:` line | A deliberate manual bump, e.g. cutting `1.0.0` |
| `app/pubspec.yaml` has unstaged changes | `git add` would sweep unrelated edits into the commit. Prints a message and skips |
| Version line missing or non-numeric | Prints a message and skips rather than guessing |

`git commit --no-verify` bypasses it entirely, by design.

**`git commit --amend` bumps again.** With nothing else staged, the index matches HEAD, so there is no version change for the hook to notice, and git offers a pre-commit hook no reliable way to tell an amend from an ordinary commit — every discriminator that looks like one also matches a normal commit following a bumped one. This is accepted rather than worked around: an amended commit really is a different build, and the counter only has to be unique and increasing, not contiguous. Amend freely; the number just moves faster than the commit count.

**Not a validation gate.** The hook never rejects a commit. A stale version number is a much smaller problem than a repo you cannot commit to, and a hook that can block commits is a hook people disable.

Because `core.hooksPath` is per-clone and not carried by `git clone`, a fresh clone gets no bumping until that config is set. That is the known weak point of this approach; the alternative (deriving the version from `git describe` at Docker build time) was rejected because `.dockerignore` excludes `.git/` and it would have meant replacing the deploy command with a wrapper script.

## The changelog

`changelog` in `app/lib/struct/changelog.dart` holds this fork's changelog, newest section first. Upstream Cashew's changelog was removed when the fork started numbering its own releases; it is still readable verbatim in the read-only clone at `upstream/budget/lib/widgets/showChangelog.dart`.

**Add a section only when a change is worth interrupting someone for.** A version with no section shows nothing: `hasNews` looks for a section newer than the version the person last opened. The page with the news opens once after an update, never on the first start, and stays available in About.

Format:
- `    < 1.0.0-beta.14` opens a section and is rendered as its heading.
- Any other non-empty line is a bullet; an empty line is a spacer.
- Four-space indent on every line, which the parser strips.
- A line starting with `## ` is a short bold title for the paragraph under it, so a version covering more than one change reads as sections rather than a wall of text. Skip it for a single bug fix.
- **`.tr()` keys, not raw English**, for titles and texts alike, translated into all 8 languages. The oldest sections are raw English and stay so: `.tr()` on a string with no key shows the string itself.

This section covers *mechanics* only — the file, the parser, the format. For guidance on *what* to actually write (how to decide something's worth a section, how to phrase it, how much is too much), see `08-release-notes-style.md`.

### Version ordering

`parseVersionInt()` maps a version string to a comparable integer with semver ordering: `1.0.0-beta.1 < 1.0.0-beta.2 < 1.0.0 < 1.0.1`. A release outranks every pre-release of the same `major.minor.patch`.

This is load-bearing and silent when wrong in either direction — too permissive and the changelog reappears after every deploy, too strict and it never appears. `app/test/version_ordering_test.dart` pins it, including that every section heading in the changelog actually parses.

One consequence, handled explicitly: an install carried over from upstream Cashew has `lastLoginVersion: "5.4.3"` stored, which outranks the fork's current releases and would hide the changelog. `hasNews` treats a stored version newer than the running one as nothing seen, which also covers downgrades.

## Choosing a release

Stage the intended version in the pubspec, preserving an increasing build number. The hook leaves a manual version change alone. The [release workflow](09-releases.md) matches a `v<version>` tag against the release name without the build suffix.

## Non-goals

- **No update checking.** The app never phones home to ask whether a newer version exists. Immich does this against the GitHub releases API; this fork does not, and a self-hosted budget app has no business making outbound requests it does not need.
- **No client/server version mismatch warning.** The operator coordinates upgrades across browsers and installed web apps.
- **No separate server version.** `server/pubspec.yaml`'s `version: 0.1.0` is vestigial and read by nothing.
- **No `CHANGELOG.md` at the repo root.** The changelog is part of the app, root `*.md` is excluded by `.dockerignore`, and a second copy would drift. A mirror can be generated later if the repo ever needs a public changelog.

## Acceptance criteria

- [x] About shows the running version, build and file format.
- [x] `parseVersionInt` orders betas, releases and the abandoned 5.x lineage correctly (`app/test/version_ordering_test.dart`).
- [x] `/health` reports the version of the web build actually being served, and still answers when there is no web build (`server/test/api_test.dart`).
- [x] A normal commit bumps the counter and includes `app/pubspec.yaml` in that same commit.
- [x] Merges, rebases and cherry-picks do not bump; a commit that already changes the version line is left alone; a dirty `pubspec.yaml` skips with a message rather than widening the commit.
- [x] `--amend` bumps again — known and accepted, see above.
- [ ] Verify the chosen release and build in About after deployment. Confirm the changelog appears once when applicable.
