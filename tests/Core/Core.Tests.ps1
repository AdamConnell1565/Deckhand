BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest -TasksPath (Join-Path $PSScriptRoot '..' 'fixtures' 'tasks')
}
AfterAll { Remove-DeckhandTestData }

Describe 'Settings' {
    It 'returns defaults and saves overrides' {
        Get-DeckhandSetting -Name LogRetentionDays | Should -Be 90
        Set-DeckhandSetting -Values @{ LogRetentionDays = 30 }
        Get-DeckhandSetting -Name LogRetentionDays | Should -Be 30
        Get-DeckhandSetting -Name ShareMailboxLimitGB | Should -Be 50
    }
    It 'defaults to automatic client sign-in and carries the old Teams WAM switch over' {
        Get-DeckhandSetting -Name GraphClientSignIn | Should -Be 'Auto'
        Get-DeckhandSetting -Name TeamsDisableWAM | Should -BeTrue
        Set-DeckhandSetting -Values @{ GraphDisableWAM = $false; ClientId = 'old-app-id' }
        Get-DeckhandSetting -Name TeamsDisableWAM | Should -BeFalse
        $all = Get-DeckhandSetting
        $all.Contains('GraphDisableWAM') | Should -BeFalse
        $all.Contains('ClientId') | Should -BeFalse
        $file = Join-Path (Get-DeckhandPath -Kind Data) 'settings.json'
        $saved = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $saved.Remove('GraphDisableWAM'); $saved.Remove('ClientId')
        $saved | ConvertTo-Json | Set-Content $file
    }
}

Describe 'Format-DeckhandResult' {
    BeforeAll {
        $run = @{
            TaskName = 'Offboard user'; Target = 'jane@contoso.com'; TenantName = 'Contoso Ltd'; Tech = 'adam@msp.example'
            StartedAt = [datetime]::new(2026, 12, 7, 23, 10, 0, [DateTimeKind]::Utc)
            Steps = @(
                New-DeckhandStepResult -Id a -Title 'Block sign-in' -Status done
                New-DeckhandStepResult -Id b -Title 'Reset password' -Status done -Message 'Must change at next sign-in' -Secret @{ Label = 'Temporary password'; Value = 'Xy12!abc' }
                New-DeckhandStepResult -Id c -Title 'Remove licence E3' -Status blocked -Message 'Mailbox is 62 GB'
                New-DeckhandStepResult -Id d -Title 'Revoke sessions' -Status failed -ErrorText "Line one`r`nline two"
                New-DeckhandStepResult -Id e -Title 'Forward mail' -Status skipped -Message 'Unticked'
            )
        }
    }
    It 'tags every step and counts results' {
        $t = Format-DeckhandResult -Run $run -IncludeSecrets
        $t | Should -Match '(?m)^Deckhand: Offboard user - jane@contoso.com$'
        $t | Should -Match '(?m)^Client: Contoso Ltd \| By: adam@msp.example \| \d\d/12/2026 \d\d:\d\d$'
        $t | Should -Match '(?m)^\[OK\] Block sign-in$'
        $t | Should -Match '(?m)^\[BLOCKED\] Remove licence E3 - Mailbox is 62 GB$'
        $t | Should -Match '(?m)^\[FAIL\] Revoke sessions - Line one line two$'
        $t | Should -Match '(?m)^\[SKIP\] Forward mail - Unticked$'
        $t | Should -Match '(?m)^Result: 2 done, 1 skipped, 1 blocked, 1 failed$'
    }
    It 'includes the password only when asked' {
        Format-DeckhandResult -Run $run -IncludeSecrets | Should -Match 'Temporary password: Xy12!abc'
        $without = Format-DeckhandResult -Run $run
        $without | Should -Not -Match 'Xy12'
        $without | Should -Match 'Temporary password: \(left out of this copy\)'
    }
    It 'marks dry runs' {
        Format-DeckhandResult -Run @{ TaskName = 'X'; TenantName = 'T'; DryRun = $true; Steps = @() } | Should -Match 'DRY RUN'
    }
}

Describe 'Write-DeckhandLog' {
    It 'writes one JSON line per call without secrets' {
        $run = @{ RunId = 'r1'; TaskId = 'user.offboard'; TaskVersion = '1.0.0'; TenantId = 't'; TenantName = 'T'; Tech = 'me'; Target = 'jane' }
        $entry = New-DeckhandStepResult -Id b -Title 'Reset password' -Status done -Secret @{ Label = 'pw'; Value = 'SuperSecret1' }
        Write-DeckhandLog -Run $run -Entry $entry
        Write-DeckhandLog -Run $run -Entry @{ event = 'x'; nested = @{ password = 'p@ss'; ok = 1 } }
        $file = Get-ChildItem (Get-DeckhandPath -Kind Logs) -Filter '*r1.jsonl'
        $lines = Get-Content $file.FullName
        $lines.Count | Should -Be 2
        ($lines -join "`n") | Should -Not -Match 'SuperSecret1|p@ss'
        ($lines[0] | ConvertFrom-Json).task | Should -Be 'user.offboard'
    }
    It 'keeps entries with empty values (null, empty text, empty list)' {
        $run = @{ RunId = 'r2'; TaskId = 't'; TenantName = 'T' }
        Write-DeckhandLog -Run $run -Entry ([ordered]@{ event = 'step'; error = $null; message = ''; list = @() })
        $line = Get-ChildItem (Get-DeckhandPath -Kind Logs) -Filter '*r2.jsonl' | Get-Content | ConvertFrom-Json
        $line.event | Should -Be 'step'
        $line.error | Should -BeNullOrEmpty
    }
}

Describe 'Secrets' {
    It 'round-trips' {
        $p = Protect-DeckhandSecret -Value 'abc!123'
        $p | Should -Not -Be 'abc!123'
        Unprotect-DeckhandSecret -Value $p | Should -Be 'abc!123'
    }
}

Describe 'Test-DeckhandRole' {
    It 'allows read-only steps with no roles' { Test-DeckhandRole -Granted @() -AnyOf @() | Should -BeTrue }
    It 'checks any-of' {
        Test-DeckhandRole -Granted 'User Administrator' -AnyOf 'User Administrator', 'Global Administrator' | Should -BeTrue
        Test-DeckhandRole -Granted 'Global Reader' -AnyOf 'User Administrator' | Should -BeFalse
    }
    It 'knows implied roles' {
        Test-DeckhandRole -Granted 'Exchange Administrator' -AnyOf 'Exchange Recipient Administrator' | Should -BeTrue
        Test-DeckhandRole -Granted 'Global Administrator' -AnyOf 'Privileged Authentication Administrator' | Should -BeTrue
        Test-DeckhandRole -Granted 'Exchange Recipient Administrator' -AnyOf 'Exchange Administrator' | Should -BeFalse
    }
}

Describe 'Task discovery' {
    It 'finds fixture tasks and validates them' {
        $tasks = Get-DeckhandTask
        ($tasks | Where-Object Id -eq 'test.echo').Valid | Should -BeTrue
        $broken = $tasks | Where-Object Name -eq 'Broken'
        $broken.Valid | Should -BeFalse
        ($broken.Problems -join ' ') | Should -Match 'area.name'
        ($broken.Problems -join ' ') | Should -Match "Unknown connection 'Nope'"
        ($broken.Problems -join ' ') | Should -Match 'task.ps1 is missing'
    }
    It 'fills defaults' {
        $t = Get-DeckhandTask -Id test.echo
        $t.Kind | Should -Be 'action'
        $t.TenantScope | Should -Be 'Client'
    }
    It 'validates every real task in the repo' {
        $env:DECKHAND_TASKS = Join-Path (Get-DeckhandRepoPath) 'tasks'
        try {
            foreach ($t in Get-DeckhandTask -IncludeHidden) { $t.Problems | Should -BeNullOrEmpty -Because $t.Id }
        } finally { $env:DECKHAND_TASKS = Join-Path $PSScriptRoot '..' 'fixtures' 'tasks' }
    }
}

Describe 'Profiles' {
    It 'merges a client override over the MSP default' {
        $env:DECKHAND_APPROOT = $TestDrive
        New-Item -ItemType Directory -Path (Join-Path $TestDrive 'profiles') -Force | Out-Null
        @{ licenceRule = 'removeAfterConversion'; steps = @{ blockSignIn = $true; autoReply = $false } } | ConvertTo-Json | Set-Content (Join-Path $TestDrive 'profiles/demo.default.json')
        $tid = '11111111-2222-3333-4444-555555555555'
        Set-DeckhandClientProfile -Name demo -TenantId $tid -Override @{ steps = @{ autoReply = $true } }
        $p = Get-DeckhandProfile -Name demo -TenantId $tid
        $p.licenceRule | Should -Be 'removeAfterConversion'
        $p.steps.blockSignIn | Should -BeTrue
        $p.steps.autoReply | Should -BeTrue
        $p.sources.steps | Should -Be 'Client override'
        $p.sources.licenceRule | Should -Be 'MSP default'
        $env:DECKHAND_APPROOT = Get-DeckhandRepoPath
    }
}

Describe 'Tenants' {
    It 'sorts pinned then recent then by name, with fixed colours' {
        Save-DeckhandTenantCache -Tenants @(
            @{ TenantId = 'a'; Name = 'Alpha'; Roles = @() }
            @{ TenantId = 'b'; Name = 'Bravo'; Roles = @() }
            @{ TenantId = 'c'; Name = 'Charlie'; Roles = @() }
        )
        Set-DeckhandSetting -Values @{ PinnedTenants = @('c') }
        Add-DeckhandRecentTenant -TenantId 'b'
        (Get-DeckhandTenant).Name | Should -Be @('Charlie', 'Bravo', 'Alpha')
        (Get-DeckhandTenant -TenantId a).Color | Should -Be (Get-DeckhandTenantColor -TenantId a)
    }
    It 'keeps a learned initial domain across refreshes' {
        Set-DeckhandTenantDomain -TenantId a -Domain 'alpha.onmicrosoft.com'
        Save-DeckhandTenantCache -Tenants @(@{ TenantId = 'a'; Name = 'Alpha'; Roles = @() })
        (Get-DeckhandTenant -TenantId a).InitialDomain | Should -Be 'alpha.onmicrosoft.com'
    }
}

Describe 'Invoke-DeckhandStep' {
    It 'turns an exception into a failed result with the Graph message' {
        $r = Invoke-DeckhandStep -Id x -Title 'X' -Action { throw '{"error":{"code":"Authorization_RequestDenied","message":"Insufficient privileges"}}' }
        $r.status | Should -Be 'failed'
        $r.error | Should -Be 'Authorization_RequestDenied: Insufficient privileges'
    }
    It 'uses the last string as the message' {
        (Invoke-DeckhandStep -Id x -Title 'X' -Action { 'first'; 'second' }).message | Should -Be 'second'
    }
}
