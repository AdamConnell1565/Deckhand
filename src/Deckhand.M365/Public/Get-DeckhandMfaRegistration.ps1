function Get-DeckhandMfaRegistration {
    <#
    .SYNOPSIS
        Which users have an MFA method registered, and which methods.
    .DESCRIPTION
        Uses Microsoft's registration report (/reports/authenticationMethods/userRegistrationDetails),
        which needs Entra ID P1 in the client. Without it, falls back to reading each user's
        authentication methods, for the users given in -UserId (up to -MaxPerUser of them).
    .OUTPUTS
        @{ Source = 'report' | 'perUser'; Note = '...'; Users = @{ <userId> = @{ IsMfaRegistered; Methods; SmsOnly } } }
        A user missing from Users could not be read.
    #>
    [CmdletBinding()]
    param(
        [string[]]$UserId = @(),
        [int]$MaxPerUser = 1000
    )
    $result = @{ Source = 'report'; Note = ''; Users = @{} }
    $weak = @('mobilePhone', 'alternateMobilePhone', 'officePhone', 'phone', 'sms', 'voice')
    try {
        $rows = Invoke-DeckhandGraph -Uri '/v1.0/reports/authenticationMethods/userRegistrationDetails' -All
        foreach ($r in $rows) {
            $methods = @($r.methodsRegistered | Where-Object { $_ })
            $mfaMethods = @($methods | Where-Object { $_ -notin 'email', 'password', 'securityQuestion' })
            $result.Users[[string]$r.id] = @{
                IsMfaRegistered = [bool]$r.isMfaRegistered
                Methods         = $methods
                SmsOnly         = [bool]$r.isMfaRegistered -and $mfaMethods.Count -gt 0 -and -not @($mfaMethods | Where-Object { $_ -notin $weak }).Count
            }
        }
        return $result
    } catch {
        $reason = Get-DeckhandErrorText -ErrorRecord $_
    }

    $result.Source = 'perUser'
    $result.Note = if ($reason -match 'premium|licen[cs]e|NonPremium') {
        "Microsoft's MFA registration report needs Entra ID P1, so methods were read user by user."
    } else { "Microsoft's MFA registration report couldn't be read ($reason), so methods were read user by user." }

    $mfaTypes = @{
        '#microsoft.graph.microsoftAuthenticatorAuthenticationMethod' = 'microsoftAuthenticator'
        '#microsoft.graph.phoneAuthenticationMethod'                  = 'phone'
        '#microsoft.graph.fido2AuthenticationMethod'                  = 'fido2'
        '#microsoft.graph.softwareOathAuthenticationMethod'           = 'softwareOath'
        '#microsoft.graph.hardwareOathAuthenticationMethod'           = 'hardwareOath'
        '#microsoft.graph.windowsHelloForBusinessAuthenticationMethod' = 'windowsHelloForBusiness'
        '#microsoft.graph.platformCredentialAuthenticationMethod'     = 'platformCredential'
    }
    $ids = @($UserId | Where-Object { $_ } | Select-Object -Unique)
    if ($ids.Count -gt $MaxPerUser) {
        $result.Note += " Only the first $MaxPerUser users were read."
        $ids = $ids[0..($MaxPerUser - 1)]
    }
    $i = 0
    foreach ($id in $ids) {
        $i++
        if ($i % 25 -eq 0 -and (Get-Command Write-DeckhandStatus -ErrorAction SilentlyContinue)) { Write-DeckhandStatus -Message "Reading MFA methods ($i of $($ids.Count))" }
        try {
            $m = Invoke-DeckhandGraph -Uri "/v1.0/users/$id/authentication/methods" -All
        } catch { continue }
        $names = @($m | ForEach-Object { $mfaTypes[[string]$_.'@odata.type'] } | Where-Object { $_ })
        $result.Users[[string]$id] = @{
            IsMfaRegistered = $names.Count -gt 0
            Methods         = $names
            SmsOnly         = $names.Count -gt 0 -and -not @($names | Where-Object { $_ -ne 'phone' }).Count
        }
    }
    $result
}
