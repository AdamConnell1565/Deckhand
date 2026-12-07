function Set-DeckhandOneDriveAdmin {
    <#
    .SYNOPSIS
        Gives a person full access to a OneDrive by making them a site admin (what the admin centre's
        "Manage site admins" does), or takes it away with -Remove. Needs a SharePoint connection and
        the SharePoint Administrator GDAP role. Used by user.onedrive-handover and offboarding.
    .OUTPUTS
        The step message, e.g. 'bob@contoso.com can open it at https://...'.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$SiteUrl,
        [Parameter(Mandatory)][string]$UserPrincipalName,
        [switch]$Remove
    )
    Set-SPOUser -Site $SiteUrl -LoginName $UserPrincipalName -IsSiteCollectionAdmin (-not $Remove) -ErrorAction Stop | Out-Null
    if ($Remove) { "$UserPrincipalName no longer has access" } else { "$UserPrincipalName can open it at $SiteUrl" }
}
