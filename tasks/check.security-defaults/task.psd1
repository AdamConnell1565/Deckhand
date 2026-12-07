@{
    Id          = 'check.security-defaults'
    Name        = 'Security defaults and Conditional Access'
    Version     = '1.0.0'
    Category    = 'Security checks'
    Kind        = 'query'
    Phase       = 3
    Description = 'Whether MFA is enforced: security defaults on, or Conditional Access policies that require MFA and block legacy sign-in.'
    Target      = 'Tenant'
    Destructive = $false
    Connections = @('Graph')
    GraphScopes = @('Policy.Read.All', 'Organization.Read.All')
    Roles       = @()
    Keywords    = @('security defaults', 'conditional access', 'ca', 'mfa', 'legacy auth', 'baseline')
    Parameters  = @()
}
