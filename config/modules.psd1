# Pinned module versions. Install-Deckhand.ps1 saves exactly these into the app's own modules folder
# (no admin rights needed). Change a version only after testing GDAP sign-in against a lab tenant.
@{
    PowerShellVersion = '7.4.6'
    Modules = @(
        @{ Name = 'Pode';                           Version = '2.13.4' }
        @{ Name = 'Microsoft.Graph.Authentication'; Version = '2.42.0' }
        # 3.7 to 3.8 broke GDAP sign-in; 3.9.2 with -DisableWAM is reported working.
        @{ Name = 'ExchangeOnlineManagement';       Version = '3.9.2' }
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
