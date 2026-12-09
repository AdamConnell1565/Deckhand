function Get-DeckhandTraceParameterSpec {
    <#
    .SYNOPSIS
        The parameters a trace wrapper declares for -Command: every parameter name (switches stay switches,
        the rest take any value) and its aliases, minus PowerShell's common parameters (the wrapper has
        those), plus one catch-all for pipeline input and one for positional values.
    #>
    param([Parameter(Mandatory)][System.Management.Automation.CommandInfo]$Command)
    $common = [System.Management.Automation.Cmdlet]::CommonParameters + [System.Management.Automation.Cmdlet]::OptionalCommonParameters
    $taken = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($n in $common) { [void]$taken.Add($n) }
    foreach ($a in 'ea', 'ev', 'wa', 'wv', 'ia', 'iv', 'ov', 'ob', 'vb', 'db', 'infa', 'pv', 'proga', 'wi', 'cf', 'ErrAct', 'ErrVar', 'WarnAct', 'WarnVar', 'InfoAct', 'InfoVar', 'OutVar', 'OutBuf', 'PipeVar', 'ProgAct') { [void]$taken.Add($a) }
    $params = @($Command.Parameters.Values | Where-Object { $common -notcontains $_.Name })
    foreach ($p in $params) { [void]$taken.Add($p.Name) }
    $spec = foreach ($p in $params) {
        $aliases = @($p.Aliases | Where-Object { $_ -and $taken.Add($_) })
        @{ Name = $p.Name; Type = $(if ($p.SwitchParameter) { [switch] } else { [object] }); Aliases = $aliases; Pipeline = $false; Rest = $false }
    }
    @($spec) + @(
        @{ Name = '__DeckhandInput'; Type = [object]; Aliases = @(); Pipeline = $true; Rest = $false }
        @{ Name = '__DeckhandArgs'; Type = [object[]]; Aliases = @(); Pipeline = $false; Rest = $true }
    )
}
