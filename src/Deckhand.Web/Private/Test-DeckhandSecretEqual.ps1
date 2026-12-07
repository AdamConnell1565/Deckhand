function Test-DeckhandSecretEqual {
    # Constant-time string comparison for tokens.
    param([string]$A, [string]$B)
    $a1 = [Text.Encoding]::UTF8.GetBytes([string]$A); $b1 = [Text.Encoding]::UTF8.GetBytes([string]$B)
    [Security.Cryptography.CryptographicOperations]::FixedTimeEquals($a1, $b1)
}
