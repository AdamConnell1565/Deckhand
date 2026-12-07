function Get-DeckhandPath {
    <#
    .SYNOPSIS
        Returns a Deckhand folder path, creating data folders on first use.
    .DESCRIPTION
        App folders (read-only, part of the install): AppRoot, Tasks, Profiles, Config, Modules.
        Data folders (per engineer, under %LOCALAPPDATA%\Deckhand): Data, Logs, Runs, Cache, ClientProfiles.
        Set $env:DECKHAND_DATA to move the data folder (the tests do this).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('AppRoot', 'Tasks', 'Profiles', 'Config', 'Modules', 'Data', 'Logs', 'Runs', 'Cache', 'ClientProfiles')]
        [string]$Kind
    )

    $appRoot = if ($env:DECKHAND_APPROOT) { $env:DECKHAND_APPROOT } else {
        (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
    }
    $dataRoot = if ($env:DECKHAND_DATA) { $env:DECKHAND_DATA }
    elseif ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'Deckhand' }
    else { Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Deckhand' }

    $path = switch ($Kind) {
        'AppRoot'        { $appRoot }
        'Tasks'          { if ($env:DECKHAND_TASKS) { $env:DECKHAND_TASKS } else { Join-Path $appRoot 'tasks' } }
        'Profiles'       { Join-Path $appRoot 'profiles' }
        'Config'         { Join-Path $appRoot 'config' }
        'Modules'        { Join-Path $appRoot 'modules' }
        'Data'           { $dataRoot }
        'Logs'           { Join-Path $dataRoot 'logs' }
        'Runs'           { Join-Path $dataRoot 'runs' }
        'Cache'          { Join-Path $dataRoot 'cache' }
        'ClientProfiles' { Join-Path $dataRoot 'profiles' }
    }
    if ($Kind -in 'Data', 'Logs', 'Runs', 'Cache', 'ClientProfiles' -and -not (Test-Path $path)) {
        New-Item -ItemType Directory -Path $path -Force | Out-Null
    }
    $path
}
