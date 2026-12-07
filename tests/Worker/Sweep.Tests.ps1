BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest -TasksPath (Join-Path $PSScriptRoot '..' 'fixtures' 'tasks')
    $script:Tenants = @(
        @{ TenantId = '11111111-0000-0000-0000-000000000001'; Name = 'Contoso Ltd'; InitialDomain = 'contoso.onmicrosoft.com'; Roles = @('Global Reader') }
        @{ TenantId = '11111111-0000-0000-0000-000000000002'; Name = 'Broken Co'; InitialDomain = 'broken.onmicrosoft.com'; Roles = @('Global Reader') }
        @{ TenantId = '11111111-0000-0000-0000-000000000003'; Name = 'Adatum'; InitialDomain = 'adatum.onmicrosoft.com'; Roles = @('Global Reader') }
    )
    Save-DeckhandTenantCache -Tenants $script:Tenants
    function New-SweepFolder([hashtable]$Request) {
        $folder = Join-Path (Get-DeckhandPath -Kind Runs) ([guid]::NewGuid().ToString('n'))
        New-Item -ItemType Directory -Path $folder | Out-Null
        $Request.runId = Split-Path -Leaf $folder
        $Request.mode = 'sweep'
        if (-not $Request.startedAt) { $Request.startedAt = [DateTime]::UtcNow.ToString('o') }
        Write-DeckhandJsonFile -Path (Join-Path $folder 'request.json') -InputObject $Request
        Write-DeckhandJsonFile -Path (Join-Path $folder 'run.json') -InputObject @{ runId = $Request.runId; mode = 'sweep'; pid = $PID }
        $folder
    }
}
AfterAll { Remove-DeckhandTestData }

Describe 'Start-DeckhandSweep' {
    It 'refuses action tasks' { { Start-DeckhandSweep -TaskId test.echo } | Should -Throw '*read-only*' }
    It 'refuses when no clients match' { { Start-DeckhandSweep -TaskId test.query -TenantIds '99999999-0000-0000-0000-000000000000' } | Should -Throw '*No clients*' }
}

Describe 'Invoke-DeckhandSweepHost (in process, worker runs mocked)' {
    BeforeEach {
        Mock -ModuleName Deckhand.Worker Wait-DeckhandRunExit { $true }
        Mock -ModuleName Deckhand.Worker Start-DeckhandRun {
            # Fake a finished child run folder with the events a real worker would write.
            $id = 'child-' + [guid]::NewGuid().ToString('n').Substring(0, 8)
            $f = Join-Path (Get-DeckhandPath -Kind Runs) $id
            New-Item -ItemType Directory $f | Out-Null
            Write-DeckhandJsonFile -Path (Join-Path $f 'request.json') -InputObject @{ runId = $id; mode = 'query'; taskId = $TaskId; tenant = $Tenant; startedAt = [DateTime]::UtcNow.ToString('o') }
            Write-DeckhandJsonFile -Path (Join-Path $f 'run.json') -InputObject @{ runId = $id; pid = 0 }
            $lines = if ($Tenant.Name -eq 'Broken Co') {
                @(@{ type = 'error'; message = 'AADSTS65001: not consented' }, @{ type = 'end'; status = 'failed' })
            } else {
                @(@{ type = 'signedIn'; account = 'tech@msp.example' }, @{ type = 'tenantInfo'; tenantId = $Tenant.TenantId; initialDomain = $Tenant.InitialDomain },
                  @{ type = 'data'; data = @(@{ spare = 2 }); text = "[SPARE] 2 in $($Tenant.Name)" }, @{ type = 'end'; status = 'completed' })
            }
            Set-Content -Path (Join-Path $f 'events.jsonl') -Value ($lines | ForEach-Object { $_ | ConvertTo-Json -Compress -Depth 5 })
            @{ runId = $id; pid = 0 }
        }
    }

    It 'runs each client in turn, keeps going after a failure and adds a summary' {
        $f = New-SweepFolder @{ taskId = 'test.sweep'; tenants = $script:Tenants; parameters = @{ Days = 30 }; tech = 'tech@msp.example' }
        Invoke-DeckhandSweepHost -RunFolder $f
        $ev = Get-DeckhandRunEvent -RunId (Split-Path -Leaf $f)
        $t = @($ev | Where-Object type -eq 'tenant')
        $t.name | Should -Be @('Contoso Ltd', 'Broken Co', 'Adatum')
        $t.status | Should -Be @('completed', 'failed', 'completed')
        $t[1].error | Should -Match 'AADSTS65001'
        $t[0].text | Should -Be '[SPARE] 2 in Contoso Ltd'
        ($ev | Where-Object type -eq 'data').text | Should -Be '4 spare across 2 clients'
        @($ev | Where-Object type -eq 'signedIn').Count | Should -Be 1
        @($ev | Where-Object type -eq 'tenantInfo').Count | Should -Be 2
        $end = $ev | Select-Object -Last 1
        $end.status | Should -Be 'completedWithErrors'
        $end.failed | Should -Be 1
        Should -Invoke -ModuleName Deckhand.Worker Start-DeckhandRun -Times 3 -ParameterFilter { $Mode -eq 'query' -and $Parameters.Days -eq 30 -and $Tech -eq 'tech@msp.example' }
    }

    It 'skips clients where the cached roles do not cover the task' {
        $dir = Join-Path $TestDrive 'tasks/test.roles'
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        "@{ Id='test.roles'; Name='R'; Version='1.0.0'; Category='Reports'; Kind='query'; Target='Tenant'; Description='d'; Roles=@('Exchange Administrator') }" | Set-Content (Join-Path $dir 'task.psd1')
        'function Invoke-Query { param($Context) 1 }' | Set-Content (Join-Path $dir 'task.ps1')
        $env:DECKHAND_TASKS = Join-Path $TestDrive 'tasks'
        try {
            $f = New-SweepFolder @{ taskId = 'test.roles'; tenants = @($script:Tenants[0]) }
            Invoke-DeckhandSweepHost -RunFolder $f
            $t = Get-DeckhandRunEvent -RunId (Split-Path -Leaf $f) | Where-Object type -eq 'tenant'
            $t.status | Should -Be 'skipped'
            $t.error | Should -Match 'Exchange Administrator'
            Should -Invoke -ModuleName Deckhand.Worker Start-DeckhandRun -Times 0
        } finally { $env:DECKHAND_TASKS = Join-Path $PSScriptRoot '..' 'fixtures' 'tasks' }
    }

    It 'stops a client that takes too long and moves on' {
        Mock -ModuleName Deckhand.Worker Wait-DeckhandRunExit { $false }
        Mock -ModuleName Deckhand.Worker Stop-DeckhandRun { }
        $f = New-SweepFolder @{ taskId = 'test.sweep'; tenants = @($script:Tenants[0], $script:Tenants[2]) }
        Invoke-DeckhandSweepHost -RunFolder $f -TimeoutSeconds 60
        $t = @(Get-DeckhandRunEvent -RunId (Split-Path -Leaf $f) | Where-Object type -eq 'tenant')
        $t.Count | Should -Be 2
        $t[0].status | Should -Be 'failed'
        $t[0].error | Should -Match 'Stopped after 1 minutes'
        Should -Invoke -ModuleName Deckhand.Worker Stop-DeckhandRun -Times 2
    }

    It 'builds the copied text: summary, one block per client, and one client on its own' {
        $f = New-SweepFolder @{ taskId = 'test.sweep'; tenants = $script:Tenants; tech = 'tech@msp.example' }
        Invoke-DeckhandSweepHost -RunFolder $f
        $id = Split-Path -Leaf $f
        $text = Get-DeckhandRunText -RunId $id
        $text | Should -Match '^Deckhand: Sweep test - all clients'
        $text | Should -Match 'Client: 3 clients'
        $text | Should -Match '4 spare across 2 clients'
        $text | Should -Match '== Broken Co ==\r?\n\[FAIL\] AADSTS65001'
        $text | Should -Match '== Adatum ==\r?\n\[SPARE\] 2 in Adatum'
        $text | Should -Match 'Result: 2 clients done, 1 failed$'
        $one = Get-DeckhandRunText -RunId $id -TenantId $script:Tenants[2].TenantId
        $one | Should -Match 'Client: Adatum'
        $one | Should -Match '\[SPARE\] 2 in Adatum'
        $one | Should -Not -Match 'Contoso'
    }
}

Describe 'Sweep (real processes)' {
    It 'runs the sweep and one worker per client' {
        $run = Start-DeckhandSweep -TaskId test.sweep -TenantIds $script:Tenants[0].TenantId, $script:Tenants[2].TenantId -Wait
        Get-DeckhandRunStatus -RunId $run.runId | Should -Be 'completed'
        $ev = Get-DeckhandRunEvent -RunId $run.runId
        ($ev | Where-Object type -eq 'tenant').name | Should -Be @('Adatum', 'Contoso Ltd')
        ($ev | Where-Object type -eq 'data').text | Should -Be '4 spare across 2 clients'
    }
    It 'stopping a sweep also stops the client run it is waiting on' {
        $runs = Get-DeckhandPath -Kind Runs
        $sweep = Join-Path $runs 'sweep-stop'; $child = Join-Path $runs 'child-stop'
        New-Item -ItemType Directory $sweep, $child -Force | Out-Null
        $p1 = Start-Process (Get-DeckhandPwshPath) -ArgumentList '-NoProfile', '-Command', 'Start-Sleep 60' -PassThru
        $p2 = Start-Process (Get-DeckhandPwshPath) -ArgumentList '-NoProfile', '-Command', 'Start-Sleep 60' -PassThru
        Write-DeckhandJsonFile -Path (Join-Path $sweep 'run.json') -InputObject @{ pid = $p1.Id }
        Write-DeckhandJsonFile -Path (Join-Path $child 'run.json') -InputObject @{ pid = $p2.Id }
        Write-DeckhandJsonFile -Path (Join-Path $sweep 'child.json') -InputObject @{ runId = 'child-stop'; pid = $p2.Id }
        Stop-DeckhandRun -RunId 'sweep-stop' -Confirm:$false
        $p1.WaitForExit(5000) | Should -BeTrue
        $p2.WaitForExit(5000) | Should -BeTrue
        Get-DeckhandRunStatus -RunId 'child-stop' | Should -Be 'failed'
    }
}

Describe 'Sweep API' {
    It 'marks sweepable tasks and lists connections' {
        $r = Invoke-DeckhandApi -Method GET -Path '/api/tasks'
        ($r.Body.tasks | Where-Object id -eq 'test.sweep').sweep | Should -BeTrue
        ($r.Body.tasks | Where-Object id -eq 'test.echo').sweep | Should -BeFalse
    }
    It 'refuses a sweep of an action task' {
        (Invoke-DeckhandApi -Method POST -Path '/api/sweeps' -Body @{ taskId = 'test.echo' }).Status | Should -Be 400
    }
    It 'starts a sweep for chosen clients and returns one client''s text' {
        $r = Invoke-DeckhandApi -Method POST -Path '/api/sweeps' -Body @{ taskId = 'test.sweep'; tenantIds = @($script:Tenants[0].TenantId, 'not-a-guid') }
        $r.Status | Should -Be 200
        $r.Body.tenantCount | Should -Be 1
        $id = $r.Body.runId
        $deadline = (Get-Date).AddSeconds(60)
        while ((Get-DeckhandRunStatus -RunId $id) -eq 'running' -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 300 }
        $t = Invoke-DeckhandApi -Method GET -Path "/api/runs/$id/text" -Query @{ tenant = $script:Tenants[0].TenantId }
        $t.Body.text | Should -Match 'Contoso Ltd'
        (Invoke-DeckhandApi -Method GET -Path "/api/runs/$id/text" -Query @{ tenant = 'x' }).Status | Should -Be 400
    }
}
