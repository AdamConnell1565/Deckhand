function Get-DeckhandUserMailGroup {
    <#
    .SYNOPSIS
        Mail groups the user is a direct member of: distribution lists, Microsoft 365 groups and
        mail-enabled security groups. Dynamic and on-prem-synced groups are marked as not changeable here.
    .OUTPUTS
        @{ Id; Name; Mail; Kind = 'Microsoft 365 group'|'Distribution list'|'Mail-enabled security group'; Dynamic; Synced; Changeable; Why }
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$UserId)
    $groups = Invoke-DeckhandGraph -Uri "/v1.0/users/$UserId/memberOf/microsoft.graph.group?`$select=id,displayName,mail,mailEnabled,securityEnabled,groupTypes,onPremisesSyncEnabled" -All
    $out = foreach ($g in $groups) {
        $unified = @($g.groupTypes) -contains 'Unified'
        if (-not ($g.mailEnabled -or $unified)) { continue }
        $kind = if ($unified) { 'Microsoft 365 group' } elseif ($g.securityEnabled) { 'Mail-enabled security group' } else { 'Distribution list' }
        $dynamic = @($g.groupTypes) -contains 'DynamicMembership'
        $synced = [bool]$g.onPremisesSyncEnabled
        $why = if ($dynamic) { 'Dynamic membership: change the rule or the user''s attributes instead' } elseif ($synced) { 'Synced from on-prem AD: remove there' } else { '' }
        [ordered]@{ Id = $g.id; Name = $g.displayName; Mail = $g.mail; Kind = $kind; Dynamic = $dynamic; Synced = $synced; Changeable = -not ($dynamic -or $synced); Why = $why }
    }
    @($out | Sort-Object { $_.Kind }, { $_.Name })
}
