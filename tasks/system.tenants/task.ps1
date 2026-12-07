function Invoke-Query {
    param([hashtable]$Context)
    $tenants = Get-DeckhandGdapTenant
    @{ Data = @($tenants); Text = "$(@($tenants).Count) client tenants with active GDAP relationships." }
}
