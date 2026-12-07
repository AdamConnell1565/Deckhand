function Update-DeckhandFromRunEvent {
    <#
    .SYNOPSIS
        Lets the app learn from worker events: saves the tenant list from a GDAP refresh, remembers a
        tenant's .onmicrosoft.com domain, and remembers who is signed in.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RunId, [object[]]$Events = @())
    if (-not $Events) { return }
    $info = Get-DeckhandJson -Path (Join-Path (Join-Path (Get-DeckhandPath -Kind Runs) $RunId) 'run.json')
    foreach ($e in $Events) {
        switch ($e.type) {
            'data' { if ($info.taskId -eq 'system.tenants') { Save-DeckhandTenantCache -Tenants @($e.data) } }
            'tenantInfo' { if ($e.tenantId -and $e.initialDomain) { Set-DeckhandTenantDomain -TenantId $e.tenantId -Domain $e.initialDomain } }
            'signedIn' { if ($e.account -and $e.account -ne (Get-DeckhandSetting -Name LastTech)) { Set-DeckhandSetting -Values @{ LastTech = $e.account } } }
        }
    }
}
