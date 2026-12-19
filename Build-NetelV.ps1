param([string]$Compiler = 'dcc64')

$ErrorActionPreference = 'Stop'
$source = Join-Path $PSScriptRoot 'source'
$output = Join-Path $PSScriptRoot 'build/NetelVWin64'
$units = Join-Path $output 'dcu'
$searchPath = 'Vpn;ThirdParty/mORMot2/src/core;ThirdParty/mORMot2/src/crypt'

New-Item -ItemType Directory -Force -Path $units | Out-Null
Push-Location $source
try {
    & $Compiler -B '-NSSystem;System.Win;Winapi;Vcl' "-U$searchPath" "-N0$units" "-E$output" 'Vpn/NetelV.dpr'
    if ($LASTEXITCODE -ne 0) { throw 'NetelV Win64 build failed.' }
} finally {
    Pop-Location
}
Get-Item -LiteralPath (Join-Path $output 'NetelV.exe')
