BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest -TasksPath (Join-Path $PSScriptRoot '..' 'fixtures' 'tasks')
    $script:Tenant = New-TestTenant -Roles 'User Administrator', 'Exchange Administrator'
    Save-DeckhandTenantCache -Tenants @($script:Tenant)
    $script:Echo = Get-DeckhandTask -Id test.echo
    function Wait-Run([string]$Id) {
        $deadline = (Get-Date).AddSeconds(90)
        while ((Get-DeckhandRunStatus -RunId $Id) -eq 'running' -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 300 }
    }
}
AfterAll { Remove-DeckhandTestData }

Describe 'ConvertFrom-DeckhandBulkCsv' {
    It 'reads users, parameter columns and step columns, with form values as defaults' {
        $csv = "User,Fail,three,Step one`njane@contoso.com,yes,A;B,`nbob@contoso.com,,,no"
        $r = ConvertFrom-DeckhandBulkCsv -Text $csv -Task $script:Echo -Defaults @{ Fail = $false }
        $r.Problems | Should -BeNullOrEmpty
        $r.Rows.Count | Should -Be 2
        $r.Rows[0].User | Should -Be 'jane@contoso.com'
        $r.Rows[0].Parameters.Fail | Should -BeTrue
        $r.Rows[0].Steps['three'] | Should -Be 'A;B'
        $r.Rows[0].Steps.Contains('Step one') | Should -BeFalse
        $r.Rows[1].Parameters.Fail | Should -BeFalse
        $r.Rows[1].Steps['Step one'] | Should -Be 'no'
    }
    It 'accepts Email as the user column and a byte-order mark' {
        $r = ConvertFrom-DeckhandBulkCsv -Text "$([char]0xFEFF)Email`njane@contoso.com" -Task $script:Echo
        $r.Rows[0].User | Should -Be 'jane@contoso.com'
    }
    It 'lists every problem: bad values, duplicates, passwords, missing users' {
        $csv = "User,Fail,A password`njane@contoso.com,maybe,`n,no,`nJANE@contoso.com,no,`nbob@contoso.com,no,Pw1!"
        $r = ConvertFrom-DeckhandBulkCsv -Text $csv -Task $script:Echo
        $r.Problems | Should -Contain "Row 1: 'Fail' must be yes or no, not 'maybe'."
        $r.Problems | Should -Contain 'Row 2: no user.'
        $r.Problems | Should -Contain 'Row 3: JANE@contoso.com is also on row 1.'
        $r.Problems | Should -Contain "Row 4: passwords can't come from a CSV ('A password')."
    }
    It 'needs a user column and some rows' {
        (ConvertFrom-DeckhandBulkCsv -Text "Name`nJane" -Task $script:Echo).Problems | Should -Match "needs a 'User' column"
        (ConvertFrom-DeckhandBulkCsv -Text '' -Task $script:Echo).Problems | Should -Be 'The CSV is empty.'
        (ConvertFrom-DeckhandBulkCsv -Text "User`na@b.c`nd@e.f" -Task $script:Echo -MaxRows 1).Problems | Should -Match 'limit is 1'
    }
}

Describe 'Bulk selections and user lookup' {
    It 'starts from the step defaults and applies step columns by id or title' {
        InModuleScope Deckhand.Worker {
            $steps = @(
                (New-DeckhandStep -Id one -Title 'Step one')
                (New-DeckhandStep -Id three -Title 'Step three' -Choices @(@{ Id = 'a'; Label = 'A'; Selected = $true }, @{ Id = 'b'; Label = 'B' }))
                (New-DeckhandStep -Id four -Title 'Step four' -State blocked -Reason 'Safeguard')
            )
            $r = Get-DeckhandBulkSelection -Steps $steps -Columns ([ordered]@{ 'Step one' = 'no'; three = 'B' })
            $r.Problems | Should -BeNullOrEmpty
            $r.Selections.one.enabled | Should -BeFalse
            $r.Selections.three.choices | Should -Be @('b')
            $r.Selections.four.enabled | Should -BeFalse
            $bad = Get-DeckhandBulkSelection -Steps $steps -Columns ([ordered]@{ nope = 'yes'; three = 'C'; four = 'yes' })
            $bad.Problems | Should -Contain "Column 'nope' doesn't match a step."
            $bad.Problems | Should -Contain "'Step three': no choice called 'C'."
            $bad.Problems | Should -Contain "'Step four' can't be changed: Safeguard"
        }
    }
    It 'finds exactly one user by username or email' {
        InModuleScope Deckhand.Worker {
            Mock Find-DeckhandUser { @(@{ id = 'u1'; userPrincipalName = 'jane@contoso.com'; mail = 'jane.doe@contoso.com'; displayName = 'Jane'; onPremisesSyncEnabled = $true }, @{ id = 'u2'; userPrincipalName = 'janet@contoso.com'; displayName = 'Janet' }) }
            $t = Resolve-DeckhandTargetUser -Lookup 'jane.doe@contoso.com' -UseGraph
            $t.id | Should -Be 'u1'; $t.synced | Should -BeTrue
            { Resolve-DeckhandTargetUser -Lookup 'jan@contoso.com' -UseGraph } | Should -Throw '*No user found*'
            (Resolve-DeckhandTargetUser -Lookup 'x@y.z').id | Should -Be 'x@y.z'
        }
    }
}

Describe 'Bulk run (real processes)' {
    It 'checks each row, then runs only the rows picked, and builds one combined text' {
        $csv = ConvertFrom-DeckhandBulkCsv -Task $script:Echo -Text "User,Fail,three,Step four`njane@contoso.com,no,A;B,`nbob@contoso.com,yes,B,`nzed@contoso.com,no,Z,`nann@contoso.com,no,,yes"
        $csv.Problems | Should -BeNullOrEmpty
        $pre = Start-DeckhandBulk -TaskId test.echo -Tenant $script:Tenant -Rows $csv.Rows -Wait
        $rows = @(Get-DeckhandRunEvent -RunId $pre.runId | Where-Object type -eq 'row')
        $rows.user | Should -Be @('jane@contoso.com', 'bob@contoso.com', 'zed@contoso.com', 'ann@contoso.com')
        $rows.status | Should -Be @('ready', 'ready', 'problem', 'problem')
        $rows[0].target.userPrincipalName | Should -Be 'jane@contoso.com'
        $rows[0].selections.three.choices | Should -Be @('a', 'b')
        ($rows[0].steps | Where-Object id -eq 'two').state | Should -Be 'ready'
        $rows[2].problems | Should -Contain "'Step three': no choice called 'Z'."
        (Get-DeckhandRunText -RunId $pre.runId) | Should -Match '== Row 3: zed@contoso.com ==\r?\n\[PROBLEM\]'

        { Start-DeckhandBulk -TaskId test.echo -Tenant $script:Tenant -Phase execute -PreviewRunId $pre.runId -RowNumbers 3 } | Should -Throw '*not ready*'
        $run = Start-DeckhandBulk -TaskId test.echo -Tenant $script:Tenant -Phase execute -PreviewRunId $pre.runId -RowNumbers 1, 2 -Wait
        Get-DeckhandRunStatus -RunId $run.runId | Should -Be 'completedWithErrors'
        $done = @(Get-DeckhandRunEvent -RunId $run.runId | Where-Object type -eq 'row')
        $done.status | Should -Be @('completed', 'completedWithErrors')
        $done[0].steps.id | Should -Be @('one', 'two', 'three:a', 'three:b', 'four')
        ($done[1].steps | Where-Object id -eq 'three:b').status | Should -Be 'failed'
        $text = Get-DeckhandRunText -RunId $run.runId
        $text | Should -Match '^Deckhand: Echo test - bulk'
        $text | Should -Match '== Row 1: jane@contoso.com ==\r?\n\[OK\] Step one'
        $text | Should -Match '== Row 2: bob@contoso.com =='
        $text | Should -Match 'Rows: 1 completed, 1 completedWithErrors'
        (Get-DeckhandRunText -RunId $run.runId -Row 2) | Should -Match '^Deckhand: Echo test - bob@contoso.com'
    }
}

Describe 'Bulk API' {
    It 'marks user action tasks as bulk-capable' {
        $t = (Invoke-DeckhandApi -Method GET -Path '/api/tasks').Body.tasks
        ($t | Where-Object id -eq 'test.echo').bulk | Should -BeTrue
        ($t | Where-Object id -eq 'test.query').bulk | Should -BeFalse
    }
    It 'returns the CSV problems instead of starting' {
        $r = Invoke-DeckhandApi -Method POST -Path '/api/bulk' -Body @{ taskId = 'test.echo'; tenantId = $script:Tenant.TenantId; csv = "User,Fail`na@b.c,maybe" }
        $r.Status | Should -Be 400
        $r.Body.problems | Should -Match 'yes or no'
    }
    It 'needs the second confirmation before running' {
        $r = Invoke-DeckhandApi -Method POST -Path '/api/bulk' -Body @{ taskId = 'test.echo'; tenantId = $script:Tenant.TenantId; csv = "User`njane@contoso.com" }
        $r.Status | Should -Be 200
        Wait-Run $r.Body.runId
        (Invoke-DeckhandApi -Method POST -Path "/api/bulk/$($r.Body.runId)/run" -Body @{ rows = @(1); confirm = 2 }).Status | Should -Be 400
        $ok = Invoke-DeckhandApi -Method POST -Path "/api/bulk/$($r.Body.runId)/run" -Body @{ rows = @(1); dryRun = $true }
        $ok.Status | Should -Be 200
        Wait-Run $ok.Body.runId
        $text = (Invoke-DeckhandApi -Method GET -Path "/api/runs/$($ok.Body.runId)/text").Body.text
        $text | Should -Match 'DRY RUN'
        $text | Should -Match '\[PLAN\] Step one'
    }
}
