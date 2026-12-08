function Start-DeckhandSignIn {
    <#
    .SYNOPSIS
        Opens the visible sign-in window (tools\SignIn-Deckhand.ps1). Returns the request id that the
        window writes into signin.json when it finishes.
    .DESCRIPTION
        A normal console window, not a hidden worker: the Graph module signs in through WAM on Windows,
        which needs a window for its account picker, MFA and consent prompts.
    #>
    [CmdletBinding()]
    param([string]$TenantId, [string]$TenantName, [string[]]$Scopes)
    $requestId = [guid]::NewGuid().ToString()
    $script = Join-Path (Get-DeckhandPath -Kind AppRoot) 'tools/SignIn-Deckhand.ps1'
    $argList = @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$script`"", '-RequestId', $requestId)
    if ($TenantId) { $argList += @('-TenantId', $TenantId) }
    $Scopes = @($Scopes | Where-Object { $_ -match '^[A-Za-z0-9.]+$' })
    if ($Scopes) { $argList += @('-Scopes', ($Scopes -join ',')) }
    if ($TenantName) { $argList += @('-TenantName', "`"$($TenantName -replace '"', '')`"") }
    $file = Join-Path (Get-DeckhandPath -Kind Data) 'signin.json'
    Write-DeckhandJsonFile -Path $file -InputObject @{ status = 'starting'; requestId = $requestId; tenantId = $TenantId; at = [DateTime]::UtcNow.ToString('o') }
    Start-Process -FilePath (Get-DeckhandPwshPath) -ArgumentList $argList | Out-Null
    $requestId
}
