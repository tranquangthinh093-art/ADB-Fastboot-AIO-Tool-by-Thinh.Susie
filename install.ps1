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
        if (Test-Path -LiteralPath $pf7 -ErrorAction SilentlyContinue) { $candidates.Add($pf7) }
    }
    foreach ($cmd in @(Get-Command "pwsh.exe" -All -ErrorAction SilentlyContinue)) {
        if ($cmd.Source -and ($cmd.Source -notmatch "\\WindowsApps\\Microsoft\.PowerShell_") -and (Test-Path -LiteralPath $cmd.Source -ErrorAction SilentlyContinue)) {
            $candidates.Add($cmd.Source)
        }
    }
    if ($PSVersionTable.PSVersion.Major -ge 7) {
        $selfExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
        if (-not [string]::IsNullOrWhiteSpace($selfExe) -and ($selfExe -notmatch "\\WindowsApps\\") -and (Test-Path -LiteralPath $selfExe -ErrorAction SilentlyContinue)) {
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
    if ($ps5 -and $ps5.Source -and (Test-Path -LiteralPath $ps5.Source -ErrorAction SilentlyContinue)) {
        return $ps5.Source
    }
    return (Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe")
}

$repoRaw = "https://raw.githubusercontent.com/tranquangthinh093-art/ADB-Fastboot-AIO-Tool-by-Thinh.Susie/main"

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
    if (Test-Path -LiteralPath $adbInDir -ErrorAction SilentlyContinue) {
        try { & $adbInDir kill-server 2>$null | Out-Null } catch {}
    }

    $shortcutDirs = @(
        [Environment]::GetFolderPath("Desktop"),
        [Environment]::GetFolderPath("Programs")
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    foreach ($dir in $shortcutDirs) {
        $lnk = Join-Path $dir "ADB Fastboot AIO (Thinh.Susie).lnk"
        if (Test-Path -LiteralPath $lnk) { Remove-Item -LiteralPath $lnk -Force -ErrorAction SilentlyContinue }
    }

    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    $segments = @($userPath -split ";" | Where-Object {
        (-not [string]::IsNullOrWhiteSpace($_)) -and ((Normalize-DirPath $_) -ine $installDir)
    })
    [Environment]::SetEnvironmentVariable("Path", ($segments -join ";"), "User")

    $currentLoc = Normalize-DirPath (Get-Location).Path
    if (Test-Path -LiteralPath $installDir) {
        if (($currentLoc -ieq $installDir) -or ($scriptRootNorm -and ($scriptRootNorm -ieq $installDir))) {
            $cmdLine = '/c ping 127.0.0.1 -n 3 >nul & rmdir /s /q "' + $installDir + '"'
            Start-Process -FilePath "cmd.exe" -ArgumentList $cmdLine -WindowStyle Hidden
            Write-Host "Uninstallation complete. Install folder cleanup scheduled." -ForegroundColor Yellow
        } else {
            Remove-Item -LiteralPath $installDir -Recurse -Force -ErrorAction SilentlyContinue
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
if ($scriptRootNorm -and (Test-Path -LiteralPath (Join-Path $scriptRootNorm "core.ps1"))) {
    $localSourceDir = $scriptRootNorm
}
$sameDir = (-not [string]::IsNullOrWhiteSpace($localSourceDir)) -and ($localSourceDir -ieq $installDir)

$toDownload = New-Object System.Collections.Generic.List[string]
foreach ($fileName in $filesToFetch) {
    $destFile = Join-Path $installDir $fileName
    if ($sameDir) {
        if (Test-Path -LiteralPath $destFile) {
            Write-Host "Keeping existing $fileName..." -ForegroundColor DarkGray
        } else {
            $toDownload.Add($fileName)
        }
    } elseif ($localSourceDir) {
        $srcFile = Join-Path $localSourceDir $fileName
        if (Test-Path -LiteralPath $srcFile) {
            Write-Host "Copying $fileName..." -ForegroundColor Cyan
            Copy-Item -LiteralPath $srcFile -Destination $destFile -Force
        } else {
            $toDownload.Add($fileName)
        }
    } else {
        $toDownload.Add($fileName)
    }
}

if ($toDownload.Count -gt 0) {
    $repoBase = $repoRaw.TrimEnd('/')
    $stageDir = Join-Path $env:TEMP ("thinhsusie_install_" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $stageDir -Force | Out-Null
    try {
        foreach ($fileName in $toDownload) {
            $tmpFile = Join-Path $stageDir $fileName
            Write-Host "Downloading $fileName..." -ForegroundColor Cyan
            Invoke-WebRequest -Uri "$repoBase/$fileName" -OutFile $tmpFile -UseBasicParsing
            if (-not (Test-Path -LiteralPath $tmpFile) -or (Get-Item -LiteralPath $tmpFile).Length -lt 10) {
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
            Copy-Item -LiteralPath (Join-Path $stageDir $fileName) -Destination (Join-Path $installDir $fileName) -Force
        }
    } finally {
        Remove-Item -LiteralPath $stageDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

if ($selectedMode -eq "cli") {
    $oldGui = Join-Path $installDir "gui.ps1"
    if (Test-Path -LiteralPath $oldGui) { Remove-Item -LiteralPath $oldGui -Force -ErrorAction SilentlyContinue }
}
if ($selectedMode -eq "gui") {
    $oldCli = Join-Path $installDir "cli.ps1"
    if (Test-Path -LiteralPath $oldCli) { Remove-Item -LiteralPath $oldCli -Force -ErrorAction SilentlyContinue }
}

# --- Android Platform-Tools ---
if (-not (Test-Path -LiteralPath (Join-Path $installDir "adb.exe"))) {
    $needPlatformToolsDownload = $true
    if ($localSourceDir -and (-not $sameDir) -and (Test-Path -LiteralPath (Join-Path $localSourceDir "adb.exe"))) {
        Write-Host "Copying local Android Platform-Tools..." -ForegroundColor Cyan
        $ptFiles = @(
            "adb.exe", "fastboot.exe", "AdbWinApi.dll", "AdbWinUsbApi.dll",
            "libwinpthread-1.dll", "sqlite3.exe", "etc1tool.exe", "hprof-conv.exe",
            "make_f2fs.exe", "make_f2fs_casefold.exe", "mke2fs.exe", "mke2fs.conf",
            "source.properties"
        )
        foreach ($pt in $ptFiles) {
            $srcPt = Join-Path $localSourceDir $pt
            if (Test-Path -LiteralPath $srcPt) {
                Copy-Item -LiteralPath $srcPt -Destination (Join-Path $installDir $pt) -Force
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
        $ptUrl = "https://dl.google.com/android/repository/platform-tools-latest-windows.zip"
        $zipPath = Join-Path $env:TEMP ("thinhsusie_platform_tools_" + [guid]::NewGuid().ToString("N") + ".zip")
        $extractDir = Join-Path $env:TEMP ("thinhsusie_platform_tools_extract_" + [guid]::NewGuid().ToString("N"))
        try {
            Write-Host "Downloading Android Platform-Tools from Google..." -ForegroundColor Cyan
            Invoke-WebRequest -Uri $ptUrl -OutFile $zipPath -UseBasicParsing
            if (-not (Test-Path -LiteralPath $zipPath) -or (Get-Item -LiteralPath $zipPath).Length -lt 1024) {
                throw "Downloaded Android Platform-Tools archive is invalid or empty."
            }
            Expand-Archive -LiteralPath $zipPath -DestinationPath $extractDir -Force

            $ptDir = Join-Path $extractDir "platform-tools"
            if (-not (Test-Path -LiteralPath (Join-Path $ptDir "adb.exe"))) {
                $adbFound = Get-ChildItem -LiteralPath $extractDir -Filter "adb.exe" -Recurse -File | Select-Object -First 1
                if (-not $adbFound) {
                    throw "Could not find adb.exe in downloaded Platform-Tools archive."
                }
                $ptDir = $adbFound.DirectoryName
            }
            foreach ($item in (Get-ChildItem -LiteralPath $ptDir)) {
                Copy-Item -LiteralPath $item.FullName -Destination (Join-Path $installDir $item.Name) -Recurse -Force
            }
        } finally {
            Remove-Item -LiteralPath $zipPath, $extractDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

# --- scrcpy ---
$hasScrcpy = (Test-Path -LiteralPath (Join-Path $installDir "scrcpy.exe")) -or ($null -ne (Get-Command "scrcpy.exe" -ErrorAction SilentlyContinue))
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
            $scRel = Invoke-RestMethod -Uri "https://api.github.com/repos/Genymobile/scrcpy/releases/latest" -Headers @{ "User-Agent" = "ThinhSusieADB" }
            $scPattern = if ([Environment]::Is64BitOperatingSystem) { "^scrcpy-win64-.*\.zip$" } else { "^scrcpy-win32-.*\.zip$" }
            $scAsset = $scRel.assets | Where-Object { $_.name -match $scPattern } | Select-Object -First 1
            if (-not $scAsset -or [string]::IsNullOrWhiteSpace($scAsset.browser_download_url)) {
                throw "Could not locate a matching Windows scrcpy release asset."
            }

            Invoke-WebRequest -Uri $scAsset.browser_download_url -OutFile $scZip -UseBasicParsing
            if (-not (Test-Path -LiteralPath $scZip) -or (Get-Item -LiteralPath $scZip).Length -lt 1024) {
                throw "Downloaded scrcpy archive is invalid or empty."
            }

            Expand-Archive -LiteralPath $scZip -DestinationPath $scExtract -Force
            $scExe = Get-ChildItem -LiteralPath $scExtract -Filter "scrcpy.exe" -Recurse -File | Select-Object -First 1
            if (-not $scExe) {
                throw "Could not find scrcpy.exe inside downloaded archive."
            }

            $preserve = @("adb.exe", "AdbWinApi.dll", "AdbWinUsbApi.dll", "fastboot.exe")
            foreach ($item in (Get-ChildItem -LiteralPath $scExe.DirectoryName)) {
                $dstItem = Join-Path $installDir $item.Name
                if (($preserve -contains $item.Name) -and (Test-Path -LiteralPath $dstItem)) { continue }
                Copy-Item -LiteralPath $item.FullName -Destination $dstItem -Recurse -Force
            }
            Write-Host "Installed scrcpy $($scRel.tag_name)." -ForegroundColor Green
        } catch {
            Write-Host "Warning: Could not download scrcpy ($($_.Exception.Message))." -ForegroundColor Yellow
        } finally {
            Remove-Item -LiteralPath $scZip, $scExtract -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

# --- Google USB Driver ---
$installDriver = $WithDriver.IsPresent
if (-not $installDriver -and [string]::IsNullOrWhiteSpace($Mode)) {
    $drvAns = (Read-Host "Install official Google USB Driver for Fastboot/ADB? (y/N)").Trim()
    $installDriver = ($drvAns -match "^[yY]")
}
if ($installDriver) {
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $isAdmin) {
        Write-Host "Warning: Google USB Driver requires Administrator rights. Please re-run PowerShell as Administrator with -WithDriver to install it. Skipping..." -ForegroundColor Yellow
    } else {
        $drvUrl = "https://dl.google.com/android/repository/latest_usb_driver_windows.zip"
        $drvZip = Join-Path $env:TEMP ("thinhsusie_usb_driver_" + [guid]::NewGuid().ToString("N") + ".zip")
        $drvExtract = Join-Path $env:TEMP ("thinhsusie_usb_driver_extract_" + [guid]::NewGuid().ToString("N"))
        try {
            Write-Host "Downloading official Google USB Driver..." -ForegroundColor Cyan
            Invoke-WebRequest -Uri $drvUrl -OutFile $drvZip -UseBasicParsing
            if (-not (Test-Path -LiteralPath $drvZip) -or (Get-Item -LiteralPath $drvZip).Length -lt 1024) {
                throw "Downloaded Google USB Driver archive is invalid or empty."
            }

            Expand-Archive -LiteralPath $drvZip -DestinationPath $drvExtract -Force

            $infFile = Get-ChildItem -LiteralPath $drvExtract -Filter "android_winusb.inf" -Recurse -File | Select-Object -First 1
            if (-not $infFile) {
                throw "Could not find android_winusb.inf inside downloaded archive."
            }

            $pnputilExe = if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
                Join-Path $env:SystemRoot "Sysnative\pnputil.exe"
            } else {
                "pnputil.exe"
            }

            Write-Host "Installing Google USB Driver via pnputil..." -ForegroundColor Cyan
            $prevEap = $ErrorActionPreference
            try {
                $ErrorActionPreference = "Continue"
                $pnpOut = & $pnputilExe /add-driver $infFile.FullName /install 2>&1
                $pnpExit = $LASTEXITCODE
            } finally {
                $ErrorActionPreference = $prevEap
            }
            $pnpText = ($pnpOut | Out-String).Trim()

            switch ($pnpExit) {
                0 {
                    Write-Host "Installed Google USB Driver." -ForegroundColor Green
                }
                3010 {
                    Write-Host "Installed Google USB Driver (reboot required to finish)." -ForegroundColor Yellow
                }
                259 {
                    Write-Host "Google USB Driver added to Driver Store (no matching device connected yet or newer driver already installed)." -ForegroundColor Yellow
                }
                default {
                    throw "pnputil failed (exit code $pnpExit): $pnpText"
                }
            }
        } catch {
            Write-Host "Warning: Could not install Google USB Driver ($($_.Exception.Message))." -ForegroundColor Yellow
        } finally {
            Remove-Item -LiteralPath $drvZip, $drvExtract -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

# --- CLI shim & PATH ---
$preferredPs = Resolve-PreferredPowerShell
if ($selectedMode -in @("cli", "both")) {
    $shimPath = Join-Path $installDir "susie-adb.cmd"
    $defaultPf7 = if (-not [string]::IsNullOrWhiteSpace($env:ProgramFiles)) {
        Join-Path $env:ProgramFiles "PowerShell\7\pwsh.exe"
    } else {
        ""
    }
    $useCustomPwsh = ($preferredPs -match "pwsh\.exe$") -and ($preferredPs -ine $defaultPf7)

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
    $shimLines.Add('"%ProgramFiles%\PowerShell\7\pwsh.exe" -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0susie-adb.ps1" %*')
    $shimLines.Add("exit /b %errorlevel%")
    if ($useCustomPwsh) {
        $shimLines.Add("")
        $shimLines.Add(":run_custom")
        $shimLines.Add('"' + $preferredPs + '" -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0susie-adb.ps1" %*')
        $shimLines.Add("exit /b %errorlevel%")
    }
    $shimLines.Add("")
    $shimLines.Add(":run_ps5")
    $shimLines.Add('"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0susie-adb.ps1" %*')
    $shimLines.Add("exit /b %errorlevel%")

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($shimPath, ($shimLines -join "`r`n") + "`r`n", $utf8NoBom)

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
        $env:Path = if ([string]::IsNullOrWhiteSpace($env:Path)) {
            $installDir
        } else {
            $env:Path.TrimEnd(';') + ";" + $installDir
        }
    }
}

# --- GUI Shortcuts ---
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