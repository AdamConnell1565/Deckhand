function New-DeckhandTraceWrapper {
    <#
    .SYNOPSIS
        Builds the pass-through wrapper the command trace runs instead of -Command. The wrapper takes the same
        parameter names (no parameter sets, positions or validation of its own, so the real command does all
        the binding), runs the real command in a steppable pipeline so pipeline input and output flow as
        normal, and writes one transcript entry when the call ends, however it ends.
    #>
    param([Parameter(Mandatory)][System.Management.Automation.CommandInfo]$Command, [Parameter(Mandatory)][string]$Kind)
    $s = $script:DeckhandTraceState
    $key = "$($Command.ModuleName)\$($Command.Name)"
    if (-not $s.Specs.ContainsKey($key)) { $s.Specs[$key] = Get-DeckhandTraceParameterSpec -Command $Command }
    $spec = $s.Specs[$key]
    $real = $Command
    $state = $s
    $format = ${function:Format-DeckhandTraceCommand}
    $finish = ${function:Complete-DeckhandTraceEntry}

    {
        [CmdletBinding(SupportsShouldProcess)]
        param()
        dynamicparam {
            $d = [System.Management.Automation.RuntimeDefinedParameterDictionary]::new()
            foreach ($p in $spec) {
                $attrs = [System.Collections.ObjectModel.Collection[System.Attribute]]::new()
                $pa = [System.Management.Automation.ParameterAttribute]::new()
                if ($p.Pipeline) { $pa.ValueFromPipeline = $true }
                if ($p.Rest) { $pa.ValueFromRemainingArguments = $true }
                $attrs.Add($pa)
                if ($p.Aliases.Count) { $attrs.Add([System.Management.Automation.AliasAttribute]::new([string[]]$p.Aliases)) }
                $d.Add($p.Name, [System.Management.Automation.RuntimeDefinedParameter]::new($p.Name, $p.Type, $attrs))
            }
            $d
        }
        begin {
            $state.Depth++
            $trace = @{ Error = $null; Out = [System.Collections.Generic.List[object]]::new(); Piped = 0; Watch = [Diagnostics.Stopwatch]::StartNew(); ErrorBefore = $(if ($global:Error.Count) { $global:Error[0] } else { $null }) }
            $named = [ordered]@{}; $positional = @()
            foreach ($k in @($PSBoundParameters.Keys)) {
                if ($k -eq '__DeckhandInput') { continue }
                if ($k -eq '__DeckhandArgs') { $positional = @($PSBoundParameters[$k]); continue }
                $named[$k] = $PSBoundParameters[$k]
            }
            $out = $trace.Out
            $trace.Command = try { & $format -Name $real.Name -Named $named -Positional $positional } catch { $real.Name }
            try {
                # While an output object travels on down the task's pipeline (e.g. into ForEach-Object { Set-Mailbox ... }),
                # the depth is lowered so commands run there are traced too.
                $pipe = { & $real @named @positional | ForEach-Object { $out.Add($_); $state.Depth--; try { $_ } finally { $state.Depth++ } } }.GetSteppablePipeline($MyInvocation.CommandOrigin)
                $pipe.Begin($PSCmdlet)
            } catch { $trace.Error = $_; throw }
        }
        process {
            try {
                if ($MyInvocation.ExpectingInput) { $trace.Piped++; $pipe.Process($_) } else { $pipe.Process() }
            } catch { $trace.Error = $_; throw }
        }
        end {
            try { $pipe.End() } catch { $trace.Error = $_; throw }
        }
        clean {
            try { & $finish -Kind $Kind -Trace $trace } catch { }
            $state.Depth = [Math]::Max(0, $state.Depth - 1)
            if ($pipe) { try { $pipe.Clean() } catch { } }
        }
    }.GetNewClosure()
}
