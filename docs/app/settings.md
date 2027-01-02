# Settings

Everything lives in one map, `appStateSettings`, filled by `struct/defaultPreferences.dart`. That file
groups the keys by owner, and the owner decides where a change is saved. `updateSettings` is the only
way to change one.

| Owner | Keys | Saved |
|---|---|---|
| The person | `syncedViewSettingKeys` in `struct/perUserViewSettings.dart` | on the server, `/me/preferences` |
| The household | `automationKeys` in the same file, and the exchange rates | on the server, as a financial command |
| The device | everything else: server address, lock, reminders | in the device's storage |

## Personal settings

Language, name in the greeting, first day of the week, decimal places, the primary account and the
order of accounts, hidden accounts, and the blocks of the home page, separately for phones and wide
windows.

Each has a version of its own on the server. A change sends the version it was based on. A stale one is
refused, the app refreshes and sends it again, so the last choice wins. Values that were never changed
are not stored, so a new default reaches everyone who did not choose.

**The list exists twice**, in `perUserViewSettings.dart` and in the server's
`lib/src/ledger/preferences.dart`, which also checks the values. Change both. A name the server does not
know is refused.

## Choosing an owner for a new setting

- Would two people with the same data expect the same answer? Then it belongs to the household, usually
  as a column of a table and not as a setting. The order of categories is one.
- Would the person expect it on their other device? Then it is personal.
- Is it about this browser or phone? Then it stays on the device. The server address and the session
  must never be sent to another person.

Exchange rates look like a setting of the device, but two people who read one household must read it
the same way. They come from the server ([../server/rates.md](../server/rates.md)).

---

Why: [personal views](../../specs/06-shared-household-data.md).
