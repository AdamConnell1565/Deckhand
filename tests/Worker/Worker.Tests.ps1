BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest -TasksPath (Join-Path $PSScriptRoot '..' 'fixtures' 'tasks')

    function New-RunFolder([hashtable]$Request) {
        $folder = Join-Path (Get-DeckhandPath -Kind Runs) ([guid]::NewGuid().ToString('n'))
        New-Item -ItemType Directory -Path $folder | Out-Null
        $Request.runId = Split-Path -Leaf $folder
        Write-DeckhandJsonFile -Path (Join-Path $folder 'request.json') -InputObject $Request
        $folder
    }
    function Get-Events([string]$Folder) { Get-DeckhandRunEvent -RunId (Split-Path -Leaf $Folder) -RevealSecrets }
}
AfterAll { Remove-DeckhandTestData }

Describe 'Worker host (in process)' {
    It 'preflight marks steps the roles do not allow' {
        $f = New-RunFolder @{ mode = 'preflight'; taskId = 'test.echo'; tenant = (New-TestTenant -Roles 'User Administrator'); target = @{ id = 'u1' } }
        Invoke-DeckhandWorkerHost -RunFolder $f
        $pre = Get-Events $f | Where-Object type -eq 'preflight'
        ($pre.steps | Where-Object id -eq 'one').state | Should -Be 'ready'
        ($pre.steps | Where-Object id -eq 'two').state | Should -Be 'notPermitted'
        ($pre.steps | Where-Object id -eq 'four').locked | Should -BeTrue
        (Get-Events $f | Select-Object -Last 1).status | Should -Be 'completed'
    }

    It 'execute applies ticks, never runs locked steps, orders results and protects secrets' {
        $f = New-RunFolder @{
            mode = 'execute'; taskId = 'test.echo'; tenant = (New-TestTenant -Roles 'Global Administrator'); target = @{ id = 'u1' }
            parameters = @{ Secret = (Protect-DeckhandSecret -Value 'Pw-123!') }
            selections = @{ two = @{ enabled = $false }; three = @{ enabled = $true; choices = @('a', 'b') }; four = @{ enabled = $true } }
        }
        Invoke-DeckhandWorkerHost -RunFolder $f
        $raw = Get-Content (Join-Path $f 'events.jsonl') -Raw
        $raw | Should -Not -Match 'Pw-123!'
        $result = Get-Events $f | Where-Object type -eq 'result'
        $result.steps.id | Should -Be @('one', 'two', 'three:a', 'three:b', 'four')
        ($result.steps | Where-Object id -eq 'one').secret.value | Should -Be 'Pw-123!'
        ($result.steps | Where-Object id -eq 'two').status | Should -Be 'skipped'
        ($result.steps | Where-Object id -eq 'four').status | Should -Be 'blocked'
        ($result.steps | Where-Object id -eq 'four').message | Should -Be 'Safeguard'
        $log = Get-ChildItem (Get-DeckhandPath -Kind Logs) -Filter "*$(Split-Path -Leaf $f).jsonl" | Get-Content -Raw
        $log | Should -Not -Match 'Pw-123!'
    }

    It 'a failing step does not stop the others and marks the run' {
        $f = New-RunFolder @{ mode = 'execute'; taskId = 'test.echo'; tenant = (New-TestTenant -Roles 'Global Administrator'); target = @{ id = 'u1' }; parameters = @{ Fail = $true } }
        Invoke-DeckhandWorkerHost -RunFolder $f
        $result = Get-Events $f | Where-Object type -eq 'result'
        ($result.steps | Where-Object id -eq 'three:a').status | Should -Be 'failed'
        ($result.steps | Where-Object id -eq 'three:a').error | Should -Be 'Microsoft said no'
        ($result.steps | Where-Object id -eq 'two').status | Should -Be 'done'
        (Get-Events $f | Select-Object -Last 1).status | Should -Be 'completedWithErrors'
    }

    It 'dry run plans and changes nothing' {
        $f = New-RunFolder @{ mode = 'dryrun'; taskId = 'test.echo'; tenant = (New-TestTenant -Roles 'Global Administrator'); target = @{ id = 'u1' } }
        Invoke-DeckhandWorkerHost -RunFolder $f
        $result = Get-Events $f | Where-Object type -eq 'result'
        ($result.steps | Where-Object id -eq 'one').status | Should -Be 'planned'
        ($result.steps | Where-Object id -eq 'one').message | Should -Be 'Would do one'
        @($result.steps | Where-Object status -eq 'done').Count | Should -Be 0
    }

    It 'connects to Graph and Exchange as the manifest asks' {
        $dir = Join-Path $TestDrive 'tasks/test.connect'
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        "@{ Id='test.connect'; Name='C'; Version='1.0.0'; Category='Reports'; Kind='query'; Target='Tenant'; Description='d'; Connections=@('Graph','Exchange'); GraphScopes=@('User.Read.All') }" | Set-Content (Join-Path $dir 'task.psd1')
        'function Invoke-Query { param($Context) @{ Data = $Context.Tenant.InitialDomain } }' | Set-Content (Join-Path $dir 'task.ps1')
        $env:DECKHAND_TASKS = Join-Path $TestDrive 'tasks'
        try {
            Mock -ModuleName Deckhand.Worker Connect-DeckhandGraph { @{ Account = 'tech@msp.example' } }
            Mock -ModuleName Deckhand.Worker Get-DeckhandInitialDomain { 'fabrikam.onmicrosoft.com' }
            Mock -ModuleName Deckhand.Worker Connect-DeckhandExchange { }
            Mock -ModuleName Deckhand.Worker Disconnect-ExchangeOnline { }
            $t = New-TestTenant; $t.Remove('InitialDomain')
            $f = New-RunFolder @{ mode = 'query'; taskId = 'test.connect'; tenant = $t }
            Invoke-DeckhandWorkerHost -RunFolder $f
            Should -Invoke -ModuleName Deckhand.Worker Connect-DeckhandGraph -Times 1 -ParameterFilter { $TenantId -eq $t.TenantId -and $Scopes -contains 'User.Read.All' }
            Should -Invoke -ModuleName Deckhand.Worker Connect-DeckhandExchange -Times 1 -ParameterFilter { $Organization -eq 'fabrikam.onmicrosoft.com' -and $UserPrincipalName -eq 'tech@msp.example' }
            (Get-Events $f | Where-Object type -eq 'data').data | Should -Be 'fabrikam.onmicrosoft.com'
            (Get-Events $f | Where-Object type -eq 'tenantInfo').initialDomain | Should -Be 'fabrikam.onmicrosoft.com'
        } finally { $env:DECKHAND_TASKS = Join-Path $PSScriptRoot '..' 'fixtures' 'tasks' }
    }

    It 'connects to SharePoint with the admin URL and disconnects afterwards' {
        $dir = Join-Path $TestDrive 'tasks/test.sharepoint'
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        "@{ Id='test.sharepoint'; Name='S'; Version='1.0.0'; Category='Reports'; Kind='query'; Target='Tenant'; Description='d'; Connections=@('Graph','SharePoint') }" | Set-Content (Join-Path $dir 'task.psd1')
        'function Invoke-Query { param($Context) @{ Data = $Context.Tenant.SharePointAdminUrl } }' | Set-Content (Join-Path $dir 'task.ps1')
        $env:DECKHAND_TASKS = Join-Path $TestDrive 'tasks'
        try {
            Mock -ModuleName Deckhand.Worker Connect-DeckhandGraph { @{ Account = 'tech@msp.example' } }
            Mock -ModuleName Deckhand.Worker Get-DeckhandSharePointAdminUrl { 'https://fabrikam-admin.sharepoint.com' }
            Mock -ModuleName Deckhand.Worker Connect-DeckhandSharePoint { }
            Mock -ModuleName Deckhand.Worker Disconnect-SPOService { }
            $f = New-RunFolder @{ mode = 'query'; taskId = 'test.sharepoint'; tenant = (New-TestTenant) }
            Invoke-DeckhandWorkerHost -RunFolder $f
            Should -Invoke -ModuleName Deckhand.Worker Connect-DeckhandSharePoint -Times 1 -ParameterFilter { $AdminUrl -eq 'https://fabrikam-admin.sharepoint.com' -and $TenantId -eq '11111111-2222-3333-4444-555555555555' }
            Should -Invoke -ModuleName Deckhand.Worker Disconnect-SPOService -Times 1
            (Get-Events $f | Where-Object type -eq 'data').data | Should -Be 'https://fabrikam-admin.sharepoint.com'
        } finally { $env:DECKHAND_TASKS = Join-Path $PSScriptRoot '..' 'fixtures' 'tasks' }
    }

    It 'connects to Microsoft Teams when the manifest asks and disconnects after' {
        $dir = Join-Path $TestDrive 'tasks3/test.teams'
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        "@{ Id='test.teams'; Name='T'; Version='1.0.0'; Category='Reports'; Kind='query'; Target='Tenant'; Description='d'; Connections=@('Graph','Teams'); GraphScopes=@('User.Read.All') }" | Set-Content (Join-Path $dir 'task.psd1')
        'function Invoke-Query { param($Context) @{ Data = 1 } }' | Set-Content (Join-Path $dir 'task.ps1')
        $env:DECKHAND_TASKS = Join-Path $TestDrive 'tasks3'
        try {
            Mock -ModuleName Deckhand.Worker Connect-DeckhandGraph { @{ Account = 'tech@msp.example' } }
            Mock -ModuleName Deckhand.Worker Connect-DeckhandTeams { }
            Mock -ModuleName Deckhand.Worker Disconnect-MicrosoftTeams { }
            Mock -ModuleName Deckhand.Worker Disconnect-MgGraph { }
            $t = New-TestTenant
            $f = New-RunFolder @{ mode = 'query'; taskId = 'test.teams'; tenant = $t }
            Invoke-DeckhandWorkerHost -RunFolder $f
            Should -Invoke -ModuleName Deckhand.Worker Connect-DeckhandTeams -Times 1 -ParameterFilter { $TenantId -eq $t.TenantId -and $AccountId -eq 'tech@msp.example' }
            Should -Invoke -ModuleName Deckhand.Worker Disconnect-MicrosoftTeams -Times 1
            Should -Invoke -ModuleName Deckhand.Worker Disconnect-MgGraph -Times 0
            (Get-Events $f | Select-Object -Last 1).status | Should -Be 'completed'
        } finally { $env:DECKHAND_TASKS = Join-Path $PSScriptRoot '..' 'fixtures' 'tasks' }
    }

    It 'does not disconnect Teams when the Teams sign-in failed' {
        $dir = Join-Path $TestDrive 'tasks4/test.teamsfail'
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        "@{ Id='test.teamsfail'; Name='T'; Version='1.0.0'; Category='Reports'; Kind='query'; Target='Tenant'; Description='d'; Connections=@('Teams') }" | Set-Content (Join-Path $dir 'task.psd1')
        'function Invoke-Query { param($Context) 1 }' | Set-Content (Join-Path $dir 'task.ps1')
        $env:DECKHAND_TASKS = Join-Path $TestDrive 'tasks4'
        try {
            Mock -ModuleName Deckhand.Worker Connect-DeckhandTeams { throw 'AADSTS50020: User account does not exist in tenant' }
            Mock -ModuleName Deckhand.Worker Disconnect-MicrosoftTeams { }
            $f = New-RunFolder @{ mode = 'query'; taskId = 'test.teamsfail'; tenant = (New-TestTenant) }
            Invoke-DeckhandWorkerHost -RunFolder $f
            Should -Invoke -ModuleName Deckhand.Worker Disconnect-MicrosoftTeams -Times 0
            (Get-Events $f | Where-Object type -eq 'error').message | Should -Match 'AADSTS50020'
            (Get-Events $f | Select-Object -Last 1).status | Should -Be 'failed'
        } finally { $env:DECKHAND_TASKS = Join-Path $PSScriptRoot '..' 'fixtures' 'tasks' }
    }

    It "uses a device code for clients when the setting says so, and asks for no scopes" {
        $dir = Join-Path $TestDrive 'tasks3/test.devicecode'
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        "@{ Id='test.devicecode'; Name='C'; Version='1.0.0'; Category='Reports'; Kind='query'; Target='Tenant'; Description='d'; Connections=@('Graph'); GraphScopes=@('User.Read.All') }" | Set-Content (Join-Path $dir 'task.psd1')
        'function Invoke-Query { param($Context) 1 }' | Set-Content (Join-Path $dir 'task.ps1')
        $env:DECKHAND_TASKS = Join-Path $TestDrive 'tasks3'
        try {
            Mock -ModuleName Deckhand.Worker Connect-DeckhandGraph { [pscustomobject]@{ Account = 'tech@msp.example' } }
            Set-DeckhandSetting -Values @{ GraphClientSignIn = 'DeviceCode' }
            $f = New-RunFolder @{ mode = 'query'; taskId = 'test.devicecode'; tenant = (New-TestTenant) }
            Invoke-DeckhandWorkerHost -RunFolder $f
            Should -Invoke -ModuleName Deckhand.Worker Connect-DeckhandGraph -Times 1 -ParameterFilter { $UseDeviceCode -and $Scopes -contains 'User.Read.All' -and -not $RequestScopes }
            Set-DeckhandSetting -Values @{ GraphClientSignIn = 'Auto' }
            $f = New-RunFolder @{ mode = 'query'; taskId = 'test.devicecode'; tenant = (New-TestTenant) }
            Invoke-DeckhandWorkerHost -RunFolder $f
            Should -Invoke -ModuleName Deckhand.Worker Connect-DeckhandGraph -Times 1 -ParameterFilter { -not $UseDeviceCode }
        } finally { $env:DECKHAND_TASKS = Join-Path $PSScriptRoot '..' 'fixtures' 'tasks'; Set-DeckhandSetting -Values @{ GraphClientSignIn = 'Auto' } }
    }

    It 'reports a sign-in failure as an error event' {
        $dir = Join-Path $TestDrive 'tasks2/test.signin'
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        "@{ Id='test.signin'; Name='C'; Version='1.0.0'; Category='Reports'; Kind='query'; Target='Tenant'; Description='d'; Connections=@('Graph') }" | Set-Content (Join-Path $dir 'task.psd1')
        'function Invoke-Query { param($Context) 1 }' | Set-Content (Join-Path $dir 'task.ps1')
        $env:DECKHAND_TASKS = Join-Path $TestDrive 'tasks2'
        try {
            Mock -ModuleName Deckhand.Worker Connect-DeckhandGraph { throw 'AADSTS65001: The user or administrator has not consented' }
            $f = New-RunFolder @{ mode = 'query'; taskId = 'test.signin'; tenant = (New-TestTenant) }
            Invoke-DeckhandWorkerHost -RunFolder $f
            (Get-Events $f | Where-Object type -eq 'error').message | Should -Match 'AADSTS65001'
            (Get-Events $f | Select-Object -Last 1).status | Should -Be 'failed'
        } finally { $env:DECKHAND_TASKS = Join-Path $PSScriptRoot '..' 'fixtures' 'tasks' }
    }
}

Describe 'Start-DeckhandRun (real worker process)' {
    It 'runs a query task in a separate pwsh process' {
        $run = Start-DeckhandRun -TaskId test.query -Mode query -Tenant (New-TestTenant) -Wait
        Get-DeckhandRunStatus -RunId $run.runId | Should -Be 'completed'
        $data = Get-DeckhandRunEvent -RunId $run.runId | Where-Object type -eq 'data'
        $data.text | Should -Be 'Tenant Contoso Ltd'
        $data.data.n | Should -Be @(1, 2)
    }
    It 'encrypts password parameters in the request file' {
        $run = Start-DeckhandRun -TaskId test.echo -Mode execute -Tenant (New-TestTenant -Roles 'Global Administrator') -Target @{ id = 'u1' } -Parameters @{ Secret = 'Typed-Pw-9' } -Wait
        Get-Content (Join-Path (Get-DeckhandPath -Kind Runs) $run.runId 'request.json') -Raw | Should -Not -Match 'Typed-Pw-9'
        $r = Get-DeckhandRunEvent -RunId $run.runId -RevealSecrets | Where-Object type -eq 'result'
        ($r.steps | Where-Object id -eq 'one').secret.value | Should -Be 'Typed-Pw-9'
        $hidden = Get-DeckhandRunEvent -RunId $run.runId | Where-Object type -eq 'result'
        ($hidden.steps | Where-Object id -eq 'one').secret.value | Should -BeNullOrEmpty
    }
    It 'refuses a missing tenant for a client task' {
        { Start-DeckhandRun -TaskId test.query -Mode query } | Should -Throw '*Pick a client*'
    }
}
