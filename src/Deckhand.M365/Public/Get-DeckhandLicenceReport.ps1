function Get-DeckhandLicenceReport {
    <#
    .SYNOPSIS
        Licence counts per SKU plus licences held by blocked accounts, shared mailboxes and (optionally)
        people who haven't signed in for a while. Graph only.
    .DESCRIPTION
        Used by report.licence-summary and the all-clients licence sweep, so keep the output shape.
        Pass the Entra object ids of shared mailboxes in -SharedMailboxIds when you have them (from
        Exchange, ExternalDirectoryObjectId); without them, licensed shared mailboxes that can't sign
        in show up under BlockedUsers.
        -IncludeSignInActivity reads signInActivity, which needs Entra ID P1. Without P1, Graph refuses;
        SignInActivity is then 'needsP1' and everything else is still returned.
    .OUTPUTS
        @{ Skus = @(@{ SkuId; SkuPartNumber; Name; Purchased; Assigned; Free; Suspended; Warning; Status; Paid })
           BlockedUsers = @(@{ Id; DisplayName; UserPrincipalName; Licences })
           SharedMailboxes = @(same); InactiveUsers = @(same + LastSignIn)
           SignInActivity = 'ok' | 'needsP1' | 'notRequested'; Notes = @() }
    #>
    [CmdletBinding()]
    param(
        [string[]]$SharedMailboxIds = @(),
        [switch]$IncludeSignInActivity,
        [ValidateRange(1, 3650)][int]$InactiveDays = 90
    )
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $notes = [Collections.Generic.List[string]]::new()

    # Free, self-service, viral and trial SKUs: never counted as paid or as spare.
    $freeParts = @(
        'FLOW_FREE', 'POWER_BI_STANDARD', 'TEAMS_EXPLORATORY', 'WINDOWS_STORE', 'POWERAPPS_VIRAL'
        'CCIBOTS_PRIVPREV_VIRAL', 'POWERAPPS_DEV', 'MCOPSTNC', 'STREAM', 'RIGHTSMANAGEMENT_ADHOC'
        'PROJECT_MADEIRA_PREVIEW_IW_SKU', 'TEAMS_FREE'
    )
    $toInt = { param($v) if ($null -eq $v) { 0 } else { [int]$v } }

    # Licences bought.
    $skus = [Collections.Generic.List[object]]::new()
    $nameById = @{}
    # -All returns one array object: assign first, then @(), or the array ends up nested.
    $raw = Invoke-DeckhandGraph -Uri '/v1.0/subscribedSkus' -All
    foreach ($s in @($raw)) {
        if (-not $s -or $s.appliesTo -eq 'Company') { continue }
        $part = [string]$s.skuPartNumber
        $name = Get-DeckhandSkuName -SkuPartNumber $part
        $nameById[[string]$s.skuId] = $name
        $enabled = & $toInt $s.prepaidUnits.enabled
        $consumed = & $toInt $s.consumedUnits
        $paid = -not ($part -in $freeParts -or $part -match '_VIRAL$|_TRIAL$|FREE' -or $enabled -ge 10000)
        $skus.Add(@{
                SkuId = [string]$s.skuId; SkuPartNumber = $part; Name = $name
                Purchased = $enabled; Assigned = $consumed; Free = [Math]::Max(0, $enabled - $consumed)
                Suspended = & $toInt $s.prepaidUnits.suspended; Warning = & $toInt $s.prepaidUnits.warning
                Status = [string]$s.capabilityStatus; Paid = $paid
            })
    }
    $skus = @($skus | Sort-Object { $_.Name }, { $_.SkuPartNumber })
    foreach ($s in $skus) {
        $n = $s.Warning
        if ($n -gt 0) { $notes.Add("$n x $($s.Name) $(if ($n -eq 1) { 'has' } else { 'have' }) expired and $(if ($n -eq 1) { 'is' } else { 'are' }) in the grace period: renew or reduce the subscription") }
        $n = $s.Suspended
        if ($n -gt 0) { $notes.Add("$n x $($s.Name) $(if ($n -eq 1) { 'is' } else { 'are' }) disabled after expiry and will be removed unless renewed") }
    }

    # Users with licences.
    $base = 'id,displayName,userPrincipalName,accountEnabled,assignedLicenses,userType,createdDateTime'
    $signIn = 'notRequested'
    $users = @()
    if ($IncludeSignInActivity) {
        try {
            $users = Invoke-DeckhandGraph -Uri "/v1.0/users?`$select=$base,signInActivity" -All
            $signIn = 'ok'
        } catch {
            $signIn = 'needsP1'
            $msg = "$($_.Exception.Message)"
            if ($msg -match 'premium|B2C') { $notes.Add('Last sign-in not checked: needs Entra ID P1') }
            else { $notes.Add("Last sign-in not checked: needs Entra ID P1 (Microsoft said: $($msg.Split("`n")[0].Trim()))") }
        }
    }
    if ($signIn -ne 'ok') { $users = Invoke-DeckhandGraph -Uri "/v1.0/users?`$select=$base&`$top=999" -All }

    $toDate = {
        param($v)
        if (-not $v) { return $null }
        if ($v -is [datetime]) { return $v.ToUniversalTime() }
        if ($v -is [datetimeoffset]) { return $v.UtcDateTime }
        $d = [datetime]::MinValue
        if ([datetime]::TryParse([string]$v, $inv, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$d)) { return $d }
        $null
    }
    $shared = @{}
    foreach ($id in @($SharedMailboxIds)) { if ($id) { $shared[([string]$id).ToLowerInvariant()] = $true } }
    $now = (Get-Date).ToUniversalTime()
    $cutoff = $now.AddDays(-$InactiveDays)

    $blocked = [Collections.Generic.List[object]]::new()
    $sharedRows = [Collections.Generic.List[object]]::new()
    $inactive = [Collections.Generic.List[object]]::new()
    foreach ($u in @($users)) {
        if (-not $u) { continue }
        $lic = @($u.assignedLicenses | Where-Object { $_ -and $_.skuId })
        if (-not $lic.Count) { continue }
        $names = @($lic | ForEach-Object { $id = [string]$_.skuId; if ($nameById.ContainsKey($id)) { $nameById[$id] } else { $id } } | Sort-Object -Unique)
        $row = @{ Id = [string]$u.id; DisplayName = [string]$u.displayName; UserPrincipalName = [string]$u.userPrincipalName; Licences = $names }
        if ($shared.ContainsKey(([string]$u.id).ToLowerInvariant())) { $sharedRows.Add($row); continue }
        if ($u.accountEnabled -eq $false) { $blocked.Add($row); continue }
        if ($signIn -ne 'ok') { continue }

        $a = & $toDate $u.signInActivity.lastSignInDateTime
        $b = & $toDate $u.signInActivity.lastNonInteractiveSignInDateTime
        $last = if ($a -and $b) { if ($a -gt $b) { $a } else { $b } } elseif ($a) { $a } else { $b }
        if ($last) {
            if ($last -ge $cutoff) { continue }
        } else {
            $created = & $toDate $u.createdDateTime
            if ($created -and $created -ge $cutoff) { continue }   # new account, not had the chance yet
        }
        $row.LastSignIn = if ($last) { $last.ToString('yyyy-MM-ddTHH:mm:ssZ', $inv) } else { $null }
        $inactive.Add($row)
    }

    $byName = { $_.DisplayName }
    @{
        Skus            = $skus
        BlockedUsers    = @($blocked | Sort-Object $byName)
        SharedMailboxes = @($sharedRows | Sort-Object $byName)
        InactiveUsers   = @($inactive | Sort-Object $byName)
        SignInActivity  = $signIn
        Notes           = $notes.ToArray()
    }
}
