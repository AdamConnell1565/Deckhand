# Entry point of a Deckhand worker process. Started by Start-DeckhandRun as:
#   pwsh -NoLogo -NoProfile -File worker.ps1 -RunFolder <folder>
# Runs one task for one tenant, writes progress to <folder>\events.jsonl, then exits so no session
# stays signed in to a client tenant.
param([Parameter(Mandatory)][string]$RunFolder)
$ErrorActionPreference = 'Stop'
try {
    Import-Module (Join-Path $PSScriptRoot '..\Deckhand.Core\Deckhand.Core.psd1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\Deckhand.M365\Deckhand.M365.psd1') -Force
    Import-Module (Join-Path $PSScriptRoot 'Deckhand.Worker.psd1') -Force
    Invoke-DeckhandWorkerHost -RunFolder $RunFolder
    exit 0
} catch {
    $line = @{ type = 'end'; status = 'failed'; error = "Worker crashed: $($_.Exception.Message)"; at = [DateTime]::UtcNow.ToString('o') } | ConvertTo-Json -Compress
    [IO.File]::AppendAllText((Join-Path $RunFolder 'events.jsonl'), $line + "`n")
    ($_ | Out-String) | Set-Content -Path (Join-Path $RunFolder 'crash.txt')
    exit 1
}
