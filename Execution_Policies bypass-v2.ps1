<#
.SYNOPSIS
    Helper script to unblock downloaded .ps1 files and bypass ExecutionPolicy
    for PowerShell 5.1 / PowerShell ISE. Works both locally and when executed
    directly via: irm <url> | iex
#>

param(
    [ValidateSet("Process", "CurrentUser")]
    [string]$Scope = "Process",

    [string]$RepoRaw = "https://raw.githubusercontent.com/tranquangthinh093-art/ADB-Fastboot-AIO-Tool-by-Thinh.Susie/main",

    [switch]$LaunchInstaller,
    [switch]$LaunchTool,
    [switch]$NoPause
)

$ErrorActionPreference = "Continue"

# Ensure TLS 1.2 for PowerShell 5.1 when downloading via irm/iwr
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch {}

# Detect whether running via irm | iex (in-memory) or from a local file
$isRemote = [string]::IsNullOrWhiteSpace($PSScriptRoot) -and [string]::IsNullOrWhiteSpace($MyInvocation.MyCommand.Path)
$scriptDir = if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
    $PSScriptRoot
} else {
    (Get-Location).Path
}

Write-Host "=== PowerShell ExecutionPolicy Bypass Helper ===" -ForegroundColor Cyan
Write-Host "Host   : PowerShell $($PSVersionTable.PSVersion)" -ForegroundColor DarkGray
Write-Host "Mode   : $(if ($isRemote) { 'Remote (irm | iex)' } else { 'Local file' })" -ForegroundColor DarkGray
Write-Host "Folder : $scriptDir" -ForegroundColor DarkGray
Write-Host "Scope  : $Scope" -ForegroundColor DarkGray
Write-Host ""

# 1. Check Group Policy locks
$machinePolicy = Get-ExecutionPolicy -Scope MachinePolicy -ErrorAction SilentlyContinue
$userPolicy    = Get-ExecutionPolicy -Scope UserPolicy -ErrorAction SilentlyContinue

if (($machinePolicy -notin @("Undefined", $null)) -or ($userPolicy -notin @("Undefined", $null))) {
    Write-Host "[!] Notice: ExecutionPolicy is managed by Group Policy." -ForegroundColor Yellow
    Write-Host "    MachinePolicy=$machinePolicy | UserPolicy=$userPolicy" -ForegroundColor Yellow
    Write-Host "    You can still run scripts with: powershell.exe -NoProfile -ExecutionPolicy Bypass -File <script.ps1>" -ForegroundColor Yellow
} else {
    try {
        if ($Scope -eq "CurrentUser") {
            Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy Bypass -Force -ErrorAction Stop
            Write-Host "[OK] Set CurrentUser ExecutionPolicy to Bypass." -ForegroundColor Green
        } else {
            Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force -ErrorAction Stop
            Write-Host "[OK] Set Process ExecutionPolicy to Bypass (this session only)." -ForegroundColor Green
        }
    } catch {
        Write-Host "[!] Could not change ExecutionPolicy: $($_.Exception.Message)" -ForegroundColor Red
    }
}

# 2. Unblock local .ps1 files (only if running locally or files exist in current dir)
try {
    $psFiles = @(Get-ChildItem -Path $scriptDir -Filter "*.ps1" -ErrorAction SilentlyContinue)
    if ($psFiles.Count -gt 0) {
        $psFiles | Unblock-File -ErrorAction SilentlyContinue
        Write-Host "[OK] Unblocked $($psFiles.Count) .ps1 file(s) in $scriptDir." -ForegroundColor Green
    }
} catch {
    Write-Host "[!] Could not unblock files: $($_.Exception.Message)" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "Current effective policy: $(Get-ExecutionPolicy)" -ForegroundColor Cyan

# 3. Optional launch (supports both local and remote irm | iex)
$installPath = Join-Path $scriptDir "install.ps1"
$toolPath    = Join-Path $scriptDir "susie-adb.ps1"

if ($LaunchInstaller) {
    if (Test-Path $installPath) {
        Write-Host "Launching local install.ps1..." -ForegroundColor Magenta
        & $installPath
    } elseif ($isRemote) {
        Write-Host "Downloading and running install.ps1 from GitHub..." -ForegroundColor Magenta
        Invoke-RestMethod -Uri "$RepoRaw/install.ps1" | Invoke-Expression
    } else {
        Write-Host "[!] install.ps1 not found at $installPath" -ForegroundColor Red
    }
} elseif ($LaunchTool) {
    if (Test-Path $toolPath) {
        Write-Host "Launching local susie-adb.ps1..." -ForegroundColor Magenta
        & $toolPath
    } else {
        Write-Host "[!] susie-adb.ps1 not found at $toolPath" -ForegroundColor Red
    }
} elseif (-not $NoPause) {
    Write-Host ""
    Write-Host "Tip: In PowerShell 5.1 / ISE, you can run this via irm:" -ForegroundColor DarkGray
    Write-Host "  irm '$RepoRaw/Execution_Policies%20bypass.ps1' | iex" -ForegroundColor DarkGray
}
