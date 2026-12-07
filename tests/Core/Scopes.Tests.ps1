BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    $script:allowed = Import-PowerShellDataFile (Join-Path (Get-DeckhandRepoPath) 'config/graph-scopes.psd1')
}
AfterAll { Remove-DeckhandTestData }

Describe 'Graph scopes' {
    It 'every task asks only for scopes in config/graph-scopes.psd1' {
        foreach ($t in Get-DeckhandTask -IncludeHidden) {
            $list = if ($t.TenantScope -eq 'Partner') { $allowed.Partner } else { $allowed.Client }
            foreach ($s in @($t.GraphScopes)) { $list | Should -Contain $s -Because "$($t.Id) asks for $s" }
        }
    }
    It 'docs/setup.md lists every scope' {
        $doc = Get-Content (Join-Path (Get-DeckhandRepoPath) 'docs/setup.md') -Raw
        foreach ($s in @($allowed.Partner) + @($allowed.Client) | Select-Object -Unique) { $doc | Should -Match ([regex]::Escape("``$s``")) -Because $s }
    }
}
