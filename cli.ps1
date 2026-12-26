param(
    [string]$Command = "",
    [string[]]$ExtraArgs = @()
)

. (Join-Path $PSScriptRoot "core.ps1")

function Write-CliBanner {
    $conn = Get-ConnectionStatus
    $adbColor = switch ($conn.AdbSeverity) {
        "ok" { "Cyan" }
        "warn" { "Yellow" }
        default { "DarkGray" }
    }
    $fbColor = if ($conn.FastbootConnected) { "Yellow" } else { "DarkGray" }
    $targetLabel = if ($script:SelectedAdbSerial -or $script:SelectedFastbootSerial) {
        "ADB=$($script:SelectedAdbSerial) FB=$($script:SelectedFastbootSerial)"
    } else {
        "Auto"
    }

    Write-Host ""
    Write-Host "=========================================================" -ForegroundColor Magenta
    Write-Host "  DELTARUNE // ADB & Fastboot AIO CLI - Thinh.Susie" -ForegroundColor White
    Write-Host "=========================================================" -ForegroundColor Magenta
    Write-Host "  Dir: $script:CurrentDir" -ForegroundColor DarkGray
    Write-Host "  Shell: PowerShell $($PSVersionTable.PSVersion)  |  Target: $targetLabel" -ForegroundColor DarkGray
    Write-Host -NoNewline "  ADB: "
    Write-Host -NoNewline $conn.AdbSummaryText -ForegroundColor $adbColor
    Write-Host -NoNewline "  |  Fastboot: "
    Write-Host $conn.FastbootSummaryText -ForegroundColor $fbColor
    Write-Host "---------------------------------------------------------" -ForegroundColor Magenta
}

function Write-CliHelp {
    Write-CliBanner
    Write-Host "Usage: susie-adb [-s <serial>] <command> [args]" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Commands:" -ForegroundColor White
    Write-Host "  gui                           Launch DELTARUNE GUI"
    Write-Host "  cli                           Launch interactive CLI menu"
    Write-Host "  status                        Scan ADB and Fastboot devices"
    Write-Host "  doctor                        Restart ADB server and diagnose USB/drivers"
    Write-Host "  target [serial|auto]          Set target device serial"
    Write-Host "  reboot [mode]                 system | recovery | bootloader | fastbootd | fb"
    Write-Host "  bl-status                     Run fastboot getvar all"
    Write-Host "  unlock                        Unlock bootloader (erases all data)"
    Write-Host "  lock                          Relock bootloader"
    Write-Host "  slot [get|a|b]                Check or switch A/B slot"
    Write-Host "  install <apk_path>            Install or update APK"
    Write-Host "  sideload <zip_path>           ADB sideload ZIP package"
    Write-Host "  flash <partition> <img_path>  Flash IMG file to partition"
    Write-Host "  push <local_path> [remote]    Push file to device (default: /sdcard/Download/)"
    Write-Host "  pull <remote_path> [dir]      Pull file from device"
    Write-Host "  tcpip [port]                  Enable ADB over TCP/IP (default: 5555)"
    Write-Host "  wifi-ip                       Read device Wi-Fi IP"
    Write-Host "  wifi-connect <ip:port>        Connect Wireless ADB"
    Write-Host "  wifi-disconnect [ip:port]     Disconnect Wireless ADB"
    Write-Host "  shell <cmd...>                Run ADB shell command"
    Write-Host "  battery                       Show battery status"
    Write-Host "  info                          Show device properties"
    Write-Host "  display                       Show display size and DPI"
    Write-Host "  dpi <value|reset>             Set or reset display density"
    Write-Host "  resolution <WxH|reset>        Set or reset display size"
    Write-Host "  screencap [output_dir]        Save device screenshot"
    Write-Host "  logcat [output_dir]           Save adb logcat dump"
    Write-Host "  mirror                        Start scrcpy screen mirror (auto-installs if missing)"
    Write-Host "  install-scrcpy                Download latest official scrcpy for mirroring"
    Write-Host "  apps [filter]                 List system packages"
    Write-Host "  disable-app <package>         Disable system app for user 0"
    Write-Host "  enable-app <package>          Enable system app"
    Write-Host "  uninstall-app <package>       Uninstall app for user 0 (keep data)"
    Write-Host "  clear-app <package>           Clear app data and cache"
    Write-Host "  stop-app <package>            Force stop app"
    Write-Host "  update                        Update tool scripts from GitHub"
    Write-Host "  uninstall                     Remove tool shortcuts, PATH, and files"
    Write-Host "  help                          Show this help message"
    Write-Host ""
}

function Confirm-CliAction {
    param(
        [string]$WarningText,
        [switch]$RequireYesWord
    )
    Write-Host "* WARNING: $WarningText" -ForegroundColor Red
    if ($RequireYesWord) {
        $ans = Read-Host "Type YES to proceed"
        return ($ans -ceq "YES")
    }
    $ans = Read-Host "Proceed? (y/N)"
    return ($ans -match "^[yY]")
}

function Set-CliTarget {
    param(
        [string]$Serial,
        [ValidateSet("auto", "adb", "fb")]
        [string]$Type = "auto"
    )
    if ([string]::IsNullOrWhiteSpace($Serial) -or $Serial -ieq "auto") {
        $script:SelectedAdbSerial = ""
        $script:SelectedFastbootSerial = ""
        Write-Host "* Target reset to Auto." -ForegroundColor Cyan
        return
    }
    if ($Type -eq "adb") {
        $script:SelectedAdbSerial = $Serial
        $script:SelectedFastbootSerial = ""
        Write-Host "* ADB target set to: $Serial" -ForegroundColor Cyan
    } elseif ($Type -eq "fb") {
        $script:SelectedFastbootSerial = $Serial
        $script:SelectedAdbSerial = ""
        Write-Host "* Fastboot target set to: $Serial" -ForegroundColor Cyan
    } elseif ($Serial -match '^\d{1,3}(\.\d{1,3}){3}(:\d+)?$') {
        $script:SelectedAdbSerial = $Serial
        $script:SelectedFastbootSerial = ""
        Write-Host "* Wi-Fi ADB target set to: $Serial (Fastboot cleared)" -ForegroundColor Cyan
    } else {
        $script:SelectedAdbSerial = $Serial
        $script:SelectedFastbootSerial = $Serial
        Write-Host "* Target set to: $Serial" -ForegroundColor Cyan
    }
}

function Invoke-CliRun {
    param(
        [string]$ToolType,
        [string]$Arguments
    )
    $finalArgs = Build-ToolArguments -ToolType $ToolType -Arguments $Arguments
    $failPattern = Get-KnownToolFailurePattern -ToolType $ToolType -Arguments $finalArgs
    Write-Host "* Susie used $ToolType $finalArgs!" -ForegroundColor Magenta
    $res = Invoke-ToolProcess -ExePath (Resolve-ToolExecutable -ToolType $ToolType) -Arguments $finalArgs -FailurePattern $failPattern
    if ([string]::IsNullOrWhiteSpace($res.Output)) {
        if ($res.Success) {
            Write-Host "* Done." -ForegroundColor DarkGray
        } else {
            Write-Host "* Command failed (exit code $($res.ExitCode))." -ForegroundColor Yellow
        }
    } else {
        $col = if ($res.Success) { "White" } else { "Yellow" }
        Write-Host $res.Output -ForegroundColor $col
    }
    return $res
}

function Invoke-CliDispatch {
    param(
        [string]$Cmd,
        [string[]]$CmdArgs
    )

    $remaining = New-Object System.Collections.Generic.List[string]
    $parsedCmd = $Cmd
    if ($parsedCmd -eq "-s" -and $CmdArgs.Count -ge 1) {
        $sVal = $CmdArgs[0]
        if ($sVal -match '^\d{1,3}(\.\d{1,3}){3}(:\d+)?$') {
            $script:SelectedAdbSerial = $sVal
            $script:SelectedFastbootSerial = ""
        } else {
            $script:SelectedAdbSerial = $sVal
            $script:SelectedFastbootSerial = $sVal
        }
        $parsedCmd = if ($CmdArgs.Count -ge 2) { $CmdArgs[1] } else { "" }
        for ($i = 2; $i -lt $CmdArgs.Count; $i++) { $remaining.Add($CmdArgs[$i]) }
    } else {
        $i = 0
        while ($i -lt $CmdArgs.Count) {
            if ($parsedCmd -ne "shell" -and $CmdArgs[$i] -eq "-s" -and ($i + 1) -lt $CmdArgs.Count) {
                $sVal = $CmdArgs[$i + 1]
                if ($sVal -match '^\d{1,3}(\.\d{1,3}){3}(:\d+)?$') {
                    $script:SelectedAdbSerial = $sVal
                    $script:SelectedFastbootSerial = ""
                } else {
                    $script:SelectedAdbSerial = $sVal
                    $script:SelectedFastbootSerial = $sVal
                }
                $i += 2
            } else {
                $remaining.Add($CmdArgs[$i])
                $i++
            }
        }
    }

    $argsList = @($remaining.ToArray())
    $c = if ($parsedCmd) { $parsedCmd.ToLowerInvariant() } else { "" }

    switch ($c) {
        { $_ -in @("help", "-h", "--help", "/?") } {
            Write-CliHelp
        }
        { $_ -in @("status", "scan") } {
            [void](Start-AdbDaemon)
            $conn = Get-ConnectionStatus
            $adbCol = if ($conn.AdbSeverity -eq "ok") { "Cyan" } elseif ($conn.AdbSeverity -eq "warn") { "Yellow" } else { "DarkGray" }
            Write-Host "* ADB: $($conn.AdbSummaryText)" -ForegroundColor $adbCol
            foreach ($d in $conn.AdbDevices) { Write-Host "  - $($d.Serial) [$($d.State)]" -ForegroundColor White }
            $fbCol = if ($conn.FastbootConnected) { "Yellow" } else { "DarkGray" }
            Write-Host "* Fastboot: $($conn.FastbootSummaryText)" -ForegroundColor $fbCol
            foreach ($d in $conn.FastbootDevices) { Write-Host "  - $($d.Serial) [$($d.State)]" -ForegroundColor White }
        }
        { $_ -in @("doctor", "restart-adb", "fix-adb") } {
            Write-Host "* Running ADB Doctor (restarting ADB server & scanning drivers)..." -ForegroundColor Cyan
            $doc = Invoke-AdbDoctor
            Write-Host $doc.Report -ForegroundColor White
        }
        "target" {
            if ($argsList.Count -eq 0 -or $argsList[0] -ieq "auto") {
                Set-CliTarget -Serial "auto"
            } elseif ($argsList[0].ToLowerInvariant() -in @("exit", "back", "cancel", "quit", "q", "0")) {
                Write-Host "* Kept current target." -ForegroundColor DarkGray
            } else {
                Set-CliTarget -Serial $argsList[0]
            }
        }
        "reboot" {
            $mode = if ($argsList.Count -gt 0) { $argsList[0].ToLowerInvariant() } else { "system" }
            switch ($mode) {
                { $_ -in @("sys", "system", "") } { [void](Invoke-CliRun "adb" "reboot") }
                "recovery" { [void](Invoke-CliRun "adb" "reboot recovery") }
                "bootloader" { [void](Invoke-CliRun "adb" "reboot bootloader") }
                "fastbootd" { [void](Invoke-CliRun "adb" "reboot fastboot") }
                { $_ -in @("fb", "fastboot") } { [void](Invoke-CliRun "fastboot" "reboot") }
                default { Write-Host "* Unknown reboot target: $mode" -ForegroundColor Yellow }
            }
        }
        "bl-status" {
            [void](Invoke-CliRun "fastboot" "getvar all")
        }
        "unlock" {
            if (Confirm-CliAction "Unlocking bootloader will ERASE ALL DATA on your device." -RequireYesWord) {
                [void](Invoke-CliRun "fastboot" "flashing unlock")
            } else {
                Write-Host "* Cancelled." -ForegroundColor DarkGray
            }
        }
        "lock" {
            if (Confirm-CliAction "Relocking bootloader may BRICK your device if modified firmware is installed." -RequireYesWord) {
                [void](Invoke-CliRun "fastboot" "flashing lock")
            } else {
                Write-Host "* Cancelled." -ForegroundColor DarkGray
            }
        }
        "slot" {
            $target = if ($argsList.Count -gt 0) { $argsList[0].ToLowerInvariant() } else { "get" }
            switch ($target) {
                "get" { [void](Invoke-CliRun "fastboot" "getvar current-slot") }
                "a" {
                    if (Confirm-CliAction "Switch active partition to SLOT A (Normal Route)?") {
                        [void](Invoke-CliRun "fastboot" "--set-active=a")
                    }
                }
                "b" {
                    if (Confirm-CliAction "Switch active partition to SLOT B (Weird Route)?") {
                        [void](Invoke-CliRun "fastboot" "--set-active=b")
                    }
                }
                default { Write-Host "* Usage: susie-adb slot [get|a|b]" -ForegroundColor Yellow }
            }
        }
        "install" {
            if ($argsList.Count -lt 1) {
                Write-Host "* Usage: susie-adb install <apk_path>" -ForegroundColor Yellow
                return
            }
            $apk = ($argsList -join " ").Trim().Trim('"')
            if (-not (Test-Path $apk)) {
                Write-Host "* File not found: $apk" -ForegroundColor Red
                return
            }
            [void](Invoke-CliRun "adb" ("install -r " + (Format-QuotedPath -Path $apk)))
        }
        "sideload" {
            if ($argsList.Count -lt 1) {
                Write-Host "* Usage: susie-adb sideload <zip_path>" -ForegroundColor Yellow
                return
            }
            $zip = ($argsList -join " ").Trim().Trim('"')
            if (-not (Test-Path $zip)) {
                Write-Host "* File not found: $zip" -ForegroundColor Red
                return
            }
            [void](Invoke-CliRun "adb" ("sideload " + (Format-QuotedPath -Path $zip)))
        }
        "flash" {
            if ($argsList.Count -lt 2) {
                Write-Host "* Usage: susie-adb flash <partition> <img_path>" -ForegroundColor Yellow
                return
            }
            $part = $argsList[0].Trim()
            $img = (($argsList | Select-Object -Skip 1) -join " ").Trim().Trim('"')
            if (-not (Test-Path $img)) {
                Write-Host "* File not found: $img" -ForegroundColor Red
                return
            }
            $imgName = [System.IO.Path]::GetFileName($img)
            if (Confirm-CliAction "Flash $imgName to [$part] partition?") {
                [void](Invoke-CliRun "fastboot" ("flash $part " + (Format-QuotedPath -Path $img)))
            } else {
                Write-Host "* Cancelled." -ForegroundColor DarkGray
            }
        }
        "push" {
            if ($argsList.Count -lt 1) {
                Write-Host "* Usage: susie-adb push <local_path> [remote_dir]" -ForegroundColor Yellow
                return
            }
            $localFile = $argsList[0].Trim().Trim('"')
            $remoteDir = if ($argsList.Count -ge 2) { $argsList[1] } else { "/sdcard/Download/" }
            $res = Invoke-PushFile -LocalPath $localFile -RemoteDir $remoteDir
            $col = if ($res.Success) { "White" } else { "Yellow" }
            Write-Host $res.Output -ForegroundColor $col
        }
        "pull" {
            if ($argsList.Count -lt 1) {
                Write-Host "* Usage: susie-adb pull <remote_path> [local_dir]" -ForegroundColor Yellow
                return
            }
            $remoteFile = $argsList[0]
            $localDir = if ($argsList.Count -ge 2) { $argsList[1].Trim().Trim('"') } else { "" }
            $res = Invoke-PullFile -RemotePath $remoteFile -LocalDir $localDir
            $col = if ($res.Success) { "White" } else { "Yellow" }
            Write-Host $res.Output -ForegroundColor $col
        }
        "tcpip" {
            $port = if ($argsList.Count -gt 0) { $argsList[0].Trim() } else { "5555" }
            if ($port -notmatch '^\d+$' -or [int]$port -lt 1 -or [int]$port -gt 65535) {
                Write-Host "* Invalid port: $port (expected 1-65535)." -ForegroundColor Yellow
                return
            }
            [void](Invoke-CliRun "adb" "tcpip $port")
        }
        "wifi-ip" {
            $res = Get-WifiIpFromDevice
            if ($res.Success) {
                Write-Host "* Wi-Fi ADB Address: $($res.Address)" -ForegroundColor Yellow
            } else {
                Write-Host "* Could not detect Wi-Fi IP. Check ADB connection." -ForegroundColor Yellow
            }
        }
        "wifi-connect" {
            if ($argsList.Count -lt 1) {
                Write-Host "* Usage: susie-adb wifi-connect <ip:port>" -ForegroundColor Yellow
                return
            }
            [void](Invoke-CliRun "adb" "connect $($argsList[0])")
        }
        "wifi-disconnect" {
            $target = if ($argsList.Count -gt 0) { $argsList[0].Trim() } else { "" }
            $argStr = if ([string]::IsNullOrWhiteSpace($target)) { "disconnect" } else { "disconnect $target" }
            [void](Invoke-CliRun "adb" $argStr)
        }
        "shell" {
            if ($argsList.Count -lt 1) {
                Write-Host "* Usage: susie-adb shell <command>" -ForegroundColor Yellow
                return
            }
            [void](Invoke-CliRun "adb" ("shell " + ($argsList -join " ")))
        }
        "battery" {
            $res = Get-BatterySummary
            $col = if ($res.Success) { "Yellow" } else { "Red" }
            Write-Host "* $($res.Summary)" -ForegroundColor $col
        }
        "info" {
            $res = Get-DeviceSummary
            $col = if ($res.Success) { "Cyan" } else { "Red" }
            Write-Host $res.Summary -ForegroundColor $col
        }
        "display" {
            $res = Get-DisplayMetrics
            $col = if ($res.Success) { "Cyan" } else { "Red" }
            Write-Host $res.Summary -ForegroundColor $col
        }
        "dpi" {
            if ($argsList.Count -lt 1) {
                Write-Host "* Usage: susie-adb dpi <value|reset>" -ForegroundColor Yellow
                return
            }
            $val = $argsList[0].Trim()
            if ($val -ieq "reset") {
                [void](Invoke-CliRun "adb" "shell wm density reset")
            } elseif ($val -match "^\d+$") {
                [void](Invoke-CliRun "adb" "shell wm density $val")
            } else {
                Write-Host "* Invalid DPI value: $val" -ForegroundColor Yellow
            }
        }
        "resolution" {
            if ($argsList.Count -lt 1) {
                Write-Host "* Usage: susie-adb resolution <WxH|reset>" -ForegroundColor Yellow
                return
            }
            $val = $argsList[0].Trim()
            if ($val -ieq "reset") {
                [void](Invoke-CliRun "adb" "shell wm size reset")
            } elseif ($val -match "^\d+x\d+$") {
                [void](Invoke-CliRun "adb" "shell wm size $val")
            } else {
                Write-Host "* Invalid resolution format (use WxH, e.g. 1080x2400): $val" -ForegroundColor Yellow
            }
        }
        "screencap" {
            $outDir = if ($argsList.Count -gt 0) { ($argsList -join " ").Trim().Trim('"') } else { "" }
            $res = Invoke-ScreenCapture -OutputDir $outDir
            $col = if ($res.Success) { "Yellow" } else { "Red" }
            Write-Host "* $($res.Message)" -ForegroundColor $col
        }
        "logcat" {
            $outDir = if ($argsList.Count -gt 0) { ($argsList -join " ").Trim().Trim('"') } else { "" }
            $res = Invoke-LogcatDump -OutputDir $outDir
            $col = if ($res.Success) { "Yellow" } else { "Red" }
            Write-Host "* $($res.Message)" -ForegroundColor $col
        }
        "install-scrcpy" {
            Write-Host "* Downloading latest official scrcpy from GitHub..." -ForegroundColor Cyan
            $inst = Install-ScrcpyPackage
            $col = if ($inst.Success) { "Green" } else { "Red" }
            Write-Host "* $($inst.Message)" -ForegroundColor $col
        }
        "mirror" {
            $scrcpyExe = Resolve-ScrcpyPath
            if ([string]::IsNullOrWhiteSpace($scrcpyExe)) {
                $ans = (Read-Host "* scrcpy.exe not found. Download latest official scrcpy now? (Y/n)").Trim()
                if ($ans -notmatch "^[nN]") {
                    Write-Host "* Downloading scrcpy..." -ForegroundColor Cyan
                    $inst = Install-ScrcpyPackage
                    if (-not $inst.Success) {
                        Write-Host "* $($inst.Message)" -ForegroundColor Red
                        return
                    }
                    Write-Host "* $($inst.Message)" -ForegroundColor Green
                } else {
                    Write-Host "* Mirror cancelled (scrcpy.exe required)." -ForegroundColor Yellow
                    return
                }
            }
            $res = Start-PhoneMirror
            $col = if ($res.Success) { "Cyan" } else { "Yellow" }
            Write-Host "* $($res.Message)" -ForegroundColor $col
        }
        "apps" {
            $filter = if ($argsList.Count -gt 0) { $argsList -join " " } else { "" }
            $res = Get-SystemAppList -FilterText $filter
            if (-not $res.Success) {
                Write-Host "* Failed to list system apps." -ForegroundColor Yellow
                return
            }
            if ($res.Packages.Count -eq 0) {
                Write-Host "* No system apps matched filter." -ForegroundColor Yellow
                return
            }
            Write-Host "* Found $($res.Packages.Count) system apps:" -ForegroundColor Cyan
            foreach ($p in $res.Packages) { Write-Host "  $p" -ForegroundColor White }
        }
        "disable-app" {
            if ($argsList.Count -lt 1) {
                Write-Host "* Usage: susie-adb disable-app <package>" -ForegroundColor Yellow
                return
            }
            $pkg = $argsList[0]
            if (Confirm-CliAction "Disable system app [$pkg] for user 0?") {
                [void](Invoke-CliRun "adb" "shell pm disable-user --user 0 $pkg")
            }
        }
        "enable-app" {
            if ($argsList.Count -lt 1) {
                Write-Host "* Usage: susie-adb enable-app <package>" -ForegroundColor Yellow
                return
            }
            [void](Invoke-CliRun "adb" "shell pm enable $($argsList[0])")
        }
        "uninstall-app" {
            if ($argsList.Count -lt 1) {
                Write-Host "* Usage: susie-adb uninstall-app <package>" -ForegroundColor Yellow
                return
            }
            $pkg = $argsList[0]
            if (Confirm-CliAction "Uninstall [$pkg] for user 0 (keep data)?") {
                [void](Invoke-CliRun "adb" "shell pm uninstall -k --user 0 $pkg")
            }
        }
        "clear-app" {
            if ($argsList.Count -lt 1) {
                Write-Host "* Usage: susie-adb clear-app <package>" -ForegroundColor Yellow
                return
            }
            $pkg = $argsList[0]
            if (Confirm-CliAction "Clear all app data and cache for [$pkg]?") {
                [void](Invoke-CliRun "adb" "shell pm clear $pkg")
            }
        }
        "stop-app" {
            if ($argsList.Count -lt 1) {
                Write-Host "* Usage: susie-adb stop-app <package>" -ForegroundColor Yellow
                return
            }
            [void](Invoke-CliRun "adb" "shell am force-stop $($argsList[0])")
        }
        "update" {
            Write-Host "* Checking GitHub for latest scripts..." -ForegroundColor Cyan
            $res = Invoke-SelfUpdate
            $col = if ($res.Success) { "Green" } else { "Red" }
            Write-Host "* $($res.Message)" -ForegroundColor $col
        }
        "uninstall" {
            if (Confirm-CliAction "Remove ADB & Fastboot AIO Tool shortcuts, PATH entry, and installed files." -RequireYesWord) {
                $res = Invoke-UninstallTool
                Write-Host "* $($res.Message)" -ForegroundColor Yellow
                return $true
            } else {
                Write-Host "* Cancelled." -ForegroundColor DarkGray
                return $false
            }
        }
        default {
            Write-Host "* Unknown command: $parsedCmd" -ForegroundColor Yellow
            Write-Host "* Run 'susie-adb help' to see available commands." -ForegroundColor DarkGray
        }
    }
}

function Start-CliMenu {
    $hasGui = Test-Path (Join-Path $PSScriptRoot "gui.ps1")
    [void](Start-AdbDaemon)
    while ($true) {
        Write-CliBanner
        Write-Host "  [1]  Scan, Diagnose & Select Target Device" -ForegroundColor Cyan
        Write-Host "  [2]  Reboot (System / Recovery / Bootloader / Fastbootd / FB)" -ForegroundColor Yellow
        Write-Host "  [3]  Bootloader & Slots (Status / Unlock / Lock / Slot A-B)" -ForegroundColor Magenta
        Write-Host "  [4]  Install APK" -ForegroundColor White
        Write-Host "  [5]  ADB Sideload ZIP" -ForegroundColor White
        Write-Host "  [6]  Flash IMG to Partition" -ForegroundColor White
        Write-Host "  [7]  File Transfer (Push / Pull)" -ForegroundColor White
        Write-Host "  [8]  Wireless ADB (TCP/IP 5555 / Get IP / Connect / Disconnect)" -ForegroundColor White
        Write-Host "  [9]  Run ADB Shell Command" -ForegroundColor White
        Write-Host "  [10] Device Info, Battery & Display (DPI / Resolution)" -ForegroundColor Cyan
        Write-Host "  [11] Screen Capture, Logcat & Mirror" -ForegroundColor Cyan
        Write-Host "  [12] System Apps (List / Disable / Enable / Uninstall / Clear / Stop)" -ForegroundColor White
        Write-Host "  [U]  Update Tool from GitHub" -ForegroundColor DarkCyan
        Write-Host "  [X]  Uninstall Tool" -ForegroundColor DarkRed
        if ($hasGui) {
            Write-Host "  [G]  Switch to DELTARUNE GUI" -ForegroundColor Green
        }
        Write-Host "  [0]  MERCY (Exit)" -ForegroundColor DarkGray
        Write-Host ""

        $sel = (Read-Host "* Select ACT").Trim()
        switch ($sel.ToUpperInvariant()) {
            "1" {
                $conn = Get-ConnectionStatus
                $adbCol = if ($conn.AdbSeverity -eq "ok") { "Cyan" } elseif ($conn.AdbSeverity -eq "warn") { "Yellow" } else { "DarkGray" }
                Write-Host "* ADB: $($conn.AdbSummaryText)" -ForegroundColor $adbCol
                $allTargets = New-Object System.Collections.Generic.List[object]
                $idx = 1
                foreach ($d in $conn.AdbDevices) {
                    Write-Host "  [$idx] [ADB] $($d.Serial) ($($d.State))" -ForegroundColor White
                    $allTargets.Add([PSCustomObject]@{ Type = "adb"; Serial = $d.Serial })
                    $idx++
                }
                $fbCol = if ($conn.FastbootConnected) { "Yellow" } else { "DarkGray" }
                Write-Host "* Fastboot: $($conn.FastbootSummaryText)" -ForegroundColor $fbCol
                foreach ($d in $conn.FastbootDevices) {
                    Write-Host "  [$idx] [FB] $($d.Serial) ($($d.State))" -ForegroundColor White
                    $allTargets.Add([PSCustomObject]@{ Type = "fb"; Serial = $d.Serial })
                    $idx++
                }
                if ($allTargets.Count -gt 0) {
                    $serialIn = (Read-Host "Pick number, enter serial, 'auto' to reset, 'fix' for ADB Doctor, or Enter").Trim()
                    if (-not [string]::IsNullOrWhiteSpace($serialIn)) {
                        if ($serialIn -ieq "fix") {
                            Invoke-CliDispatch "doctor" @()
                        } elseif ($serialIn -match "^\d+$" -and [int]$serialIn -ge 1 -and [int]$serialIn -le $allTargets.Count) {
                            $chosen = $allTargets[[int]$serialIn - 1]
                            Set-CliTarget -Serial $chosen.Serial -Type $chosen.Type
                        } else {
                            Invoke-CliDispatch "target" @($serialIn)
                        }
                    }
                } else {
                    $fixAns = (Read-Host "No devices found. Run ADB Doctor (restart server & check drivers)? (Y/n)").Trim()
                    if ($fixAns -notmatch "^[nN]") {
                        Invoke-CliDispatch "doctor" @()
                    }
                }
            }
            "2" {
                Write-Host "  [1] System  [2] Recovery  [3] Bootloader  [4] Fastbootd  [5] Fastboot Reboot" -ForegroundColor Yellow
                $r = (Read-Host "Target").Trim()
                switch ($r) {
                    "1" { Invoke-CliDispatch "reboot" @("system") }
                    "2" { Invoke-CliDispatch "reboot" @("recovery") }
                    "3" { Invoke-CliDispatch "reboot" @("bootloader") }
                    "4" { Invoke-CliDispatch "reboot" @("fastbootd") }
                    "5" { Invoke-CliDispatch "reboot" @("fb") }
                }
            }
            "3" {
                Write-Host "  [1] BL Status  [2] Unlock  [3] Relock  [4] Check Slot  [5] Slot A  [6] Slot B" -ForegroundColor Magenta
                $b = (Read-Host "Action").Trim()
                switch ($b) {
                    "1" { Invoke-CliDispatch "bl-status" @() }
                    "2" { Invoke-CliDispatch "unlock" @() }
                    "3" { Invoke-CliDispatch "lock" @() }
                    "4" { Invoke-CliDispatch "slot" @("get") }
                    "5" { Invoke-CliDispatch "slot" @("a") }
                    "6" { Invoke-CliDispatch "slot" @("b") }
                }
            }
            "4" {
                $path = Read-Host "APK file path"
                if (-not [string]::IsNullOrWhiteSpace($path)) { Invoke-CliDispatch "install" @($path) }
            }
            "5" {
                $path = Read-Host "ZIP file path"
                if (-not [string]::IsNullOrWhiteSpace($path)) { Invoke-CliDispatch "sideload" @($path) }
            }
            "6" {
                Write-Host "  Common partitions: recovery, boot, init_boot, vbmeta, vendor_boot, system, super" -ForegroundColor DarkGray
                $part = (Read-Host "Partition name").Trim()
                $path = Read-Host "IMG file path"
                if (-not [string]::IsNullOrWhiteSpace($part) -and -not [string]::IsNullOrWhiteSpace($path)) {
                    Invoke-CliDispatch "flash" @($part, $path)
                }
            }
            "7" {
                Write-Host "  [1] Push file to device  [2] Pull file from device" -ForegroundColor White
                $t = (Read-Host "Action").Trim()
                if ($t -eq "1") {
                    $lp = Read-Host "Local file path"
                    $rd = (Read-Host "Remote folder (default /sdcard/Download/)").Trim()
                    if (-not [string]::IsNullOrWhiteSpace($lp)) {
                        if ([string]::IsNullOrWhiteSpace($rd)) { Invoke-CliDispatch "push" @($lp) }
                        else { Invoke-CliDispatch "push" @($lp, $rd) }
                    }
                } elseif ($t -eq "2") {
                    $rp = (Read-Host "Remote file path (e.g. /sdcard/Download/test.txt)").Trim()
                    if (-not [string]::IsNullOrWhiteSpace($rp)) { Invoke-CliDispatch "pull" @($rp) }
                }
            }
            "8" {
                Write-Host "  [1] Enable TCP/IP 5555  [2] Get Wi-Fi IP  [3] Connect  [4] Disconnect" -ForegroundColor Yellow
                $w = (Read-Host "Action").Trim()
                switch ($w) {
                    "1" { Invoke-CliDispatch "tcpip" @("5555") }
                    "2" { Invoke-CliDispatch "wifi-ip" @() }
                    "3" {
                        $ip = (Read-Host "Enter IP:Port (e.g. 192.168.1.10:5555)").Trim()
                        if (-not [string]::IsNullOrWhiteSpace($ip)) { Invoke-CliDispatch "wifi-connect" @($ip) }
                    }
                    "4" {
                        $ip = (Read-Host "Enter IP:Port (blank for all)").Trim()
                        if ([string]::IsNullOrWhiteSpace($ip)) { Invoke-CliDispatch "wifi-disconnect" @() }
                        else { Invoke-CliDispatch "wifi-disconnect" @($ip) }
                    }
                }
            }
            "9" {
                $shellCmd = (Read-Host "adb shell").Trim()
                if (-not [string]::IsNullOrWhiteSpace($shellCmd)) { Invoke-CliDispatch "shell" @($shellCmd) }
            }
            "10" {
                Write-Host "  [1] Device & Battery  [2] Show Display  [3] Set DPI  [4] Set Resolution" -ForegroundColor Cyan
                $d = (Read-Host "Action").Trim()
                switch ($d) {
                    "1" {
                        Invoke-CliDispatch "info" @()
                        Invoke-CliDispatch "battery" @()
                    }
                    "2" { Invoke-CliDispatch "display" @() }
                    "3" {
                        $v = (Read-Host "Enter DPI (e.g. 420 or 'reset')").Trim()
                        if (-not [string]::IsNullOrWhiteSpace($v)) { Invoke-CliDispatch "dpi" @($v) }
                    }
                    "4" {
                        $v = (Read-Host "Enter WxH (e.g. 1080x2400 or 'reset')").Trim()
                        if (-not [string]::IsNullOrWhiteSpace($v)) { Invoke-CliDispatch "resolution" @($v) }
                    }
                }
            }
            "11" {
                Write-Host "  [1] Screen Capture  [2] Dump Logcat  [3] Launch Mirror (scrcpy)" -ForegroundColor Cyan
                $m = (Read-Host "Action").Trim()
                if ($m -eq "1") { Invoke-CliDispatch "screencap" @() }
                elseif ($m -eq "2") { Invoke-CliDispatch "logcat" @() }
                elseif ($m -eq "3") { Invoke-CliDispatch "mirror" @() }
            }
            "12" {
                Write-Host "  [1] List  [2] Disable  [3] Enable  [4] Uninstall U0  [5] Clear Data  [6] Force Stop" -ForegroundColor White
                $a = (Read-Host "Action").Trim()
                if ($a -eq "1") {
                    $flt = (Read-Host "Filter keyword (blank for all)").Trim()
                    Invoke-CliDispatch "apps" @($flt)
                } elseif ($a -in @("2", "3", "4", "5", "6")) {
                    $pkg = (Read-Host "Package name").Trim()
                    if (-not [string]::IsNullOrWhiteSpace($pkg)) {
                        switch ($a) {
                            "2" { Invoke-CliDispatch "disable-app" @($pkg) }
                            "3" { Invoke-CliDispatch "enable-app" @($pkg) }
                            "4" { Invoke-CliDispatch "uninstall-app" @($pkg) }
                            "5" { Invoke-CliDispatch "clear-app" @($pkg) }
                            "6" { Invoke-CliDispatch "stop-app" @($pkg) }
                        }
                    }
                }
            }
            "U" {
                Invoke-CliDispatch "update" @()
            }
            "X" {
                $didUninstall = Invoke-CliDispatch "uninstall" @()
                if ($didUninstall -eq $true) { return }
            }
            "G" {
                if ($hasGui) {
                    & (Join-Path $PSScriptRoot "gui.ps1")
                    [void](Start-AdbDaemon)
                }
            }
            "0" {
                Write-Host "* You spared the terminal." -ForegroundColor Yellow
                return
            }
            default {
                Write-Host "* Invalid selection." -ForegroundColor Yellow
            }
        }

        if ($sel.ToUpperInvariant() -ne "G") {
            Write-Host ""
            [void](Read-Host "Press Enter to continue")
        }
    }
}

if ([string]::IsNullOrWhiteSpace($Command) -or ($Command -ieq "cli")) {
    Start-CliMenu
} else {
    [void](Invoke-CliDispatch -Cmd $Command -CmdArgs $ExtraArgs)
}