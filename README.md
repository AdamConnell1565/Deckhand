# Deckhand

A local Microsoft 365 admin app for MSP engineers. Pick a client, find a user, act: offboarding, password
and MFA resets, aliases, licences, shared mailboxes, groups, security checks and licence reports. Every
result comes out as plain text to paste into an Autotask time entry.

- **Runs only on your PC.** A PowerShell web server on 127.0.0.1 with a browser window. No hosted backend,
  no stored secrets, no connection to Autotask.
- **Signs in as you, through GDAP**, with MFA. If your GDAP roles allow it in that client, Deckhand can do
  it; there are no extra permission levels. Steps your roles don't cover are marked before anything runs.
- **Shows every step before it runs.** Untick what you don't want, dry-run first, then run.

## Install (once, no admin rights)

1. Copy or clone this folder somewhere you own, e.g. `%LOCALAPPDATA%\Deckhand\app`.
2. Double-click **Install-Deckhand.cmd**. It downloads portable PowerShell 7 if you don't have it, saves the
   pinned modules into the app folder, and adds Start menu and desktop shortcuts. Re-run it after updating
   the folder; it only fetches what's missing.
3. Start **Deckhand** from the shortcut. The first time, open Settings and enter the Deckhand app (client) ID
   and your partner tenant ID (see [docs/setup.md](docs/setup.md)), then click **Refresh client list**.

If your organisation enforces an AllSigned execution policy through Group Policy, the scripts must be
signed first; see docs/setup.md.

## Use

- Pick a client on the left (pinned and recent first; type to search all of them). The banner colour is
  fixed per client, so a wrong tenant looks wrong.
- Find a user, pick a task, **Check what will happen**, adjust the step list, then **Run** or **Dry run**.
- Copy the result for Autotask. Passwords are masked on screen and can be left out of the copy.
- Ctrl+K: command bar (`contoso jane offboard`). Ctrl+Enter: run. Ctrl+Shift+C: copy result. Esc: back.

Logs: `%LOCALAPPDATA%\Deckhand\logs`, one JSON Lines file per run, kept 90 days. No passwords or tokens.

## Develop

See [CONTRIBUTING.md](CONTRIBUTING.md) (task folders, rules, tests) and [docs/architecture.md](docs/architecture.md).
