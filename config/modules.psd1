# Pinned module versions. Install-Deckhand.ps1 saves exactly these into the app's own modules folder
# (no admin rights needed). Change a version only after testing GDAP sign-in against a lab tenant.
@{
    # 7.6 is the minimum for ExchangeOnlineManagement 3.10+ (7.6 is the current LTS).
    PowerShellVersion = '7.6.11'
    Modules = @(
        @{ Name = 'Pode';                           Version = '2.13.4' }
        @{ Name = 'Microsoft.Graph.Authentication'; Version = '2.42.0' }
        # 3.7 to 3.8 broke GDAP sign-in. Microsoft enforces stricter sign-in from 31 March 2027 (MC1483974):
        # older than 3.10.1 may then fail interactive sign-in on PowerShell 7 with -DisableWAM, which GDAP needs.
        # 3.10.x needs PowerShell 7.6. 3.10.1 with Graph 2.41.2+ loads in one process without the MSAL clash.
        @{ Name = 'ExchangeOnlineManagement';       Version = '3.10.1' }
        # SharePoint Online Management Shell: Windows PowerShell module, loaded into PowerShell 7 with
        # -UseWindowsPowerShell. Only tasks with Connections 'SharePoint' load it (OneDrive handover).
        @{ Name = 'Microsoft.Online.SharePoint.PowerShell'; Version = '16.0.27911.12000' }
        # Teams PowerShell (*-Cs* cmdlets). 8.1.0 is the GA release of November 2026; GDAP supports all its cmdlets.
        @{ Name = 'MicrosoftTeams';                 Version = '8.1.0' }
    )
    # Only needed by contributors running the tests.
    DevModules = @(
        @{ Name = 'Pester'; Version = '5.7.1' }
    )
}
