function Invoke-DeckhandWorkerHost {
    <#
    .SYNOPSIS
        Runs one task inside a worker process: reads the request, signs in, calls the task's
        functions, writes progress events and the run log, then signs out.
    .DESCRIPTION
        Task authors never call this. It is what makes a task script only about Microsoft 365 logic:
        connecting, role checks, ticks from the step list, dry run, error capture, ordering the result
        and logging all happen here.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RunFolder)

    $script:DeckhandRunFolder = $RunFolder
    $req = Get-DeckhandJson -Path (Join-Path $RunFolder 'request.json')
    if (-not $req) { throw "No request.json in $RunFolder" }
    $task = Get-DeckhandTask -Id $req.taskId -IncludeHidden
    if (-not $task -or -not $task.Valid) { throw "Task '$($req.taskId)' is missing or invalid." }

    $tenant = if ($req.tenant) { $req.tenant } else { @{} }
    $logRun = @{
        RunId = $req.runId; TaskId = $task.Id; TaskVersion = $task.Version; TenantId = $tenant.TenantId
        TenantName = $tenant.Name; Tech = $req.tech; Ticket = $req.ticket
        Target = if ($req.target) { $req.target.userPrincipalName ?? $req.target.displayName ?? $req.target.id } else { '' }
    }

    # Run transcript (Commands and responses in the UI): numbering starts again, typed passwords are hidden.
    $script:DeckhandTraceNumber = 0
    $script:DeckhandTraceSecrets = [System.Collections.Generic.List[string]]::new()

    $parameters = @{}
    if ($req.parameters) { foreach ($k in $req.parameters.Keys) { $parameters[$k] = $req.parameters[$k] } }
    foreach ($p in @($task.Parameters)) {
        if ($p.Type -eq 'password' -and $parameters[$p.Name]) {
            $parameters[$p.Name] = Unprotect-DeckhandSecret -Value ([string]$parameters[$p.Name])
            Register-DeckhandTraceSecret -Value ([string]$parameters[$p.Name])
        }
        if ($null -eq $parameters[$p.Name] -and $null -ne $p.Default) { $parameters[$p.Name] = $p.Default }
    }

    $context = @{
        RunId      = $req.runId
        Mode       = $req.mode
        DryRun     = $req.mode -eq 'dryrun'
        Task       = $task
        Tenant     = $tenant
        Target     = $req.target
        Parameters = $parameters
        Profile    = if ($task.Profile) { Get-DeckhandProfile -Name $task.Profile -TenantId $tenant.TenantId } else { @{} }
        Tech       = $req.tech
        Ticket     = $req.ticket
        Steps      = @()
        State      = @{}   # Invoke-Preflight can leave data here for Invoke-Task (same run only)
        Settings   = Get-DeckhandSetting
    }

    $connected = @{ Graph = $false; Exchange = $false; SharePoint = $false; Teams = $false }
    $status = 'completed'
    $tracing = $false
    try {
        Write-DeckhandLog -Run $logRun -Entry ([ordered]@{ event = 'start'; mode = $req.mode })
        # Record every Exchange/Teams/SharePoint/Graph module command in the transcript (Graph requests
        # are recorded by Invoke-DeckhandGraph). Setting RecordCommands = $false turns the module part off.
        if ((Get-DeckhandSetting -Name RecordCommands) -ne $false) {
            try { Enable-DeckhandCommandTrace; $tracing = $true } catch { }
        }
        if (@($task.Connections).Count) { Write-DeckhandTrace -Kind section -Command 'Sign in' -NoResponse }

        # Sign in.
        $graphTenant = if ($task.TenantScope -eq 'Partner') {
            $pt = Get-DeckhandSetting -Name PartnerTenantId; if ($pt) { $pt } else { 'organizations' }
        } else { $tenant.TenantId }
        if ($task.Connections -contains 'Graph' -and $graphTenant) {
            Write-DeckhandStatus -Message 'Signing in to Microsoft Graph'
            # No scopes are requested: the sign-in gets what Microsoft Graph Command Line Tools is already
            # approved for, and Connect-DeckhandGraph checks the task's scopes are covered (never a consent prompt here).
            $graphParams = @{ TenantId = $graphTenant; Scopes = @($task.GraphScopes | Where-Object { $_ }) }
            if ($task.TenantScope -ne 'Partner' -and (Get-DeckhandSetting -Name GraphClientSignIn) -eq 'DeviceCode') { $graphParams.UseDeviceCode = $true }
            $mg = Connect-DeckhandGraph @graphParams
            $connected.Graph = $true
            if (-not $context.Tech -and $mg.Account) { $context.Tech = $mg.Account; $logRun.Tech = $mg.Account }
            Write-DeckhandEvent -Event ([ordered]@{ type = 'signedIn'; account = $mg.Account })
        }
        if ($task.Connections -contains 'Exchange') {
            if (-not $tenant.InitialDomain -and $connected.Graph) {
                $tenant.InitialDomain = Get-DeckhandInitialDomain
                Write-DeckhandEvent -Event ([ordered]@{ type = 'tenantInfo'; tenantId = $tenant.TenantId; initialDomain = $tenant.InitialDomain })
            }
            $org = if ($tenant.InitialDomain) { $tenant.InitialDomain } else { $tenant.TenantId }
            Write-DeckhandStatus -Message 'Connecting to Exchange Online'
            Connect-DeckhandExchange -Organization $org -UserPrincipalName $context.Tech
            $connected.Exchange = $true
        }
        if ($task.Connections -contains 'SharePoint') {
            # SharePoint Online Management Shell, for what Graph can't do through GDAP (site admins on a
            # OneDrive). Needs the SharePoint Administrator GDAP role.
            if (-not $tenant.SharePointAdminUrl) {
                if (-not $connected.Graph) { throw 'A SharePoint task must also list Graph in Connections.' }
                $tenant.SharePointAdminUrl = Get-DeckhandSharePointAdminUrl -InitialDomain $tenant.InitialDomain
            }
            Write-DeckhandStatus -Message 'Connecting to SharePoint Online'
            Connect-DeckhandSharePoint -AdminUrl $tenant.SharePointAdminUrl -TenantId $tenant.TenantId
            $connected.SharePoint = $true
        }
        if ($task.Connections -contains 'Teams') {
            if (-not $tenant.TenantId) { throw 'No client tenant chosen for Microsoft Teams.' }
            Write-DeckhandStatus -Message 'Connecting to Microsoft Teams'
            Connect-DeckhandTeams -TenantId $tenant.TenantId -AccountId $context.Tech | Out-Null
            $connected.Teams = $true
        }

        # Bulk rows name the user by UPN or email only: resolve to one exact user before the task sees it.
        if ($context.Target -and $context.Target.lookup -and -not $context.Target.id) {
            $context.Target = Resolve-DeckhandTargetUser -Lookup ([string]$context.Target.lookup) -UseGraph:$connected.Graph
            $logRun.Target = $context.Target.userPrincipalName
            Write-DeckhandEvent -Event ([ordered]@{ type = 'target'; target = $context.Target })
        }

        # Load the task's functions into this scope.
        . $task.ScriptPath

        if ($req.mode -eq 'query') {
            Write-DeckhandStatus -Message 'Reading'
            Write-DeckhandTrace -Kind section -Command 'Read (changes nothing)' -NoResponse
            $q = Invoke-Query -Context $context
            if ($q -isnot [System.Collections.IDictionary]) { $q = @{ Data = $q; Text = '' } }
            Write-DeckhandEvent -Event ([ordered]@{ type = 'data'; data = $q.Data; text = [string]$q.Text })
            Write-DeckhandLog -Run $logRun -Entry ([ordered]@{ event = 'query'; result = 'done' })
        } else {
            Write-DeckhandStatus -Message 'Checking (read-only)'
            Write-DeckhandTrace -Kind section -Command 'Check current state (changes nothing)' -NoResponse
            $pre = Invoke-Preflight -Context $context
            if ($pre -isnot [System.Collections.IDictionary]) { throw 'Invoke-Preflight must return @{ Card = ...; Steps = @(...) }.' }
            $steps = @($pre.Steps | Where-Object { $_ })
            $steps = Set-DeckhandStepPermission -Steps $steps -Granted @($tenant.Roles)
            if ($req.mode -eq 'preflight') {
                Write-DeckhandEvent -Event ([ordered]@{ type = 'preflight'; card = $pre.Card; steps = @($steps); notes = @($pre.Notes) })
            } else {
                $steps = Merge-DeckhandSelection -Steps $steps -Selections $req.selections
                $context.Steps = @($steps)
                $context.Card = $pre.Card
                $results = [Collections.Generic.List[object]]::new()
                if ($context.DryRun) {
                    foreach ($s in $steps | Where-Object enabled) {
                        $r = New-DeckhandStepResult -Id $s.id -Title $s.title -Status planned -Message $s.detail
                        $results.Add($r); Write-DeckhandEvent -Event $r
                    }
                } else {
                    Write-DeckhandTrace -Kind section -Command 'Make the changes' -NoResponse
                    try {
                        Invoke-Task -Context $context | ForEach-Object {
                            if ($_ -is [System.Collections.IDictionary] -and $_.type -eq 'step') {
                                $results.Add($_)
                                Write-DeckhandEvent -Event $_
                                Write-DeckhandLog -Run $logRun -Entry ([ordered]@{ event = 'step'; step = $_.id; title = $_.title; result = $_.status; message = $_.message; error = $_.error })
                            }
                        }
                    } catch {
                        $status = 'failed'
                        $r = New-DeckhandStepResult -Id 'task' -Title 'Task stopped early' -Status failed -ErrorText (Get-DeckhandErrorText -ErrorRecord $_)
                        $results.Add($r); Write-DeckhandEvent -Event $r
                        Write-DeckhandLog -Run $logRun -Entry ([ordered]@{ event = 'step'; step = 'task'; result = 'failed'; error = $r.error })
                    }
                }
                $final = Complete-DeckhandResult -Steps $steps -Results $results.ToArray()
                Write-DeckhandEvent -Event ([ordered]@{ type = 'result'; steps = @($final); notes = @($pre.Notes); card = $pre.Card })
                if (@($final | Where-Object { $_.status -eq 'failed' }).Count -and $status -eq 'completed') { $status = 'completedWithErrors' }
            }
        }
    } catch {
        $status = 'failed'
        $msg = Get-DeckhandErrorText -ErrorRecord $_
        Write-DeckhandEvent -Event ([ordered]@{ type = 'error'; message = $msg })
        Write-DeckhandLog -Run $logRun -Entry ([ordered]@{ event = 'error'; error = $msg })
    } finally {
        if ($connected.Exchange -or $connected.SharePoint -or $connected.Teams) { Write-DeckhandTrace -Kind section -Command 'Sign out' -NoResponse }
        if ($connected.Exchange) { try { Disconnect-ExchangeOnline -Confirm:$false -ErrorAction SilentlyContinue | Out-Null } catch { } }
        if ($connected.SharePoint) { try { Disconnect-SPOService -ErrorAction SilentlyContinue | Out-Null } catch { } }
        if ($connected.Teams) { try { Disconnect-MicrosoftTeams -ErrorAction SilentlyContinue | Out-Null } catch { } }
        # No Disconnect-MgGraph: it would clear the engineer's cached sign-in and force a new MFA
        # prompt on every run. The Graph session ends when this process exits.
        Write-DeckhandEvent -Event ([ordered]@{ type = 'end'; status = $status })
        Write-DeckhandLog -Run $logRun -Entry ([ordered]@{ event = 'end'; result = $status })
        if ($tracing) { Disable-DeckhandCommandTrace }
        $script:DeckhandRunFolder = $null
    }
}
