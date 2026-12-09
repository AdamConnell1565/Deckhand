# Deckhand

A local Microsoft 365 admin app for MSP engineers. Pick a client, find a user, act: offboarding, password
and MFA resets, aliases, licences, shared mailboxes, groups, security checks and licence reports. Every
result comes out as plain text to paste into an Autotask time entry.

- **Runs only on your PC.** A PowerShell web server on 127.0.0.1 with a browser window. No hosted backend,
  no stored secrets, no connection to Autotask.
- **Signs in as you, through GDAP**, with MFA, exactly like the PowerShell modules (no app registration). If your GDAP roles allow it in that client, Deckhand can do
  it; there are no extra permission levels. Steps your roles don't cover are marked before anything runs.
- **Shows every step before it runs.** Untick what you don't want, dry-run first, then run.

## Install, update, uninstall (one command each, no admin rights)

Open a normal PowerShell window (not as admin) and paste one line.

**Install or update** (the same command does both):

```powershell
irm https://raw.githubusercontent.com/AdamConnell1565/Deckhand/main/install.ps1 | iex
```

It closes Deckhand if it's open, downloads the latest version into `%LOCALAPPDATA%\Deckhand\app`, fetches
portable PowerShell 7 and the pinned modules if they're missing, removes module versions that are no longer
pinned, resets Deckhand's own Edge window profile, and adds Start menu and desktop shortcuts. Your settings,
logs and client profiles are kept. Nothing ever needs deleting by hand: if something looks stale, run it again.

Then start **Deckhand** from the shortcut and click **Sign in**. Sign in with your MSP admin account in the
PowerShell window that opens, the same as `Connect-MgGraph`. Your GDAP clients load on the left. There is no
app registration: sign-in logs show Microsoft's own PowerShell apps (see [docs/setup.md](docs/setup.md)).

**Uninstall:**

```powershell
irm https://raw.githubusercontent.com/AdamConnell1565/Deckhand/main/uninstall.ps1 | iex
```

It closes Deckhand, removes the app, shortcuts, Edge profile, run folders and caches, then asks whether to
delete your settings, logs and client profiles too (Enter keeps them; `y` removes everything). Your Microsoft
sign-in cache is shared with the PowerShell modules and is left alone.

The commands need the GitHub repository to be public. **By hand** (private repo, GitHub blocked, or an EDR
that blocks the install line): download the repository zip, extract it to `%LOCALAPPDATA%\Deckhand\app` and
double-click **Install-Deckhand.cmd**; to update, replace the folder and double-click it again.

**Antivirus and EDR.** Deckhand is plain, readable PowerShell. It avoids the patterns security tools
watch for: no `-ExecutionPolicy Bypass` or `-EncodedCommand` on any process it starts, no hidden policy or
Defender changes, no stripping of "downloaded from the internet" marks on its own downloads, no admin. Setup
sets your own account's PowerShell policy to RemoteSigned (Microsoft's recommended setting) only if it is
Restricted. What a strict EDR may still notice: the `irm ... | iex` install line (download-and-run, though the
script is scanned by AMSI first), PowerShell starting windowless PowerShell processes for each run, and a
web server on `127.0.0.1` only. If it's blocked, allow-list `%LOCALAPPDATA%\Deckhand\app\` or use the
by-hand route below.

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
