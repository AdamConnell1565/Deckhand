function Write-DeckhandTrace {
    <#
    .SYNOPSIS
        Adds one command and its response to the current run's transcript (transcript.jsonl in the run
        folder), which the UI shows as "Commands and responses". Safe to call outside a run (does nothing).
    .DESCRIPTION
        Called by Invoke-DeckhandGraph for every Graph request and by the command trace for every Exchange,
        Teams, SharePoint and Graph module command. Task authors don't call it. Secrets are hidden (see
        Protect-DeckhandTraceValue) and long responses are cut. Never throws: a transcript problem must not
        stop a task.
    .PARAMETER Kind
        graph | exchange | teams | sharepoint | powershell
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Kind,
        [Parameter(Mandatory)][string]$Command,
        $Request,
        $Response,
        [switch]$NoResponse,
        [string]$ErrorText,
        [string[]]$Warnings,
        [string]$Note,
        [int]$Milliseconds = -1,
        [string]$RunFolder = $script:DeckhandRunFolder
    )
    if (-not $RunFolder) { return }
    try {
        $script:DeckhandTraceNumber = [int]$script:DeckhandTraceNumber + 1
        $entry = [ordered]@{
            n = $script:DeckhandTraceNumber; at = [DateTime]::UtcNow.ToString('o'); kind = $Kind
            command = Hide-DeckhandTraceSecret -Text $Command
            status = $(if ($ErrorText) { 'error' } else { 'ok' })
        }
        if ($Milliseconds -ge 0) { $entry.ms = $Milliseconds }
        if ($Note) { $entry.note = Hide-DeckhandTraceSecret -Text $Note }
        if ($PSBoundParameters.ContainsKey('Request') -and $null -ne $Request) {
            $r = ConvertTo-DeckhandTraceText -Value $Request
            $entry.request = $r.Text
            if ($r.Truncated) { $entry.requestSize = $r.Size }
        }
        if (-not $NoResponse -and -not $ErrorText) {
            $r = ConvertTo-DeckhandTraceText -Value $Response
            $entry.response = $r.Text
            $entry.responseSize = $r.Size
            if ($r.Truncated) { $entry.truncated = $true }
            if ($null -ne $r.Items) { $entry.count = $r.Items }
        }
        if ($ErrorText) { $entry.error = Hide-DeckhandTraceSecret -Text $ErrorText }
        if ($Warnings) { $entry.warnings = @($Warnings | ForEach-Object { Hide-DeckhandTraceSecret -Text ([string]$_) }) }
        $json = ConvertTo-Json -InputObject $entry -Depth 5 -Compress
        Add-DeckhandFileLine -Path (Join-Path $RunFolder 'transcript.jsonl') -Line $json
    } catch {
        # Never let the transcript stop a task.
    }
}
