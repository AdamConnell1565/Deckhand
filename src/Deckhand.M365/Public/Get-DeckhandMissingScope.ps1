function Get-DeckhandMissingScope {
    <#
    .SYNOPSIS
        Returns the Graph scopes in -Required that the token's scopes (-Granted) don't cover.
    .DESCRIPTION
        Deckhand signs in without asking for scopes (Connect-MgGraph's default, ".default"), so the token
        carries whatever Microsoft Graph Command Line Tools is already approved for in that tenant. This
        compares that with what a task needs. A broader scope covers a narrower one:
        - X.ReadWrite.Y covers X.Read.Y (User.ReadWrite.All covers User.Read.All);
        - Directory.Read.All / Directory.ReadWrite.All cover reading users, groups, members, the
          organisation, domains and directory roles;
        - User.Read.All / User.ReadWrite.All cover User.Read (your own profile).
        Matching ignores case.
    #>
    [CmdletBinding()]
    param([string[]]$Granted, [string[]]$Required)
    $have = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($g in @($Granted)) { if ($g) { [void]$have.Add($g.Trim()) } }
    $directoryReads = 'User.Read.All', 'Group.Read.All', 'GroupMember.Read.All', 'Organization.Read.All', 'Domain.Read.All', 'RoleManagement.Read.Directory', 'Directory.Read.All'
    $missing = foreach ($r in @($Required | Where-Object { $_ } | Select-Object -Unique)) {
        if ($have.Contains($r)) { continue }
        if ($r -match '^(?<a>.+)\.Read\.(?<b>.+)$' -and $have.Contains("$($Matches.a).ReadWrite.$($Matches.b)")) { continue }
        if ($r -eq 'User.Read' -and ($have.Contains('User.Read.All') -or $have.Contains('User.ReadWrite.All'))) { continue }
        if ($r -in $directoryReads -and ($have.Contains('Directory.Read.All') -or $have.Contains('Directory.ReadWrite.All'))) { continue }
        $r
    }
    @($missing)
}
