# One-time setup

## For the MSP (once, by someone with admin rights in the partner tenant)

### 1. Register the Deckhand app in your partner tenant

Entra admin centre > App registrations > New registration:

- Name: **Deckhand**
- Supported account types: **Accounts in any organizational directory (multitenant)**
- Redirect URI: platform **Public client/native (mobile & desktop)**, value `http://localhost`
- Authentication > Advanced settings > **Allow public client flows: Yes**. No client secret or certificate.
- Graph sign-in: Microsoft.Graph.Authentication 2.34+ uses WAM on Windows by default, which needs the redirect URI
  `ms-appx-web://Microsoft.AAD.BrokerPlugin/<client id>` (else AADSTS50011) and a visible console window. Deckhand
  turns WAM off for its own app and signs in through the browser (Settings > "Graph sign-in in the browser"),
  so `http://localhost` is enough. Add the broker URI as well only if you want to switch WAM back on.

API permissions (all **Delegated**, Microsoft Graph). The source of truth is `config/graph-scopes.psd1`;
a test fails if a task asks for a scope that isn't there or this table misses one. Adding scopes later means
re-consenting every client, so all phases are listed now:

| Used for | Scopes |
|---|---|
| Partner tenant (client list) | `DelegatedAdminRelationship.Read.All`, `GroupMember.Read.All`, `User.Read` |
| Users, groups, licences (Phases 1-2) | `User.Read.All`, `User.ReadWrite.All`, `UserAuthenticationMethod.ReadWrite.All`, `Group.Read.All`, `Group.ReadWrite.All`, `GroupMember.ReadWrite.All`, `Directory.Read.All`, `Organization.Read.All`, `Domain.Read.All`, `RoleManagement.Read.Directory` |
| SharePoint access (Phase 2) | `Sites.Read.All` |
| Checks and reports (Phase 3) | `AuditLog.Read.All`, `Policy.Read.All`, `SecurityEvents.Read.All`, `IdentityRiskyUser.Read.All`, `Reports.Read.All`, `DelegatedPermissionGrant.Read.All`, `Application.Read.All` |
| Intune devices: list, retire, wipe (Phase 4) | `DeviceManagementManagedDevices.Read.All`, `DeviceManagementManagedDevices.PrivilegedOperations.All` |

Grant admin consent in the partner tenant.

### 2. Consent the app into each client tenant

Use the Partner Center consent API (`POST https://api.partnercenter.microsoft.com/v1/customers/{tenantId}/applicationconsents`)
or your existing onboarding tooling. Per Microsoft's GDAP FAQ this needs a GDAP relationship with
**Application Administrator** or **Cloud Application Administrator** in that client. Until a client is
consented, Graph sign-in there fails with AADSTS65001 and Deckhand says so.

Exchange Online needs no consent: Deckhand uses Microsoft's own Exchange app with `-DelegatedOrganization`.

SharePoint Online (only OneDrive handover) also needs no consent: Deckhand uses the SharePoint Online
Management Shell with the client's own sign-in address, as Microsoft's GDAP guidance says. It needs the
**SharePoint Administrator** GDAP role. Graph can't do this one: delegated Graph only reaches files the
engineer can already open, and GDAP roles can't open client files.

Microsoft Teams needs no consent either: Deckhand uses the MicrosoftTeams module (Microsoft's own app) with
`Connect-MicrosoftTeams -TenantId <client tenant id>`, signed in as the engineer.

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

### 3. Optional: sign the scripts

If Group Policy enforces **AllSigned**, sign every `.ps1`, `.psm1` and `.psd1` with the MSP's code-signing
certificate, and turn on `RequireSignedTasks` in `%LOCALAPPDATA%\Deckhand\settings.json` so Deckhand refuses
unsigned task folders.

## For each engineer (once, no admin rights)

1. Copy the app folder somewhere you own, e.g. `%LOCALAPPDATA%\Deckhand\app`.
2. Double-click `Install-Deckhand.cmd`.
3. Start Deckhand, open **Settings**: paste the Deckhand **app (client) ID** and the **partner tenant ID**. Save.
4. Click **Refresh client list**. Sign in with your MSP account (MFA). Your GDAP clients and roles appear.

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
