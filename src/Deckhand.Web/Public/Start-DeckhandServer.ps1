function Start-DeckhandServer {
    <#
    .SYNOPSIS
        Starts the local Deckhand web server (Pode) on 127.0.0.1 and opens the UI. Blocks until the
        window's Quit button, Ctrl+C, or the idle timeout stops it.
    .DESCRIPTION
        - Listens on 127.0.0.1 only, on a random free port.
        - Opens Edge in app mode (falls back to the default browser) at /launch?t=<one-time token>.
          That exchanges the token for an HttpOnly, SameSite=Strict session cookie.
        - Every other request needs the cookie; state-changing requests also need the CSRF header.
        - Stops after IdleTimeoutMinutes (default 30) without a request.
        The server never connects to a client tenant: all Microsoft 365 work runs in worker processes.
    #>
    [CmdletBinding()]
    param(
        [int]$Port = (Get-DeckhandFreePort),
        [switch]$NoBrowser
    )
    if (-not (Get-Module -ListAvailable -Name Pode)) {
        throw 'The Pode module is missing. Run Install-Deckhand.ps1 once (no admin rights needed).'
    }
    Import-Module Pode -ErrorAction Stop

    Remove-DeckhandOldData -Confirm:$false

    $launchToken = New-DeckhandToken
    $url = "http://127.0.0.1:$Port"
    $public = Join-Path $PSScriptRoot '..' 'public'
    $moduleRoot = Join-Path $PSScriptRoot '..' '..'

    # Pode runs route scriptblocks in their own runspaces; hand values over through server state.
    $env:DECKHAND_SRV_PORT = $Port
    $env:DECKHAND_SRV_LAUNCH = $launchToken
    $env:DECKHAND_SRV_PUBLIC = (Resolve-Path $public).Path
    $env:DECKHAND_SRV_MODULES = (Resolve-Path $moduleRoot).Path
    $env:DECKHAND_SRV_IDLE = [string](Get-DeckhandSetting -Name IdleTimeoutMinutes)
    # The window is opened by Pode's 'Running' event once the server is listening (opening it here raced the
    # server start: Edge could show "can't reach this page" on a slow first start).
    $env:DECKHAND_SRV_OPEN = if ($NoBrowser) { '' } else { "$url/launch?t=$launchToken" }
    Write-Host "Deckhand is running at $url (close the window or press Ctrl+C here to stop)."

    Start-PodeServer -Threads 4 -ScriptBlock {
        $port = [int]$env:DECKHAND_SRV_PORT
        Set-PodeState -Name Port -Value $port | Out-Null
        Set-PodeState -Name LaunchToken -Value $env:DECKHAND_SRV_LAUNCH | Out-Null
        Set-PodeState -Name SessionSecret -Value (New-DeckhandToken) | Out-Null
        Set-PodeState -Name CsrfToken -Value (New-DeckhandToken) | Out-Null
        Set-PodeState -Name LastActivity -Value ([DateTime]::UtcNow) | Out-Null
        Set-PodeState -Name IdleMinutes -Value ([int]$env:DECKHAND_SRV_IDLE) | Out-Null
        $publicPath = $env:DECKHAND_SRV_PUBLIC
        $modules = $env:DECKHAND_SRV_MODULES
        Set-PodeState -Name OpenUrl -Value $env:DECKHAND_SRV_OPEN | Out-Null
        foreach ($n in 'DECKHAND_SRV_PORT', 'DECKHAND_SRV_LAUNCH', 'DECKHAND_SRV_PUBLIC', 'DECKHAND_SRV_MODULES', 'DECKHAND_SRV_IDLE', 'DECKHAND_SRV_OPEN') {
            Remove-Item "Env:$n" -ErrorAction SilentlyContinue
        }
        foreach ($m in 'Deckhand.Core', 'Deckhand.Worker', 'Deckhand.Web') {
            Import-PodeModule -Path (Join-Path $modules "$m/$m.psd1")
        }

        Add-PodeEndpoint -Address 127.0.0.1 -Port $port -Protocol Http

        Add-PodeMiddleware -Name 'DeckhandGuard' -ScriptBlock {
            # Header names are case-insensitive; don't rely on the listener's table being so.
            $h = @{}
            foreach ($k in $WebEvent.Request.Headers.Keys) { $h[[string]$k] = [string]$WebEvent.Request.Headers[$k] }
            $why = Test-DeckhandRequest -Method $WebEvent.Method.ToUpperInvariant() -Path $WebEvent.Path `
                -HostHeader $h['Host'] -CookieHeader $h['Cookie'] -CsrfHeader $h['X-Deckhand-Csrf'] `
                -Port (Get-PodeState -Name Port) -SessionSecret (Get-PodeState -Name SessionSecret) -CsrfToken (Get-PodeState -Name CsrfToken)
            if ($why) {
                Write-PodeTextResponse -Value $why -StatusCode 403
                return $false
            }
            Lock-PodeObject -ScriptBlock { Set-PodeState -Name LastActivity -Value ([DateTime]::UtcNow) | Out-Null }
            # Pages and API answers must not be cached or framed by other sites.
            Set-PodeHeader -Name 'Cache-Control' -Value 'no-store'
            Set-PodeHeader -Name 'X-Frame-Options' -Value 'DENY'
            Set-PodeHeader -Name 'Content-Security-Policy' -Value "default-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:"
            return $true
        }

        Add-PodeRoute -Method Get -Path '/launch' -ScriptBlock {
            $given = [string]$WebEvent.Query['t']
            $expected = Get-PodeState -Name LaunchToken
            if (-not $expected -or -not $given -or $given -ne $expected) {
                Write-PodeTextResponse -Value 'This launch link has already been used. Start Deckhand again from its shortcut.' -StatusCode 403
                return
            }
            Lock-PodeObject -ScriptBlock { Set-PodeState -Name LaunchToken -Value $null | Out-Null }
            $secret = Get-PodeState -Name SessionSecret
            Set-PodeHeader -Name 'Set-Cookie' -Value "deckhand=$secret; Path=/; HttpOnly; SameSite=Strict"
            Move-PodeResponseUrl -Url '/'
        }

        Add-PodeRoute -Method Get -Path '/api/csrf' -ScriptBlock {
            Write-PodeJsonResponse -Value @{ csrf = (Get-PodeState -Name CsrfToken) }
        }

        Add-PodeRoute -Method Post -Path '/api/shutdown' -ScriptBlock {
            Write-PodeJsonResponse -Value @{ stopping = $true }
            Close-PodeServer
        }

        $api = {
            $body = @{}
            $raw = $WebEvent.Request.Body
            if ($raw -is [string] -and $raw.Trim()) {
                try { $body = $raw | ConvertFrom-Json -AsHashtable -Depth 20 } catch { $body = @{} }
            }
            $query = @{}
            if ($WebEvent.Query) { foreach ($k in $WebEvent.Query.Keys) { $query[$k] = $WebEvent.Query[$k] } }
            $r = Invoke-DeckhandApi -Method $WebEvent.Method -Path $WebEvent.Path -Body $body -Query $query
            Write-PodeJsonResponse -Value $r.Body -StatusCode $r.Status -Depth 20
        }
        Add-PodeRoute -Method Get -Path '/api/*' -ScriptBlock $api
        Add-PodeRoute -Method Post -Path '/api/*' -ScriptBlock $api

        Add-PodeStaticRoute -Path '/' -Source $publicPath -Defaults @('index.html')

        if (Get-PodeState -Name OpenUrl) {
            # 'Running' fires once the listener is up (timers and 'Start' fire before it).
            Register-PodeEvent -Type Running -Name 'DeckhandOpenWindow' -ScriptBlock {
                try { Open-DeckhandWindow -Url (Get-PodeState -Name OpenUrl) } catch { Write-Warning "Could not open the Deckhand window: $_" }
            }
        }

        Add-PodeTimer -Name 'DeckhandIdle' -Interval 60 -ScriptBlock {
            $last = Get-PodeState -Name LastActivity
            $limit = Get-PodeState -Name IdleMinutes
            if ($limit -gt 0 -and ([DateTime]::UtcNow - $last).TotalMinutes -ge $limit) { Close-PodeServer }
        }
    }
}
