# One-time setup

## How Deckhand signs in (no app registration)

Deckhand signs in exactly like the PowerShell modules do when you run them by hand. Nothing is registered
in your tenant or your clients' tenants, and no client ID, app name or user agent is set:

| Service | How | Shows in sign-in logs as |
|---|---|---|
| Microsoft Graph | `Connect-MgGraph -TenantId <client> -Scopes ...` (Microsoft.Graph.Authentication) | Microsoft Graph Command Line Tools |
| Exchange Online | `Connect-ExchangeOnline -DelegatedOrganization <client>` | Microsoft Exchange REST API Based Powershell |
| Teams | `Connect-MicrosoftTeams -TenantId <client>` | Microsoft Teams PowerShell |
| SharePoint (OneDrive handover, SharePoint groups) | `Connect-SPOService` | SharePoint Online Management Shell |

You sign in with your MSP admin account; through GDAP, your roles in each client decide what you can do.

### Sign in

Click **Sign in** at the top of Deckhand. A PowerShell window opens and runs `Connect-MgGraph` against your
own (partner) tenant; pick your account and do MFA. Deckhand then reads your GDAP relationships and loads
the client list. Later runs reuse that sign-in without a window, as `Connect-MgGraph` does in a new
PowerShell session. When a run says your sign-in needs you again, click the button it shows.

The first time, Microsoft may ask you to approve **Microsoft Graph Command Line Tools** for your own tenant
with the read scopes for GDAP relationships (`DelegatedAdminRelationship.Read.All`, `GroupMember.Read.All`,
`User.Read`). That is the same prompt `Connect-MgGraph` shows.

### Signing in to a client (WAM, device code)

Microsoft.Graph.Authentication 2.34+ signs in through Windows' account broker (WAM), and with Microsoft
Graph Command Line Tools that can't be turned off (`Set-MgGraphOption -DisableLoginByWAM` only works with
your own app registration). WAM sign-in to a **GDAP client** is known to fail on Windows
([msgraph-sdk-powershell #3613](https://github.com/microsoftgraph/msgraph-sdk-powershell/issues/3613): it works
to your own tenant and on macOS, and fails to customer tenants). Microsoft's workaround without an app
registration is device code sign-in (`Connect-MgGraph -UseDeviceCode`), so Deckhand does this:

- **Settings > Client sign-in = Automatic** (default): the client sign-in window tries WAM first. If that
  fails, it switches to device code in the same window: your browser opens `microsoft.com/devicelogin` and
  you type the code shown in the window. If the device code works, Deckhand switches the setting to
  **Device code**, and runs for clients use it from then on.
- **Windows sign-in (WAM) only** or **Device code** force one method.

Device code sign-in is blocked by Conditional Access in some tenants (Microsoft recommends blocking it for
ordinary users). Through GDAP, the client's policies decide; if a client blocks it, use WAM for that client
or do the task by hand. Sign-in logs show Microsoft Graph Command Line Tools either way, with "Device code"
as the authentication protocol when it is used, the same as running `Connect-MgGraph -UseDeviceCode` by hand.

### Microsoft Graph Command Line Tools in each client (approval)

Graph tasks need Microsoft Graph Command Line Tools to be approved (consented) in the client for the scopes
the task uses. Many tenants already have it from someone running the Graph module by hand.

**Deckhand never approves anything on its own.** A run signs in without asking for scopes (plain
`Connect-MgGraph`, which gets whatever is already approved), then checks the task's scopes are covered (a
`ReadWrite` scope covers its `Read` scope, and `Directory.Read.All` covers reading users, groups, the
organisation, domains and roles). If any are missing, the run stops before doing anything and names them,
with a **Sign in to this client** button. That window asks only for that task's scopes; Microsoft shows its
approval prompt for the missing ones, and you choose whether to approve. Cancel it and nothing changes in
the client. Approving needs **Cloud Application Administrator** or **Application Administrator** in your
GDAP roles for that client (delegated scopes only, so Privileged Role Administrator isn't needed), or the
client's own Global Administrator.

Scopes Deckhand's tasks use (delegated Microsoft Graph). Read-only tasks use read scopes only, so tenants
where someone approved just the read scopes for the Graph module work for checks and the user card. The source of truth is `config/graph-scopes.psd1`;
a test fails if a task uses a scope that isn't there or this table misses one:

| Used for | Scopes |
|---|---|
| Partner tenant (client list) | `DelegatedAdminRelationship.Read.All`, `GroupMember.Read.All`, `User.Read` |
| Users, groups, licences (Phases 1-2) | `User.Read.All`, `User.ReadWrite.All`, `UserAuthenticationMethod.Read.All`, `UserAuthenticationMethod.ReadWrite.All`, `Group.Read.All`, `Group.ReadWrite.All`, `GroupMember.ReadWrite.All`, `Directory.Read.All`, `Organization.Read.All`, `Domain.Read.All`, `RoleManagement.Read.Directory` |
| SharePoint access (Phase 2) | `Sites.Read.All` |
| Checks and reports (Phase 3) | `AuditLog.Read.All`, `Policy.Read.All`, `SecurityEvents.Read.All`, `IdentityRiskyUser.Read.All`, `Reports.Read.All`, `DelegatedPermissionGrant.Read.All`, `Application.Read.All` |
| Intune devices: list, retire, wipe (Phase 4) | `DeviceManagementManagedDevices.Read.All`, `DeviceManagementManagedDevices.PrivilegedOperations.All` |

Exchange, SharePoint and Teams need no approval in clients: they use Microsoft's own apps.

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
  has a `-DisableWAM` switch (7.8.1-preview and later, described by Microsoft as temporary); Deckhand passes it
  when the module has it and Settings > "Teams sign-in without WAM" is on (default).
- **Graph sign-in per client.** Each client is its own sign-in. With device code, the first run in a new client
  may need **Sign in to this client** once; after that, runs there reuse it. All-clients reports may stop at
  clients you haven't signed in to yet, and say so per client.
- **Exchange Online module and GDAP.** Microsoft documents that WAM tokens can miss the role claims that
  `-DelegatedOrganization` needs, so Deckhand passes `-DisableWAM` (Settings > "Exchange sign-in without WAM").
  3.7 to 3.8 broke GDAP sign-in. Version 3.10.1 is pinned because Microsoft enforces stricter sign-in from
  31 March 2027 (MC1483974): older versions may then fail interactive sign-in on PowerShell 7 with WAM off.
  3.10 needs PowerShell 7.6, which setup now downloads. Not yet tested with GDAP: check it in the first run.
- **SharePoint Online module on PowerShell 7.** It is a Windows PowerShell module, so Deckhand imports it with
  `-UseWindowsPowerShell` (a hidden Windows PowerShell 5.1 process). Check that the sign-in window appears
  and that OneDrive handover and SharePoint site access (Visitors, sites without a Microsoft 365 group) work
  in a lab tenant before relying on it. Tasks that only sometimes need SharePoint (site access, new starter)
  connect it only for those steps, so without the SharePoint Administrator role the rest still runs.
