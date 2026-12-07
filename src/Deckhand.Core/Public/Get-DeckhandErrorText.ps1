function Get-DeckhandErrorText {
    <#
    .SYNOPSIS
        Turns an error from Graph, Exchange or PowerShell into one readable line.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$ErrorRecord)
    $msg = if ($ErrorRecord -is [System.Management.Automation.ErrorRecord]) {
        if ($ErrorRecord.ErrorDetails -and $ErrorRecord.ErrorDetails.Message) { $ErrorRecord.ErrorDetails.Message }
        else { $ErrorRecord.Exception.Message }
    } elseif ($ErrorRecord -is [Exception]) { $ErrorRecord.Message } else { [string]$ErrorRecord }

    # Graph errors often arrive as JSON: pull out error.message.
    if ($msg -match '^\s*\{') {
        try {
            $j = $msg | ConvertFrom-Json -AsHashtable
            if ($j.error.message) { $msg = if ($j.error.code) { "$($j.error.code): $($j.error.message)" } else { $j.error.message } }
        } catch { }
    }
    # Exchange errors start with a long "|Microsoft.Exchange...|" prefix.
    $msg = $msg -replace '^\|?[\w\.]+Exception\|', ''
    ($msg -replace '\s*[\r\n]+\s*', ' ').Trim()
}
