# Entry point of a Deckhand bulk process. Started by Start-DeckhandBulk as:
#   pwsh -NoLogo -NoProfile -File bulk.ps1 -RunFolder <folder>
# Checks or runs one action task for every CSV row, one worker process per row in turn, and
# writes one 'row' event per row to <folder>\events.jsonl. It never signs in to a tenant itself.
param([Parameter(Mandatory)][string]$RunFolder)
$ErrorActionPreference = 'Stop'
try {
    Import-Module (Join-Path $PSScriptRoot '..\Deckhand.Core\Deckhand.Core.psd1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\Deckhand.M365\Deckhand.M365.psd1') -Force   # names only: no sign-in here
    Import-Module (Join-Path $PSScriptRoot 'Deckhand.Worker.psd1') -Force
    Invoke-DeckhandBulkHost -RunFolder $RunFolder
    exit 0
} catch {
    $line = @{ type = 'end'; status = 'failed'; error = "Bulk run crashed: $($_.Exception.Message)"; at = [DateTime]::UtcNow.ToString('o') } | ConvertTo-Json -Compress
    [IO.File]::AppendAllText((Join-Path $RunFolder 'events.jsonl'), $line + "`n")
    ($_ | Out-String) | Set-Content -Path (Join-Path $RunFolder 'crash.txt')
    exit 1
}
