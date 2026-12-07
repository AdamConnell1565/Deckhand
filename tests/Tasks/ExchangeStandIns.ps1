# Dot-source from a task test's BeforeAll, after Initialize-DeckhandTest:
#   . (Join-Path $PSScriptRoot 'ExchangeStandIns.ps1')
#   Set-ExchangeStandIn 'Add-DistributionGroupMember' 'Identity', 'Member'
# The shared stand-ins in TestHelpers.psm1 take any arguments, so a Mock -ParameterFilter can't see
# named values like $Identity. This replaces a stand-in with one that names the parameters you list
# (still throwing if called unmocked). Other arguments (-Confirm:$false, switches) are still accepted.

function Set-ExchangeStandIn {
    param([Parameter(Mandatory)][string]$Name, [string[]]$Parameters = @('Identity'))
    $params = @($Parameters | ForEach-Object { "`$$_" }) + '[Parameter(ValueFromRemainingArguments)]$Rest'
    $body = "[CmdletBinding()] param($($params -join ', ')) throw 'Test called $Name without mocking it.'"
    Set-Item -Path "function:global:$Name" -Value ([scriptblock]::Create($body))
}
