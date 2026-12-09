function Hide-DeckhandTraceSecret {
    # Replaces every known secret (passwords typed into this run's form) with [hidden], as typed and as
    # it would appear inside JSON. The last line of defence: secret keys are already hidden by name.
    param([AllowEmptyString()][string]$Text)
    if (-not $Text) { return $Text }
    foreach ($s in @($script:DeckhandTraceSecrets)) {
        if (-not $s -or $s.Length -lt 4) { continue }
        $Text = $Text.Replace($s, '[hidden]')
        $json = (ConvertTo-Json -InputObject $s -Compress).Trim('"')
        if ($json -ne $s) { $Text = $Text.Replace($json, '[hidden]') }
    }
    $Text
}
