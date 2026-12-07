@{
    RootModule        = 'Deckhand.Worker.psm1'
    ModuleVersion     = '0.1.0'
    GUID              = '5d3c1a8e-2f0b-4f5e-9a51-6f0f1d2c7a03'
    Author            = 'Deckhand contributors'
    Description       = 'Deckhand worker runner (starts one pwsh process per run) and worker host (runs a task inside that process).'
    PowerShellVersion = '7.4'
    FunctionsToExport = '*'
    CmdletsToExport   = @()
    AliasesToExport   = @()
}
