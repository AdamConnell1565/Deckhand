# Entry point of a Deckhand sweep process. Started by Start-DeckhandSweep as:
#   pwsh -NoLogo -NoProfile -File sweep.ps1 -RunFolder <folder>
# Runs one query task for every client in the request, one worker process per client in turn, and
# writes one 'tenant' event per client to <folder>\events.jsonl. It never signs in to a tenant itself.
param([Parameter(Mandatory)][string]$RunFolder)
$ErrorActionPreference = 'Stop'
try {
    Import-Module (Join-Path $PSScriptRoot '..\Deckhand.Core\Deckhand.Core.psd1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\Deckhand.M365\Deckhand.M365.psd1') -Force   # names only: no sign-in here
    Import-Module (Join-Path $PSScriptRoot 'Deckhand.Worker.psd1') -Force
    Invoke-DeckhandSweepHost -RunFolder $RunFolder
    exit 0
} catch {
    $line = @{ type = 'end'; status = 'failed'; error = "Sweep crashed: $($_.Exception.Message)"; at = [DateTime]::UtcNow.ToString('o') } | ConvertTo-Json -Compress
    [IO.File]::AppendAllText((Join-Path $RunFolder 'events.jsonl'), $line + "`n")
    ($_ | Out-String) | Set-Content -Path (Join-Path $RunFolder 'crash.txt')
    exit 1
}
