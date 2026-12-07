function Remove-DeckhandOldData {
    <#
    .SYNOPSIS
        Deletes run logs older than LogRetentionDays (default 90) and run folders older than 1 day.
        Called once at app start.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([int]$RetentionDays = (Get-DeckhandSetting -Name LogRetentionDays))
    $cutoff = (Get-Date).AddDays(-$RetentionDays)
    Get-ChildItem -Path (Get-DeckhandPath -Kind Logs) -Filter '*.jsonl' -File -ErrorAction SilentlyContinue |
        Where-Object LastWriteTime -lt $cutoff |
        ForEach-Object { if ($PSCmdlet.ShouldProcess($_.FullName, 'Delete old log')) { Remove-Item $_.FullName -Force } }
    # Run folders hold live progress and the result (which can include a password): keep them briefly.
    Get-ChildItem -Path (Get-DeckhandPath -Kind Runs) -Directory -ErrorAction SilentlyContinue |
        Where-Object LastWriteTime -lt (Get-Date).AddDays(-1) |
        ForEach-Object { if ($PSCmdlet.ShouldProcess($_.FullName, 'Delete old run folder')) { Remove-Item $_.FullName -Recurse -Force } }
}
