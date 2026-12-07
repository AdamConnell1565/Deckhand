function Test-DeckhandRequest {
    <#
    .SYNOPSIS
        Decides whether a request to the local server is allowed. Returns $null when allowed, or the
        reason it was refused.
    .DESCRIPTION
        Any program on the PC can reach a loopback port, so every request must:
        - name our own address in the Host header (stops DNS-rebinding pages in a browser);
        - carry the session cookie handed out once at launch (stops other local programs);
        - for anything that changes state, carry the CSRF header (stops other web pages posting forms).
        /launch is the only open path: it trades the one-time launch token for the cookie.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Method,
        [Parameter(Mandatory)][string]$Path,
        [string]$HostHeader,
        [string]$CookieHeader,
        [string]$CsrfHeader,
        [Parameter(Mandatory)][int]$Port,
        [Parameter(Mandatory)][string]$SessionSecret,
        [Parameter(Mandatory)][string]$CsrfToken
    )
    $okHosts = @("127.0.0.1:$Port", "localhost:$Port")
    if ($HostHeader -notin $okHosts) { return 'Wrong host' }
    if ($Path -eq '/launch') { return $null }
    $cookie = $null
    foreach ($part in ([string]$CookieHeader).Split(';')) {
        $kv = $part.Trim().Split('=', 2)
        if ($kv.Count -eq 2 -and $kv[0] -eq 'deckhand') { $cookie = $kv[1] }
    }
    if (-not $cookie -or -not (Test-DeckhandSecretEqual $cookie $SessionSecret)) { return 'Not signed in to this Deckhand window. Start Deckhand again.' }
    if ($Method -notin 'GET', 'HEAD') {
        if (-not $CsrfHeader -or -not (Test-DeckhandSecretEqual $CsrfHeader $CsrfToken)) { return 'Missing or wrong CSRF token' }
    }
    $null
}
