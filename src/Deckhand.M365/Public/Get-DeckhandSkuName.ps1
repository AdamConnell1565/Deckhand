function Get-DeckhandSkuName {
    <#
    .SYNOPSIS
        Friendly name for a licence SKU part number, e.g. SPE_E3 -> Microsoft 365 E3.
        Unknown part numbers are returned as they are.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$SkuPartNumber)
    $names = @{
        'O365_BUSINESS_ESSENTIALS'   = 'Microsoft 365 Business Basic'
        'O365_BUSINESS_PREMIUM'      = 'Microsoft 365 Business Standard'
        'SMB_BUSINESS_PREMIUM'       = 'Microsoft 365 Business Premium'
        'SPB'                        = 'Microsoft 365 Business Premium'
        'O365_BUSINESS'              = 'Microsoft 365 Apps for business'
        'OFFICESUBSCRIPTION'         = 'Microsoft 365 Apps for enterprise'
        'SPE_E3'                     = 'Microsoft 365 E3'
        'SPE_E5'                     = 'Microsoft 365 E5'
        'SPE_F1'                     = 'Microsoft 365 F3'
        'ENTERPRISEPACK'             = 'Office 365 E3'
        'ENTERPRISEPREMIUM'          = 'Office 365 E5'
        'STANDARDPACK'               = 'Office 365 E1'
        'DESKLESSPACK'               = 'Office 365 F3'
        'EXCHANGESTANDARD'           = 'Exchange Online (Plan 1)'
        'EXCHANGEENTERPRISE'         = 'Exchange Online (Plan 2)'
        'EXCHANGEARCHIVE_ADDON'      = 'Exchange Online Archiving'
        'EXCHANGEDESKLESS'           = 'Exchange Online Kiosk'
        'EXCHANGE_S_ESSENTIALS'      = 'Exchange Online Essentials'
        'AAD_PREMIUM'                = 'Microsoft Entra ID P1'
        'AAD_PREMIUM_P2'             = 'Microsoft Entra ID P2'
        'EMS'                        = 'Enterprise Mobility + Security E3'
        'INTUNE_A'                   = 'Microsoft Intune Plan 1'
        'VISIOCLIENT'                = 'Visio Plan 2'
        'VISIO_PLAN1_DEPT'           = 'Visio Plan 1'
        'PROJECTPROFESSIONAL'        = 'Project Plan 3'
        'POWER_BI_PRO'               = 'Power BI Pro'
        'POWER_BI_STANDARD'          = 'Power BI (free)'
        'FLOW_FREE'                  = 'Power Automate Free'
        'MCOEV'                      = 'Teams Phone Standard'
        'MCOPSTN1'                   = 'Teams Domestic Calling Plan'
        'MCOMEETADV'                 = 'Teams Audio Conferencing'
        'Microsoft_Teams_Premium'    = 'Teams Premium'
        'TEAMS_ESSENTIALS_AAD'       = 'Teams Essentials'
        'Microsoft_365_Copilot'      = 'Microsoft 365 Copilot'
        'ATP_ENTERPRISE'             = 'Defender for Office 365 (Plan 1)'
        'WIN_DEF_ATP'                = 'Defender for Endpoint P2'
        'DEFENDER_ENDPOINT_P1'       = 'Defender for Endpoint P1'
        'RIGHTSMANAGEMENT'           = 'Azure Information Protection P1'
        'WINDOWS_STORE'              = 'Windows Store for Business'
    }
    if ($names.ContainsKey($SkuPartNumber)) { $names[$SkuPartNumber] } else { $SkuPartNumber }
}
