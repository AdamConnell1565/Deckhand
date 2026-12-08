# Work packages

Each package is one or more task folders plus tests, independent of the others. Read CONTRIBUTING.md
first. Graph scopes must be in the scope list in docs/setup.md; if a package needs a new
one, add it there in the same commit.

Status: `todo` / `in progress (thread)` / `done`.

## Phase 1: daily tasks

| # | Task id(s) | What | Connections | Notes | Status |
|---|---|---|---|---|---|
| 1.0 | `user.offboard` | Adam's offboarding order with the data-loss safeguard | Graph + Exchange | Foundation thread builds this | done |
| 1.1 | `user.card` (query) | User card: status, sign-in, licences (direct/group), groups, mailbox type and size, MFA methods, last sign-in, manager | Graph + Exchange | Return `Data.Sections`; last sign-in needs P1 (`signInActivity`), show "needs Entra ID P1" otherwise | done |
| 1.2 | `user.reset-password` | Microsoft-generated temp password (resetPassword, no body) or typed; force change at next sign-in; optional revoke sessions | Graph | Synced users: `onPrem` state, or generate locally if writeback; admins need Privileged Auth Admin | done |
| 1.3 | `user.reset-mfa` | List auth methods; remove all or chosen (choices) so the user re-registers; optional revoke sessions | Graph | Can't delete the default method until others are gone: delete non-default first | done |
| 1.4 | `user.block-signin`, `user.unblock-signin` | Toggle accountEnabled; block also revokes sessions | Graph | Synced users: `onPrem` | done |
| 1.5 | `user.alias` | Add or remove a proxy address on a verified domain; optionally make it primary | Exchange (+ Graph for domains) | Domain choice from `Get-MgDomain` equivalent via Graph `/domains`; synced users: on-prem | done |
| 1.6 | `user.licence` | Tick SKUs to add/remove with free counts; warn when none free or no usage location; group-based shown read-only | Graph | `assignLicense` | done |
| 1.7 | `mailbox.new-shared` | Name, address + domain, members with Full Access / Send As, hide from GAL | Exchange | `New-Mailbox -Shared` | done |
| 1.8 | `mailbox.shared-access` | Add/remove Full Access, Send As, Send on Behalf for one or more people | Exchange | Target = Mailbox; `user` parameter type for people | done |

## Phase 2: new starters, profile, groups, mailboxes

| # | Task id(s) | What | Connections | Notes | Status |
|---|---|---|---|---|---|
| 2.1 | `user.new` | New user: name, username + domain, password, usage location, optional profile fields, licences, groups, shared mailbox and SharePoint access; `CopyFrom` user pre-fills licences, groups, mailbox access | Graph + Exchange | Largest package; mailbox access steps wait for the mailbox to exist (poll with timeout) | done |
| 2.2 | `user.edit-profile` | Job title, department, phones, manager, office, display name | Graph | Synced users: on-prem | done |
| 2.3 | `user.rename` | Change UPN and primary email, keep old as alias | Graph + Exchange | | done |
| 2.4 | `group.membership` | Add/remove a user to/from DLs, M365 groups, mail-enabled security groups | Graph + Exchange | DLs and mail-enabled security groups need Exchange cmdlets; dynamic groups read-only | done |
| 2.5 | `mailbox.calendar-permissions` | Grant/change/remove calendar access | Exchange | `*-MailboxFolderPermission` on `<upn>:\Calendar` (localised folder name: resolve via `Get-MailboxFolderStatistics`) | done |
| 2.6 | `mailbox.forwarding` | Set/clear forwarding, warn on external | Exchange | | done |
| 2.7 | `mailbox.auto-reply` | Set, schedule, clear OOO | Exchange | | done |
| 2.8 | `mailbox.convert` | User to shared / shared to user, same safeguard as offboarding | Exchange + Graph | Reuse the offboarding safeguard helper (`Test-DeckhandSharedMailboxSafe`, added by 1.0) | done |
| 2.9 | `sharepoint.access` | Add a user to a site's members/owners/visitors through its M365 group or SharePoint group | Graph (+ SharePoint admin role for site groups) | | done (members/owners via the M365 group; Visitors, sites without a group and removal from site groups via the SharePoint Online shell when the engineer has SharePoint Administrator, otherwise not permitted with a link to do it by hand) |

## Phase 3: security checks and licence reports (all read-only `query` tasks)

Each check returns findings as `Text` (plain, one line per finding, "No issues found" when clean) and `Data`
as rows. Category `Security checks`, Target `Tenant`, Roles empty (Global Reader).

| # | Task ids | Notes | Status |
|---|---|---|---|
| 3.1 | `check.mfa-registration`, `check.admin-roles`, `check.password-never-expires` | `/reports/authenticationMethods/userRegistrationDetails` needs P1? (check); fallback to per-user methods for small tenants | done |
| 3.2 | `check.external-forwarding`, `check.shared-mailbox-signin`, `check.licensed-blocked` | Forwarding: mailbox ForwardingSmtpAddress + inbox rules (Exchange) | done |
| 3.3 | `check.stale-accounts`, `check.guests`, `check.risky-users` | Sign-in data needs Entra ID P1, risky users P2: detect SKU and say "needs P1/P2" instead of failing | done |
| 3.4 | `check.security-defaults`, `check.secure-score`, `check.app-consents` | Security defaults vs Conditional Access policies list | done |
| 3.5 | `report.licence-summary` | Per SKU purchased/assigned/free, licensed-but-blocked users, shared mailboxes holding licences; second text block in plain English for the client's primary contact | done |
| 3.6 | Foundation: all-clients sweep | Run a query task across every tenant (sequentially, one worker per tenant), one text block per client; `Target = 'AllTenants'` in manifests; UI button on Security checks and Reports | Touches Worker + Web; one thread only | done |
| 3.7 | `report.licence-sweep` | Unused and wasted licences across all clients | Needs 3.6 | done |

## Phase 4: extras

| # | Task id(s) | What | Connections | Notes | Status |
|---|---|---|---|---|---|
| 4.1 | `user.onedrive-handover` + offboarding step | Give a manager (or chosen person) access to a leaver's OneDrive; add as an optional offboarding step (off by default) | Graph (+ SharePoint admin role) | Needs `Sites.FullControl.All` or SharePoint admin via GDAP: check what works delegated and add the scope to config/graph-scopes.psd1 | done (task + helpers; offboarding step: foundation thread) |
| 4.2 | `device.list`, `device.retire`, `device.wipe` + offboarding steps | Intune devices for a user (model, OS, last check-in, compliance); retire or wipe Intune-managed devices only, typed confirmation per device | Graph | Scopes `DeviceManagementManagedDevices.Read.All` / `.PrivilegedOperations.All`; Intune Administrator role; add to role map and scopes | done (tasks; offboarding steps not added yet) |
| 4.3 | `user.reset-mfa` as an offboarding step | Remove MFA methods during offboarding (optional, off by default) | Graph | Reuse the user.reset-mfa helpers; user.offboard owner: foundation thread | done |
| 4.4 | `user.hybrid-helper` (query) | For synced users, print the exact on-prem AD steps for what Deckhand marked "do on-prem" (disable account, reset password, hide from GAL, remove synced groups), as PowerShell lines to run on a DC | Graph | Read-only; no on-prem connection | done |
| 4.5 | Foundation: bulk CSV runner | Upload a CSV, preview one step list per row, second confirmation, run one worker per row, one combined result | Worker + Web | Touches foundation; one thread only. Start with group adds and licences, then offboarding | done |
| 4.6 | Foundation: Teams connection + `teams.phone-number` | Add `Teams` to manifest Connections (MicrosoftTeams module pinned, connect with `-TenantId` via GDAP), then assign/remove phone numbers | Teams | Pin MicrosoftTeams in config/modules.psd1; GDAP needs Teams Administrator | done |
| 4.7 | Fewer Exchange sign-in prompts | Investigate reusing a token for Exchange across worker processes (e.g. `-AccessToken` with a delegated token from the Deckhand app, or a short-lived per-tenant Exchange worker) | Worker | Foundation; needs testing on Windows first | todo |
