function Format-DeckhandTraceCommand {
    <#
    .SYNOPSIS
        Writes a PowerShell command call as one readable line for the transcript, e.g.
        Get-Mailbox -Identity 'jo@contoso.com' -ResultSize 'Unlimited'. Secret values show as [hidden].
    #>
    param([Parameter(Mandatory)][string]$Name, [System.Collections.IDictionary]$Named = @{}, [object[]]$Positional = @())
    $secretKey = '(?i)pass(word|wd)|secret|token|credential|privatekey'
    $parts = [System.Collections.Generic.List[string]]::new()
    $parts.Add($Name)
    foreach ($p in $Positional) { $parts.Add((Format-DeckhandTraceArgument -Value $p)) }
    # Common parameters (-ErrorAction, -Confirm...) are bound first; show them last, as people write them.
    $common = [System.Management.Automation.Cmdlet]::CommonParameters + [System.Management.Automation.Cmdlet]::OptionalCommonParameters
    $keys = @($Named.Keys | Where-Object { $common -notcontains $_ }) + @($Named.Keys | Where-Object { $common -contains $_ })
    foreach ($k in $keys) {
        $v = $Named[$k]
        if ($v -is [switch]) { $parts.Add($(if ($v.IsPresent) { "-$k" } else { "-${k}:`$false" })); continue }
        if ($v -is [bool]) { $parts.Add("-${k}:`$$($v.ToString().ToLowerInvariant())"); continue }
        if (([string]$k -match $secretKey -and $null -ne $v -and $v -isnot [System.Collections.IDictionary]) -or $v -is [securestring] -or $v -is [pscredential]) { $parts.Add("-$k [hidden]"); continue }
        $parts.Add("-$k " + (Format-DeckhandTraceArgument -Value $v))
    }
    Hide-DeckhandTraceSecret -Text ($parts -join ' ')
}
