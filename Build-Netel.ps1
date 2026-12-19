param(
    [string]$Compiler = 'dcc64',
    [string]$DaisyUIRoot = $env:DaisyUIRoot,
    [string]$Markdown4DRoot = $env:Markdown4DRoot
)

$ErrorActionPreference = 'Stop'
$source = Join-Path $PSScriptRoot 'source'
$output = Join-Path $PSScriptRoot 'build/NetelWin64'
$units = Join-Path $output 'dcu'

if (-not $DaisyUIRoot) {
    $DaisyUIRoot = Join-Path $PSScriptRoot 'deps/DaisyUI'
}
if (-not $Markdown4DRoot) {
    $Markdown4DRoot = Join-Path $PSScriptRoot 'deps/Markdown4D'
}
if (-not (Test-Path -LiteralPath (Join-Path $DaisyUIRoot 'Source/VCL/Daisy.VCL.Dock.pas'))) {
    throw "DaisyUI source was not found. Set -DaisyUIRoot or extract DaisyUI to deps/DaisyUI."
}
if (-not (Test-Path -LiteralPath (Join-Path $Markdown4DRoot 'Source/Vcl/Markdown4D.Vcl.Viewer.pas'))) {
    throw "Markdown4D source was not found. Set -Markdown4DRoot or extract Markdown4D to deps/Markdown4D."
}

$daisyPaths = 'Common', 'VCL' | ForEach-Object {
    (Resolve-Path -LiteralPath (Join-Path $DaisyUIRoot "Source/$_")).Path
}
$markdownPaths = 'Core', 'Layout', 'Vcl' | ForEach-Object {
    (Resolve-Path -LiteralPath (Join-Path $Markdown4DRoot "Source/$_")).Path
}
$searchPaths = @('ThirdParty/mORMot2/src/core', 'ThirdParty/mORMot2/src/crypt') +
    $daisyPaths + $markdownPaths
$namespaces = 'Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;System;Xml;Data;Datasnap;Web;Soap;Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win'

New-Item -ItemType Directory -Force -Path $units | Out-Null
Push-Location $source
try {
    & $Compiler -B "-NS$namespaces" "-U$($searchPaths -join ';')" "-N0$units" "-E$output" Netel.dpr
    if ($LASTEXITCODE -ne 0) { throw 'Netel Win64 build failed.' }
} finally {
    Pop-Location
}
Get-Item -LiteralPath (Join-Path $output 'Netel.exe')
