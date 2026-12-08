BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest -TasksPath (Join-Path $PSScriptRoot '..' 'fixtures' 'tasks')
    $tid = '11111111-2222-3333-4444-555555555555'
    Save-DeckhandTenantCache -Tenants @(@{ TenantId = $tid; Name = 'Contoso Ltd'; Roles = @('User Administrator'); InitialDomain = 'contoso.onmicrosoft.com' })
}
AfterAll { Remove-DeckhandTestData }

Describe 'Test-DeckhandRequest' {
    BeforeAll { $base = @{ Port = 5000; SessionSecret = 'sess'; CsrfToken = 'csrf'; HostHeader = '127.0.0.1:5000'; CookieHeader = 'a=b; deckhand=sess' } }
    It 'allows a GET with the cookie' { Test-DeckhandRequest @base -Method GET -Path '/api/tenants' | Should -BeNullOrEmpty }
    It 'refuses another host (DNS rebinding)' { Test-DeckhandRequest @base -Method GET -Path '/' -HostHeader 'evil.example:5000' | Should -Be 'Wrong host' }
    It 'refuses without the cookie' { Test-DeckhandRequest @base -Method GET -Path '/' -CookieHeader 'deckhand=nope' | Should -Match 'Not signed in' }
    It 'refuses a POST without CSRF' { Test-DeckhandRequest @base -Method POST -Path '/api/runs' | Should -Match 'CSRF' }
    It 'allows a POST with CSRF' { Test-DeckhandRequest @base -Method POST -Path '/api/runs' -CsrfHeader 'csrf' | Should -BeNullOrEmpty }
    It 'lets /launch through without a cookie' { Test-DeckhandRequest @base -Method GET -Path '/launch' -CookieHeader '' | Should -BeNullOrEmpty }
}

Describe 'Invoke-DeckhandApi' {
    It 'lists tenants with colours' {
        $r = Invoke-DeckhandApi -Method GET -Path '/api/tenants'
        $r.Status | Should -Be 200
        $r.Body.tenants[0].Name | Should -Be 'Contoso Ltd'
        $r.Body.tenants[0].Color | Should -Match '^#'
    }
    It 'lists visible tasks with permission against the tenant roles' {
        $r = Invoke-DeckhandApi -Method GET -Path '/api/tasks' -Query @{ tenantId = $tid }
        ($r.Body.tasks | Where-Object id -eq 'test.echo').permitted | Should -BeTrue
        $r.Body.tasks.id | Should -Not -Contain 'user.search'
    }
    It 'validates settings and has no app registration settings' {
        (Invoke-DeckhandApi -Method POST -Path '/api/settings' -Body @{ ConfirmationStyle = 'nope' }).Status | Should -Be 400
        (Invoke-DeckhandApi -Method POST -Path '/api/settings' -Body @{ ClientId = '14d82eec-204b-4c2f-b7e8-296a70dab67e'; LogRetentionDays = 60; Bogus = 1 }).Body.saved | Should -Be @('LogRetentionDays')
        Get-DeckhandSetting -Name Bogus | Should -BeNullOrEmpty
        Get-DeckhandSetting -Name ClientId | Should -BeNullOrEmpty
        (Invoke-DeckhandApi -Method GET -Path '/api/settings').Body.Keys | Should -Not -Contain 'ClientId'
    }
    It 'reports signed-in state from the last sign-in' {
        (Invoke-DeckhandApi -Method GET -Path '/api/session').Body.signedIn | Should -BeFalse
        Set-DeckhandSetting -Values @{ LastTech = 'tech@msp.example' }
        $b = (Invoke-DeckhandApi -Method GET -Path '/api/session').Body
        $b.signedIn | Should -BeTrue
        $b.tech | Should -Be 'tech@msp.example'
        Set-DeckhandSetting -Values @{ LastTech = '' }
    }
    It 'opens the sign-in window for the partner tenant or a known client only' {
        Mock -ModuleName Deckhand.Web Start-Process { }
        $r = Invoke-DeckhandApi -Method POST -Path '/api/signin'
        $r.Status | Should -Be 200
        $r.Body.requestId | Should -Match '^[0-9a-f-]{36}$'
        Should -Invoke -ModuleName Deckhand.Web Start-Process -Times 1 -ParameterFilter { ($ArgumentList -join ' ') -match 'SignIn-Deckhand\.ps1' -and ($ArgumentList -notcontains '-TenantId') }
        (Invoke-DeckhandApi -Method GET -Path '/api/signin').Body.requestId | Should -Be $r.Body.requestId
        $c = Invoke-DeckhandApi -Method POST -Path '/api/signin' -Body @{ tenantId = $tid }
        $c.Status | Should -Be 200
        Should -Invoke -ModuleName Deckhand.Web Start-Process -Times 1 -ParameterFilter { $ArgumentList -contains $tid -and ($ArgumentList -join ' ') -match 'Contoso Ltd' }
        (Invoke-DeckhandApi -Method POST -Path '/api/signin' -Body @{ tenantId = '99999999-2222-3333-4444-555555555555' }).Status | Should -Be 400
    }
    It "asks a client sign-in for the failing task's scopes only" {
        Mock -ModuleName Deckhand.Web Start-Process { }
        Mock -ModuleName Deckhand.Web Get-DeckhandTask { [pscustomobject]@{ Id = 'user.card'; TenantScope = 'Client'; GraphScopes = @('User.Read.All', 'AuditLog.Read.All') } } -ParameterFilter { $Id -eq 'user.card' }
        (Invoke-DeckhandApi -Method POST -Path '/api/signin' -Body @{ tenantId = $tid; taskId = 'user.card' }).Status | Should -Be 200
        Should -Invoke -ModuleName Deckhand.Web Start-Process -Times 1 -ParameterFilter { $i = [array]::IndexOf([object[]]$ArgumentList, '-Scopes'); $i -ge 0 -and $ArgumentList[$i + 1] -eq 'User.Read.All,AuditLog.Read.All' }
        (Invoke-DeckhandApi -Method POST -Path '/api/signin' -Body @{ tenantId = $tid; taskId = 'no.such.task' }).Status | Should -Be 400
    }
    It 'saves the client sign-in method and the Teams WAM switch, and refuses unknown methods' {
        (Invoke-DeckhandApi -Method POST -Path '/api/settings' -Body @{ GraphClientSignIn = 'Browser' }).Status | Should -Be 400
        (Invoke-DeckhandApi -Method POST -Path '/api/settings' -Body @{ GraphClientSignIn = 'DeviceCode'; TeamsDisableWAM = $false }).Status | Should -Be 200
        $b = (Invoke-DeckhandApi -Method GET -Path '/api/settings').Body
        $b.GraphClientSignIn | Should -Be 'DeviceCode'
        $b.TeamsDisableWAM | Should -BeFalse
        $b.Keys | Should -Not -Contain 'GraphDisableWAM'
        Set-DeckhandSetting -Values @{ GraphClientSignIn = 'Auto'; TeamsDisableWAM = $true }
    }
    It 'pins a tenant' {
        Invoke-DeckhandApi -Method POST -Path "/api/tenants/$tid/pin" | Out-Null
        Get-DeckhandSetting -Name PinnedTenants | Should -Contain $tid
    }
    It 'refuses a run for an unknown tenant' {
        (Invoke-DeckhandApi -Method POST -Path '/api/runs' -Body @{ taskId = 'test.query'; mode = 'query'; tenantId = 'x' }).Status | Should -Be 400
    }
    It 'starts a run with roles from the cache, not the browser, and returns its text' {
        $r = Invoke-DeckhandApi -Method POST -Path '/api/runs' -Body @{ taskId = 'test.echo'; mode = 'execute'; tenantId = $tid; target = @{ id = 'u1'; userPrincipalName = 'jane@contoso.com' }; roles = @('Global Administrator') }
        $r.Status | Should -Be 200
        $runId = $r.Body.runId
        $deadline = (Get-Date).AddSeconds(30)
        while ((Get-DeckhandRunStatus -RunId $runId) -eq 'running' -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 200 }
        $ev = Invoke-DeckhandApi -Method GET -Path "/api/runs/$runId/events" -Query @{ after = 0 }
        $ev.Body.status | Should -Be 'completed'
        $result = $ev.Body.events | Where-Object type -eq 'result'
        ($result.steps | Where-Object id -eq 'two').status | Should -Be 'blocked'   # User Administrator only: step two needs Exchange
        $text = (Invoke-DeckhandApi -Method GET -Path "/api/runs/$runId/text").Body.text
        $text | Should -Match '^Deckhand: Echo test - jane@contoso.com'
        $text | Should -Match 'Client: Contoso Ltd'
    }
    It 'saves the tenant list from a GDAP refresh run' {
        $runId = 'fake-run'
        $folder = Join-Path (Get-DeckhandPath -Kind Runs) $runId
        New-Item -ItemType Directory $folder -Force | Out-Null
        Write-DeckhandJsonFile -Path (Join-Path $folder 'run.json') -InputObject @{ taskId = 'system.tenants'; pid = 0 }
        Update-DeckhandFromRunEvent -RunId $runId -Events @(@{ type = 'data'; data = @(@{ TenantId = 'abc'; Name = 'Fabrikam'; Roles = @('Global Reader') }) }, @{ type = 'signedIn'; account = 'adam@msp.example' })
        (Get-DeckhandTenant).Name | Should -Contain 'Fabrikam'
        Get-DeckhandSetting -Name LastTech | Should -Be 'adam@msp.example'
    }
    It 'answers 404 for unknown routes' { (Invoke-DeckhandApi -Method GET -Path '/api/nope').Status | Should -Be 404 }
}
