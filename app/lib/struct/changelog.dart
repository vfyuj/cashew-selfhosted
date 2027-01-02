/// The upstream Cashew release this fork was branched from, the number to quote
/// when diffing against `upstream/`. The fork numbers its own releases.
const upstreamBaseVersion = '5.4.3';

/// This fork's changelog, the newest version first.
///
///   * `< 2.4.0` opens the section of a version.
///   * `## ` is the short title of the change below it. A version with a single
///     change does without one.
///   * any other line is the text of a change.
///
/// Titles and texts are `.tr()` keys with a translation in all 8 languages.
/// The oldest sections are plain English, which `.tr()` shows as it is. Only a
/// change worth interrupting someone for gets a section: a version without one
/// shows nothing on start. See specs/07-versioning.md.
const _source = """
    < 3.0.0
    ## changelog-3-0-0-look-title
    changelog-3-0-0-look-body
    ## changelog-3-0-0-budgets-title
    changelog-3-0-0-budgets-body
    ## changelog-3-0-0-form-title
    changelog-3-0-0-form-body
    ## changelog-3-0-0-archive-title
    changelog-3-0-0-archive-body
    ## changelog-3-0-0-notes-title
    changelog-3-0-0-notes-body
    ## changelog-3-0-0-android-title
    changelog-3-0-0-android-body

    < 2.4.0
    ## changelog-2-4-0-archive-title
    changelog-2-4-0-archive-body
    ## changelog-2-4-0-merge-title
    changelog-2-4-0-merge-body
    ## changelog-2-4-0-loans-title
    changelog-2-4-0-loans-body

    < 2.3.0
    ## changelog-2-3-0-cards-title
    changelog-2-3-0-cards-body
    ## changelog-2-3-0-totals-title
    changelog-2-3-0-totals-body

    < 2.2.0
    ## changelog-2-2-0-home-title
    changelog-2-2-0-home-body

    < 2.1.0
    ## changelog-2-1-0-account-title
    changelog-2-1-0-account-body

    < 2.0.0
    ## changelog-2-0-0-online-title
    changelog-2-0-0-online-body
    ## changelog-2-0-0-backup-title
    changelog-2-0-0-backup-body
    ## changelog-2-0-0-migration-title
    changelog-2-0-0-migration-body

    < 1.4.5
    ## changelog-1-4-5-add-transaction-category-title
    changelog-1-4-5-add-transaction-category-body
    ## changelog-1-4-5-backup-settings-title
    changelog-1-4-5-backup-settings-body

    < 1.4.4
    ## changelog-1-4-4-attachments-title
    changelog-1-4-4-attachments-body
    ## changelog-1-4-4-password-autofill-title
    changelog-1-4-4-password-autofill-body

    < 1.4.1
    changelog-1-4-1-default-categories-body

    < 1.4.0
    ## changelog-1-4-0-rates-title
    changelog-1-4-0-rates-body
    ## changelog-1-4-0-sync-title
    changelog-1-4-0-sync-body

    < 1.3.0
    ## changelog-1-3-0-envelope-sync-title
    changelog-1-3-0-envelope-sync-body
    ## changelog-1-3-0-envelope-page-title
    changelog-1-3-0-envelope-page-body
    ## changelog-1-3-0-envelope-order-title
    changelog-1-3-0-envelope-order-body

    < 1.2.1
    changelog-1-2-1-envelope-currency-body

    < 1.2.0
    ## changelog-1-2-0-envelopes-title
    changelog-1-2-0-envelopes-body
    ## changelog-1-2-0-budgets-title
    changelog-1-2-0-budgets-body

    < 1.1.1
    changelog-1-1-1-category-transactions-body

    < 1.1.0
    ## changelog-1-1-0-date-time-picker-title
    changelog-1-1-0-date-time-picker-body
    ## changelog-1-1-0-backup-naming-title
    changelog-1-1-0-backup-naming-body
    ## changelog-1-1-0-wallet-visibility-title
    changelog-1-1-0-wallet-visibility-body

    < 1.0.4
    ## changelog-1-0-4-subcategory-colors-title
    changelog-1-0-4-subcategory-colors-body
    ## changelog-1-0-4-account-dedupe-title
    changelog-1-0-4-account-dedupe-body

    < 1.0.3
    ## changelog-1-0-3-shared-budgets-title
    changelog-1-0-3-shared-budgets-body
    ## changelog-1-0-3-subcategory-budgets-title
    changelog-1-0-3-subcategory-budgets-body
    ## changelog-1-0-3-personal-budgets-title
    changelog-1-0-3-personal-budgets-body
    ## changelog-1-0-3-overspending-warnings-title
    changelog-1-0-3-overspending-warnings-body
    ## changelog-1-0-3-hide-accounts-title
    changelog-1-0-3-hide-accounts-body
    ## changelog-1-0-3-sharing-semantics-title
    changelog-1-0-3-sharing-semantics-body

    < 1.0.2
    Translations no longer depend on anything outside this app. You can now fix any piece of text yourself: Settings, Language, Edit translations. Search for it, type the fix, and it applies immediately - no restart.
    Russian has been rewritten from scratch to match this app.
    The app now ships 8 languages instead of 46. The other 38 were never updated for this fork and were quietly showing English or a stale sentence about Google Drive. Missing one? Translate it yourself in Settings, and it can be added back.

    < 1.0.1
    Fixes a crash opening the Budgets tab on iPhone after a database import, caused by iOS Safari getting a different, less stable renderer than every other device.

    < 1.0.0
    The app reaches 1.0.0, running entirely on your own server - no Google account, nothing leaving your network.
    Your devices stay constantly synced while online. Change something on your phone and your laptop catches up on its own.
    The Home and Budgets pages show Monthly Cash Flow: what you expect to come in and what you've planned to spend, side by side, so you can see whether the month fits before you're in it.
    The app still works completely offline.

    < 1.0.0-beta.22
    Changing a budget's amount now applies from the current period onward only. Periods that have already ended keep the amount they were set to at the time, so your budget history stops rewriting itself every time you adjust a target.
    This covers every main category budget and every custom budget. Spending goals set for individual categories inside a budget still use one amount for all periods.
    Changing a budget's cycle - how often it repeats, how long a period is, or when it starts - clears its saved history, because the old period boundaries no longer line up. The app asks before doing that.

    < 1.0.0-beta.20
    The Home and Budgets pages now show Monthly Cash Flow instead of Planned vs. Actual: income and expenses as two separate, readable figures instead of one net number nobody could reconstruct on sight.
    Settings is reorganized into grouped cards and now follows your Material You accent colour, with a colour swatch on the Accent Color row so you can see what's set without opening the picker.
    The "changes were overwritten by another device" message is gone from ordinary syncing. It only ever meant last-write-wins doing its job, not lost data.

    < 1.0.0-beta.12
    Every remaining Google dependency is gone. The app no longer contacts Google at all, on any screen, at any point.
    Receipt attachments now upload to your own server instead of Google Drive. Attachments you added before this update keep their old Drive links and still open, but only new ones get the in-app preview.
    Everything is unlocked. The upstream paywall on budgets, goals, past budgets and custom colours has been removed.
    Removed with it: shared budgets, Gmail receipt scanning, Google Sheets import, and the feedback and app-rating prompts.
    Scanning transactions from Android notifications is unaffected, along with importing a CSV file.

    < 1.0.0-beta.1
    The app now has its own version number, starting over at 1.0.0-beta.1.
    The version is shown in the sidebar, so you can tell at a glance whether a redeploy actually reached your browser.
    This changelog now covers only this fork's changes.

    What the fork changed before it started numbering releases:
    Google Sign-In, Firebase and Google Drive are gone. You sign in to an account on your own server instead.
    Sync and backup are handled by that server, with an optional WebDAV/Nextcloud target for backups.
    A first-run setup wizard creates the first account, which becomes the instance administrator.
    Your name, email and password can be changed in the app, and administrators can create further accounts.
    The app still works fully offline. Signing in is never required to use it.
""";

/// What changed, as (version, title and text of each change). A change
/// without a title has an empty one.
List<(String, List<(String, String)>)> changelog([String source = _source]) {
  final versions = <(String, List<(String, String)>)>[];
  var title = '';
  for (final line in source.split('\n').map((l) => l.trim())) {
    if (line.startsWith('< ')) {
      versions.add((line.substring(2), []));
      title = '';
    } else if (line.startsWith('## ')) {
      title = line.substring(3);
    } else if (line.isNotEmpty && versions.isNotEmpty) {
      versions.last.$2.add((title, line));
      title = '';
    }
  }
  return versions;
}

/// Whether [now] has something to tell a person who last opened [seen].
/// The first start tells nothing. A [seen] newer than [now] comes from another
/// line of versions, such as the original Cashew, and counts as nothing seen.
bool hasNews(String seen, String now) {
  final last = parseVersionInt(seen), current = parseVersionInt(now);
  if (seen.isEmpty || last == current) return false;
  return changelog().any((section) {
    final version = parseVersionInt(section.$1);
    return version <= current && (last > current || version > last);
  });
}

/// A comparable integer for a version string like "1.0.0-beta.12" or "1.0.0",
/// ordered the way semver says: 1.0.0-beta.1 < 1.0.0-beta.2 < 1.0.0 < 1.0.1.
/// A release therefore sorts above every pre-release of the same
/// major.minor.patch.
///
/// This replaced a version that stripped the dots and called `int.parse` on
/// what was left. That worked for upstream's plain "5.4.3" but throws on any
/// pre-release suffix, and the catch returned 0 -- which would have silently
/// disabled the changelog entirely once this fork moved to 1.0.0-beta.N.
///
/// Returns 0 for anything unparseable, including "", which is what
/// `lastLoginVersion` holds on a fresh install.
int parseVersionInt(String versionString) {
  final RegExpMatch? match =
      RegExp(r"^(\d+)\.(\d+)\.(\d+)(?:-[A-Za-z]+\.?(\d+))?")
          .firstMatch(versionString.trim());
  if (match == null) return 0;

  final int major = int.parse(match.group(1)!);
  final int minor = int.parse(match.group(2)!);
  final int patch = int.parse(match.group(3)!);
  // No pre-release means a final release, which outranks every pre-release of
  // the same patch. 99999 also caps the usable beta counter at 99998, which is
  // roughly 99998 commits more than this fork needs before 1.0.0.
  final int preRelease =
      match.group(4) == null ? 99999 : int.parse(match.group(4)!);

  // Tops out around 1e12 even for an absurd 9999.999.999, well inside the
  // range Dart ints keep exact on the web (2^53).
  return ((major * 1000 + minor) * 1000 + patch) * 100000 + preRelease;
}
