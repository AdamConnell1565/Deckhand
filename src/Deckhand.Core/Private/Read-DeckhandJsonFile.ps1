function Read-DeckhandJsonFile {
    # Reads a JSON file into a hashtable. Returns $Default when the file is missing or empty.
    param([Parameter(Mandatory)][string]$Path, $Default = $null)
    if (-not (Test-Path $Path)) { return $Default }
    $raw = Get-Content -Path $Path -Raw -Encoding utf8
    if ([string]::IsNullOrWhiteSpace($raw)) { return $Default }
    $raw | ConvertFrom-Json -AsHashtable -Depth 20
}
