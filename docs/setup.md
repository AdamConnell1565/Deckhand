# One-time setup

## How Deckhand signs in (no app registration)

Deckhand signs in exactly like the PowerShell modules do when you run them by hand. Nothing is registered
in your tenant or your clients' tenants, and no client ID, app name or user agent is set:

| Service | How | Shows in sign-in logs as |
|---|---|---|
| Microsoft Graph | `Connect-MgGraph -TenantId <client> -Scopes ...` (Microsoft.Graph.Authentication) | Microsoft Graph Command Line Tools |
| Exchange Online | `Connect-ExchangeOnline -DelegatedOrganization <client>` | Microsoft Exchange REST API Based Powershell |
| Teams | `Connect-MicrosoftTeams -TenantId <client>` | Microsoft Teams PowerShell |
| SharePoint (OneDrive handover only) | `Connect-SPOService` | SharePoint Online Management Shell |

You sign in with your MSP admin account; through GDAP, your roles in each client decide what you can do.

### Sign in

Click **Sign in** at the top of Deckhand. A PowerShell window opens and runs `Connect-MgGraph` against your
own (partner) tenant; pick your account and do MFA. Deckhand then reads your GDAP relationships and loads
the client list. Later runs reuse that sign-in without a window, as `Connect-MgGraph` does in a new
PowerShell session. When a run says your sign-in needs you again, click the button it shows.

The first time, Microsoft may ask you to approve **Microsoft Graph Command Line Tools** for your own tenant
with the read scopes for GDAP relationships (`DelegatedAdminRelationship.Read.All`, `GroupMember.Read.All`,
`User.Read`). That is the same prompt `Connect-MgGraph` shows.

### Microsoft Graph Command Line Tools in each client

Graph tasks need Microsoft Graph Command Line Tools to be approved (consented) in the client for the
scopes below. Many tenants already have it from someone running the Graph module. Where it isn't, a task
says "not approved in this client" and shows **Sign in to this client**: that opens the sign-in window for
the client and asks for all the scopes at once, so one approval covers every task. Approving needs
**Application Administrator** or **Cloud Application Administrator** in your GDAP roles for that client, or
the client's own Global Administrator.

Scopes Deckhand asks for (delegated Microsoft Graph). The source of truth is `config/graph-scopes.psd1`;
a test fails if a task asks for a scope that isn't there or this table misses one:

| Used for | Scopes |
|---|---|
| Partner tenant (client list) | `DelegatedAdminRelationship.Read.All`, `GroupMember.Read.All`, `User.Read` |
| Users, groups, licences (Phases 1-2) | `User.Read.All`, `User.ReadWrite.All`, `UserAuthenticationMethod.ReadWrite.All`, `Group.Read.All`, `Group.ReadWrite.All`, `GroupMember.ReadWrite.All`, `Directory.Read.All`, `Organization.Read.All`, `Domain.Read.All`, `RoleManagement.Read.Directory` |
| SharePoint access (Phase 2) | `Sites.Read.All` |
| Checks and reports (Phase 3) | `AuditLog.Read.All`, `Policy.Read.All`, `SecurityEvents.Read.All`, `IdentityRiskyUser.Read.All`, `Reports.Read.All`, `DelegatedPermissionGrant.Read.All`, `Application.Read.All` |
| Intune devices: list, retire, wipe (Phase 4) | `DeviceManagementManagedDevices.Read.All`, `DeviceManagementManagedDevices.PrivilegedOperations.All` |

Microsoft.Graph.Authentication 2.34+ signs in through Windows' account broker (WAM), and with Microsoft
Graph Command Line Tools that can't be turned off. That is why the first sign-in happens in a visible
window. Exchange, SharePoint and Teams need no approval in clients: they use Microsoft's own apps.

### GDAP roles for Teams (phone numbers)

Teams tasks (e.g. `teams.phone-number`) need **Teams Administrator** or **Teams Communications Administrator**
in the client's GDAP relationship. Add one to your GDAP role templates and security groups; Deckhand marks the
steps "not permitted" in clients where you don't hold either. What Microsoft documents (checked December 2026):

- Partner Center, *Workloads supported by GDAP*: "All PowerShell cmdlets from the Teams PowerShell module" are
  supported through GDAP (module 3.2.0 Preview and later), and Teams phone numbers (Users and Voice) are listed.
  Supported roles include Teams Administrator, Teams Communications Administrator, Teams Communications Support
  Engineer/Specialist, Teams Device Administrator and Global Reader.
- The same page lists **Operator Connect** as *not supported* through GDAP. Changes to Operator Connect numbers
  may be refused for a partner account: test in a lab tenant first, and use the client's own admin if so.
- `Connect-MicrosoftTeams` docs only say `-TenantId` picks the tenant (home tenant if left out); nothing more on
  GDAP. Deckhand passes `-TenantId` and, when known, `-AccountId` with your UPN.

### Optional: sign the scripts

If Group Policy enforces **AllSigned**, sign every `.ps1`, `.psm1` and `.psd1` with the MSP's code-signing
certificate, and turn on `RequireSignedTasks` in `%LOCALAPPDATA%\Deckhand\settings.json` so Deckhand refuses
unsigned task folders.

## For each engineer (once, no admin rights)

1. Run the one-command install from the README (or copy the folder and double-click `Install-Deckhand.cmd`).
2. Start Deckhand and click **Sign in**. Sign in with your MSP admin account (MFA) in the window that opens.
3. Your GDAP clients and roles appear on the left. **Refresh client list** reads them again.

Settings, the client list cache, logs and run folders live in `%LOCALAPPDATA%\Deckhand`. Nothing is shared
between engineers.

## Known limits to test in a lab tenant first

- **Exchange sign-in per run.** Each task runs in a fresh PowerShell process; Graph reuses your cached sign-in,
  but Exchange Online may ask you to pick your account again for each run that touches mailboxes.
- **Teams sign-in per run.** Like Exchange, each Teams run is a new process, so Teams may ask you to pick your
  account again. MicrosoftTeams 8.1.0 is pinned. If sign-in fails with a WAM error, `Connect-MicrosoftTeams`
  has a `-DisableWAM` switch (7.8.1-preview and later); Deckhand passes it when the module has it and
  Settings > "Graph and Teams sign-in in the browser" is on (default).
- **ExchangeOnlineManagement 3.7 to 3.8 broke GDAP sign-in.** Version 3.9.2 is pinned with `-DisableWAM`
  (Settings > "Exchange sign-in without WAM"). Test any upgrade before changing `config/modules.psd1`.
  Microsoft will enforce stricter sign-in from 31 March 2027: versions older than 3.10.1 may then fail
  interactive sign-in with WAM turned off. Test 3.10.1+ with GDAP in a lab tenant and move the pin before then.
- **SharePoint Online module on PowerShell 7.** It is a Windows PowerShell module, so Deckhand imports it with
  `-UseWindowsPowerShell` (a hidden Windows PowerShell 5.1 process). Check that the sign-in window appears
  and that OneDrive handover works in a lab tenant before relying on it.
