function Register-DeckhandTraceSecret {
    # Remembers a secret (e.g. a password typed into the task form) so the transcript hides it wherever it appears.
    param([AllowEmptyString()][string[]]$Value)
    if ($null -eq $script:DeckhandTraceSecrets) { $script:DeckhandTraceSecrets = [System.Collections.Generic.List[string]]::new() }
    foreach ($v in $Value) { if ($v -and -not $script:DeckhandTraceSecrets.Contains($v)) { $script:DeckhandTraceSecrets.Add($v) } }
}
