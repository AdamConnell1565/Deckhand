# Shared test setup. Import in BeforeAll:
#   Import-Module (Join-Path $PSScriptRoot '..\TestHelpers.psm1') -Force
#   Initialize-DeckhandTest
# It loads the Deckhand modules, points the data folder at a temp folder, and defines stand-ins for
# every Microsoft Graph and Exchange Online cmdlet Deckhand uses, so Pester can Mock them without the
# real modules installed. A stand-in that is called without being mocked throws, so a test can never
# reach a real tenant.

$script:Repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

$script:ExternalCommands = @(
    # Microsoft.Graph.Authentication
    'Connect-MgGraph', 'Disconnect-MgGraph', 'Get-MgContext', 'Invoke-MgGraphRequest'
    # ExchangeOnlineManagement
    'Connect-ExchangeOnline', 'Disconnect-ExchangeOnline'
    'Get-Mailbox', 'Set-Mailbox', 'Get-EXOMailbox', 'Get-MailboxStatistics', 'Get-EXOMailboxStatistics'
    'Get-Recipient', 'Get-EXORecipient', 'Get-User'
    'Get-MailboxPermission', 'Add-MailboxPermission', 'Remove-MailboxPermission'
    'Get-RecipientPermission', 'Add-RecipientPermission', 'Remove-RecipientPermission'
    'Get-DistributionGroup', 'Get-DistributionGroupMember', 'Add-DistributionGroupMember', 'Remove-DistributionGroupMember'
    'Get-UnifiedGroup', 'Get-UnifiedGroupLinks', 'Add-UnifiedGroupLinks', 'Remove-UnifiedGroupLinks'
    'New-Mailbox', 'Get-MailboxAutoReplyConfiguration', 'Set-MailboxAutoReplyConfiguration'
    'Get-MailboxFolderPermission', 'Add-MailboxFolderPermission', 'Set-MailboxFolderPermission', 'Remove-MailboxFolderPermission'
    'Get-InboxRule', 'Get-OrganizationConfig', 'Get-TransportRule', 'Get-MailboxJunkEmailConfiguration'
    'Get-MailboxFolderStatistics'
    'Disable-InboxRule'
    'Get-HostedOutboundSpamFilterPolicy'
    'Get-MailboxRegionalConfiguration'
    'Get-AcceptedDomain'
    # SharePoint Online Management Shell
    'Connect-SPOService', 'Disconnect-SPOService', 'Get-SPOSite', 'Get-SPOUser', 'Set-SPOUser'
    'Get-SPOSiteGroup', 'Add-SPOUser', 'Remove-SPOUser'
    # MicrosoftTeams
    'Connect-MicrosoftTeams', 'Disconnect-MicrosoftTeams'
    'Get-CsOnlineUser', 'Get-CsPhoneNumberAssignment', 'Set-CsPhoneNumberAssignment', 'Remove-CsPhoneNumberAssignment'
)

$script:StubParameters = @(
    # Graph
    'TenantId', 'Scopes', 'ClientId', 'ContextScope', 'Method', 'Uri', 'Body', 'OutputType', 'Headers', 'ContentType'
    # Exchange connection
    'DelegatedOrganization', 'UserPrincipalName', 'ShowBanner'
    # Exchange common
    'Identity', 'Type', 'User', 'Member', 'Members', 'Links', 'LinkType', 'Trustee', 'AccessRights', 'InheritanceType', 'AutoMapping'
    'Name', 'DisplayName', 'Alias', 'PrimarySmtpAddress', 'EmailAddresses', 'MicrosoftOnlineServicesID', 'ResultSize', 'Filter', 'RecipientTypeDetails'
    'Properties', 'PropertySets', 'HiddenFromAddressListsEnabled', 'ForwardingSmtpAddress', 'ForwardingAddress', 'DeliverToMailboxAndForward'
    'GrantSendOnBehalfTo', 'MessageCopyForSentAsEnabled', 'MessageCopyForSendOnBehalfEnabled'
    'AutoReplyState', 'InternalMessage', 'ExternalMessage', 'ExternalAudience', 'StartTime', 'EndTime'
    'FolderScope', 'IncludeOldestAndNewestItems', 'WindowsEmailAddress'
    # SharePoint
    'Url', 'ModernAuth', 'AuthenticationUrl', 'Site', 'LoginName', 'IsSiteCollectionAdmin', 'IncludePersonalSite', 'Limit'
    'Group'
    # Teams
    'AccountId', 'TelephoneNumber', 'NumberType', 'LocationId', 'EnterpriseVoiceEnabled', 'CapabilitiesContain', 'PstnAssignmentStatus', 'Top'
)
$script:StubSwitches = @('NoWelcome', 'DisableWAM', 'Shared', 'BypassSecurityGroupManagerCheck', 'Force', 'Archive', 'IncludeInactiveMailbox', 'SendAs', 'SendOnBehalf', 'RemoveAll', 'UseDeviceCode')

function Initialize-DeckhandTest {
    <#
    .SYNOPSIS
        Call from BeforeAll. -TasksPath points task discovery at another folder (default: the real tasks).
    #>
    param([string]$TasksPath)
    $env:DECKHAND_APPROOT = $script:Repo
    $env:DECKHAND_DATA = Join-Path ([IO.Path]::GetTempPath()) ("deckhand-test-" + [guid]::NewGuid().ToString('n'))
    New-Item -ItemType Directory -Path $env:DECKHAND_DATA -Force | Out-Null
    if ($TasksPath) { $env:DECKHAND_TASKS = $TasksPath } else { Remove-Item Env:DECKHAND_TASKS -ErrorAction SilentlyContinue }

    foreach ($name in $script:ExternalCommands) {
        if (-not (Get-Command $name -ErrorAction SilentlyContinue) -or (Get-Command $name).CommandType -eq 'Function') { Reset-DeckhandStandIn -Name $name }
    }
    foreach ($m in 'Deckhand.Core', 'Deckhand.M365', 'Deckhand.Worker', 'Deckhand.Web') {
        Import-Module (Join-Path $script:Repo "src/$m/$m.psd1") -Force -Global
    }
}

function Reset-DeckhandStandIn {
    <#
    .SYNOPSIS
        (Re)defines the global stand-in for an external cmdlet. Stand-ins declare the parameters Deckhand
        uses ($script:StubParameters / $script:StubSwitches), so a Mock body or -ParameterFilter can read
        $Identity, $Type, $Filter... directly; anything else lands in $Rest. Add names to those lists
        (append only) when a task needs one.
    #>
    param([Parameter(Mandatory)][string]$Name)
    $paramText = (@($script:StubParameters | ForEach-Object { "[object]`$$_" }) + @($script:StubSwitches | ForEach-Object { "[switch]`$$_" }) +
        '[Parameter(ValueFromRemainingArguments)][object[]]$Rest') -join ', '
    $body = "throw 'Test called $Name without mocking it.'"
    Set-Item -Path "function:global:$Name" -Value ([scriptblock]::Create("[CmdletBinding(SupportsShouldProcess)] param($paramText) $body"))
}

function Remove-DeckhandTestData {
    # Call from AfterAll.
    if ($env:DECKHAND_DATA -and $env:DECKHAND_DATA -like '*deckhand-test-*') { Remove-Item $env:DECKHAND_DATA -Recurse -Force -ErrorAction SilentlyContinue }
    Remove-Item Env:DECKHAND_TASKS -ErrorAction SilentlyContinue
}

function Get-DeckhandRepoPath { $script:Repo }

function New-TestTenant {
    param([string[]]$Roles = @('Global Reader', 'User Administrator', 'Exchange Administrator', 'License Administrator'), [string]$Name = 'Contoso Ltd')
    @{ TenantId = '11111111-2222-3333-4444-555555555555'; Name = $Name; InitialDomain = 'contoso.onmicrosoft.com'; Roles = $Roles }
}

function New-TestContext {
    <#
    .SYNOPSIS
        A task context like the worker host builds, for calling Invoke-Preflight / Invoke-Task / Invoke-Query directly.
    #>
    param(
        [hashtable]$Tenant = (New-TestTenant),
        [hashtable]$Target = @{ id = 'u1'; userPrincipalName = 'jane@contoso.com'; displayName = 'Jane Doe' },
        [hashtable]$Parameters = @{},
        [hashtable]$Profile = @{},
        [object[]]$Steps = @(),
        [switch]$DryRun
    )
    @{
        RunId = 'test'; Mode = if ($DryRun) { 'dryrun' } else { 'execute' }; DryRun = [bool]$DryRun
        Task = @{}; Tenant = $Tenant; Target = $Target; Parameters = $Parameters; Profile = $Profile
        Tech = 'tech@msp.example'; Ticket = ''; Steps = $Steps; State = @{}; Settings = (Get-DeckhandSetting)
    }
}

function Import-DeckhandTaskScript {
    <#
    .SYNOPSIS
        Dot-source this in a test to load a task's functions: . (Import-DeckhandTaskScript 'user.offboard')
    #>
    param([Parameter(Mandatory)][string]$TaskId)
    Join-Path $script:Repo "tasks/$TaskId/task.ps1"
}

function New-GraphPage {
    # Shapes a Graph list response: New-GraphPage @(@{id=1})
    param([object[]]$Items = @(), [string]$NextLink)
    $p = @{ value = @($Items) }
    if ($NextLink) { $p['@odata.nextLink'] = $NextLink }
    $p
}

Export-ModuleMember -Function Initialize-DeckhandTest, Reset-DeckhandStandIn, Remove-DeckhandTestData, Get-DeckhandRepoPath, New-TestTenant, New-TestContext, Import-DeckhandTaskScript, New-GraphPage
