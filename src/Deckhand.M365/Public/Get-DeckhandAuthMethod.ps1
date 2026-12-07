function Get-DeckhandAuthMethod {
    <#
    .SYNOPSIS
        A user's authentication methods with plain names, and the Graph path to remove each one.
    .DESCRIPTION
        Phone numbers are shown by their last three digits only, because card text is pasted into
        tickets. The password method is listed with Removable = $false. IsDefault marks the method
        that matches the user's default sign-in method when Microsoft reports one (beta API; if it
        can't be read, no method is marked).
    .OUTPUTS
        @{ Id; Type; Name; Detail; Label; Removable; Path; IsDefault; Created }
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$UserId)
    $kinds = @{
        'microsoftAuthenticatorAuthenticationMethod'  = @{ Name = 'Microsoft Authenticator'; Path = 'microsoftAuthenticatorMethods'; Pref = 'push' }
        'phoneAuthenticationMethod'                   = @{ Name = 'Phone'; Path = 'phoneMethods' }
        'fido2AuthenticationMethod'                   = @{ Name = 'Passkey or security key'; Path = 'fido2Methods' }
        'softwareOathAuthenticationMethod'            = @{ Name = 'Authenticator app code'; Path = 'softwareOathMethods'; Pref = 'oath' }
        'temporaryAccessPassAuthenticationMethod'     = @{ Name = 'Temporary Access Pass'; Path = 'temporaryAccessPassMethods' }
        'emailAuthenticationMethod'                   = @{ Name = 'Email (password reset only)'; Path = 'emailMethods' }
        'windowsHelloForBusinessAuthenticationMethod' = @{ Name = 'Windows Hello for Business'; Path = 'windowsHelloForBusinessMethods' }
        'platformCredentialAuthenticationMethod'      = @{ Name = 'Platform credential (Mac)'; Path = 'platformCredentialMethods' }
        'passwordAuthenticationMethod'                = @{ Name = 'Password'; Path = '' }
    }
    $methods = Invoke-DeckhandGraph -Uri "/v1.0/users/$UserId/authentication/methods" -All

    $pref = $null
    try {
        $sp = Invoke-DeckhandGraph -Uri "/beta/users/$UserId/authentication/signInPreferences"
        if (-not $sp.isSystemPreferredAuthenticationMethodEnabled) { $pref = $sp.userPreferredMethodForSecondaryAuthentication }
    } catch { $pref = $null }

    foreach ($m in $methods) {
        $type = ([string]$m.'@odata.type') -replace '^#microsoft\.graph\.', ''
        $k = $kinds[$type]
        $name = if ($k) { $k.Name } else { $type -replace 'AuthenticationMethod$', '' }
        $detail = switch ($type) {
            'microsoftAuthenticatorAuthenticationMethod' { $m.displayName }
            'phoneAuthenticationMethod' {
                $digits = ([string]$m.phoneNumber) -replace '\D', ''
                $end = if ($digits.Length -ge 3) { $digits.Substring($digits.Length - 3) } else { '' }
                $kind = switch ($m.phoneType) { 'mobile' { 'mobile' } 'alternateMobile' { 'alternate mobile' } 'office' { 'office' } default { $m.phoneType } }
                (@($kind, $(if ($end) { "ending $end" })) | Where-Object { $_ }) -join ', '
            }
            'fido2AuthenticationMethod' { @($m.displayName, $m.model | Where-Object { $_ }) -join ', ' }
            'emailAuthenticationMethod' { $m.emailAddress }
            'windowsHelloForBusinessAuthenticationMethod' { $m.displayName }
            'platformCredentialAuthenticationMethod' { $m.displayName }
            'temporaryAccessPassAuthenticationMethod' { if ($m.lifetimeInMinutes) { "$($m.lifetimeInMinutes) minutes" } }
            default { '' }
        }
        $isDefault = $false
        if ($pref -and $k) {
            if ($k.Pref -and $k.Pref -eq $pref) { $isDefault = $true }
            if ($type -eq 'phoneAuthenticationMethod') {
                $isDefault = ($pref -eq 'sms' -and $m.phoneType -eq 'mobile') -or ($pref -eq 'voiceMobile' -and $m.phoneType -eq 'mobile') -or
                    ($pref -eq 'voiceAlternateMobile' -and $m.phoneType -eq 'alternateMobile') -or ($pref -eq 'voiceOffice' -and $m.phoneType -eq 'office')
            }
        }
        $label = if ($detail) { "$name ($detail)" } else { $name }
        [ordered]@{
            Id        = [string]$m.id
            Type      = $type
            Name      = $name
            Detail    = [string]$detail
            Label     = $label
            Removable = [bool]($k -and $k.Path)
            Path      = if ($k -and $k.Path) { "/v1.0/users/$UserId/authentication/$($k.Path)/$($m.id)" } else { '' }
            IsDefault = $isDefault
            Created   = $m.createdDateTime
        }
    }
}
