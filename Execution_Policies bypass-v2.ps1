<#
.SYNOPSIS
    Helper script to unblock tool .ps1 files and set ExecutionPolicy
    for PowerShell 5.1 / 7 / PowerShell ISE. Works both locally and via:
    irm <url> | iex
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

Write-Host "=== PowerShell ExecutionPolicy Helper ===" -ForegroundColor Cyan
Write-Host "Host   : PowerShell $($PSVersionTable.PSVersion)" -ForegroundColor DarkGray
Write-Host "Mode   : $(if ($isRemote) { 'Remote (irm | iex)' } else { 'Local file' })" -ForegroundColor DarkGray
Write-Host "Folder : $scriptDir" -ForegroundColor DarkGray
Write-Host "Scope  : $Scope" -ForegroundColor DarkGray
Write-Host ""

# 1. Check Group Policy locks
$machinePolicy = Get-ExecutionPolicy -Scope MachinePolicy -ErrorAction SilentlyContinue
$userPolicy    = Get-ExecutionPolicy -Scope UserPolicy -ErrorAction SilentlyContinue
$policyLocked  = (
    ($machinePolicy -notin @("Undefined", "Bypass", "Unrestricted", $null)) -or
    ($userPolicy -notin @("Undefined", "Bypass", "Unrestricted", $null))
)

if ($policyLocked) {
    Write-Host "[!] Notice: ExecutionPolicy is restricted by Group Policy." -ForegroundColor Yellow
    Write-Host "    MachinePolicy=$machinePolicy | UserPolicy=$userPolicy" -ForegroundColor Yellow
    Write-Host "    Run scripts with: powershell.exe -NoProfile -ExecutionPolicy Bypass -File <script.ps1>" -ForegroundColor Yellow
} else {
    try {
        if ($Scope -eq "CurrentUser") {
            Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy Bypass -Force -WarningAction SilentlyContinue -ErrorAction Stop
            Write-Host "[OK] Set CurrentUser ExecutionPolicy to Bypass." -ForegroundColor Green
            $procPolicy = Get-ExecutionPolicy -Scope Process -ErrorAction SilentlyContinue
            if ($procPolicy -notin @("Undefined", "Bypass", "Unrestricted", $null)) {
                Write-Host "[!] Note: Current Process policy ($procPolicy) temporarily overrides CurrentUser in this window." -ForegroundColor Yellow
            }
        } else {
            Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force -WarningAction SilentlyContinue -ErrorAction Stop
            Write-Host "[OK] Set Process ExecutionPolicy to Bypass (this session only)." -ForegroundColor Green
        }
    } catch {
        Write-Host "[!] Could not change ExecutionPolicy: $($_.Exception.Message)" -ForegroundColor Red
    }
}

# 2. Unblock only this tool's .ps1 files (avoid unblocking unrelated scripts in remote cwd)
$toolScripts = @(
    "core.ps1",
    "cli.ps1",
    "gui.ps1",
    "susie-adb.ps1",
    "install.ps1",
    "Execution_Policies bypass-v2.ps1"
)
try {
    if (-not $isRemote) {
        $psFiles = @(Get-ChildItem -Path $scriptDir -Filter "*.ps1" -ErrorAction SilentlyContinue)
    } else {
        $psFiles = @(
            $toolScripts |
            ForEach-Object { Join-Path $scriptDir $_ } |
            Where-Object { Test-Path $_ -ErrorAction SilentlyContinue } |
            ForEach-Object { Get-Item $_ -ErrorAction SilentlyContinue }
        )
    }

    if ($psFiles.Count -gt 0) {
        $psFiles | Unblock-File -ErrorAction SilentlyContinue
        Write-Host "[OK] Unblocked $($psFiles.Count) tool .ps1 file(s) in $scriptDir." -ForegroundColor Green
    } elseif (-not $isRemote) {
        Write-Host "[i] No .ps1 files found to unblock in $scriptDir." -ForegroundColor DarkGray
    }
} catch {
    Write-Host "[!] Could not unblock files: $($_.Exception.Message)" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "Current effective policy: $(Get-ExecutionPolicy)" -ForegroundColor Cyan

# 3. Optional launch (supports both local and remote irm | iex)
$installPath = Join-Path $scriptDir "install.ps1"
$toolPath    = Join-Path $scriptDir "susie-adb.ps1"
$installedToolPath = if (-not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
    Join-Path (Join-Path $env:LOCALAPPDATA "ThinhSusieADB") "susie-adb.ps1"
} else {
    ""
}

if ($LaunchInstaller) {
    if (Test-Path $installPath) {
        Write-Host "Launching local install.ps1..." -ForegroundColor Magenta
        & $installPath
    } elseif ($isRemote) {
        $tmpInstall = Join-Path $env:TEMP ("thinhsusie_install_" + [guid]::NewGuid().ToString("N") + ".ps1")
        try {
            Write-Host "Downloading install.ps1 from GitHub..." -ForegroundColor Magenta
            Invoke-WebRequest -Uri "$RepoRaw/install.ps1" -OutFile $tmpInstall -UseBasicParsing
            if ((Get-Item $tmpInstall).Length -lt 10) {
                throw "Downloaded install.ps1 is unexpectedly empty."
            }
            $tokens = $null
            $parseErrors = $null
            [void][System.Management.Automation.Language.Parser]::ParseFile($tmpInstall, [ref]$tokens, [ref]$parseErrors)
            if ($parseErrors -and $parseErrors.Count -gt 0) {
                throw "Syntax check failed for install.ps1: $($parseErrors[0].Message)"
            }
            & $tmpInstall
        } catch {
            Write-Host "[!] Failed to launch remote installer: $($_.Exception.Message)" -ForegroundColor Red
        } finally {
            Remove-Item -Path $tmpInstall -Force -ErrorAction SilentlyContinue
        }
    } else {
        Write-Host "[!] install.ps1 not found at $installPath" -ForegroundColor Red
    }
} elseif ($LaunchTool) {
    if (Test-Path $toolPath) {
        Write-Host "Launching local susie-adb.ps1..." -ForegroundColor Magenta
        & $toolPath
    } elseif ($installedToolPath -and (Test-Path $installedToolPath)) {
        Write-Host "Launching installed susie-adb.ps1..." -ForegroundColor Magenta
        & $installedToolPath
    } else {
        Write-Host "[!] susie-adb.ps1 not found at $toolPath" -ForegroundColor Red
    }
} elseif (-not $NoPause) {
    Write-Host ""
    Write-Host "Tip: In PowerShell 5.1 / ISE, you can run this via irm:" -ForegroundColor DarkGray
    Write-Host "  irm '$RepoRaw/Execution_Policies%20bypass-v2.ps1' | iex" -ForegroundColor DarkGray
    if (-not $isRemote) {
        Write-Host ""
        [void](Read-Host "Press Enter to exit")
    }
}