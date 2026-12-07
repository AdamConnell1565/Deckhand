function Get-DeckhandTenantColor {
    <#
    .SYNOPSIS
        A fixed banner colour for a tenant, derived from its tenant ID, so the same client always
        looks the same and a different one looks different.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$TenantId)
    $palette = @('#c0392b', '#d35400', '#b7950b', '#27ae60', '#16a085', '#2980b9', '#8e44ad', '#c2185b',
                 '#6d4c41', '#00838f', '#5d6d7e', '#7cb342', '#3949ab', '#f4511e', '#00897b', '#ad1457')
    $bytes = [Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($TenantId.ToLowerInvariant()))
    $palette[$bytes[0] % $palette.Count]
}
