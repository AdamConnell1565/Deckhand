function Get-DeckhandFreePort {
    <#
    .SYNOPSIS
        A free random TCP port on 127.0.0.1, chosen by the OS.
    #>
    [CmdletBinding()]
    param()
    $l = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $l.Start(); $port = $l.LocalEndpoint.Port; $l.Stop()
    $port
}
