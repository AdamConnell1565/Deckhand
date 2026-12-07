function Get-DeckhandGroupKind {
    <#
    .SYNOPSIS
        Says how membership of a Graph group object can be changed.
    .OUTPUTS
        'm365'     Microsoft 365 group: Graph
        'security' Security group: Graph
        'mail'     Distribution list or mail-enabled security group: Exchange (Add-DistributionGroupMember)
        'dynamic'  Dynamic membership: cannot be changed by hand
        'onPrem'   Synced from on-prem AD: change it there
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Group)
    $types = @($Group.groupTypes)
    if ($Group.onPremisesSyncEnabled) { return 'onPrem' }
    if ($types -contains 'DynamicMembership') { return 'dynamic' }
    if ($types -contains 'Unified') { return 'm365' }
    if ($Group.mailEnabled) { return 'mail' }
    'security'
}
