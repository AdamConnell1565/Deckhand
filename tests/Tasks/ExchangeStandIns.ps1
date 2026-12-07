# Dot-source from a task test's BeforeAll, after Initialize-DeckhandTest:
#   . (Join-Path $PSScriptRoot 'ExchangeStandIns.ps1')
#   Set-ExchangeStandIn 'Add-DistributionGroupMember' 'Identity', 'Member'
# and call Restore-ExchangeStandIn in AfterAll.
# The shared stand-ins in TestHelpers.psm1 already name the common parameters ($Identity, $Type, ...).
# Use this only for a parameter they don't list: it replaces a stand-in with one that names the parameters you list
# (still throwing if called unmocked). Other arguments (-Confirm:$false, switches) are still accepted.
# Stand-ins are global, so Restore-ExchangeStandIn puts the generic ones back for the next test file.

$script:ReplacedStandIns = [Collections.Generic.List[string]]::new()

function Set-ExchangeStandIn {
    param([Parameter(Mandatory)][string]$Name, [string[]]$Parameters = @('Identity'))
    $params = @($Parameters | ForEach-Object { "`$$_" }) + '[Parameter(ValueFromRemainingArguments)]$Rest'
    $body = "[CmdletBinding()] param($($params -join ', ')) throw 'Test called $Name without mocking it.'"
    Set-Item -Path "function:global:$Name" -Value ([scriptblock]::Create($body))
    if (-not $script:ReplacedStandIns.Contains($Name)) { $script:ReplacedStandIns.Add($Name) }
}

function Restore-ExchangeStandIn {
    # Puts back the shared stand-ins from TestHelpers.psm1 (which name the common parameters).
    foreach ($name in $script:ReplacedStandIns) { Reset-DeckhandStandIn -Name $name }
    $script:ReplacedStandIns.Clear()
}
