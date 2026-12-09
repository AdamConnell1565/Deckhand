# Contributing to Deckhand

Deckhand is built in parallel: the foundation (Phase 0) is shared, and each feature is a **task folder**
that can be written, tested and merged without touching anyone else's. Read this before adding a task.

## Layout

```
Start-Deckhand.ps1          launcher (PowerShell 7.6+)
Install-Deckhand.ps1/.cmd   one-time, no-admin setup: portable pwsh, pinned modules, shortcuts
config/modules.psd1         pinned module versions
profiles/                   MSP-default task profiles (<name>.default.json)
src/
  Deckhand.Core/            paths, settings, step model, output text, logging, task discovery,
                            role checks, profiles, tenant cache. No Microsoft 365 calls. Pure and testable.
  Deckhand.M365/            helpers used inside workers: Invoke-DeckhandGraph, Connect-*, user lookup,
                            licences, roles. Loaded only in worker processes.
  Deckhand.Worker/          Start-DeckhandRun (UI side: spawns pwsh) and Invoke-DeckhandWorkerHost
                            (worker side: sign-in, calls your task, events, log, ordering, dry run).
  Deckhand.Web/             Pode server on 127.0.0.1, request guard, JSON API, browser UI (public/).
tasks/<task.id>/            one folder per task: task.psd1 (manifest) + task.ps1 (logic)
tests/                      Pester 5 tests; TestHelpers.psm1 stubs every Graph/Exchange cmdlet
docs/                       setup, architecture, work packages
```

Each module loads every `.ps1` in its `Public/` and `Private/` folders. **One function per file, file
named after the function.** Adding a file is enough; there is no export list to edit, so parallel work
doesn't collide on manifests.

## Who owns what (to avoid merge conflicts)

| Area | Rule for feature work |
|---|---|
| `tasks/<your.task>/`, `tests/Tasks/<your.task>.Tests.ps1`, `profiles/<your>.default.json` | Yours. |
| `src/Deckhand.M365/Public/` | Add **new** helper files freely. Don't change an existing helper's parameters or output; add an optional parameter if you must. |
| `Get-DeckhandRoleMap.ps1`, `Get-DeckhandSkuName.ps1`, `TestHelpers.psm1` `$ExternalCommands` list | Append only, one entry per line. |
| `src/Deckhand.Core`, `src/Deckhand.Worker`, `src/Deckhand.Web` | Foundation. Change only for a real gap, in a separate commit that says why, with tests. |
| `src/Deckhand.Web/public/app.js` | The UI is generic (manifest-driven forms, step list, results). Prefer fitting your task to it. |

## Writing a task

A task is `tasks/<area.name>/` (lower case, e.g. `user.reset-password`) with two files.

### task.psd1 (manifest)

```powershell
@{
    Id          = 'user.reset-password'
    Name        = 'Reset password'
    Version     = '1.0.0'
    Category    = 'Users'          # Users | Mailboxes | Groups | Licences | Security checks | Reports | System
    Kind        = 'action'         # action: step list then run | query: read-only, returns data/text
    Phase       = 1
    Description = 'Microsoft-generated temporary password, change required at next sign-in.'
    Target      = 'User'           # User | Mailbox | Group | Tenant | AllTenants | None
    Destructive = $false           # $true = typed confirmation before Run
    Connections = @('Graph')       # Graph, Exchange, SharePoint (SPO shell, needs Graph too), Teams; the host signs in for you
    GraphScopes = @('User.ReadWrite.All', 'UserAuthenticationMethod.ReadWrite.All')
    Roles       = @('User Administrator', 'Helpdesk Administrator', 'Password Administrator')  # any one; empty = read-only
    Keywords    = @('password', 'pw', 'reset')   # command bar matches
    Profile     = ''               # optional: profiles/<Profile>.default.json, client overrides merged in
    Parameters  = @(
        @{ Name = 'Mode'; Label = 'Password'; Type = 'choice'; Options = @('Microsoft generated', 'Type one'); Default = 'Microsoft generated' }
        @{ Name = 'Password'; Label = 'Typed password'; Type = 'password' }   # encrypted at rest, never logged
    )
}
```

Parameter types: `text`, `textarea`, `bool`, `number`, `choice` (`Options`), `multichoice`, `password`, `user`.
The selected user, when `Target = 'User'`, arrives as `$Context.Target` (`id`, `userPrincipalName`, `displayName`, `synced`).

### task.ps1 (logic)

An **action** task defines two functions:

```powershell
function Invoke-Preflight {
    param([hashtable]$Context)          # read-only: never change anything here
    $u = Invoke-DeckhandGraph -Uri "/v1.0/users/$($Context.Target.id)?`$select=id,displayName,onPremisesSyncEnabled"
    @{
        Card  = @{ Title = $u.displayName; Lines = @('Cloud-only account'); Warnings = @() }
        Steps = @(
            New-DeckhandStep -Id reset -Title 'Reset password' -RequiredRoles 'User Administrator', 'Helpdesk Administrator' `
                -Detail 'Microsoft generates a temporary password' -Undo 'Set a new password'
        )
        Notes = @()
    }
}

function Invoke-Task {
    param([hashtable]$Context)          # $Context.Steps = the step list with the engineer's ticks applied
    foreach ($s in $Context.Steps | Where-Object enabled) {
        switch ($s.id) {
            'reset' {
                Invoke-DeckhandStep -Id reset -Title $s.title -Action {
                    $r = Invoke-DeckhandGraph -Method POST -Uri "/v1.0/users/$($Context.Target.id)/authentication/methods/28c10230-6103-485e-b985-444c60001490/resetPassword" -Body @{}
                    @{ Message = 'Must change at next sign-in'; Secret = @{ Label = 'Temporary password'; Value = $r.newPassword } }
                }
            }
        }
    }
}
```

A **query** task defines `Invoke-Query` and returns `@{ Data = ...; Text = '...' }`. `Text` is what the
engineer copies. `Data` is shown as a table (array of flat objects) or as sections
(`@{ Sections = @(@{ Title = 'Mailbox'; Rows = @(@{ Label = 'Size'; Value = '12 GB' }) }) }`).

### Running across all clients (sweeps)

Every read-only `query` task in **Security checks**, **Reports** or **Licences** with `Target = 'Tenant'` gets a
**Run for all clients** button. The sweep runs your `Invoke-Query` once per client, one client at a time, each in
its own worker, and shows one text block per client (each can be copied on its own). Nothing extra is needed.

`Target = 'AllTenants'` marks a task that only makes sense across all clients (e.g. `report.licence-sweep`):
it is opened without picking a client and only offers the all-clients button. `Invoke-Query` is still written
for one client. Optionally add `Invoke-SweepSummary`, called once at the end **without any sign-in**, to add a
summary on top of the per-client blocks:

```powershell
function Invoke-SweepSummary {
    param([hashtable]$Context)   # $Context.Results = @(@{ TenantId; Name; Status = completed|failed|skipped; Text; Data; Error })
    @{ Text = '37 spare licences across 12 clients'; Data = @(...) }
}
```

Clients where your cached GDAP roles don't include any of the task's `Roles` are skipped. A client that takes
longer than 15 minutes (usually a sign-in window nobody answered) is stopped and marked failed.

### Bulk from a CSV

Every `action` task with `Target = 'User'` can also run from a CSV (set `Bulk = $false` in the manifest to
opt out). Nothing extra is needed in the task: each row is an ordinary preflight and run for one user, so
your safeguards, role checks and step results work as they do for one user. The engineer sees every row's
step list first, ticks the rows to run, and types the row count to confirm.

- Column `User` (or `Email`, `UPN`): the user. The host finds exactly one user with that username or
  email and passes it as `$Context.Target`, as if it had been picked on screen.
- A column named after a parameter (`Name` or `Label`) sets it for that row; blank uses the form's value.
  bool = yes/no; multichoice and textarea take several values separated by `;`. Passwords are never read
  from a CSV.
- Any other column is matched to a **step id or title**: `yes`/`no` turns the step on or off, and a `;` list
  ticks just those choices (by `Label` or `Id`). So give choices stable, readable labels (licence names,
  group names) and keep step ids stable.

### What the host does for you (don't repeat it)

- Signs in to Graph/Exchange/SharePoint/Teams for the chosen client, from the manifest. Never call `Connect-*` yourself.
- Marks steps whose `RequiredRoles` the engineer doesn't hold as **not permitted** before anything runs.
- Applies the engineer's ticks and choices; locked steps (`blocked`, `notPermitted`, `onPrem`) can never be switched on.
- **Execute re-runs `Invoke-Preflight`** on fresh data before `Invoke-Task`, so safeguards always see current state.
- Dry run: `Invoke-Task` is never called; enabled steps are listed as `[PLAN]` with their `-Detail`.
- Unticked/locked steps get `[SKIP]`/`[BLOCKED]` lines with the reason automatically. You only report steps you ran.
- Orders results by the step list. Several results for one step use ids `<stepId>:<something>` (e.g. `groups:<groupId>`).
- Writes the JSON Lines log (secrets stripped), turns exceptions into one-line Microsoft errors, formats the Autotask text.
- Records every command in the run's **Commands and responses** transcript (`runs\<id>\transcript.jsonl`, shown in the UI):
  each `Invoke-DeckhandGraph` request (method, URL, body, response or error, each page) and each Exchange, Teams,
  SharePoint and Graph module cmdlet (parameters, output, errors). Secrets are hidden by key name (`password`,
  `secret`, `token`, `credential`...), SecureString/PSCredential values and typed password fields, so keep secrets
  in keys or parameters named like that. Nothing to do in your task; it is another reason to keep Graph inside
  `Invoke-DeckhandGraph` and Exchange inside the EXO cmdlets.

### Rules

1. **Graph only through `Invoke-DeckhandGraph`** (`-All` pages, `-Eventual` adds ConsistencyLevel). That keeps
   the worker to one Graph module and makes mocking one command. `-All` writes items to the pipeline one by
   one (0 items = nothing, 1 item = that item), so always use `@(Invoke-DeckhandGraph ... -All)` before `.Count`
   or indexing. In tests, mock it with a plain `{ @(...) }`, never a leading comma: that is the real shape.
2. **Exchange through the EXO cmdlets** (`Get-Mailbox`, ...), **Teams through the MicrosoftTeams cmdlets**
   (`Get-CsOnlineUser`, ...). If you use one not yet in `tests/TestHelpers.psm1` `$ExternalCommands`, append it
   (and any parameter name a mock filter needs to `$StubParameters` / `$StubSwitches`).
3. **Preflight is read-only.** Every change happens in `Invoke-Task`, inside `Invoke-DeckhandStep` so one failure
   doesn't stop independent steps. No silent retries on writes.
4. **Secrets only in `Secret`** (`@{ Label; Value }`), never in `Message`, `Detail`, card lines or logs.
5. **Plain, short UK English** in titles and messages: they go straight into an Autotask time entry.
   Title = what the step does ("Block sign-in"); message = what happened ("Sign-in blocked").
6. Show synced (on-prem AD) users' cloud-blocked steps as `-State onPrem` with what to do instead.
7. Give each step an `-Undo` hint where there is one.
8. Use `Write-DeckhandStatus 'Waiting for the mailbox to show as shared'` for long waits.
9. Never store client data outside the run folder and log. Nothing is sent anywhere except Microsoft.

## Testing

Tests never reach a tenant. `tests/TestHelpers.psm1` defines a throwing stand-in for every Graph and
Exchange cmdlet, so `Mock` works without the real modules and an unmocked call fails loudly.

```powershell
BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'user.reset-password')
}
AfterAll { Remove-DeckhandTestData }

Describe 'user.reset-password' {
    It 'returns the generated password as a secret' {
        Mock Invoke-DeckhandGraph { @{ newPassword = 'Tmp-123' } } -ParameterFilter { $Method -eq 'POST' }
        $ctx = New-TestContext -Steps @(New-DeckhandStep -Id reset -Title 'Reset password')
        $r = Invoke-Task -Context $ctx
        $r.secret.value | Should -Be 'Tmp-123'
    }
}
```

Inside a mock, parameters left at their default are empty: `Invoke-DeckhandGraph`'s `$Method` is `''` for a GET.
Mock `Invoke-DeckhandGraph` (not `Invoke-MgGraphRequest`) in task tests, and mock the `Deckhand.M365` helpers your
task calls (e.g. `Get-DeckhandUserLicense`) rather than the Graph calls inside them, and use `-ParameterFilter { $Uri -like '*...*' }`
to answer different calls. For end-to-end tests of the host with your task, see `tests/Worker/Worker.Tests.ps1`.

Run tests: `./tools/Invoke-Tests.ps1` (all) or `./tools/Invoke-Tests.ps1 -Path tests/Tasks/<file>`.
The suite also validates every manifest in `tasks/`.

## Git workflow (until the GitHub repo exists)

The shared repo is a bare git repo on the project folder: `/mnt/project-files/deckhand/deckhand.git`.

```bash
git clone /mnt/project-files/deckhand/deckhand.git deckhand && cd deckhand
git checkout -b task/<task.id>
# ... work, run tests ...
git fetch origin && git rebase origin/main && ./tools/Invoke-Tests.ps1   # must pass
git push origin HEAD:main              # fast-forward only; if refused, fetch, rebase, retest, push again
git push origin task/<task.id>         # optional: keep the branch
```

Commit messages: `<task.id>: what changed`. One task per commit series. Keep foundation changes in their own commit.
