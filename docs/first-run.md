# First run: Windows smoke test

About 30 minutes. Nothing here needs local admin rights. The web server part of Deckhand has not been
run yet (it couldn't be installed in the build sandbox), so step 3 is the real first test.

## 1. Install (per engineer, no admin)

1. Put the repo in a folder you own, e.g. `C:\Users\<you>\AppData\Local\Deckhand\app`
   (clone it, or unzip a copy).
2. Double-click `Install-Deckhand.cmd`. It:
   - uses PowerShell 7.4+ if installed, otherwise downloads portable PowerShell 7.4.6 into `runtime\pwsh`;
   - saves Pode 2.13.4, Microsoft.Graph.Authentication 2.42.0 and ExchangeOnlineManagement 3.9.2 into `modules\`;
   - adds Deckhand shortcuts to the Start menu and desktop.
3. If it stops on "running scripts is disabled", your PC enforces an execution policy through Group Policy.
   Tell Claude what `Get-ExecutionPolicy -List` shows.

## 2. One-time MSP setup (once, by an admin of the partner tenant)

Follow [setup.md](setup.md) section 1: register the **Deckhand** app (multi-tenant, public client,
redirect `http://localhost`, no secret) with the delegated scopes listed there, and grant consent in the
partner tenant. Note the **Application (client) ID** and your **partner tenant ID**.

## 3. Start Deckhand

1. Start **Deckhand** from the shortcut. A minimised PowerShell window starts the server, and an Edge
   window opens with no address bar.
2. Open **Settings**, paste the client ID and partner tenant ID, Save.
3. Click **Refresh client list** and sign in with your MSP account. Your GDAP clients should appear on the
   left, each with your roles in it.

If the window shows an error, or the client list stays empty, send Claude the text in the PowerShell window
and the newest file in `%LOCALAPPDATA%\Deckhand\logs`.

## 4. Approve the app in each client (once per client)

Until the Deckhand app is consented in a client, Graph sign-in there fails with **AADSTS65001**. Consent it
with the Partner Center consent API, which needs Application Administrator or Cloud Application
Administrator in that client's GDAP relationship (setup.md section 2). Start with one test client.

Exchange needs no consent: it uses Microsoft's own app through GDAP.

## 5. Things to try first, in a test client

Do these in order; each read-only one is safe anywhere.

1. **Find a user**: type part of a name, press Enter. The user card should load licences, mailbox size,
   MFA methods and groups. (Graph sign-in works if this does.)
2. **Security checks > MFA registration**: read-only. Copy the result and check the text looks right for Autotask.
3. **Offboard user** on a test account, **Dry run** first: check the step list, licence ticks, the mail
   group list and the safeguard warnings. Exchange sign-in works if the mailbox size shows.
4. Run the offboarding for real on the test account, then copy the result. Check the password is masked on
   screen and present in the copied text.
5. **Reset password** and **Block sign-in** on the same test account.

## What to tell Claude afterwards

- Did Exchange ask you to sign in on every run? (Expected for now; it can be reduced.)
- Any step that failed: the `[FAIL]` line from the result is enough.
- Anything in the step list that reads wrong or is in the wrong order for how you work.
