<div align="center">
  <img alt="A glass piggy bank on a gold coin" src="app/assets/icon/icon.png" width="160px">
</div>

<h1 align="center"><b>Keshew</b></h1>

<p align="center">
  <b>Your budget, on your server.</b><br>
  Created by Kesha
</p>

<p align="center">
  <a href="https://github.com/vfyuj/cashew-selfhosted/releases/latest">Releases</a> ·
  <a href="DEPLOYMENT.md">Deployment runbook</a> ·
  <a href="docs/">How it works</a> ·
  <a href="specs/">Design specs</a>
</p>

---

Keshew is a self-hosted budgeting app for those who share budget with partners. 
Each member gets shared access to household finances. Nothing goes through Google or any other cloud. 

<img alt="Home on a wide screen: accounts, recent transactions, envelopes and upcoming payments" src="docs/images/wide-home.png">

<!-- One cell that does not wrap: GitHub lets a wide table scroll sideways, but shrinks pictures in separate cells. -->
<table><tr><td nowrap>
<img alt="Home" src="docs/images/phone-home.png" width="250">&nbsp;
<img alt="Transactions of a month" src="docs/images/phone-transactions.png" width="250">&nbsp;
<img alt="Envelopes of a month" src="docs/images/phone-envelopes.png" width="250">&nbsp;
<img alt="An account" src="docs/images/phone-account.png" width="250">&nbsp;
<img alt="Choosing a category for a new transaction" src="docs/images/phone-record.png" width="250">&nbsp;
<img alt="Report by category" src="docs/images/phone-reports.png" width="250">&nbsp;
<img alt="Loans" src="docs/images/phone-loans.png" width="250">
</td></tr></table>

<p align="center"><sub>Scroll the phone screens sideways. The household in the pictures is invented.</sub></p>

## Features

- **Accounts** in any currency, as cards on the home page. The first one is the primary account, and
  every total is shown in its currency at up-to-date rates.
- **Envelopes**: a plan for each category and month, next to what really came in and went out.
- **Transactions**: expenses, income, transfers, and payments planned for later or repeating. Search,
  filters, and changes to several at once.
- **Loans and goals** with their payments, and a calculator that splits a bill.
- **Reports** by category and over time.
- **Files** attached to a transaction, kept on your server.
- **CSV** import and export, and a history that returns what was deleted.

### Shared finances, personal view

Each user edits shared finances but can personalise the app view.

## Installing

### Requirements

- **Docker Engine** and **Docker Compose v2** on the machine that will run the server. Compose v2 is
  included with Docker Desktop and with Docker Engine's `docker-compose-plugin`; if
  `docker compose version` prints a version number, you have everything you need.
  - [Install Docker Engine](https://docs.docker.com/engine/install/)
  - [Install Docker Compose](https://docs.docker.com/compose/install/) — if you installed Engine
    without the plugin
- Roughly 500 MB of disk for the image, plus whatever your data grows to (a few MB for most people).
- `amd64` or `arm64` — both work.
- Building the web UI needs 3–4 GB of RAM, but then idles under 100 MB.

### Server

Make a folder for the instance and go into it. Everything — the app's database, backups and
attachments — stays inside this one folder, so it's the only thing you ever need to back up or move:

```bash
mkdir -p keshew && cd keshew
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
**Install app** in Chrome. There is no separate Android or iOS build. 

## ⚠ How this was built

Keshew was written with the help of Claude, Anthropic's AI coding agent. I'm not a professional
developer, and I can't guarantee the quality or security of the code — please treat it accordingly
before trusting it with anything you'd hate to lose. Keep backups.

If you *are* a professional developer, I'd genuinely welcome an audit, a second opinion, or any help. The quickest way in is [docs/server/api.md](docs/server/api.md), which lists every endpoint with its auth level and the data
it can reach; [docs/](docs/) covers the rest of the moving parts.

This is a personal project and comes with no promise of support.

## License

GPL-3.0 — see [LICENSE](LICENSE). Keshew is a fork of
[Cashew](https://github.com/jameskokoska/Cashew) by jameskokoska and can open its backups. The
[translations](app/assets/translations/README.md) began with the work of its community.
