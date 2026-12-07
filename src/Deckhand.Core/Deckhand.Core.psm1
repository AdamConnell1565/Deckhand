# Loads every function file in Private/ and Public/. One function per file, named after the function.
# Adding a file is enough: there is no export list to edit.
$ErrorActionPreference = 'Stop'
foreach ($folder in 'Private', 'Public') {
    $path = Join-Path $PSScriptRoot $folder
    if (Test-Path $path) {
        foreach ($file in Get-ChildItem -Path $path -Filter '*.ps1' -File | Sort-Object Name) {
            . $file.FullName
        }
    }
}
$public = Join-Path $PSScriptRoot 'Public'
if (Test-Path $public) {
    Export-ModuleMember -Function (Get-ChildItem -Path $public -Filter '*.ps1' -File).BaseName
}
