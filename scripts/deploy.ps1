<#
.SYNOPSIS
    Deploys RE-UE4SS and BI1945Trainer to BeachInvasion1945P/Binaries/Win64.
    Automatically switches to hot-reload mode (configs + Lua mod only) when the game is running.
#>
[CmdletBinding()]
param(
    [switch]$Minimal,
    [switch]$ModOnly
)

$ErrorActionPreference = "Stop"

$TrainerRoot = Split-Path -Parent $PSScriptRoot
$GameRoot    = Split-Path -Parent $TrainerRoot
$Win64Dir    = Join-Path $GameRoot "BeachInvasion1945P\Binaries\Win64"
$TemplateDir = Join-Path $TrainerRoot "vendor\ue4ss_template"
$ConfigDir   = Join-Path $TrainerRoot "src\config"
$ModSrcDir   = Join-Path $TrainerRoot "src\BI1945Trainer"
$RuntimeDir  = Join-Path $TrainerRoot "runtime"
$TargetUe4ss = Join-Path $Win64Dir "ue4ss"

if (-not (Test-Path $RuntimeDir)) {
    New-Item -ItemType Directory -Path $RuntimeDir -Force | Out-Null
}

if (-not (Test-Path (Join-Path $Win64Dir "BeachInvasion1945P-Win64-Shipping.exe"))) {
    throw "Cannot find BeachInvasion1945P-Win64-Shipping.exe at $Win64Dir"
}
if (-not (Test-Path (Join-Path $TemplateDir "dwmapi.dll"))) {
    throw "UE4SS template missing in $TemplateDir"
}

$GameProc = Get-Process -Name "BeachInvasion1945P-Win64-Shipping" -ErrorAction SilentlyContinue
$HasCoreRuntime = (Test-Path (Join-Path $Win64Dir "dwmapi.dll")) -and (Test-Path (Join-Path $TargetUe4ss "UE4SS.dll"))

if (($GameProc -or $ModOnly) -and $HasCoreRuntime) {
    if ($GameProc) {
        Write-Host "[Deploy] Game process detected (PID: $($GameProc.Id -join ', ')). Skipping locked core binaries..." -ForegroundColor Yellow
    } else {
        Write-Host "[Deploy] -ModOnly specified. Syncing configs & BI1945Trainer only..." -ForegroundColor Cyan
    }
} else {
    if ($GameProc -and -not $HasCoreRuntime) {
        throw "Game is running without core UE4SS runtime installed. Close the game first for initial deployment."
    }

    Write-Host "[Deploy] Copying dwmapi.dll proxy..." -ForegroundColor Cyan
    Copy-Item -Path (Join-Path $TemplateDir "dwmapi.dll") -Destination (Join-Path $Win64Dir "dwmapi.dll") -Force

    Write-Host "[Deploy] Syncing ue4ss runtime to $TargetUe4ss ..." -ForegroundColor Cyan
    if (-not (Test-Path $TargetUe4ss)) {
        New-Item -ItemType Directory -Path $TargetUe4ss -Force | Out-Null
    }

    $SourceUe4ss = Join-Path $TemplateDir "ue4ss"
    Get-ChildItem -Path $SourceUe4ss | ForEach-Object {
        if ($Minimal -and $_.Name -eq "UE4SS.pdb") {
            Write-Host "  Skipping UE4SS.pdb (-Minimal)" -ForegroundColor DarkGray
            return
        }
        Copy-Item -Path $_.FullName -Destination $TargetUe4ss -Recurse -Force
    }
}

Write-Host "[Deploy] Applying custom UE4SS-settings.ini & mods.txt..." -ForegroundColor Cyan
Copy-Item -Path (Join-Path $ConfigDir "UE4SS-settings.ini") -Destination (Join-Path $TargetUe4ss "UE4SS-settings.ini") -Force
Copy-Item -Path (Join-Path $ConfigDir "mods.txt") -Destination (Join-Path $TargetUe4ss "Mods\mods.txt") -Force

$TargetModDir = Join-Path $TargetUe4ss "Mods\BI1945Trainer"
Write-Host "[Deploy] Installing BI1945Trainer mod to $TargetModDir ..." -ForegroundColor Cyan
if (Test-Path $TargetModDir) {
    Remove-Item -Path $TargetModDir -Recurse -Force
}
Copy-Item -Path $ModSrcDir -Destination $TargetModDir -Recurse -Force

if ($GameProc) {
    Write-Host "[Deploy] Done! Press Ctrl+R inside the running game to hot-reload BI1945Trainer." -ForegroundColor Green
} else {
    Write-Host "[Deploy] Done! Launch the game via Steam to load UE4SS + BI1945Trainer." -ForegroundColor Green
}
Write-Host "[Deploy] Optional Floating Chinese Panel: run UE4SS_Trainer\启动中文修改器面板.bat" -ForegroundColor Cyan
