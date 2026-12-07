BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'TestHelpers.psm1') -Force
    Initialize-DeckhandTest
    function New-Mbx([hashtable]$Over = @{}) {
        $m = [ordered]@{ Exists = $true; Error = ''; Type = 'SharedMailbox'; SizeBytes = [long](10GB); ArchiveEnabled = $false; LitigationHold = $false
            InPlaceHolds = @(); RetentionHold = $false; ComplianceTagHold = $false; DelayHold = $false }
        foreach ($k in $Over.Keys) { $m[$k] = $Over[$k] }
        $m
    }
}
AfterAll { Remove-DeckhandTestData }

Describe 'Test-DeckhandSharedMailboxSafe' {
    It 'is safe for a small shared mailbox with no holds' { (Test-DeckhandSharedMailboxSafe -Mailbox (New-Mbx)).Safe | Should -BeTrue }
    It 'is safe when the user has no mailbox' { (Test-DeckhandSharedMailboxSafe -Mailbox (New-Mbx @{ Exists = $false })).Safe | Should -BeTrue }
    It 'blocks when not converted yet' {
        $r = Test-DeckhandSharedMailboxSafe -Mailbox (New-Mbx @{ Type = 'UserMailbox' })
        $r.Safe | Should -BeFalse; $r.Reasons[0] | Should -Match 'not shared yet'
    }
    It 'ignores the type before conversion' { (Test-DeckhandSharedMailboxSafe -Mailbox (New-Mbx @{ Type = 'UserMailbox' }) -BeforeConversion).Safe | Should -BeTrue }
    It 'blocks at or over 50 GB including recoverable items' {
        $r = Test-DeckhandSharedMailboxSafe -Mailbox (New-Mbx @{ SizeBytes = [long](50GB) })
        $r.Safe | Should -BeFalse; $r.Reasons[0] | Should -Match '50 GB'
    }
    It 'blocks on every kind of hold and on an archive' {
        foreach ($o in @(@{ LitigationHold = $true }, @{ InPlaceHolds = @('mbxabc') }, @{ RetentionHold = $true }, @{ ComplianceTagHold = $true }, @{ DelayHold = $true }, @{ ArchiveEnabled = $true })) {
            (Test-DeckhandSharedMailboxSafe -Mailbox (New-Mbx $o)).Safe | Should -BeFalse -Because ($o.Keys -join ',')
        }
    }
    It 'never trusts a mailbox it could not read' {
        (Test-DeckhandSharedMailboxSafe -Mailbox (New-Mbx @{ Error = 'timeout' }) -BeforeConversion).Safe | Should -BeFalse
    }
}

Describe 'Get-DeckhandMailboxInfo' {
    It 'reads size, holds and archive from Exchange' {
        Mock -ModuleName Deckhand.M365 Get-Mailbox { [pscustomobject]@{ RecipientTypeDetails = 'UserMailbox'; PrimarySmtpAddress = 'jane@contoso.com'; LitigationHoldEnabled = $false
            InPlaceHolds = @('-mbxexcluded', 'UniH123'); RetentionHoldEnabled = $false; ComplianceTagHoldApplied = $false; DelayHoldApplied = $false
            ArchiveStatus = 'None'; ArchiveGuid = '00000000-0000-0000-0000-000000000000'; HiddenFromAddressListsEnabled = $false } }
        Mock -ModuleName Deckhand.M365 Get-MailboxStatistics { [pscustomobject]@{ TotalItemSize = '12.5 GB (13,421,772,800 bytes)'; TotalDeletedItemSize = '1 GB (1,073,741,824 bytes)' } }
        $i = Get-DeckhandMailboxInfo -Identity jane@contoso.com
        $i.Exists | Should -BeTrue
        $i.SizeBytes | Should -Be (13421772800 + 1073741824)
        $i.InPlaceHolds | Should -Be @('UniH123')
        $i.ArchiveEnabled | Should -BeFalse
    }
    It 'reports no mailbox when Exchange cannot find one' {
        Mock -ModuleName Deckhand.M365 Get-Mailbox { throw "The operation couldn't be performed because object 'x' couldn't be found" }
        $i = Get-DeckhandMailboxInfo -Identity x
        $i.Exists | Should -BeFalse; $i.Error | Should -BeNullOrEmpty
    }
    It 'reports other errors so the safeguard blocks' {
        Mock -ModuleName Deckhand.M365 Get-Mailbox { throw 'Access denied' }
        (Get-DeckhandMailboxInfo -Identity x).Error | Should -Match 'Access denied'
    }
}

Describe 'New-DeckhandPassword' {
    It 'meets complexity rules' {
        1..20 | ForEach-Object {
            $p = New-DeckhandPassword
            $p.Length | Should -Be 16
            $p | Should -MatchExactly '[A-Z]'; $p | Should -MatchExactly '[a-z]'; $p | Should -Match '\d'; $p | Should -Match '[!#$%*+\-=?@]'
        }
    }
}
