function Enable-DeckhandCommandTrace {
    <#
    .SYNOPSIS
        Records every Exchange Online, Teams, SharePoint and Microsoft Graph module command a task runs
        (with its parameters and what it returned) in the run transcript. Worker side only.
    .DESCRIPTION
        Uses PowerShell's own command lookup event ($ExecutionContext.InvokeCommand.PostCommandLookupAction):
        when a command from one of those modules is looked up, the call goes through a small pass-through
        wrapper that runs the real command unchanged and writes a transcript entry afterwards. Nothing is
        written to disk except the transcript, no code is generated from text, and tasks need no changes.
        Commands called while another traced command is running (the modules' own internals) are not
        wrapped, so only what the task asked for is shown.
        Invoke-MgGraphRequest is left alone: Invoke-DeckhandGraph records Graph requests itself.
        Disable-DeckhandCommandTrace undoes it; the worker host calls both.
    .PARAMETER ModulePattern
        Regex on the command's module name or module path. Tests point it at a fake module.
    #>
    [CmdletBinding()]
    param(
        [string]$ModulePattern = '(?i)^(tmpEXO_|tmp_)|ExchangeOnlineManagement|Microsoft\.Exchange\.|MicrosoftTeams|Microsoft\.Teams\.|Microsoft\.Online\.SharePoint\.PowerShell|Microsoft\.Graph\.Authentication',
        [string[]]$ExcludeCommand = @('Invoke-MgGraphRequest')
    )
    $script:DeckhandTraceState = @{
        Depth = 0; Pattern = $ModulePattern; Exclude = $ExcludeCommand; Kinds = @{}; Specs = @{}
        Previous = $ExecutionContext.InvokeCommand.PostCommandLookupAction
    }
    $ExecutionContext.InvokeCommand.PostCommandLookupAction = {
        param($Name, $LookupArgs)
        $s = $script:DeckhandTraceState
        if (-not $s -or $s.Depth -gt 0) { return }
        $c = $LookupArgs.Command
        if (-not $c -or ($c.CommandType -ne 'Function' -and $c.CommandType -ne 'Cmdlet')) { return }
        if ($s.Exclude -contains $c.Name) { return }
        $kind = Get-DeckhandTraceKind -Command $c
        if (-not $kind) { return }
        try { $LookupArgs.CommandScriptBlock = New-DeckhandTraceWrapper -Command $c -Kind $kind } catch { }  # unwrapped still works
    }
}
