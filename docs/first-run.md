# First run: Windows smoke test

About 30 minutes. Nothing here needs local admin rights. The web server part of Deckhand has not been
run yet (it couldn't be installed in the build sandbox), so step 3 is the real first test.

## 1. Install (per engineer, no admin)

1. Put the repo in a folder you own, e.g. `C:\Users\<you>\AppData\Local\Deckhand\app`
   (clone it, or unzip a copy).
2. Double-click `Install-Deckhand.cmd`. It:
   - uses PowerShell 7.6+ if installed, otherwise downloads portable PowerShell 7.6.11 into `runtime\pwsh`
     (an older portable copy there is replaced; close Deckhand first);
   - saves Pode 2.13.4, Microsoft.Graph.Authentication 2.42.0, ExchangeOnlineManagement 3.10.1,
     the SharePoint Online Management Shell and MicrosoftTeams 8.1.0 into `modules\`;
   - adds Deckhand shortcuts to the Start menu and desktop.
3. If it stops on "running scripts is disabled", your PC enforces an execution policy through Group Policy.
   Tell Claude what `Get-ExecutionPolicy -List` shows.

## 2. Nothing to register

Deckhand has no app registration. It signs in like the PowerShell modules (see [setup.md](setup.md)).

### Scopes and GDAP roles for the newer tasks

Microsoft Graph Command Line Tools is asked for every scope in [setup.md](setup.md) (the list there is checked by the tests).
The Phase 4 tasks and the optional offboarding steps added these:

| Feature | Graph scopes (delegated) | Other connection | GDAP role needed in the client |
|---|---|---|---|
| Intune devices: list, retire, wipe; offboarding "Retire Intune devices" | `DeviceManagementManagedDevices.Read.All`, `DeviceManagementManagedDevices.PrivilegedOperations.All` | none | Intune Administrator |
| OneDrive handover; offboarding "Give the manager the OneDrive" | `Sites.Read.All` | SharePoint Online Management Shell (installed by setup; no consent needed) | SharePoint Administrator |
| SharePoint site access: Visitors, sites without a Microsoft 365 group, removing from site groups; new starter on sites without a group | `Sites.Read.All` (already there) | SharePoint Online Management Shell (only for those steps) | SharePoint Administrator (members/owners of group sites still only need Groups Administrator or User Administrator) |
| On-prem AD steps; offboarding "Print the on-prem AD steps" | `User.ReadWrite.All`, `Directory.Read.All` (already there) | none; it only prints PowerShell for you to run on a DC | Global Reader is enough |
| Teams phone numbers | none | MicrosoftTeams module (installed by setup) | Teams Administrator |

All three offboarding additions are **off by default**. Tick them on the step list, or switch them on for a
client in its offboarding profile (`retireDevices`, `oneDriveHandover`, `onPremScript`). If you don't hold
the role in a client, the step shows as "not permitted by your GDAP roles" and the rest of the offboarding
still runs.

## 3. Start Deckhand

1. Start **Deckhand** from the shortcut. A minimised PowerShell window starts the server, and an Edge
   window opens with no address bar.
2. Click **Sign in** (top right). A PowerShell window opens; sign in with your MSP admin account. The
   window closes by itself, and your GDAP clients appear on the left, each with your roles in it.

If the window shows an error, or the client list stays empty, send Claude the text in the PowerShell window
and the newest file in `%LOCALAPPDATA%\Deckhand\logs`.

## 4. First client: sign-in and approval

This is the part most likely to need a fix, so do it in one test client and note what happens.

1. Pick a test client and search for a user. If it says your sign-in needs you, click **Sign in to this client**.
2. The window tries Windows sign-in (WAM) first. WAM to a GDAP client is a known failure in the Graph module
   (see [setup.md](setup.md)); if it fails, the same window switches to a device code: your browser opens
   `microsoft.com/devicelogin`, type the code from the window. Tell Claude which of the two worked.
3. If a task says Microsoft Graph Command Line Tools "is not approved ... for: <scopes>", Deckhand has
   changed nothing. Click **Sign in to this client** to see Microsoft's approval prompt for exactly those
   scopes, and approve only if you're happy to (needs Cloud Application Administrator or Application
   Administrator in that client's GDAP roles).
4. Run the search again: it should now work without any window.

Exchange needs no approval: it uses Microsoft's own app through GDAP. It may open a browser sign-in for each
run that touches mailboxes.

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

- Which client sign-in worked: Windows (WAM) or device code? Did a second run reuse it without a window?
- Did Exchange ask you to sign in on every run? (Expected for now; it can be reduced.)
- Any error that mentions `0xcaa2`, `invalid_grant`, `Object reference not set` or a role "not supported in
  this scenario": paste it whole.
- Any step that failed: the `[FAIL]` line from the result is enough.
- Anything in the step list that reads wrong or is in the wrong order for how you work.
