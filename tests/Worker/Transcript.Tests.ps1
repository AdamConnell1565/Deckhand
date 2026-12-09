BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest -TasksPath (Join-Path $PSScriptRoot '..' 'fixtures' 'tasks')

    function New-RunFolder([hashtable]$Request) {
        $folder = Join-Path (Get-DeckhandPath -Kind Runs) ([guid]::NewGuid().ToString('n'))
        New-Item -ItemType Directory -Path $folder | Out-Null
        if ($Request) {
            $Request.runId = Split-Path -Leaf $folder
            Write-DeckhandJsonFile -Path (Join-Path $folder 'request.json') -InputObject $Request
        }
        $folder
    }
    function Use-RunFolder([string]$Folder) {
        InModuleScope Deckhand.Worker -Parameters @{ F = $Folder } { param($F) $script:DeckhandRunFolder = $F; $script:DeckhandTraceNumber = 0; $script:DeckhandTraceSecrets = $null }
    }
    function Get-Transcript([string]$Folder) { Write-Output -NoEnumerate @((Get-DeckhandRunTranscript -RunId (Split-Path -Leaf $Folder)).entries) }

    # A stand-in for an Exchange-style module: real functions in a real module, so the lookup hook sees them.
    $fake = Join-Path $TestDrive 'FakeExchange.psm1'
    @'
function Get-FakeHelper { 'internal' }
function Get-FakeMailbox {
    [CmdletBinding(DefaultParameterSetName = 'Identity')]
    param(
        [Parameter(ParameterSetName = 'Identity', Position = 0, ValueFromPipeline)][Alias('Id')][string]$Identity,
        [Parameter(ParameterSetName = 'Anr')][string]$Anr,
        [object]$ResultSize,
        [switch]$Archive
    )
    process {
        $null = Get-FakeHelper
        if ($Identity -eq 'missing') { Write-Error "The operation couldn't be performed because object 'missing' couldn't be found." ; return }
        if ($Identity -eq 'boom') { throw 'Exchange said no' }
        [pscustomobject]@{ Identity = $(if ($Identity) { $Identity } else { "anr:$Anr" }); Archive = [bool]$Archive; ResultSize = [string]$ResultSize }
    }
}
function Set-FakeMailbox {
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory, ValueFromPipelineByPropertyName)][string]$Identity, [securestring]$Password, [string]$Notes)
    process { if ($PSCmdlet.ShouldProcess($Identity)) { "set $Identity" } }
}
Export-ModuleMember -Function Get-FakeMailbox, Set-FakeMailbox, Get-FakeHelper
'@ | Set-Content $fake
    Import-Module $fake -Global -Force -DisableNameChecking
}
AfterAll {
    InModuleScope Deckhand.Worker { Disable-DeckhandCommandTrace; $script:DeckhandRunFolder = $null }
    Remove-Module FakeExchange -ErrorAction SilentlyContinue
    Remove-DeckhandTestData
}

Describe 'Write-DeckhandTrace and Get-DeckhandRunTranscript' {
    AfterEach { InModuleScope Deckhand.Worker { $script:DeckhandRunFolder = $null } }

    It 'does nothing outside a run' {
        { Write-DeckhandTrace -Kind graph -Command 'GET x' -Response @{ a = 1 } } | Should -Not -Throw
    }

    It 'numbers entries and hides secret keys, typed passwords and SecureStrings' {
        $f = New-RunFolder; Use-RunFolder $f
        InModuleScope Deckhand.Worker { Register-DeckhandTraceSecret -Value 'Typed-Pw-99' }
        Write-DeckhandTrace -Kind graph -Command 'PATCH https://graph.microsoft.com/v1.0/users/u1' -Request '{"passwordProfile":{"password":"Gen-Pw-1","forceChangePasswordNextSignIn":true},"passwordPolicies":"DisablePasswordExpiration","note":"Typed-Pw-99"}' -Response @{ newPassword = 'Gen-Pw-2'; access_token = 'eyJ.abc'; ok = $true }
        Write-DeckhandTrace -Kind exchange -Command 'Set-Mailbox -Identity x' -Response ([pscustomobject]@{ Name = 'x'; Password = (ConvertTo-SecureString 'Ss-1' -AsPlainText -Force) })
        $raw = Get-Content (Join-Path $f 'transcript.jsonl') -Raw
        foreach ($s in 'Gen-Pw-1', 'Gen-Pw-2', 'Typed-Pw-99', 'eyJ.abc', 'Ss-1') { $raw | Should -Not -Match ([regex]::Escape($s)) }
        $t = Get-Transcript $f
        $t.n | Should -Be @(1, 2)
        $t[0].request | Should -Match 'forceChangePasswordNextSignIn'
        $t[0].request | Should -Match 'DisablePasswordExpiration'
        $t[0].response | Should -Match '\[hidden\]'
        $t[1].kind | Should -Be 'exchange'
    }

    It 'cuts long responses and long lists, and counts Graph items' {
        $f = New-RunFolder; Use-RunFolder $f
        $items = 1..450 | ForEach-Object { @{ id = "id-$_" } }
        Write-DeckhandTrace -Kind graph -Command 'GET https://graph.microsoft.com/v1.0/users' -Response @{ value = $items }
        Write-DeckhandTrace -Kind graph -Command 'GET https://graph.microsoft.com/v1.0/big' -Response @{ value = @(1..150 | ForEach-Object { @{ displayName = ('x' * 2000) } }) }
        $t = Get-Transcript $f
        $t[0].count | Should -Be 450
        $t[0].response | Should -Match '250 more not shown \(450 in all\)'
        $t[0].truncated | Should -BeNullOrEmpty
        $t[1].truncated | Should -BeTrue
        $t[1].response.Length | Should -Be 200000
        $t[1].responseSize | Should -BeGreaterThan 200000
    }

    It 'reads on from an offset and leaves a half-written line for next time' {
        $f = New-RunFolder; Use-RunFolder $f
        Write-DeckhandTrace -Kind graph -Command 'GET one' -Response 1
        $first = Get-DeckhandRunTranscript -RunId (Split-Path -Leaf $f)
        @($first.entries).Count | Should -Be 1
        Write-DeckhandTrace -Kind graph -Command 'GET two' -Response 2
        [IO.File]::AppendAllText((Join-Path $f 'transcript.jsonl'), '{"n":3,"comm')
        $next = Get-DeckhandRunTranscript -RunId (Split-Path -Leaf $f) -Offset $first.offset
        @($next.entries).command | Should -Be @('GET two')
        (Get-DeckhandRunTranscript -RunId (Split-Path -Leaf $f) -Offset $next.offset).entries.Count | Should -Be 0
    }

    It 'the API returns entries and the next offset' {
        $f = New-RunFolder; Use-RunFolder $f
        Write-DeckhandTrace -Kind graph -Command 'GET one' -Response 1
        $r = Invoke-DeckhandApi -Method GET -Path "/api/runs/$(Split-Path -Leaf $f)/transcript" -Query @{ offset = '0' }
        $r.Status | Should -Be 200
        $r.Body.entries[0].command | Should -Be 'GET one'
        $r.Body.offset | Should -BeGreaterThan 0
        (Invoke-DeckhandApi -Method GET -Path "/api/runs/$(Split-Path -Leaf $f)/transcript" -Query @{ offset = 'x' }).Status | Should -Be 400
    }
}

Describe 'Invoke-DeckhandGraph records every request' {
    AfterEach { InModuleScope Deckhand.Worker { $script:DeckhandRunFolder = $null } }

    It 'records method, URL, body and response, each page separately' {
        $f = New-RunFolder; Use-RunFolder $f
        Mock -ModuleName Deckhand.M365 Invoke-MgGraphRequest { @{ value = @(@{ id = 'b' }) } } -ParameterFilter { $Uri -like '*page2*' }
        Mock -ModuleName Deckhand.M365 Invoke-MgGraphRequest { @{ value = @(@{ id = 'a' }); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/users?page2' } } -ParameterFilter { $Uri -notlike '*page2*' -and $Method -eq 'GET' }
        Mock -ModuleName Deckhand.M365 Invoke-MgGraphRequest { @{ id = 'new' } } -ParameterFilter { $Method -eq 'POST' }
        @(Invoke-DeckhandGraph -Uri '/v1.0/users' -All -Eventual).Count | Should -Be 2
        Invoke-DeckhandGraph -Method POST -Uri '/v1.0/users' -Body @{ displayName = 'Jo'; passwordProfile = @{ password = 'Secret-77' } } | Out-Null
        $t = Get-Transcript $f
        $t.command | Should -Be @('GET https://graph.microsoft.com/v1.0/users', 'GET https://graph.microsoft.com/v1.0/users?page2', 'POST https://graph.microsoft.com/v1.0/users')
        $t[0].note | Should -Be 'ConsistencyLevel: eventual'
        $t[0].count | Should -Be 1
        $t[2].request | Should -Match '"displayName": "Jo"'
        $t[2].request | Should -Not -Match 'Secret-77'
        $t[2].response | Should -Match '"id": "new"'
    }

    It 'records Microsoft''s error and still throws it' {
        $f = New-RunFolder; Use-RunFolder $f
        Mock -ModuleName Deckhand.M365 Invoke-MgGraphRequest { throw 'Insufficient privileges to complete the operation.' }
        { Invoke-DeckhandGraph -Method DELETE -Uri '/v1.0/users/u1' } | Should -Throw '*Insufficient privileges*'
        $t = Get-Transcript $f
        $t[0].status | Should -Be 'error'
        $t[0].error | Should -Match 'Insufficient privileges'
    }
}

Describe 'Command trace (Exchange, Teams, SharePoint module commands)' {
    BeforeEach {
        $script:f = New-RunFolder; Use-RunFolder $script:f
        InModuleScope Deckhand.Worker { Enable-DeckhandCommandTrace -ModulePattern '^FakeExchange$' }
    }
    AfterEach { InModuleScope Deckhand.Worker { Disable-DeckhandCommandTrace; $script:DeckhandRunFolder = $null } }

    It 'records parameters and output and returns the output unchanged' {
        $r = Get-FakeMailbox -Identity 'jo@contoso.com' -ResultSize Unlimited -Archive
        $r.Identity | Should -Be 'jo@contoso.com'
        $r.Archive | Should -BeTrue
        $t = Get-Transcript $script:f
        $t.Count | Should -Be 1
        $t[0].kind | Should -Be 'exchange'
        $t[0].command | Should -Be "Get-FakeMailbox -Identity 'jo@contoso.com' -ResultSize 'Unlimited' -Archive"
        $t[0].response | Should -Match '"Identity": "jo@contoso.com"'
        $t[0].ms | Should -BeGreaterOrEqual 0
    }

    It 'leaves binding to the real command: positional values, aliases, parameter sets, switch:$false' {
        (Get-FakeMailbox 'pos@contoso.com').Identity | Should -Be 'pos@contoso.com'
        (Get-FakeMailbox -Id 'alias@contoso.com').Identity | Should -Be 'alias@contoso.com'
        (Get-FakeMailbox -Anr 'jo').Identity | Should -Be 'anr:jo'
        (Get-FakeMailbox -Identity 'x' -Archive:$false).Archive | Should -BeFalse
        (Get-FakeMailbox).Identity | Should -Be 'anr:'
        $t = Get-Transcript $script:f
        $t[0].command | Should -Be "Get-FakeMailbox 'pos@contoso.com'"
        $t[3].command | Should -Be "Get-FakeMailbox -Identity 'x' -Archive:`$false"
    }

    It 'does not record the module''s own internal calls' {
        Get-FakeMailbox -Identity a | Out-Null
        (Get-Transcript $script:f).command | Should -Not -Contain 'Get-FakeHelper'
        (Get-Transcript $script:f).Count | Should -Be 1
    }

    It 'handles pipeline input and records commands run further down the pipeline' {
        $out = @('a', 'b') | Get-FakeMailbox | ForEach-Object { Set-FakeMailbox -Identity $_.Identity -Notes 'n' -Confirm:$false }
        $out | Should -Be @('set a', 'set b')
        $piped = @(Get-FakeMailbox -Identity c | Set-FakeMailbox -Confirm:$false)
        $piped | Should -Be @('set c')
        $t = Get-Transcript $script:f
        $t.command | Should -Contain "Set-FakeMailbox -Identity 'a' -Notes 'n' -Confirm:`$false"
        $t.command | Should -Contain "Set-FakeMailbox -Identity 'b' -Notes 'n' -Confirm:`$false"
        ($t | Where-Object { $_.command -eq 'Get-FakeMailbox' }).note | Should -Be '2 objects piped in'
        ($t | Where-Object { $_.command -eq 'Set-FakeMailbox -Confirm:$false' }).note | Should -Be '1 object piped in'
    }

    It 'hides SecureString parameters' {
        Set-FakeMailbox -Identity x -Password (ConvertTo-SecureString 'Pw-Plain-5' -AsPlainText -Force) -Confirm:$false | Out-Null
        (Get-Transcript $script:f)[0].command | Should -Be "Set-FakeMailbox -Identity 'x' -Password [hidden] -Confirm:`$false"
        Get-Content (Join-Path $script:f 'transcript.jsonl') -Raw | Should -Not -Match 'Pw-Plain-5'
    }

    It 'records an error, rethrows it, and keeps tracing later commands' {
        { Get-FakeMailbox -Identity boom -ErrorAction Stop } | Should -Throw '*Exchange said no*'
        Get-FakeMailbox -Identity missing -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        Get-FakeMailbox -Identity after | Out-Null
        $t = Get-Transcript $script:f
        $t[0].status | Should -Be 'error'
        $t[0].error | Should -Match 'Exchange said no'
        $t[1].warnings | Should -Match "couldn't be found"
        $t[2].command | Should -Be "Get-FakeMailbox -Identity 'after'"
    }

    It 'leaves Get-Command answers alone and stops after Disable' {
        (Get-Command Get-FakeMailbox).Parameters.ContainsKey('Anr') | Should -BeTrue
        InModuleScope Deckhand.Worker { Disable-DeckhandCommandTrace }
        Get-FakeMailbox -Identity quiet | Out-Null
        (Get-Transcript $script:f).Count | Should -Be 0
    }
}

Describe 'Worker host writes a transcript' {
    It 'records sections and Graph requests for a run, and hides typed passwords' {
        Mock -ModuleName Deckhand.M365 Invoke-MgGraphRequest { @{ id = 'u1'; displayName = 'Jo' } }
        $dir = Join-Path $TestDrive 'tasks/test.trace'
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        "@{ Id='test.trace'; Name='T'; Version='1.0.0'; Category='Reports'; Kind='query'; Target='Tenant'; Description='d'; Parameters=@(@{ Name='Pw'; Label='Pw'; Type='password' }) }" | Set-Content (Join-Path $dir 'task.psd1')
        'function Invoke-Query { param($Context) $u = Invoke-DeckhandGraph -Method PATCH -Uri "/v1.0/users/u1" -Body @{ note = $Context.Parameters.Pw }; @{ Data = $u; Text = $u.displayName } }' | Set-Content (Join-Path $dir 'task.ps1')
        $old = $env:DECKHAND_TASKS; $env:DECKHAND_TASKS = Join-Path $TestDrive 'tasks'
        try {
            $f = New-RunFolder @{ mode = 'query'; taskId = 'test.trace'; tenant = (New-TestTenant); parameters = @{ Pw = (Protect-DeckhandSecret -Value 'Form-Pw-42') } }
            Invoke-DeckhandWorkerHost -RunFolder $f
        } finally { $env:DECKHAND_TASKS = $old }
        $t = Get-Transcript $f
        ($t | Where-Object kind -eq 'section').command | Should -Contain 'Read (changes nothing)'
        $g = $t | Where-Object kind -eq 'graph'
        $g.command | Should -Be 'PATCH https://graph.microsoft.com/v1.0/users/u1'
        $g.response | Should -Match '"displayName": "Jo"'
        Get-Content (Join-Path $f 'transcript.jsonl') -Raw | Should -Not -Match 'Form-Pw-42'
        InModuleScope Deckhand.Worker { $script:DeckhandTraceState } | Should -BeNullOrEmpty
    }
}
