function Invoke-Preflight {
    param([hashtable]$Context)
    @{
        Card  = @{ Title = 'Echo'; Lines = @('Fixture task') }
        Steps = @(
            New-DeckhandStep -Id one -Title 'Step one' -Detail 'Would do one'
            New-DeckhandStep -Id two -Title 'Step two' -RequiredRoles 'Exchange Administrator'
            New-DeckhandStep -Id three -Title 'Step three' -Choices @(@{ Id = 'a'; Label = 'A'; Selected = $true }, @{ Id = 'b'; Label = 'B'; Selected = $false })
            New-DeckhandStep -Id four -Title 'Step four' -State blocked -Reason 'Safeguard'
        )
    }
}
function Invoke-Task {
    param([hashtable]$Context)
    foreach ($s in $Context.Steps | Where-Object enabled) {
        switch ($s.id) {
            'one' { Invoke-DeckhandStep -Id one -Title $s.title -Action { @{ Message = 'did one'; Secret = @{ Label = 'Temporary password'; Value = $Context.Parameters.Secret } } } }
            'two' { Invoke-DeckhandStep -Id two -Title $s.title -Action { 'did two' } }
            'three' {
                foreach ($c in $s.choices | Where-Object Selected) {
                    Invoke-DeckhandStep -Id "three:$($c.Id)" -Title "Step three $($c.Label)" -Action { if ($Context.Parameters.Fail) { throw 'Microsoft said no' }; 'ok' }
                }
            }
        }
    }
}
