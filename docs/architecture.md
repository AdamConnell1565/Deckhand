# Architecture

```
 Edge (app mode) ──HTTP 127.0.0.1:<random>──▶ Pode server (Start-Deckhand.ps1)
   app.js                                      ├─ request guard: Host check, session cookie, CSRF header
                                               ├─ JSON API (Invoke-DeckhandApi)
                                               ├─ reads tasks/, profiles, %LOCALAPPDATA%\Deckhand
                                               └─ Start-DeckhandRun ──spawns──▶ pwsh worker (one per run)
                                                                               ├─ Connect-MgGraph / Connect-ExchangeOnline
                                                                               ├─ task.ps1: Invoke-Preflight / Invoke-Task / Invoke-Query
                                                                               └─ writes runs\<id>\events.jsonl + logs\*.jsonl
```

- The server **never connects to a client tenant**. Even the GDAP client list is fetched by a worker
  (`tasks/system.tenants`). So Graph and Exchange assemblies never load in the long-running process, and
  they never share a process with each other beyond one run.
- **Progress** flows through `runs\<id>\events.jsonl`; the UI polls `/api/runs/<id>/events?after=n`.
- **Commands and responses** (run transcript) go to `runs\<id>\transcript.jsonl`, one JSON line per command:
  Graph requests from `Invoke-DeckhandGraph`, and Exchange/Teams/SharePoint/Graph-module cmdlets through a
  pass-through wrapper set with PowerShell's own `PostCommandLookupAction` (no generated code; the module's own
  internal calls are not recorded). Secrets are hidden, lists over 200 items and text over 200,000 characters are
  cut (the UI says so). The UI polls `/api/runs/<id>/transcript?offset=<bytes>` and shows a console-style panel
  with collapsible request and response blocks. Setting `RecordCommands = $false` keeps Graph only, as a fallback
  if a module ever misbehaves behind the wrapper. Run folders (and their transcripts) are kept for a day.
  Event types: `status`, `signedIn`, `tenantInfo`, `preflight`, `step`, `data`, `result`, `error`, `end`.
- **Secrets** (generated passwords, typed passwords) are DPAPI-encrypted for the current Windows user in
  run folders, stripped from logs, masked on screen, and included in the copied text only when asked.
  Run folders are deleted after a day.
- **Roles**: the client list stores the GDAP roles you hold in each client (from relationship access
  assignments and your partner-tenant group membership). The API looks roles up from that cache by tenant ID;
  it never takes them from the browser.
- **Modes** (`Start-DeckhandRun -Mode`): `query`, `preflight`, `dryrun`, `execute`. Execute re-runs
  preflight on fresh data, then applies the engineer's ticks.
- **UI** is plain HTML/JS served by Pode (no Pode.Web, no build step). Forms come from task manifests, so a
  new task needs no UI code.
- **Sweeps** (all clients): `Start-DeckhandSweep` starts `sweep.ps1`, a run with mode `sweep` that starts one
  ordinary query worker per client in turn (`Start-DeckhandRun`, then waits). It never signs in itself. It writes a
  `tenant` event per client (status, text, data, error, child run id) and forwards the children's `signedIn` and
  `tenantInfo` events. Stopping a sweep also stops the child it is waiting on (`child.json`). `/api/runs/<id>/text`
  gives everything; `?tenant=<id>` gives one client's block.
- **Bulk** (CSV, one client): `Start-DeckhandBulk` starts `bulk.ps1`, a run with mode `bulk` and phase `preview`, `dryrun`
  or `execute`. Preview starts one preflight worker per row (target `@{ lookup = '<upn>' }`, resolved in the worker by
  `Resolve-DeckhandTargetUser`) and writes a `row` event with the step list, the row's ticks and any CSV problems.
  Dry run / execute reads the ready rows the engineer kept from the preview's events and runs them one at a time
  (the worker re-runs preflight first). `/api/bulk/<previewId>/run` needs `confirm` = the number of rows.
  `/api/runs/<id>/text?row=<n>` gives one row's block.

