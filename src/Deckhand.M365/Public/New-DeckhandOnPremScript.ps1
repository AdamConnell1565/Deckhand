function New-DeckhandOnPremScript {
    <#
    .SYNOPSIS
        PowerShell lines an engineer runs on a domain controller (or with RSAT) to do on-prem what Deckhand
        can't do in the cloud for a synced user. Pure: builds text only, connects to nothing.
    .PARAMETER User
        Graph user with onPremisesSamAccountName / onPremisesUserPrincipalName / userPrincipalName / displayName.
    .PARAMETER Actions
        Any of: Disable, ResetPassword, HideFromGal, RemoveGroups, ClearManager, Move, Sync.
    .PARAMETER Groups
        Synced groups to remove the user from: @{ displayName; onPremisesSamAccountName }.
    .PARAMETER TargetOu
        Distinguished name of the OU for Move, e.g. 'OU=Leavers,DC=contoso,DC=local'.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$User,
        [string[]]$Actions = @(),
        [object[]]$Groups = @(),
        [string]$TargetOu = ''
    )
    $q = { param($s) "'" + ([string]$s).Replace("'", "''") + "'" }
    $sam = [string]$User.onPremisesSamAccountName
    $upn = if ($User.onPremisesUserPrincipalName) { [string]$User.onPremisesUserPrincipalName } else { [string]$User.userPrincipalName }
    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add("# On-prem steps for $($User.displayName) ($upn), from Deckhand.")
    $lines.Add('# Run in PowerShell on a domain controller, or a PC with RSAT, as an account that can change this user.')
    $lines.Add('Import-Module ActiveDirectory')
    if ($sam) { $lines.Add("`$u = Get-ADUser -Identity $(& $q $sam) -Properties MemberOf") }
    else { $lines.Add("`$u = Get-ADUser -Filter `"UserPrincipalName -eq $(& $q $upn)`" -Properties MemberOf") }
    $lines.Add("if (-not `$u) { throw 'User not found in AD' }")

    if ($Actions -contains 'Disable') {
        $lines.Add(''); $lines.Add('# Block sign-in'); $lines.Add('Disable-ADAccount -Identity $u')
    }
    if ($Actions -contains 'ResetPassword') {
        $lines.Add(''); $lines.Add('# Reset password (you type it; must change at next sign-in)')
        $lines.Add("Set-ADAccountPassword -Identity `$u -Reset -NewPassword (Read-Host -AsSecureString 'New password')")
        $lines.Add('Set-ADUser -Identity $u -ChangePasswordAtLogon $true')
    }
    if ($Actions -contains 'HideFromGal') {
        $lines.Add(''); $lines.Add('# Hide from address lists (needs the Exchange attributes in AD; with no Exchange schema, skip this)')
        $lines.Add("Set-ADUser -Identity `$u -Replace @{ msExchHideFromAddressLists = `$true }")
    }
    if ($Actions -contains 'RemoveGroups') {
        $lines.Add('')
        if ($Groups.Count) {
            $lines.Add("# Remove from synced groups ($($Groups.Count))")
            foreach ($g in $Groups) {
                $id = if ($g.onPremisesSamAccountName) { $g.onPremisesSamAccountName } else { $g.displayName }
                $lines.Add("Remove-ADGroupMember -Identity $(& $q $id) -Members `$u -Confirm:`$false")
            }
        } else { $lines.Add('# Remove from synced groups: none found') }
    }
    if ($Actions -contains 'ClearManager') {
        $lines.Add(''); $lines.Add('# Clear manager'); $lines.Add('Set-ADUser -Identity $u -Clear manager')
    }
    if ($Actions -contains 'Move' -and $TargetOu) {
        $lines.Add(''); $lines.Add('# Move to the leavers OU (check it is in sync scope if the mailbox must stay)')
        $lines.Add("Move-ADObject -Identity `$u.DistinguishedName -TargetPath $(& $q $TargetOu)")
    }
    if ($Actions -contains 'Sync') {
        $lines.Add(''); $lines.Add('# Push the changes to Microsoft 365 now. Run on the Entra Connect server:')
        $lines.Add('# Start-ADSyncSyncCycle -PolicyType Delta')
    }
    $lines -join "`n"
}
