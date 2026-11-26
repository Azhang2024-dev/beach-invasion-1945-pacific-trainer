<#
.SYNOPSIS
    Cleanly removes RE-UE4SS and BI1945Trainer from BeachInvasion1945P/Binaries/Win64.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"

$TrainerRoot = Split-Path -Parent $PSScriptRoot
$GameRoot    = Split-Path -Parent $TrainerRoot
$Win64Dir    = Join-Path $GameRoot "BeachInvasion1945P\Binaries\Win64"

$Targets = @(
    (Join-Path $Win64Dir "dwmapi.dll"),
    (Join-Path $Win64Dir "ue4ss"),
    (Join-Path $Win64Dir "UE4SS_SDK")
)

foreach ($path in $Targets) {
    if (Test-Path $path) {
        Write-Host "[Uninstall] Removing $path ..." -ForegroundColor Yellow
        Remove-Item -Path $path -Recurse -Force
    }
}

Write-Host "[Uninstall] Clean! Original Win64 contents:" -ForegroundColor Green
Get-ChildItem -Path $Win64Dir | Select-Object Mode, Length, Name | Format-Table -AutoSize
