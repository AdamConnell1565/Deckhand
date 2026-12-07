BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'user.offboard')

    $script:E3 = '05e9a617-0261-4cee-bb44-138d3ef5d965'
    $script:Visio = 'c5928f49-12ba-48f7-ada3-0d743a3601d5'
    $script:EMS = 'efccb6f7-5641-4e0e-bd10-b4976e1bf68e'

    function Set-Scenario {
        param([string]$Type = 'UserMailbox', [long]$Size = 10GB, [bool]$Synced = $false, [string[]]$AdminRoles = @(), [bool]$ConvertWorks = $true, [bool]$ReturnsPassword = $true)
        $script:calls = [Collections.Generic.List[string]]::new()
        $script:mbx = [ordered]@{ Exists = $true; Error = ''; Type = $Type; SizeBytes = $Size; ArchiveEnabled = $false; LitigationHold = $false; InPlaceHolds = @(); RetentionHold = $false; ComplianceTagHold = $false; DelayHold = $false }
        $script:convertWorks = $ConvertWorks
        $script:returnsPassword = $ReturnsPassword
        $script:user = @{ id = 'u1'; displayName = 'Jane Doe'; userPrincipalName = 'jane@contoso.com'; mail = 'jane@contoso.com'; jobTitle = 'Sales'; accountEnabled = $true
            onPremisesSyncEnabled = $Synced; manager = @{ id = 'm1'; displayName = 'Bob Boss'; userPrincipalName = 'bob@contoso.com'; mail = 'bob@contoso.com' } }
        $script:adminRoles = $AdminRoles
        $script:licences = @(
            [ordered]@{ SkuId = $E3; Name = 'Microsoft 365 E3'; Direct = $true; Groups = @(); HasExchange = $true }
            [ordered]@{ SkuId = $Visio; Name = 'Visio Plan 2'; Direct = $true; Groups = @(); HasExchange = $false }
            [ordered]@{ SkuId = $EMS; Name = 'Enterprise Mobility + Security E3'; Direct = $false; Groups = @(@{ Id = 'g9'; Name = 'EMS users' }); HasExchange = $false }
        )
        $script:groups = @(
            [ordered]@{ Id = 'g1'; Name = 'Sales Team'; Kind = 'Microsoft 365 group'; Changeable = $true; Why = '' }
            [ordered]@{ Id = 'g2'; Name = 'All Staff'; Kind = 'Distribution list'; Changeable = $true; Why = '' }
            [ordered]@{ Id = 'g3'; Name = 'Everyone (dynamic)'; Kind = 'Microsoft 365 group'; Changeable = $false; Why = 'Dynamic membership' }
        )
    }

    function New-OffboardContext([hashtable]$Parameters = @{}, [hashtable]$Profile) {
        if (-not $Profile) { $Profile = Get-DeckhandProfile -Name offboarding }
        New-TestContext -Parameters $Parameters -Profile $Profile
    }
    function Invoke-Both($ctx, [scriptblock]$Tick) {
        $pre = Invoke-Preflight -Context $ctx
        $ctx.Steps = @($pre.Steps)
        if ($Tick) { & $Tick $ctx.Steps }
        @(Invoke-Task -Context $ctx)
    }
    function Step($steps, $id) { $steps | Where-Object { $_.id -eq $id } }
}
AfterAll { Remove-DeckhandTestData }

Describe 'user.offboard' {
    BeforeEach {
        Set-Scenario
        Mock Invoke-DeckhandGraph {
            $Method = if ($Method) { $Method } else { 'GET' }   # defaults aren't bound inside a mock
            $script:calls.Add("$Method $Uri")
            if ($Method -eq 'GET' -and $Uri -like '*signInActivity*') { throw 'Needs Entra ID P1' }
            if ($Method -eq 'GET' -and $Uri -like '/v1.0/users/u1?*') { return $script:user }
            if ($Method -eq 'GET' -and $Uri -like '*domains*') { return @(@{ id = 'contoso.com'; isVerified = $true }) }
            if ($Method -eq 'PATCH' -and $Body.accountEnabled -eq $false) { $script:user.accountEnabled = $false }
            if ($Method -eq 'POST' -and $Uri -like '*resetPassword') { if ($script:returnsPassword) { return @{ newPassword = 'Ms-Gen-123' } } else { return $null } }
            if ($Method -eq 'POST' -and $Uri -like '*assignLicense') { $ids = @($Body.removeLicenses); $script:licences = @($script:licences | Where-Object { $ids -notcontains $_.SkuId }) }
            if ($Method -eq 'DELETE' -and $Uri -like '*/groups/*/members/*') { $gid = ($Uri -split '/')[3]; $script:groups = @($script:groups | Where-Object { $_.Id -ne $gid }) }
            $null
        }
        Mock Get-DeckhandUserLicense { $script:licences }
        Mock Get-DeckhandUserAdminRole { $script:adminRoles }
        Mock Get-DeckhandUserMailGroup { $script:groups }
        Mock Get-DeckhandMailboxInfo { $script:calls.Add('READ mailbox'); $script:mbx }
        Mock Get-Mailbox { [pscustomobject]@{ RecipientTypeDetails = $script:mbx.Type } }
        Mock Get-Mailbox -ModuleName Deckhand.M365 { [pscustomobject]@{ RecipientTypeDetails = $script:mbx.Type } }
        Mock Start-Sleep -ModuleName Deckhand.M365 { }
        Mock Set-Mailbox {
            $script:calls.Add("Set-Mailbox Type=$Type Hidden=$HiddenFromAddressListsEnabled")
            if ($Type -eq 'Shared' -and $script:convertWorks) { $script:mbx.Type = 'SharedMailbox' }
        }
        Mock Remove-DistributionGroupMember { $script:calls.Add("Remove-DistributionGroupMember $Identity"); $script:groups = @($script:groups | Where-Object { $_.Id -ne $Identity }) }
        Mock Add-MailboxPermission { $script:calls.Add("Add-MailboxPermission $User") }
        Mock Set-MailboxAutoReplyConfiguration { $script:calls.Add('Set-MailboxAutoReplyConfiguration') }
        Mock Start-Sleep { }
        Mock Get-DeckhandUserDevice { @(
            [ordered]@{ id = 'd1'; deviceName = 'JANE-LAPTOP'; model = 'Dell XPS'; os = 'Windows 11'; owner = 'Company'; lastCheckIn = '2026-12-01 09:00 UTC'; IntuneManaged = $true }
            [ordered]@{ id = 'd2'; deviceName = 'Jane iPhone'; model = 'Apple iPhone'; os = 'iOS 18'; owner = 'Personal'; lastCheckIn = '2026-12-06 18:00 UTC'; IntuneManaged = $true }
            [ordered]@{ id = 'd3'; deviceName = 'Old Android'; model = ''; os = 'Android'; owner = 'Unknown'; lastCheckIn = 'Never'; IntuneManaged = $false }) }
        Mock Get-DeckhandSharePointAdminUrl { 'https://contoso-admin.sharepoint.com' }
        Mock Connect-DeckhandSharePoint { $script:calls.Add('Connect SharePoint') }
        Mock Get-DeckhandOneDriveSite { @{ Url = 'https://contoso-my.sharepoint.com/personal/jane_contoso_com' } }
        Mock Set-DeckhandOneDriveAdmin { $script:calls.Add("OneDrive admin $UserPrincipalName"); "$UserPrincipalName can open it at $SiteUrl" }
        Mock Disconnect-SPOService { }
        Mock Get-DeckhandAuthMethod { @(
            @{ Id = 'a1'; Label = 'Microsoft Authenticator (iPhone)'; Removable = $true; IsDefault = $true; Path = '/v1.0/users/u1/authentication/microsoftAuthenticatorMethods/a1' }
            @{ Id = 'p1'; Label = 'Phone (mobile, ending 123)'; Removable = $true; IsDefault = $false; Path = '/v1.0/users/u1/authentication/phoneMethods/p1' }) }
        Mock Write-DeckhandStatus { }
    }

    Context 'Preflight' {
        It 'lists the steps in Adam''s order' {
            $pre = Invoke-Preflight -Context (New-OffboardContext)
            $pre.Steps.id | Should -Be @('blockSignIn', 'resetPassword', 'revokeSessions', 'removeMfa', 'convertToShared', 'verifyShared', 'removeLicences', 'mailGroups', 'retireDevices', 'managerAccess', 'autoReply', 'hideFromGal', 'forwardMail', 'oneDriveHandover', 'finalCheck')
        }
        It 'never changes anything' {
            Invoke-Preflight -Context (New-OffboardContext) | Out-Null
            @($script:calls | Where-Object { $_ -notmatch '^(GET|READ)' }) | Should -BeNullOrEmpty
        }
        It 'uses the default profile' {
            $s = (Invoke-Preflight -Context (New-OffboardContext)).Steps
            (Step $s 'blockSignIn').enabled | Should -BeTrue
            (Step $s 'managerAccess').enabled | Should -BeFalse
            (Step $s 'forwardMail').state | Should -Be 'skipped'
            $lic = Step $s 'removeLicences'
            ($lic.choices | Where-Object Id -eq $E3).Selected | Should -BeTrue
            ($lic.choices | Where-Object Id -eq $Visio).Selected | Should -BeTrue
            ($lic.choices | Where-Object Id -eq $EMS).Locked | Should -BeTrue
            ($lic.choices | Where-Object Id -eq $EMS).Note | Should -Match 'EMS users'
            $g = Step $s 'mailGroups'
            $g.state | Should -Be 'ask'
            @($g.choices | Where-Object Selected).Count | Should -Be 0
            ($g.choices | Where-Object Id -eq 'g3').Locked | Should -BeTrue
        }
        It 'locks the Exchange licence when the mailbox is over 50 GB' {
            Set-Scenario -Size 62GB
            $pre = Invoke-Preflight -Context (New-OffboardContext)
            $e3 = (Step $pre.Steps 'removeLicences').choices | Where-Object Id -eq $E3
            $e3.Locked | Should -BeTrue; $e3.Selected | Should -BeFalse; $e3.Note | Should -Match '50 GB'
            ((Step $pre.Steps 'removeLicences').choices | Where-Object Id -eq $Visio).Selected | Should -BeTrue
            $pre.Card.Warnings -join ' ' | Should -Match 'Exchange licence will be kept'
        }
        It 'marks on-prem steps for a synced user' {
            Set-Scenario -Synced $true
            $s = (Invoke-Preflight -Context (New-OffboardContext)).Steps
            (Step $s 'blockSignIn').state | Should -Be 'onPrem'
            (Step $s 'resetPassword').state | Should -Be 'onPrem'
            (Step $s 'hideFromGal').state | Should -Be 'onPrem'
            (Step $s 'revokeSessions').state | Should -Be 'ready'
        }
        It 'needs Privileged Authentication Administrator for an admin' {
            Set-Scenario -AdminRoles 'Exchange Administrator'
            $s = (Invoke-Preflight -Context (New-OffboardContext)).Steps
            (Step $s 'resetPassword').requiredRoles | Should -Be @('Privileged Authentication Administrator')
        }
        It 'follows a client profile that keeps licences and removes all groups' {
            $p = Get-DeckhandProfile -Name offboarding; $p.licenceRule = 'keepAll'; $p.mailGroups = 'removeAll'
            $s = (Invoke-Preflight -Context (New-OffboardContext -Profile $p)).Steps
            (Step $s 'removeLicences').enabled | Should -BeFalse
            @((Step $s 'mailGroups').choices | Where-Object Selected).Id | Should -Be @('g1', 'g2')
        }
        It 'warns when forwarding goes outside the tenant' {
            $s = (Invoke-Preflight -Context (New-OffboardContext -Parameters @{ ForwardTo = 'someone@gmail.com' })).Steps
            (Step $s 'forwardMail').detail | Should -Match 'external'
        }
    }

    Context 'Run' {
        It 'runs everything in order, converts before removing licences, and returns the password' {
            $r = Invoke-Both (New-OffboardContext) { param($steps) foreach ($c in (Step $steps 'mailGroups').choices) { if (-not $c.Locked) { $c.Selected = $true } } }
            ($r | Where-Object id -eq 'resetPassword').secret.value | Should -Be 'Ms-Gen-123'
            ($r | Where-Object id -eq 'resetPassword').message | Should -Not -Match 'Ms-Gen'
            $r.status | Should -Not -Contain 'failed'
            $order = @($script:calls)
            $convert = @(0..($order.Count - 1) | Where-Object { $order[$_] -like 'Set-Mailbox Type=Shared*' })[0] ?? -1
            $firstLicence = @(0..($order.Count - 1) | Where-Object { $order[$_] -like '*assignLicense' })[0] ?? -1
            $convert | Should -BeGreaterThan -1
            $firstLicence | Should -BeGreaterThan $convert
            @($order | Where-Object { $_ -like '*assignLicense' }).Count | Should -Be 2
            $order | Should -Contain 'DELETE /v1.0/groups/g1/members/u1/$ref'
            $order | Should -Contain 'Remove-DistributionGroupMember g2'
            ($r | Where-Object id -eq 'finalCheck').status | Should -Be 'done'
            ($r | Where-Object id -eq 'finalCheck').message | Should -Match 'sign-in blocked.*mailbox shared.*2 licence'
        }
        It 'leaves every licence alone when the mailbox never shows as shared' {
            Set-Scenario -ConvertWorks $false
            $r = Invoke-Both (New-OffboardContext)
            ($r | Where-Object id -eq 'verifyShared').status | Should -Be 'failed'
            @($script:calls | Where-Object { $_ -like '*assignLicense' }).Count | Should -Be 0
            @($r | Where-Object { $_.id -like 'removeLicences:*' }).status | Should -Be @('skipped', 'skipped')
        }
        It 'blocks the Exchange licence if a hold appears after the check' {
            $ctx = New-OffboardContext
            $pre = Invoke-Preflight -Context $ctx
            $ctx.Steps = @($pre.Steps)
            $script:mbx.LitigationHold = $true
            $r = @(Invoke-Task -Context $ctx)
            ($r | Where-Object id -eq "removeLicences:$E3").status | Should -Be 'blocked'
            ($r | Where-Object id -eq "removeLicences:$E3").message | Should -Match 'litigation hold'
            ($r | Where-Object id -eq "removeLicences:$Visio").status | Should -Be 'done'
        }
        It 'cannot remove a locked licence even if the browser ticks it' {
            Set-Scenario -Size 62GB
            $r = Invoke-Both (New-OffboardContext) { param($steps) foreach ($c in (Step $steps 'removeLicences').choices) { $c.Selected = $true } }
            @($script:calls | Where-Object { $_ -like '*assignLicense' }).Count | Should -Be 1
            $r.id | Should -Not -Contain "removeLicences:$EMS"
        }
        It 'sets its own password when Microsoft does not return one' {
            Set-Scenario -ReturnsPassword $false
            $r = Invoke-Both (New-OffboardContext)
            $pw = ($r | Where-Object id -eq 'resetPassword').secret.value
            $pw.Length | Should -BeGreaterOrEqual 12
            Should -Invoke Invoke-DeckhandGraph -ParameterFilter { $Method -eq 'PATCH' -and $Body.passwordProfile.forceChangePasswordNextSignIn -eq $true }
        }
        It 'removes MFA methods only when ticked, default method last' {
            $s = (Invoke-Preflight -Context (New-OffboardContext)).Steps
            (Step $s 'removeMfa').enabled | Should -BeFalse
            Invoke-Both (New-OffboardContext) { param($steps) (Step $steps 'removeMfa').enabled = $true } | Out-Null
            $dels = @($script:calls | Where-Object { $_ -like 'DELETE*authentication*' })
            $dels | Should -Be @('DELETE /v1.0/users/u1/authentication/phoneMethods/p1', 'DELETE /v1.0/users/u1/authentication/microsoftAuthenticatorMethods/a1')
        }
        It 'retires only ticked Intune devices, never ActiveSync-only ones, and is off by default' {
            $s = (Invoke-Preflight -Context (New-OffboardContext)).Steps
            $r = Step $s 'retireDevices'
            $r.enabled | Should -BeFalse
            @($r.choices | Where-Object Selected).Count | Should -Be 0
            ($r.choices | Where-Object Id -eq 'd3').Locked | Should -BeTrue
            $res = Invoke-Both (New-OffboardContext) { param($steps) $x = Step $steps 'retireDevices'; $x.enabled = $true; foreach ($c in $x.choices) { $c.Selected = $true } }
            $script:calls | Should -Contain 'POST /v1.0/deviceManagement/managedDevices/d1/retire'
            $script:calls | Should -Contain 'POST /v1.0/deviceManagement/managedDevices/d2/retire'
            $script:calls | Should -Not -Contain 'POST /v1.0/deviceManagement/managedDevices/d3/retire'
            $res.id | Should -Contain 'retireDevices:d1'
        }
        It 'skips device retire when Intune cannot be read' {
            Mock Get-DeckhandUserDevice { throw 'Forbidden' }
            (Step (Invoke-Preflight -Context (New-OffboardContext)).Steps 'retireDevices').state | Should -Be 'skipped'
        }
        It 'hands the OneDrive to the manager only when ticked' {
            $s = (Invoke-Preflight -Context (New-OffboardContext)).Steps
            (Step $s 'oneDriveHandover').enabled | Should -BeFalse
            (Step $s 'oneDriveHandover').requiredRoles | Should -Be @('SharePoint Administrator')
            $r = Invoke-Both (New-OffboardContext) { param($steps) (Step $steps 'oneDriveHandover').enabled = $true }
            ($r | Where-Object id -eq 'oneDriveHandover').status | Should -Be 'done'
            $script:calls | Should -Contain 'OneDrive admin bob@contoso.com'
            Should -Invoke Disconnect-SPOService -Times 1
        }
        It 'reports a user with no OneDrive as skipped' {
            Mock Get-DeckhandOneDriveSite { $null }
            $r = Invoke-Both (New-OffboardContext) { param($steps) (Step $steps 'oneDriveHandover').enabled = $true }
            ($r | Where-Object id -eq 'oneDriveHandover').status | Should -Be 'skipped'
        }
        It 'prints on-prem AD steps for a synced user when ticked' {
            Set-Scenario -Synced $true
            $script:groups[1].Synced = $true; $script:groups[1].Changeable = $false
            $s = (Invoke-Preflight -Context (New-OffboardContext)).Steps
            (Step $s 'onPremScript').enabled | Should -BeFalse
            $r = Invoke-Both (New-OffboardContext) { param($steps) (Step $steps 'onPremScript').enabled = $true }
            $o = $r | Where-Object id -eq 'onPremScript'
            $o.block | Should -Match 'Disable-ADAccount'
            $o.block | Should -Match 'Set-ADAccountPassword'
            $o.block | Should -Match 'All Staff'
            $text = Format-DeckhandResult -Run @{ TaskName = 'Offboard user'; TenantName = 'Contoso'; Steps = @($r) }
            $text | Should -Match "(?m)^On-prem AD steps:\r?$"
            $text | Should -Match '(?m)^Disable-ADAccount'
        }
        It 'has no on-prem step for a cloud-only user' {
            (Invoke-Preflight -Context (New-OffboardContext)).Steps.id | Should -Not -Contain 'onPremScript'
        }
        It 'runs the optional extras when ticked' {
            $r = Invoke-Both (New-OffboardContext -Parameters @{ ForwardTo = 'bob@contoso.com' }) { param($steps) foreach ($id in 'managerAccess', 'autoReply', 'hideFromGal') { (Step $steps $id).enabled = $true } }
            $script:calls | Should -Contain 'Add-MailboxPermission bob@contoso.com'
            $script:calls | Should -Contain 'Set-MailboxAutoReplyConfiguration'
            ($r | Where-Object id -eq 'autoReply').message | Should -Match 'Jane Doe no longer works at Contoso Ltd. Please contact Bob Boss'
            ($r | Where-Object id -eq 'forwardMail').status | Should -Be 'done'
        }
        It 'keeps going after a failed step' {
            Mock Invoke-DeckhandGraph { throw '{"error":{"code":"Authorization_RequestDenied","message":"Insufficient privileges to complete the operation."}}' } -ParameterFilter { $Method -eq 'POST' -and $Uri -like '*revokeSignInSessions' }
            $r = Invoke-Both (New-OffboardContext)
            ($r | Where-Object id -eq 'revokeSessions').status | Should -Be 'failed'
            ($r | Where-Object id -eq 'revokeSessions').error | Should -Match 'Insufficient privileges'
            ($r | Where-Object id -eq 'convertToShared').status | Should -Be 'done'
        }
    }
}
