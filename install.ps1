param(
    [ValidateSet("", "cli", "gui", "both")]
    [string]$Mode = "",
    [switch]$Uninstall,
    [switch]$WithScrcpy,
    [switch]$WithDriver
)

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

function Normalize-DirPath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return "" }
    $p = $Path.Trim().Trim('"')
    if ($p -match '^[A-Za-z]:\\?$') {
        return ($p.Substring(0, 2) + '\')
    }
    return $p.TrimEnd('\')
}

function Resolve-PreferredPowerShell {
    $candidates = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($env:ProgramFiles)) {
        $pf7 = Join-Path $env:ProgramFiles "PowerShell\7\pwsh.exe"
        if (Test-Path $pf7 -ErrorAction SilentlyContinue) { $candidates.Add($pf7) }
    }
    foreach ($cmd in @(Get-Command "pwsh.exe" -All -ErrorAction SilentlyContinue)) {
        if ($cmd.Source -and ($cmd.Source -notmatch "\\WindowsApps\\Microsoft\.PowerShell_") -and (Test-Path $cmd.Source -ErrorAction SilentlyContinue)) {
            $candidates.Add($cmd.Source)
        }
    }
    if ($PSVersionTable.PSVersion.Major -ge 7) {
        $selfExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
        if (-not [string]::IsNullOrWhiteSpace($selfExe) -and ($selfExe -notmatch "\\WindowsApps\\") -and (Test-Path $selfExe -ErrorAction SilentlyContinue)) {
            $candidates.Add($selfExe)
        }
    }
    foreach ($cand in ($candidates | Select-Object -Unique)) {
        try {
            $verOut = & $cand -NoProfile -Command '$PSVersionTable.PSVersion.Major' 2>$null
            $verText = ([string]$verOut).Trim()
            if ($LASTEXITCODE -eq 0 -and $verText -match '^\d+$' -and [int]$verText -ge 7) {
                return $cand
            }
        } catch {}
    }

    $ps5 = Get-Command "powershell.exe" -ErrorAction SilentlyContinue
    if ($ps5 -and $ps5.Source -and (Test-Path $ps5.Source -ErrorAction SilentlyContinue)) {
        return $ps5.Source
    }
    return (Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe")
}

$repoRaw = "https://githubusercontent.com"
$localAppBase = if (-not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
    $env:LOCALAPPDATA
} elseif (-not [string]::IsNullOrWhiteSpace($env:USERPROFILE)) {
    Join-Path $env:USERPROFILE "AppData\Local"
} else {
    [System.IO.Path]::GetTempPath()
}
$installDir = Normalize-DirPath (Join-Path $localAppBase "ThinhSusieADB")
$scriptRootNorm = Normalize-DirPath $PSScriptRoot

if ($Uninstall) {
    $adbInDir = Join-Path $installDir "adb.exe"
    if (Test-Path $adbInDir -ErrorAction SilentlyContinue) {
        try { & $adbInDir kill-server 2>$null | Out-Null } catch {}
    }

    $shortcutDirs = @(
        [Environment]::GetFolderPath("Desktop"),
        [Environment]::GetFolderPath("Programs")
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    foreach ($dir in $shortcutDirs) {
        $lnk = Join-Path $dir "ADB Fastboot AIO (Thinh.Susie).lnk"
        if (Test-Path $lnk) { Remove-Item $lnk -Force -ErrorAction SilentlyContinue }
    }

    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    $segments = @($userPath -split ";" | Where-Object {
        (-not [string]::IsNullOrWhiteSpace($_)) -and ((Normalize-DirPath $_) -ine $installDir)
    })
    [Environment]::SetEnvironmentVariable("Path", ($segments -join ";"), "User")

    $currentLoc = Normalize-DirPath (Get-Location).Path
    if (Test-Path $installDir) {
        if (($currentLoc -ieq $installDir) -or ($scriptRootNorm -and ($scriptRootNorm -ieq $installDir))) {
            $cmdLine = '/c ping 127.0.0.1 -n 3 >nul & rmdir /s /q "' + $installDir + '"'
            Start-Process -FilePath "cmd.exe" -ArgumentList $cmdLine -WindowStyle Hidden
            Write-Host "Uninstallation complete. Install folder cleanup scheduled." -ForegroundColor Yellow
        } else {
            Remove-Item $installDir -Recurse -Force -ErrorAction SilentlyContinue
            Write-Host "Uninstallation complete." -ForegroundColor Yellow
        }
    } else {
        Write-Host "Uninstallation complete." -ForegroundColor Yellow
    }
    return
}

$selectedMode = $Mode.ToLowerInvariant()
if ([string]::IsNullOrWhiteSpace($selectedMode)) {
    Write-Host "=== ADB & Fastboot AIO Tool - Thinh.Susie Installer ===" -ForegroundColor Magenta
    Write-Host "Select installation mode:" -ForegroundColor Yellow
    Write-Host "  [1] CLI only (use 'susie-adb' in terminal)"
    Write-Host "  [2] GUI only (DELTARUNE window + Desktop/Start Menu shortcut)"
    Write-Host "  [3] Both CLI and GUI (Recommended)"
    $choice = (Read-Host "Enter choice (1/2/3)").Trim()
    $selectedMode = switch ($choice) {
        "1" { "cli" }
        "2" { "gui" }
        "3" { "both" }
        default { "" }
    }
}

if ([string]::IsNullOrWhiteSpace($selectedMode)) {
    Write-Host "Invalid selection. Installation cancelled." -ForegroundColor Red
    return
}

New-Item -ItemType Directory -Path $installDir -Force | Out-Null

$filesToFetch = @("core.ps1", "susie-adb.ps1", "install.ps1")
if ($selectedMode -in @("cli", "both")) { $filesToFetch += "cli.ps1" }
if ($selectedMode -in @("gui", "both")) { $filesToFetch += "gui.ps1" }

$localSourceDir = ""
if ($scriptRootNorm -and (Test-Path (Join-Path $scriptRootNorm "core.ps1"))) {
    $localSourceDir = $scriptRootNorm
}
$sameDir = (-not [string]::IsNullOrWhiteSpace($localSourceDir)) -and ($localSourceDir -ieq $installDir)

$toDownload = New-Object System.Collections.Generic.List[string]
foreach ($fileName in $filesToFetch) {
    $destFile = Join-Path $installDir $fileName
    if ($sameDir) {
        if (Test-Path $destFile) {
            Write-Host "Keeping existing $fileName..." -ForegroundColor DarkGray
        } else {
            $toDownload.Add($fileName)
        }
    } elseif ($localSourceDir) {
        $srcFile = Join-Path $localSourceDir $fileName
        if (Test-Path $srcFile) {
            Write-Host "Copying $fileName..." -ForegroundColor Cyan
            Copy-Item -Path $srcFile -Destination $destFile -Force
        } else {
            $toDownload.Add($fileName)
        }
    } else {
        $toDownload.Add($fileName)
    }
}

if ($toDownload.Count -gt 0) {
    $stageDir = Join-Path $env:TEMP ("thinhsusie_install_" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $stageDir -Force | Out-Null
    try {
        foreach ($fileName in $toDownload) {
            $tmpFile = Join-Path $stageDir $fileName
            Write-Host "Downloading $fileName..." -ForegroundColor Cyan
            Invoke-WebRequest -Uri "$repoRaw/$fileName" -OutFile $tmpFile -UseBasicParsing
            if ((Get-Item $tmpFile).Length -lt 10) {
                throw "Downloaded file $fileName is unexpectedly empty."
            }
            $tokens = $null
            $parseErrors = $null
            [void][System.Management.Automation.Language.Parser]::ParseFile($tmpFile, [ref]$tokens, [ref]$parseErrors)
            if ($parseErrors -and $parseErrors.Count -gt 0) {
                throw "Syntax check failed for ${fileName}: $($parseErrors[0].Message)"
            }
        }
        foreach ($fileName in $toDownload) {
            Copy-Item -Path (Join-Path $stageDir $fileName) -Destination (Join-Path $installDir $fileName) -Force
        }
    } finally {
        Remove-Item -Path $stageDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

if ($selectedMode -eq "cli") {
    $oldGui = Join-Path $installDir "gui.ps1"
    if (Test-Path $oldGui) { Remove-Item $oldGui -Force -ErrorAction SilentlyContinue }
}
if ($selectedMode -eq "gui") {
    $oldCli = Join-Path $installDir "cli.ps1"
    if (Test-Path $oldCli) { Remove-Item $oldCli -Force -ErrorAction SilentlyContinue }
}

if (-not (Test-Path (Join-Path $installDir "adb.exe"))) {
    $needPlatformToolsDownload = $true
    if ($localSourceDir -and (-not $sameDir) -and (Test-Path (Join-Path $localSourceDir "adb.exe"))) {
        Write-Host "Copying local Android Platform-Tools..." -ForegroundColor Cyan
        $ptFiles = @(
            "adb.exe", "fastboot.exe", "AdbWinApi.dll", "AdbWinUsbApi.dll",
            "libwinpthread-1.dll", "sqlite3.exe", "etc1tool.exe", "hprof-conv.exe",
            "make_f2fs.exe", "make_f2fs_casefold.exe", "mke2fs.exe", "mke2fs.conf",
            "source.properties"
        )
        foreach ($pt in $ptFiles) {
            $srcPt = Join-Path $localSourceDir $pt
            if (Test-Path $srcPt) {
                Copy-Item -Path $srcPt -Destination (Join-Path $installDir $pt) -Force
            }
        }
        $needPlatformToolsDownload = $false
    } else {
        $existingAdb = Get-Command "adb.exe" -ErrorAction SilentlyContinue
        $existingFb = Get-Command "fastboot.exe" -ErrorAction SilentlyContinue
        if ($existingAdb -and $existingFb -and [string]::IsNullOrWhiteSpace($Mode)) {
            $reuseAns = (Read-Host "Found adb.exe & fastboot.exe in PATH. Reuse them instead of downloading? (Y/n)").Trim()
            if ($reuseAns -notmatch "^[nN]") {
                $needPlatformToolsDownload = $false
            }
        }
    }

    if ($needPlatformToolsDownload) {
        $zipPath = Join-Path $env:TEMP ("thinhsusie_platform_tools_" + [guid]::NewGuid().ToString("N") + ".zip")
        $extractDir = Join-Path $env:TEMP ("thinhsusie_platform_tools_extract_" + [guid]::NewGuid().ToString("N"))
        try {
            Write-Host "Downloading Android Platform-Tools from Google..." -ForegroundColor Cyan
            Invoke-WebRequest -Uri "https://google.com" -OutFile $zipPath -UseBasicParsing
            Expand-Archive -Path $zipPath -DestinationPath $extractDir -Force
Copy-Item -Path (Join-Path $extractDir "platform-tools*") -Destination $installDir -Recurse -Force
} finally {
Remove-Item -Path $zipPath, $extractDir -Recurse -Force -ErrorAction SilentlyContinue
}
}
}
$hasScrcpy = (Test-Path (Join-Path $installDir "scrcpy.exe")) -or ($null -ne (Get-Command "scrcpy.exe" -ErrorAction SilentlyContinue))
if (-not $hasScrcpy) {
$downloadScrcpy = $WithScrcpy.IsPresent
if (-not $downloadScrcpy -and [string]::IsNullOrWhiteSpace($Mode)) {
$scAns = (Read-Host "Install scrcpy for Phone Screen Mirroring? (Y/n)").Trim()
$downloadScrcpy = ($scAns -notmatch "^[nN]")
}
if ($downloadScrcpy) {
$scZip = Join-Path $env:TEMP ("thinhsusie_scrcpy_" + [guid]::NewGuid().ToString("N") + ".zip")
$scExtract = Join-Path $env:TEMP ("thinhsusie_scrcpy_extract_" + [guid]::NewGuid().ToString("N"))
try {
Write-Host "Downloading latest official scrcpy from GitHub..." -ForegroundColor Cyan
$scRel = Invoke-RestMethod -Uri "github.com" -Headers @{ "User-Agent" = "ThinhSusieADB" }
$scAsset = $scRel.assets | Where-Object { $.name -match "^scrcpy-win64-.*.zip$" } | Select-Object -First 1
if ($scAsset -and $scAsset.browser_download_url) {
Invoke-WebRequest -Uri $scAsset.browser_download_url -OutFile $scZip -UseBasicParsing
Expand-Archive -Path $scZip -DestinationPath $scExtract -Force
$scExe = Get-ChildItem -Path $scExtract -Filter "scrcpy.exe" -Recurse | Select-Object -First 1
if ($scExe) {
$preserve = @("adb.exe", "AdbWinApi.dll", "AdbWinUsbApi.dll", "fastboot.exe")
foreach ($item in (Get-ChildItem -Path $scExe.DirectoryName)) {
$dstItem = Join-Path $installDir $item.Name
if (($preserve -contains $item.Name) -and (Test-Path $dstItem)) { continue }
Copy-Item -Path $item.FullName -Destination $dstItem -Recurse -Force
}
Write-Host "Installed scrcpy $($scRel.tag_name)." -ForegroundColor Green
}
}
} catch {
Write-Host "Warning: Could not download scrcpy ($($.Exception.Message))." -ForegroundColor Yellow
} finally {
Remove-Item -Path $scZip, $scExtract -Recurse -Force -ErrorAction SilentlyContinue
}
}
}
$installDriver = $WithDriver.IsPresent
if (-not $installDriver -and [string]::IsNullOrWhiteSpace($Mode)) {
$drvAns = (Read-Host "Install official Google USB Driver for Fastboot/ADB? (y/N)").Trim()
$installDriver = ($drvAns -match "^[yY]")
}
if ($installDriver) {
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
Write-Host "Warning: Google USB Driver requires Administrator rights. Skipping..." -ForegroundColor Yellow
} else {
$drvZip = Join-Path $env:TEMP ("thinhsusie_usb_driver_" + [guid]::NewGuid().ToString("N") + ".zip")
$drvExtract = Join-Path $env:TEMP ("thinhsusie_usb_driver_extract_" + [guid]::NewGuid().ToString("N"))
try {
Write-Host "Downloading official Google USB Driver..." -ForegroundColor Cyan
Invoke-WebRequest -Uri "google.com" -OutFile $drvZip -UseBasicParsing
Expand-Archive -Path $drvZip -DestinationPath $drvExtract -Force
$infFile = Get-ChildItem -Path $drvExtract -Filter "android_winusb.inf" -Recurse | Select-Object -First 1
if ($infFile) {
Write-Host "Installing Google USB Driver via pnputil..." -ForegroundColor Cyan
& pnputil.exe /add-driver $infFile.FullName /install | Out-Null
Write-Host "Installed Google USB Driver." -ForegroundColor Green
}
} catch {
Write-Host "Warning: Could not install Google USB Driver ($($_.Exception.Message))." -ForegroundColor Yellow
} finally {
Remove-Item -Path $drvZip, $drvExtract -Recurse -Force -ErrorAction SilentlyContinue
}
}
}
$preferredPs = Resolve-PreferredPowerShell
if ($selectedMode -in @("cli", "both")) {
$shimPath = Join-Path $installDir "susie-adb.cmd"
$defaultPf7 = if (-not [string]::IsNullOrWhiteSpace($env:ProgramFiles)) {
Join-Path $env:ProgramFiles "PowerShell\7\pwsh.exe"
} else {
""
}
$useCustomPwsh = ($preferredPs -match "pwsh.exe$") -and ($preferredPs -ine $defaultPf7)
$shimLines = New-Object System.Collections.Generic.List[string]
$shimLines.Add("@echo off")
$shimLines.Add("chcp 65001 >nul")
$shimLines.Add('if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" goto run_pf7')
if ($useCustomPwsh) {
$shimLines.Add('if exist "' + $preferredPs + '" goto run_custom')
}
$shimLines.Add("goto run_ps5")
$shimLines.Add("")
$shimLines.Add(":run_pf7")
$shimLines.Add('"%ProgramFiles%\PowerShell\7\pwsh.exe" -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0susie-adb.ps1" %')
$shimLines.Add("exit /b %errorlevel%")
if ($useCustomPwsh) {
$shimLines.Add("")
$shimLines.Add(":run_custom")
$shimLines.Add('"' + $preferredPs + '" -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0susie-adb.ps1" %')
$shimLines.Add("exit /b %errorlevel%")
}
$shimLines.Add("")
$shimLines.Add(":run_ps5")
$shimLines.Add('"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0susie-adb.ps1" %*')
$shimLines.Add("exit /b %errorlevel%")
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($shimPath, ($shimLines -join "rn") + "rn", $utf8NoBom)
$userPath = [Environment]::GetEnvironmentVariable("Path", "User")
$segments = @($userPath -split ";" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
$hasEntry = $false
foreach ($seg in $segments) {
if ((Normalize-DirPath $seg) -ieq $installDir) {
$hasEntry = $true
break
}
}
if (-not $hasEntry) {
$newPath = ($segments + $installDir) -join ";"
[Environment]::SetEnvironmentVariable("Path", $newPath, "User")
}
$hasInProc = $false
foreach ($seg in ($env:Path -split ";")) {
if (-not [string]::IsNullOrWhiteSpace($seg) -and ((Normalize-DirPath $seg) -ieq $installDir)) {
$hasInProc = $true
break
}
}
if (-not $hasInProc) {
$env:Path = ($env:Path.TrimEnd(';') + ";" + $installDir)
}
}
if ($selectedMode -in @("gui", "both")) {
$wsh = New-Object -ComObject WScript.Shell
$shortcutDirs = @(
[Environment]::GetFolderPath("Desktop"),
[Environment]::GetFolderPath("Programs")
) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
$guiScriptPath = Join-Path $installDir "gui.ps1"
foreach ($dir in $shortcutDirs) {
$lnkPath = Join-Path $dir "ADB Fastboot AIO (Thinh.Susie).lnk"
$sc = $wsh.CreateShortcut($lnkPath)
$sc.TargetPath = $preferredPs
$sc.Arguments = '-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + $guiScriptPath + '"'
$sc.WorkingDirectory = $installDir
$sc.WindowStyle = 7
$sc.Save()
}
}

Write-Host ""
Write-Host "Installation complete!" -ForegroundColor Green
Write-Host "PowerShell host: $preferredPs" -ForegroundColor DarkGray
Write-Host "Install folder: $installDir" -ForegroundColor DarkGray
if ($selectedMode -in @("cli", "both")) {
Write-Host "-> Run 'susie-adb' or 'susie-adb help' in PowerShell/CMD." -ForegroundColor Yellow
}
if ($selectedMode -in @("gui", "both")) {
Write-Host "-> Desktop & Start Menu shortcuts created for GUI." -ForegroundColor Yellow
}