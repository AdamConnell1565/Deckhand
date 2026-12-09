function Invoke-DeckhandApi {
    <#
    .SYNOPSIS
        Handles one JSON API request from the browser UI. Pode routes call this; tests call it directly.
    .DESCRIPTION
        Returns @{ Status = <http status>; Body = <object to send as JSON> }.
        Security (token cookie, CSRF header, host check) is enforced by the server before this runs.
        The server never trusts roles or tenant details sent by the browser: it looks them up from the
        local tenant cache by tenant ID.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Method,
        [Parameter(Mandatory)][string]$Path,
        [System.Collections.IDictionary]$Body = @{},
        [System.Collections.IDictionary]$Query = @{}
    )
    $ok = { param($b) @{ Status = 200; Body = $b } }
    $bad = { param($code, $msg) @{ Status = $code; Body = @{ error = $msg } } }
    $segments = @($Path.Trim('/').Split('/') | Where-Object { $_ })
    if ($segments[0] -ne 'api') { return & $bad 404 'Not found' }
    $route = "$($Method.ToUpperInvariant()) /" + ($segments[1..($segments.Count - 1)] -join '/')

    try {
        switch -Regex ($route) {
            '^GET /session$' {
                $s = Get-DeckhandSetting
                return & $ok @{
                    tech = $s.LastTech; version = (Get-DeckhandVersion); accent = $s.AccentColor
                    confirmationStyle = $s.ConfirmationStyle; includePasswordInCopy = [bool]$s.IncludePasswordInCopy
                    signedIn = [bool]$s.LastTech
                }
            }
            '^POST /signin$' {
                $tid = [string]$Body.tenantId; $name = ''; $scopes = @()
                if ($tid) {
                    $tenant = Get-DeckhandTenant -TenantId $tid
                    if (-not $tenant) { return & $bad 400 'Unknown client. Refresh the client list first.' }
                    $name = [string]$tenant.Name
                    # Ask only for the scopes of the task that needed the sign-in, so any approval prompt
                    # covers what that task uses and nothing more.
                    if ($Body.taskId) {
                        $t = Get-DeckhandTask -Id ([string]$Body.taskId)
                        if (-not $t) { return & $bad 400 'Unknown task.' }
                        if ($t.TenantScope -ne 'Partner') { $scopes = @($t.GraphScopes | Where-Object { $_ }) }
                    }
                }
                return & $ok @{ requestId = (Start-DeckhandSignIn -TenantId $tid -TenantName $name -Scopes $scopes) }
            }
            '^GET /signin$' {
                $file = Join-Path (Get-DeckhandPath -Kind Data) 'signin.json'
                return & $ok (Get-DeckhandJson -Path $file -Default @{ status = 'none' })
            }
            '^GET /settings$' {
                $s = Get-DeckhandSetting
                $keys = 'LogRetentionDays', 'ConfirmationStyle', 'AccentColor', 'IdleTimeoutMinutes', 'ExchangeDisableWAM', 'TeamsDisableWAM', 'GraphClientSignIn', 'IncludePasswordInCopy', 'RecordCommands', 'RequireSignedTasks'
                $out = [ordered]@{}; foreach ($k in $keys) { $out[$k] = $s[$k] }
                $out.LogFolder = Get-DeckhandPath -Kind Logs
                return & $ok $out
            }
            '^POST /settings$' {
                $allowed = 'LogRetentionDays', 'ConfirmationStyle', 'AccentColor', 'IdleTimeoutMinutes', 'ExchangeDisableWAM', 'TeamsDisableWAM', 'GraphClientSignIn', 'IncludePasswordInCopy', 'RecordCommands'
                $v = @{}
                foreach ($k in $Body.Keys) { if ($k -in $allowed) { $v[$k] = $Body[$k] } }
                if ($v.ConfirmationStyle -and $v.ConfirmationStyle -notin 'typed', 'click') { return & $bad 400 'Confirmation style must be typed or click.' }
                if ($v.GraphClientSignIn -and $v.GraphClientSignIn -notin 'Auto', 'Windows', 'DeviceCode') { return & $bad 400 'Client sign-in must be Auto, Windows or DeviceCode.' }
                Set-DeckhandSetting -Values $v
                return & $ok @{ saved = @($v.Keys) }
            }
            '^GET /tenants$' {
                $file = Join-Path (Get-DeckhandPath -Kind Cache) 'tenants.json'
                $cache = Get-DeckhandJson -Path $file -Default @{}
                return & $ok @{ refreshedAt = $cache.refreshedAt; tenants = @(Get-DeckhandTenant) }
            }
            '^POST /tenants/refresh$' {
                $run = Start-DeckhandRun -TaskId 'system.tenants' -Mode query
                return & $ok $run
            }
            '^POST /tenants/([0-9a-fA-F-]{36})/(pin|unpin)$' {
                $tid = $Matches[1]; $pin = $Matches[2] -eq 'pin'
                $pinned = @(@(Get-DeckhandSetting -Name PinnedTenants) | Where-Object { $_ -and $_ -ne $tid })
                if ($pin) { $pinned = @($pinned) + $tid }
                Set-DeckhandSetting -Values @{ PinnedTenants = @($pinned) }
                return & $ok @{ pinned = $pin }
            }
            '^POST /tenants/([0-9a-fA-F-]{36})/open$' {
                Add-DeckhandRecentTenant -TenantId $Matches[1]
                return & $ok @{ }
            }
            '^GET /tasks$' {
                $tenant = if ($Query.tenantId) { Get-DeckhandTenant -TenantId $Query.tenantId } else { $null }
                $list = foreach ($t in Get-DeckhandTask) {
                    $permitted = if ($tenant -and @($tenant.Roles).Count) { Test-DeckhandRole -Granted @($tenant.Roles) -AnyOf @($t.Roles) } else { $true }
                    [ordered]@{
                        id = $t.Id; name = $t.Name; version = $t.Version; category = $t.Category; kind = $t.Kind
                        description = $t.Description; target = $t.Target; destructive = [bool]$t.Destructive
                        parameters = @($t.Parameters); keywords = @($t.Keywords); roles = @($t.Roles)
                        valid = $t.Valid; problems = @($t.Problems); permitted = $permitted; phase = $t.Phase
                        connections = @($t.Connections); bulk = (Test-DeckhandBulkTask -Task $t)
                        sweep = $t.Kind -eq 'query' -and $t.TenantScope -ne 'Partner' -and $t.Target -in 'Tenant', 'AllTenants' -and $t.Category -in 'Security checks', 'Reports', 'Licences'
                    }
                }
                return & $ok @{ tasks = @($list) }
            }
            '^POST /runs$' {
                $taskId = [string]$Body.taskId
                $mode = [string]$Body.mode
                if ($mode -notin 'query', 'preflight', 'dryrun', 'execute') { return & $bad 400 'Unknown mode.' }
                $task = Get-DeckhandTask -Id $taskId -IncludeHidden
                if (-not $task) { return & $bad 404 "No task '$taskId'." }
                $tenant = $null
                if ($task.TenantScope -ne 'Partner') {
                    $tenant = Get-DeckhandTenant -TenantId ([string]$Body.tenantId)
                    if (-not $tenant) { return & $bad 400 'Pick a client first (or refresh the client list).' }
                }
                $tenantArg = if ($tenant) { @{ TenantId = $tenant.TenantId; Name = $tenant.Name; InitialDomain = $tenant.InitialDomain; Roles = @($tenant.Roles) } } else { $null }
                $params = @{ TaskId = $taskId; Mode = $mode; Tech = [string](Get-DeckhandSetting -Name LastTech); Ticket = [string]$Body.ticket }
                if ($tenantArg) { $params.Tenant = $tenantArg }
                if ($Body.target) { $params.Target = [hashtable]$Body.target }
                if ($Body.parameters) { $params.Parameters = [hashtable]$Body.parameters }
                if ($Body.selections) { $params.Selections = [hashtable]$Body.selections }
                $run = Start-DeckhandRun @params
                return & $ok $run
            }
            '^POST /bulk$' {
                $task = Get-DeckhandTask -Id ([string]$Body.taskId)
                if (-not $task) { return & $bad 404 "No task '$($Body.taskId)'." }
                $tenant = Get-DeckhandTenant -TenantId ([string]$Body.tenantId)
                if (-not $tenant) { return & $bad 400 'Pick a client first (or refresh the client list).' }
                if (-not (Test-DeckhandBulkTask -Task $task)) { return & $bad 400 "'$($task.Name)' can't be run in bulk." }
                $defaults = if ($Body.parameters) { [hashtable]$Body.parameters } else { @{} }
                $csv = ConvertFrom-DeckhandBulkCsv -Text ([string]$Body.csv) -Task $task -Defaults $defaults
                if ($csv.Problems.Count) { return @{ Status = 400; Body = @{ error = 'The CSV needs fixing first.'; problems = @($csv.Problems) } } }
                $run = Start-DeckhandBulk -TaskId $task.Id -Phase preview -Rows $csv.Rows -Ticket ([string]$Body.ticket) -Tech ([string](Get-DeckhandSetting -Name LastTech)) `
                    -Tenant @{ TenantId = $tenant.TenantId; Name = $tenant.Name; InitialDomain = $tenant.InitialDomain; Roles = @($tenant.Roles) }
                return & $ok $run
            }
            '^POST /bulk/([\w-]+)/run$' {
                $previewId = $Matches[1]
                $preview = Get-DeckhandJson -Path (Join-Path (Join-Path (Get-DeckhandPath -Kind Runs) $previewId) 'request.json')
                if (-not $preview -or $preview.mode -ne 'bulk' -or $preview.phase -ne 'preview') { return & $bad 404 'Bulk check not found.' }
                $tenant = Get-DeckhandTenant -TenantId ([string]$preview.tenant.TenantId)
                if (-not $tenant) { return & $bad 400 'That client is no longer in your client list.' }
                $rows = @(@($Body.rows) | ForEach-Object { [int]$_ } | Select-Object -Unique)
                $dry = [bool]$Body.dryRun
                # Second confirmation: the browser must send back how many rows it is about to run.
                if (-not $dry -and [int]$Body.confirm -ne $rows.Count) { return & $bad 400 "Type $($rows.Count) to confirm." }
                try {
                    $run = Start-DeckhandBulk -TaskId $preview.taskId -Phase $(if ($dry) { 'dryrun' } else { 'execute' }) -PreviewRunId $previewId -RowNumbers $rows `
                        -Ticket ([string]$preview.ticket) -Tech ([string](Get-DeckhandSetting -Name LastTech)) `
                        -Tenant @{ TenantId = $tenant.TenantId; Name = $tenant.Name; InitialDomain = $tenant.InitialDomain; Roles = @($tenant.Roles) }
                } catch { return & $bad 400 $_.Exception.Message }
                return & $ok $run
            }
            '^POST /sweeps$' {
                $task = Get-DeckhandTask -Id ([string]$Body.taskId)
                if (-not $task) { return & $bad 404 "No task '$($Body.taskId)'." }
                $params = @{ TaskId = $task.Id; Tech = [string](Get-DeckhandSetting -Name LastTech); Ticket = [string]$Body.ticket }
                if ($Body.parameters) { $params.Parameters = [hashtable]$Body.parameters }
                $ids = @(@($Body.tenantIds) | Where-Object { $_ -match '^[0-9a-fA-F-]{36}$' })
                if ($ids.Count) { $params.TenantIds = $ids }
                try { $run = Start-DeckhandSweep @params } catch { return & $bad 400 $_.Exception.Message }
                return & $ok $run
            }
            '^GET /runs/([\w-]+)/events$' {
                $runId = $Matches[1]
                $after = [int]($Query.after ?? 0)
                $events = @(Get-DeckhandRunEvent -RunId $runId -After $after -RevealSecrets)
                Update-DeckhandFromRunEvent -RunId $runId -Events $events
                return & $ok @{ status = (Get-DeckhandRunStatus -RunId $runId); events = $events }
            }
            '^GET /runs/([\w-]+)/transcript$' {
                $offset = 0L
                if ($Query.offset -and -not [long]::TryParse([string]$Query.offset, [ref]$offset)) { return & $bad 400 'Bad offset.' }
                $t = Get-DeckhandRunTranscript -RunId $Matches[1] -Offset $offset
                return & $ok @{ entries = @($t.entries); offset = $t.offset }
            }
            '^GET /runs/([\w-]+)/text$' {
                $tp = @{ RunId = $Matches[1]; IncludeSecrets = ([string]$Query.secrets -eq '1') }
                if ($Query.row) { $tp.Row = [int]$Query.row }
                if ($Query.tenant) {
                    if ([string]$Query.tenant -notmatch '^[0-9a-fA-F-]{36}$') { return & $bad 400 'Bad client id.' }
                    $tp.TenantId = [string]$Query.tenant
                }
                $text = Get-DeckhandRunText @tp
                return & $ok @{ text = $text }
            }
            '^POST /runs/([\w-]+)/stop$' {
                Stop-DeckhandRun -RunId $Matches[1] -Confirm:$false
                return & $ok @{ stopped = $true }
            }
            '^GET /profiles/([\w-]+)$' {
                return & $ok (Get-DeckhandProfile -Name $Matches[1] -TenantId ([string]$Query.tenantId))
            }
            '^POST /profiles/([\w-]+)/([0-9a-fA-F-]{36})$' {
                Set-DeckhandClientProfile -Name $Matches[1] -TenantId $Matches[2] -Override ([hashtable]$Body) -Confirm:$false
                return & $ok @{ saved = $true }
            }
            default { return & $bad 404 "No API route for $route" }
        }
    } catch {
        return & $bad 500 (Get-DeckhandErrorText -ErrorRecord $_)
    }
}
