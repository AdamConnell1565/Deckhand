BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
}
AfterAll { Remove-DeckhandTestData }

Describe 'Connect-DeckhandTeams' {
    It 'connects to the client tenant with the engineer''s account' {
        Mock -ModuleName Deckhand.M365 Connect-MicrosoftTeams { [pscustomobject]@{ Account = 'tech@msp.example'; TenantId = $TenantId } }
        $r = Connect-DeckhandTeams -TenantId 'tid-1' -AccountId 'tech@msp.example'
        $r.TenantId | Should -Be 'tid-1'
        Should -Invoke -ModuleName Deckhand.M365 Connect-MicrosoftTeams -Times 1 -ParameterFilter { $TenantId -eq 'tid-1' -and $AccountId -eq 'tech@msp.example' }
    }
    It 'leaves out -AccountId when the engineer is not known yet' {
        Mock -ModuleName Deckhand.M365 Connect-MicrosoftTeams { }
        Connect-DeckhandTeams -TenantId 'tid-1'
        Should -Invoke -ModuleName Deckhand.M365 Connect-MicrosoftTeams -Times 1 -ParameterFilter { $TenantId -eq 'tid-1' -and -not $AccountId }
    }
}

Describe 'Teams in task manifests' {
    BeforeAll {
        $script:base = @{ Id = 'teams.x'; Name = 'X'; Version = '1.0.0'; Category = 'Users'; Description = 'd'; Target = 'User'; Roles = @('Teams Administrator', 'Teams Communications Administrator') }
    }
    It 'accepts Teams as a connection' {
        $m = $base.Clone(); $m.Connections = @('Teams')
        Test-DeckhandTaskManifest -Manifest $m | Should -BeNullOrEmpty
    }
    It 'still rejects an unknown connection and names Teams in the message' {
        $m = $base.Clone(); $m.Connections = @('Nope')
        Test-DeckhandTaskManifest -Manifest $m | Should -Match 'Graph, Exchange, SharePoint and/or Teams'
    }
}
