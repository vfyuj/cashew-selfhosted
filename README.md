<h1 align="center"><b>Cashew Selfhosted</b></h1>

<div align="center">
  <img alt="Cashew Selfhosted icon" src="app/assets/icon/icon.png" width="140px">
</div>

<p align="center">
  <b>Your budget, on your server.</b><br>
  A fork of <a href="https://github.com/jameskokoska/Cashew">Cashew</a> that runs entirely on hardware you own.
</p>

<p align="center">
  <a href="https://github.com/vfyuj/cashew-selfhosted/releases/latest">Releases</a> ·
  <a href="DEPLOYMENT.md">Deployment runbook</a> ·
  <a href="docs/">How it works</a> ·
  <a href="specs/">Design specs</a>
</p>

---

Cashew Selfhosted is an online family budgeting app based on [Cashew](https://github.com/jameskokoska/Cashew).
A Dart server owns the SQLite ledger. Flutter requires sign-in and a live connection.
Each household member has a separate account and personal dashboard.

**Upgrading an existing household?** Export all old devices before installing this client.
Read the [migration and recovery guide](docs/server/ledger.md) before starting the new server.
Use a matching server and client build. Published images may predate these changes.

## ⚠ How this was built

This fork was written with the help of Claude, Anthropic's AI coding agent. I'm not a professional
developer, and I can't guarantee the quality or security of the code — please treat it accordingly
before trusting it with anything you'd hate to lose. Keep backups.

If you *are* a professional developer, I'd genuinely welcome an audit, a second opinion, or any
help — especially on the server, the sync logic and the auth code. The quickest way in is
[docs/server/api.md](docs/server/api.md), which lists every endpoint with its auth level and the data
it can reach; [docs/](docs/) covers the rest of the moving parts.

<img alt="Cashew Selfhosted home page with an invented household" src="docs/images/home.png">

## Why this fork exists

Cashew is built around Google's infrastructure, which imposes certain limitations. I decided to
completely decouple it from Google and implement self-hosted server support. That makes new features
possible, such as independent authentication and quick live synchronization. In the future I plan to
make it an ultimate solution for family finance tracking, by implementing multi-account and
data-sharing support.

## What's different from upstream Cashew

| | Upstream Cashew | Cashew Selfhosted |
|---|---|---|
| Sign-in | Google Sign-In / Firebase Auth | Accounts on your own server |
| Sync | Google Drive, manually triggered | One server ledger with live updates |
| Backup | Google Drive | [Cashew SQLite export and server backups, full server archives and recovery journal](docs/server/ledger.md#backups-in-the-app) |
| Attachments | Google Drive | Your server |
| Receipt scanning | Gmail | Removed ([BL-005](specs/backlog/BL-005-imap-receipt-scanning.md)) |
| Interface | Budgets, themes, native apps | Its own, built around accounts and monthly envelopes |
| Distribution | Play Store / App Store | Docker image with an installable web app |

I've removed Google Sign-In, Firebase, Firestore, `googleapis` and Google Play services from the
dependency list. The server fetches exchange rates for the deployment. Administrator overrides apply to all members.

### Import compatibility

The app restores files of the original Cashew and of this fork, format 46–49. Notes become part of the
title. Budgets stay behind, because this version has none: the app says how many before it changes
anything. Bringing several old devices together is a job for the
[migration tool](docs/server/ledger.md#moving-an-existing-household).

## Features

- **Accounts** in any currency, as cards on the home page. The first one is the primary account, and
  every total is shown in its currency at up-to-date rates.
- **Envelopes**: a plan for each category and month, next to what really came in and went out.
- **Transactions**: expenses, income, transfers, and payments planned for later or repeating. Search,
  filters, and changes to several at once.
- **Loans and goals** with their payments, and a calculator that splits a bill.
- **Reports** by category and over time.
- **Files** attached to a transaction, kept on your server.
- **Archive** for accounts and categories you no longer use, without touching past months.
- **CSV** import and export, and a history that returns what was deleted.
- **Links** that add transactions from other apps.

### Shared finances, personal view

A confirmed change updates the whole household. If the server becomes unreachable, the screen stays
open, and saving waits for the connection: no offline edits are queued. Language, primary account,
hidden accounts and the blocks of the home page follow each person.

## Installing

### Requirements

- **Docker Engine** and **Docker Compose v2** on the machine that will run the server. Compose v2 is
  included with Docker Desktop and with Docker Engine's `docker-compose-plugin`; if
  `docker compose version` prints a version number, you have everything you need.
  - [Install Docker Engine](https://docs.docker.com/engine/install/) — Linux servers
  - [Install Docker Desktop](https://docs.docker.com/desktop/) — macOS, Windows
  - [Install Docker Compose](https://docs.docker.com/compose/install/) — if you installed Engine
    without the plugin
- Roughly 500 MB of disk for the image, plus whatever your data grows to (a few MB for most people).
- `amd64` or `arm64` — both are published, so either works. Nothing is compiled on
  your machine, which is deliberate: building the web UI needs 3–4 GB of RAM and will not finish
  without it, while the server it produces idles under 100 MB.

### Server

Make a folder for the instance and go into it. Everything — the app's database, backups and
attachments — stays inside this one folder, so it's the only thing you ever need to back up or move:

```bash
mkdir -p cashew && cd cashew
```

Download the two templates:

```bash
curl -O https://raw.githubusercontent.com/vfyuj/cashew-selfhosted/main/deploy/docker-compose.yml
curl -O https://raw.githubusercontent.com/vfyuj/cashew-selfhosted/main/deploy/.env.example
```

Copy the example to `.env`. The defaults work as they are, so you can edit it now or leave it —
[`.env.example`](deploy/.env.example) explains every setting, and the ones you're most likely to
want are the port and which version to run:

```bash
cp .env.example .env
```

Start it:

```bash
docker compose up -d
```

That's it — open `http://localhost:8080` (or whichever port you set) and create your administrator
account. To check on it from the command line, `curl localhost:8080/health` returns the running
version.

**The deployment template stores live data in `./data`.** Use the [backup tool](docs/server/ledger.md) to create a consistent archive on separate storage.

For subsequent upgrades between compatible **online** versions, from the same folder:

```bash
docker compose pull && docker compose up -d
```

If you'd rather build from source than pull a published image, clone the repository and use the
`docker-compose.yml` at its root instead — see [DEPLOYMENT.md](DEPLOYMENT.md).

‼️ **The first person to open a fresh instance creates its administrator account.**


### Phones and desktop

Open your server's address and install the page as an app: **Add to Home Screen** in Safari,
**Install app** in Chrome. There is no separate Android or iOS build. If you used an APK of an earlier
version, replace it with the installed web app.

## License and credit

GPL-3.0 — see [LICENSE](LICENSE).

This is a fork of **[Cashew](https://github.com/jameskokoska/Cashew)** by
[jameskokoska](https://github.com/jameskokoska), which this app grew out of. Cashew has been developed since September 2021 and is available on the [App
Store](https://apps.apple.com/us/app/cashew-expense-budget-tracker/id6463662930), [Google
Play](https://play.google.com/store/apps/details?id=com.budget.tracker_app) and as a [web
app](https://budget-track.web.app/) — if you don't specifically need self-hosting, use the original.

The translations also come from upstream, and are the work of Cashew's community translators. This
fork now maintains them itself rather than regenerating them from upstream's spreadsheet — what it
has changed, and when, is recorded in
[app/assets/translations/README.md](app/assets/translations/README.md).

This fork is a personal project, built for one household's server and published because GPL-3.0 asks
for the source to stay available. It comes with no promise of support — though see the note at the
top if you'd like to help.
