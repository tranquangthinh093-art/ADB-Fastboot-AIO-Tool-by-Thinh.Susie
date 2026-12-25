param(
    [Parameter(Position = 0)]
    [string]$Command = "",

    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$ExtraArgs = @()
)

$cliPath = Join-Path $PSScriptRoot "cli.ps1"
$guiPath = Join-Path $PSScriptRoot "gui.ps1"

$hasCli = Test-Path $cliPath
$hasGui = Test-Path $guiPath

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
