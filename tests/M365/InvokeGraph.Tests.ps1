BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
}
AfterAll { Remove-DeckhandTestData }

# The real -All shape must match what a test Mock returning @(...) produces, so task tests catch
# shape bugs. These run the real helper with only Invoke-MgGraphRequest mocked.
Describe 'Invoke-DeckhandGraph -All' {
    It 'returns nothing for an empty list' {
        Mock -ModuleName Deckhand.M365 Invoke-MgGraphRequest { @{ value = @() } }
        @(Invoke-DeckhandGraph -Uri '/v1.0/users' -All).Count | Should -Be 0
    }
    It 'returns the single item itself for a one-item list, like a mock does' {
        Mock -ModuleName Deckhand.M365 Invoke-MgGraphRequest { @{ value = @(@{ id = 'a' }) } }
        $r = @(Invoke-DeckhandGraph -Uri '/v1.0/users' -All)
        $r.Count | Should -Be 1
        $r[0].id | Should -Be 'a'
        $mocked = @(& { @(@{ id = 'a' }) })
        $mocked.Count | Should -Be $r.Count
    }
    It 'follows nextLink and returns every item flat' {
        Mock -ModuleName Deckhand.M365 Invoke-MgGraphRequest { @{ value = @(@{ id = 'a' }, @{ id = 'b' }); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/users?page=2' } } -ParameterFilter { $Uri -notlike '*page=2' }
        Mock -ModuleName Deckhand.M365 Invoke-MgGraphRequest { @{ value = @(@{ id = 'c' }) } } -ParameterFilter { $Uri -like '*page=2' }
        $r = @(Invoke-DeckhandGraph -Uri '/v1.0/users' -All)
        $r.id | Should -Be @('a', 'b', 'c')
        @(Invoke-DeckhandGraph -Uri '/v1.0/users' -All | ForEach-Object { $_.id }) | Should -Be @('a', 'b', 'c')
    }
    It 'returns the raw response without -All' {
        Mock -ModuleName Deckhand.M365 Invoke-MgGraphRequest { @{ id = 'me' } }
        (Invoke-DeckhandGraph -Uri '/v1.0/me').id | Should -Be 'me'
    }
}

Describe 'Graph -All mocks in tests' {
    It 'no test mock wraps its list in a leading comma (that is not the real shape)' {
        $bad = Get-ChildItem (Join-Path (Get-DeckhandRepoPath) 'tests') -Recurse -Filter '*.ps1' |
            Select-String -Pattern '\{\s*,\s*@\(', '^\s*,\s*@\(' |
            Where-Object { $_.Path -notlike '*InvokeGraph.Tests.ps1' }
        @($bad | ForEach-Object { "$($_.Path):$($_.LineNumber)" }) | Should -BeNullOrEmpty
    }
}
