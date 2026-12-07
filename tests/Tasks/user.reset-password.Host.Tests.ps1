# End to end through the worker host: role checks, the fresh preflight before execute, and the
# generated password kept out of the event file and log.
BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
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

Describe 'user.reset-password through the worker host' {
    BeforeEach {
        Mock -ModuleName Deckhand.Worker Connect-DeckhandGraph { @{ Account = 'tech@msp.example' } }
        Mock -ModuleName Deckhand.M365 Invoke-DeckhandGraph { @{ id = 'u1'; displayName = 'Jane Doe'; userPrincipalName = 'jane@contoso.com'; accountEnabled = $true } } -ParameterFilter { $Uri -like '*/users/u1?*' }
        Mock -ModuleName Deckhand.Worker Invoke-DeckhandGraph { @{ newPassword = 'Cuyo5459' } } -ParameterFilter { $Uri -like '*/resetPassword' }
    }
    It 'a Helpdesk Administrator cannot reset a Global Administrator' {
        Mock -ModuleName Deckhand.M365 Get-DeckhandUserAdminRole { @('Global Administrator') }
        $f = New-RunFolder @{ mode = 'preflight'; taskId = 'user.reset-password'; tenant = (New-TestTenant -Roles 'Helpdesk Administrator'); target = @{ id = 'u1' } }
        Invoke-DeckhandWorkerHost -RunFolder $f
        $pre = Get-Events $f | Where-Object type -eq 'preflight'
        ($pre.steps | Where-Object id -eq 'reset').state | Should -Be 'notPermitted'
        $pre.card.Warnings[0] | Should -Match 'Global Administrator'
    }
    It 'resets an ordinary user and keeps the password out of the files' {
        Mock -ModuleName Deckhand.M365 Get-DeckhandUserAdminRole { @() }
        $f = New-RunFolder @{ mode = 'execute'; taskId = 'user.reset-password'; tenant = (New-TestTenant -Roles 'Helpdesk Administrator'); target = @{ id = 'u1' }; selections = @{ revoke = @{ enabled = $false } } }
        Invoke-DeckhandWorkerHost -RunFolder $f
        $result = Get-Events $f | Where-Object type -eq 'result'
        $reset = $result.steps | Where-Object id -eq 'reset'
        $reset.status | Should -Be 'done'
        $reset.secret.value | Should -Be 'Cuyo5459'
        ($result.steps | Where-Object id -eq 'revoke').status | Should -Be 'skipped'
        Get-Content (Join-Path $f 'events.jsonl') -Raw | Should -Not -Match 'Cuyo5459'
        Get-ChildItem (Get-DeckhandPath -Kind Logs) -Filter "*$(Split-Path -Leaf $f).jsonl" | Get-Content -Raw | Should -Not -Match 'Cuyo5459'
        (Get-Events $f | Select-Object -Last 1).status | Should -Be 'completed'
    }
}
