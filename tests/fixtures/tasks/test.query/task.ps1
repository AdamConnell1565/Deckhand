function Invoke-Query { param([hashtable]$Context) @{ Data = @(@{ n = 1 }, @{ n = 2 }); Text = "Tenant $($Context.Tenant.Name)" } }
