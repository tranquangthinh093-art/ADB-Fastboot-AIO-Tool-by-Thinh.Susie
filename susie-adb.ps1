$rawArgs = @($args)
$Command = ""
$ExtraArgs = @()
if ($rawArgs.Count -gt 0) {
    $Command = [string]$rawArgs[0]
    if ($rawArgs.Count -gt 1) {
        $ExtraArgs = @($rawArgs[1..($rawArgs.Count - 1)] | ForEach-Object { [string]$_ })
    }
}

. (Join-Path $PSScriptRoot "core.ps1")

if ($PSVersionTable.PSVersion.Major -lt 7 -and -not $env:SUSIE_ADB_NO_RELAUNCH) {
    $preferredHost = Resolve-PowerShellHost
    if ($preferredHost -match "pwsh\.exe$") {
        $env:SUSIE_ADB_NO_RELAUNCH = "1"
        $forwardArgs = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-STA", "-File", $PSCommandPath)
        if ($rawArgs.Count -gt 0) {
            $forwardArgs += @($rawArgs | ForEach-Object { [string]$_ })
        }
        try {
            & $preferredHost @forwardArgs
            exit $LASTEXITCODE
        } catch {}
    }
}

$cliPath = Join-Path $PSScriptRoot "cli.ps1"
$guiPath = Join-Path $PSScriptRoot "gui.ps1"

$hasCli = Test-Path $cliPath
$hasGui = Test-Path $guiPath

if ($Command -eq "-s" -and $ExtraArgs.Count -ge 2 -and $ExtraArgs[1] -ieq "gui") {
    $targetSerial = [string]$ExtraArgs[0]
    $script:SelectedAdbSerial = $targetSerial
    $script:SelectedFastbootSerial = ""
    $env:SUSIE_TARGET_SERIAL = "ADB:$targetSerial"
    if ($hasGui) {
        & $guiPath
    } else {
        Write-Host "GUI mode is not installed. Re-run installer and choose GUI or Both." -ForegroundColor Red
    }
    return
}

if ($Command -ieq "gui") {
    if ($hasGui) {
        & $guiPath
    } else {
        Write-Host "GUI mode is not installed. Re-run installer and choose GUI or Both." -ForegroundColor Red
    }
    return
}

if ($Command -ieq "cli") {
    if ($hasCli) {
        & $cliPath -Command "" -ExtraArgs @()
    } else {
        Write-Host "CLI mode is not installed. Re-run installer and choose CLI or Both." -ForegroundColor Red
    }
    return
}

if ([string]::IsNullOrWhiteSpace($Command) -and $hasCli -and $hasGui) {
    Write-Host "=== ADB & Fastboot AIO Tool - Thinh.Susie ===" -ForegroundColor Magenta
    Write-Host "Select launch mode:" -ForegroundColor Yellow
    Write-Host "  [1] CLI (Terminal)"
    Write-Host "  [2] GUI (DELTARUNE)"
    $mode = (Read-Host "Choose mode (Default 1)").Trim()
    if ($mode -eq "2") {
        & $guiPath
        return
    }
}

if ($hasCli) {
    & $cliPath -Command $Command -ExtraArgs $ExtraArgs
} elseif ($hasGui) {
    & $guiPath
} else {
    Write-Host "No tool components found in $PSScriptRoot." -ForegroundColor Red
}