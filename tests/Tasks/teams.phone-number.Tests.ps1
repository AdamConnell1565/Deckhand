BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    . (Import-DeckhandTaskScript 'teams.phone-number')

    function New-PhoneContext { param([hashtable]$Parameters = @{})
        $p = @{ Action = 'Assign'; PhoneNumber = ''; NumberType = 'CallingPlan'; LocationId = '' }
        foreach ($k in $Parameters.Keys) { $p[$k] = $Parameters[$k] }
        New-TestContext -Tenant (New-TestTenant -Roles 'Teams Administrator') -Parameters $p }
    function New-CsUser { param([string]$LineUri = '', [string[]]$Features = @('Teams', 'PhoneSystem', 'CallingPlan'), [bool]$Voice = $false, [string]$OnPrem = '')
        [pscustomobject]@{ Identity = 'u1'; DisplayName = 'Jane Doe'; UserPrincipalName = 'jane@contoso.com'; LineUri = $LineUri
            FeatureTypes = $Features; EnterpriseVoiceEnabled = $Voice; OnPremLineURI = $OnPrem } }
    function New-Number { param([string]$Number, [string]$Type = 'CallingPlan', [string]$Owner = '', [string[]]$Caps = @('UserAssignment'), [string]$City = 'London', [string]$Location = 'loc1')
        [pscustomobject]@{ TelephoneNumber = $Number; NumberType = $Type; AssignedPstnTargetId = $Owner; Capability = $Caps; City = $City; LocationId = $Location
            PstnAssignmentStatus = if ($Owner) { 'UserAssigned' } else { 'Unassigned' } } }
    function Get-Step { param($Pre, $Id) $Pre.Steps | Where-Object { $_.id -eq $Id } }
    function Invoke-Run { param($Ctx, [hashtable]$Selections = @{})
        # Preflight then Task with the step list as the host would pass it (ticks applied).
        $pre = Invoke-Preflight -Context $Ctx
        foreach ($s in $pre.Steps) {
            $sel = $Selections[$s.id]
            if ($sel -and $sel.choices) { foreach ($c in $s.choices) { $c.Selected = $sel.choices -contains $c.Id } }
        }
        $Ctx.Steps = @($pre.Steps)
        @(Invoke-Task -Context $Ctx)
    }
}
AfterAll { Remove-DeckhandTestData }

Describe 'teams.phone-number manifest' {
    It 'is valid and uses the Teams connection' {
        $t = Get-DeckhandTask -Id 'teams.phone-number'
        $t.Valid | Should -BeTrue
        $t.Connections | Should -Be @('Teams')
    }
}

Describe 'teams.phone-number preflight' {
    BeforeEach {
        Mock Get-CsOnlineUser { New-CsUser } -ParameterFilter { $Identity -eq 'u1' }
        Mock Get-CsOnlineUser { [pscustomobject]@{ Identity = 'u2'; DisplayName = 'Bob Smith' } } -ParameterFilter { $Identity -eq 'u2' }
        Mock Get-CsPhoneNumberAssignment { New-Number '+441632960123' } -ParameterFilter { $TelephoneNumber -eq '+441632960123' }
    }

    It 'blocks when the user is not in Teams' {
        Mock Get-CsOnlineUser { throw 'Management object not found' } -ParameterFilter { $Identity -eq 'u1' }
        $p = Invoke-Preflight -Context (New-PhoneContext -Parameters @{ PhoneNumber = '+441632960123' })
        (Get-Step $p 'number').state | Should -Be 'blocked'
        $p.Card.Warnings | Should -Match 'not found in Teams'
    }

    It 'blocks when the user has no Teams Phone licence' {
        Mock Get-CsOnlineUser { New-CsUser -Features @('Teams') } -ParameterFilter { $Identity -eq 'u1' }
        $p = Invoke-Preflight -Context (New-PhoneContext -Parameters @{ PhoneNumber = '+441632960123' })
        (Get-Step $p 'assign').state | Should -Be 'blocked'
        (Get-Step $p 'assign').reason | Should -Be 'No Teams Phone licence'
        (Get-Step $p 'voice').state | Should -Be 'blocked'
        $p.Card.Lines | Should -Contain 'Teams Phone licence: no'
    }

    It 'blocks a Calling Plan number without a Calling Plan licence' {
        Mock Get-CsOnlineUser { New-CsUser -Features @('Teams', 'PhoneSystem') } -ParameterFilter { $Identity -eq 'u1' }
        $p = Invoke-Preflight -Context (New-PhoneContext -Parameters @{ PhoneNumber = '+441632960123' })
        (Get-Step $p 'assign').reason | Should -Be 'No Calling Plan licence'
    }

    It 'blocks a number in the wrong format' {
        $p = Invoke-Preflight -Context (New-PhoneContext -Parameters @{ PhoneNumber = '01632 960123' })
        (Get-Step $p 'assign').state | Should -Be 'blocked'
        (Get-Step $p 'assign').reason | Should -Match 'not E.164'
        (Get-Step $p 'voice').state | Should -Be 'skipped'
    }

    It 'tidies spaces and brackets in the number' {
        $p = Invoke-Preflight -Context (New-PhoneContext -Parameters @{ PhoneNumber = '+44 (0)1632 960-123' })
        (Get-Step $p 'assign').state | Should -Be 'ready'
        (Get-Step $p 'assign').title | Should -Be 'Assign +441632960123'
    }

    It 'blocks a number assigned to someone else and names them' {
        Mock Get-CsPhoneNumberAssignment { New-Number '+441632960123' -Owner 'u2' } -ParameterFilter { $TelephoneNumber -eq '+441632960123' }
        $p = Invoke-Preflight -Context (New-PhoneContext -Parameters @{ PhoneNumber = '+441632960123' })
        (Get-Step $p 'assign').state | Should -Be 'blocked'
        (Get-Step $p 'assign').reason | Should -Be '+441632960123 is assigned to Bob Smith'
    }

    It 'skips a number the user already has' {
        Mock Get-CsOnlineUser { New-CsUser -LineUri 'tel:+441632960123' -Voice $true } -ParameterFilter { $Identity -eq 'u1' }
        Mock Get-CsPhoneNumberAssignment { New-Number '+441632960123' -Owner 'u1' } -ParameterFilter { $TelephoneNumber -eq '+441632960123' }
        $p = Invoke-Preflight -Context (New-PhoneContext -Parameters @{ PhoneNumber = '+441632960123' })
        (Get-Step $p 'assign').state | Should -Be 'skipped'
        Get-Step $p 'removeOld' | Should -BeNullOrEmpty
    }

    It 'blocks a number of another type or not in the client''s list' {
        $p = Invoke-Preflight -Context (New-PhoneContext -Parameters @{ PhoneNumber = '+441632960123'; NumberType = 'OperatorConnect' })
        (Get-Step $p 'assign').reason | Should -Be '+441632960123 is a CallingPlan number, not OperatorConnect'
        Mock Get-CsPhoneNumberAssignment { } -ParameterFilter { $TelephoneNumber -eq '+441632960999' }
        $p = Invoke-Preflight -Context (New-PhoneContext -Parameters @{ PhoneNumber = '+441632960999' })
        (Get-Step $p 'assign').reason | Should -Match 'not one of this client''s CallingPlan numbers'
    }

    It 'allows a Direct Routing number that is not in the list yet' {
        Mock Get-CsPhoneNumberAssignment { } -ParameterFilter { $TelephoneNumber -eq '+441632960999;ext=12' }
        $p = Invoke-Preflight -Context (New-PhoneContext -Parameters @{ PhoneNumber = '+441632960999;ext=12'; NumberType = 'DirectRouting' })
        (Get-Step $p 'assign').state | Should -Be 'ready'
        $p.Notes | Should -Match 'Direct Routing'
    }

    It 'offers the free numbers as a single choice when no number is typed' {
        Mock Get-CsPhoneNumberAssignment { @((New-Number '+441632960200'), (New-Number '+441632960100' -City '')) } -ParameterFilter { $PstnAssignmentStatus -eq 'Unassigned' -and $CapabilitiesContain -eq 'UserAssignment' -and $NumberType -eq 'CallingPlan' }
        $p = Invoke-Preflight -Context (New-PhoneContext)
        $s = Get-Step $p 'assign'
        $s.state | Should -Be 'ask'
        $s.choiceMode | Should -Be 'single'
        @($s.choices.Id) | Should -Be @('+441632960100', '+441632960200')
        $s.choices[1].Label | Should -Be '+441632960200 (London)'
    }

    It 'blocks when there are no free numbers and none is typed' {
        Mock Get-CsPhoneNumberAssignment { } -ParameterFilter { $PstnAssignmentStatus -eq 'Unassigned' }
        $p = Invoke-Preflight -Context (New-PhoneContext)
        (Get-Step $p 'assign').reason | Should -Be 'No free CallingPlan numbers: type one in'
    }

    It 'removes the current number first when changing it' {
        Mock Get-CsOnlineUser { New-CsUser -LineUri 'tel:+441632960555' -Voice $true } -ParameterFilter { $Identity -eq 'u1' }
        $p = Invoke-Preflight -Context (New-PhoneContext -Parameters @{ PhoneNumber = '+441632960123' })
        @($p.Steps.id) | Should -Be @('removeOld', 'voice', 'assign')
        (Get-Step $p 'removeOld').title | Should -Be 'Remove current number +441632960555'
        (Get-Step $p 'voice').state | Should -Be 'ready'
    }

    It 'marks a number set in on-prem AD as on-prem' {
        Mock Get-CsOnlineUser { New-CsUser -OnPrem 'tel:+441632960555' } -ParameterFilter { $Identity -eq 'u1' }
        $p = Invoke-Preflight -Context (New-PhoneContext -Parameters @{ PhoneNumber = '+441632960123' })
        (Get-Step $p 'assign').state | Should -Be 'onPrem'
        (Get-Step $p 'assign').reason | Should -Match 'msRTCSIP-Line'
    }

    It 'blocks removing a number the user does not have' {
        Mock Get-CsOnlineUser { New-CsUser -LineUri 'tel:+441632960555' } -ParameterFilter { $Identity -eq 'u1' }
        $p = Invoke-Preflight -Context (New-PhoneContext -Parameters @{ Action = 'Remove'; PhoneNumber = '+441632960123' })
        (Get-Step $p 'remove').state | Should -Be 'blocked'
        (Get-Step $p 'remove').reason | Should -Be "Jane Doe doesn't have +441632960123 (they have +441632960555)"
    }

    It 'skips removing when the user has no number' {
        $p = Invoke-Preflight -Context (New-PhoneContext -Parameters @{ Action = 'Remove' })
        (Get-Step $p 'remove').state | Should -Be 'skipped'
    }
}

Describe 'teams.phone-number run' {
    BeforeEach {
        $global:PhoneLine = ''
        Mock Get-CsOnlineUser { New-CsUser -LineUri $global:PhoneLine } -ParameterFilter { $Identity -eq 'u1' }
        Mock Get-CsPhoneNumberAssignment { New-Number '+441632960123' } -ParameterFilter { $TelephoneNumber -eq '+441632960123' }
        Mock Set-CsPhoneNumberAssignment { $global:PhoneLine = "tel:$TelephoneNumber" } -ParameterFilter { $TelephoneNumber }
        Mock Set-CsPhoneNumberAssignment { } -ParameterFilter { $EnterpriseVoiceEnabled -eq $true }
        Mock Remove-CsPhoneNumberAssignment { $global:PhoneLine = '' }
    }
    AfterAll { Remove-Variable -Name PhoneLine -Scope Global -ErrorAction SilentlyContinue }

    It 'turns on Enterprise Voice and assigns the typed number, then checks it' {
        $r = Invoke-Run (New-PhoneContext -Parameters @{ PhoneNumber = '+441632960123'; LocationId = 'loc9' })
        ($r | Where-Object id -eq 'voice').status | Should -Be 'done'
        $a = $r | Where-Object id -eq 'assign'
        $a.status | Should -Be 'done'
        $a.message | Should -Be '+441632960123 assigned to Jane Doe'
        Should -Invoke Set-CsPhoneNumberAssignment -Times 1 -Exactly -ParameterFilter { $Identity -eq 'u1' -and $EnterpriseVoiceEnabled -eq $true }
        Should -Invoke Set-CsPhoneNumberAssignment -Times 1 -Exactly -ParameterFilter { $Identity -eq 'u1' -and $TelephoneNumber -eq '+441632960123' -and $NumberType -eq 'CallingPlan' -and $LocationId -eq 'loc9' }
    }

    It 'assigns the free number the engineer picked' {
        Mock Get-CsPhoneNumberAssignment { @((New-Number '+441632960100'), (New-Number '+441632960200')) } -ParameterFilter { $PstnAssignmentStatus -eq 'Unassigned' }
        $r = Invoke-Run (New-PhoneContext) -Selections @{ assign = @{ choices = @('+441632960200') } }
        ($r | Where-Object id -eq 'assign').message | Should -Be '+441632960200 assigned to Jane Doe'
        Should -Invoke Set-CsPhoneNumberAssignment -Times 1 -Exactly -ParameterFilter { $TelephoneNumber -eq '+441632960200' -and -not $LocationId }
    }

    It 'skips the assignment when no free number was picked' {
        Mock Get-CsPhoneNumberAssignment { @(New-Number '+441632960100') } -ParameterFilter { $PstnAssignmentStatus -eq 'Unassigned' }
        $r = Invoke-Run (New-PhoneContext)
        ($r | Where-Object id -eq 'assign').status | Should -Be 'skipped'
        Should -Invoke Set-CsPhoneNumberAssignment -Times 0 -ParameterFilter { $TelephoneNumber }
    }

    It 'says when Teams does not show the number yet' {
        Mock Set-CsPhoneNumberAssignment { } -ParameterFilter { $TelephoneNumber }
        $r = Invoke-Run (New-PhoneContext -Parameters @{ PhoneNumber = '+441632960123' })
        ($r | Where-Object id -eq 'assign').message | Should -Match 'few minutes'
    }

    It 'removes a named number with its own type' {
        $global:PhoneLine = 'tel:+441632960123'
        Mock Get-CsPhoneNumberAssignment { New-Number '+441632960123' -Type 'DirectRouting' -Owner 'u1' } -ParameterFilter { $TelephoneNumber -eq '+441632960123' }
        $r = Invoke-Run (New-PhoneContext -Parameters @{ Action = 'Remove'; PhoneNumber = '+441632960123'; NumberType = 'CallingPlan' })
        $x = $r | Where-Object id -eq 'remove'
        $x.status | Should -Be 'done'
        $x.message | Should -Be '+441632960123 removed from Jane Doe'
        $x.undo | Should -Be 'Assign +441632960123 again with this task'
        Should -Invoke Remove-CsPhoneNumberAssignment -Times 1 -Exactly -ParameterFilter { $Identity -eq 'u1' -and $TelephoneNumber -eq '+441632960123' -and $NumberType -eq 'DirectRouting' -and -not $RemoveAll }
    }

    It 'removes every number when none is named' {
        $global:PhoneLine = 'tel:+441632960555'
        $r = Invoke-Run (New-PhoneContext -Parameters @{ Action = 'Remove' })
        ($r | Where-Object id -eq 'remove').message | Should -Be '+441632960555 removed from Jane Doe'
        Should -Invoke Remove-CsPhoneNumberAssignment -Times 1 -Exactly -ParameterFilter { $RemoveAll }
    }

    It 'a failing step is reported and the others still run' {
        Mock Set-CsPhoneNumberAssignment { throw 'Enterprise Voice could not be enabled' } -ParameterFilter { $EnterpriseVoiceEnabled -eq $true }
        $r = Invoke-Run (New-PhoneContext -Parameters @{ PhoneNumber = '+441632960123' })
        $v = $r | Where-Object id -eq 'voice'
        $v.status | Should -Be 'failed'
        $v.error | Should -Match 'Enterprise Voice could not be enabled'
        ($r | Where-Object id -eq 'assign').status | Should -Be 'done'
    }

    It 'changes a number: removes the old one, then assigns the new one' {
        $global:PhoneLine = 'tel:+441632960555'
        $r = Invoke-Run (New-PhoneContext -Parameters @{ PhoneNumber = '+441632960123' })
        @($r.id) | Should -Be @('removeOld', 'voice', 'assign')
        @($r | Where-Object status -eq 'done').Count | Should -Be 3
        Should -Invoke Remove-CsPhoneNumberAssignment -Times 1 -Exactly -ParameterFilter { $RemoveAll }
    }
}
