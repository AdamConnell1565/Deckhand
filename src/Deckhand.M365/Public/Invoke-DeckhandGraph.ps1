function Invoke-DeckhandGraph {
    <#
    .SYNOPSIS
        Calls Microsoft Graph and returns hashtables. The one way tasks talk to Graph.
    .DESCRIPTION
        Wraps Invoke-MgGraphRequest so tasks only need the Microsoft.Graph.Authentication module and
        tests can mock one command. -All follows @odata.nextLink and returns the items of 'value'.
    .PARAMETER Uri
        Relative ('/v1.0/users/...') or absolute Graph URL.
    .PARAMETER Eventual
        Adds ConsistencyLevel: eventual, needed for $search, $count and some advanced filters.
    #>
    [CmdletBinding()]
    param(
        [ValidateSet('GET', 'POST', 'PATCH', 'PUT', 'DELETE')][string]$Method = 'GET',
        [Parameter(Mandatory)][string]$Uri,
        $Body,
        [switch]$All,
        [switch]$Eventual
    )
    if ($Uri -notmatch '^https://') { $Uri = 'https://graph.microsoft.com' + ($(if ($Uri.StartsWith('/')) { '' } else { '/' })) + $Uri }
    $params = @{ Method = $Method; Uri = $Uri; OutputType = 'HashTable'; ErrorAction = 'Stop' }
    if ($Eventual) { $params.Headers = @{ ConsistencyLevel = 'eventual' } }
    if ($null -ne $Body) {
        $params.Body = if ($Body -is [string]) { $Body } else { $Body | ConvertTo-Json -Depth 10 -Compress }
        $params.ContentType = 'application/json'
    }
    $response = Invoke-MgGraphRequest @params
    if (-not $All) { return $response }

    $items = [Collections.Generic.List[object]]::new()
    while ($response) {
        foreach ($i in @($response.value)) { if ($null -ne $i) { $items.Add($i) } }
        $next = $response.'@odata.nextLink'
        if (-not $next) { break }
        $params.Uri = $next
        $params.Remove('Body'); $params.Remove('ContentType')
        $response = Invoke-MgGraphRequest @params
    }
    , $items.ToArray()
}
