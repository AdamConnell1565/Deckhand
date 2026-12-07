function Get-DeckhandRunText {
    <#
    .SYNOPSIS
        The plain-text result of a finished run, ready to paste into Autotask.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RunId, [switch]$IncludeSecrets)
    if ($RunId -notmatch '^[\w-]+$') { throw 'Bad run id.' }
    $folder = Join-Path (Get-DeckhandPath -Kind Runs) $RunId
    $req = Get-DeckhandJson -Path (Join-Path $folder 'request.json')
    if (-not $req) { throw 'Run not found.' }
    $events = @(Get-DeckhandRunEvent -RunId $RunId -RevealSecrets:$IncludeSecrets)
    $task = Get-DeckhandTask -Id $req.taskId -IncludeHidden
    $result = $events | Where-Object { $_.type -eq 'result' } | Select-Object -Last 1
    $data = $events | Where-Object { $_.type -eq 'data' } | Select-Object -Last 1
    $signed = $events | Where-Object { $_.type -eq 'signedIn' } | Select-Object -Last 1
    $errors = @($events | Where-Object { $_.type -eq 'error' } | ForEach-Object { $_.message })

    $target = if ($req.target) { $req.target.userPrincipalName ?? $req.target.displayName ?? $req.target.id } else { '' }
    $notes = @(@($result.notes) + @($errors | ForEach-Object { "Error: $_" }) | Where-Object { $_ })
    if ($data -and $data.text -and -not $result) {
        # Query tasks (checks, reports): their text is the result.
        $header = Format-DeckhandResult -Run @{ TaskName = $task.Name; Target = $target; TenantName = $req.tenant.Name; Tech = ($signed.account ?? $req.tech); StartedAt = $req.startedAt; Steps = @(); Notes = $notes }
        $lines = $header -split "`r?`n"
        return (@($lines[0..1]) + @($data.text) + @($notes | ForEach-Object { "[NOTE] $_" })) -join [Environment]::NewLine
    }
    Format-DeckhandResult -IncludeSecrets:$IncludeSecrets -Run @{
        TaskName = $task.Name; Target = $target; TenantName = $req.tenant.Name; Tech = ($signed.account ?? $req.tech)
        StartedAt = $req.startedAt; DryRun = $req.mode -eq 'dryrun'; Steps = @($result.steps); Notes = $notes
    }
}
