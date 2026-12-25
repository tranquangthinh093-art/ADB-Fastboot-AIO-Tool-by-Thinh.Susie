param(
    [string]$Command = "",
    [string[]]$ExtraArgs = @()
)

. (Join-Path $PSScriptRoot "core.ps1")

function Write-CliBanner {
    $conn = Get-ConnectionStatus
    $adbText = if ($conn.AdbConnected) { "Connected ($($conn.AdbDevices.Count))" } else { "Not connected" }
    $fbText = if ($conn.FastbootConnected) { "Connected ($($conn.FastbootDevices.Count))" } else { "Not connected" }
    $adbColor = if ($conn.AdbConnected) { "Cyan" } else { "DarkGray" }
    $fbColor = if ($conn.FastbootConnected) { "Yellow" } else { "DarkGray" }

    Write-Host ""
    Write-Host "=========================================================" -ForegroundColor Magenta
    Write-Host "  DELTARUNE // ADB & Fastboot AIO CLI - Thinh.Susie" -ForegroundColor White
    Write-Host "=========================================================" -ForegroundColor Magenta
    Write-Host "  Dir: $script:CurrentDir" -ForegroundColor DarkGray
    Write-Host -NoNewline "  ADB: "
    Write-Host -NoNewline $adbText -ForegroundColor $adbColor
    Write-Host -NoNewline "  |  Fastboot: "
    Write-Host $fbText -ForegroundColor $fbColor
    Write-Host "---------------------------------------------------------" -ForegroundColor Magenta
}

function Write-CliHelp {
    Write-CliBanner
    Write-Host "Usage: susie-adb <command> [args]" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Commands:" -ForegroundColor White
    Write-Host "  gui                           Launch DELTARUNE GUI"
    Write-Host "  cli                           Launch interactive CLI menu"
    Write-Host "  status                        Scan ADB and Fastboot devices"
    Write-Host "  reboot [mode]                 system | recovery | bootloader | fastbootd | fb"
    Write-Host "  bl-status                     Run fastboot getvar all"
    Write-Host "  unlock                        Unlock bootloader (erases all data)"
    Write-Host "  lock                          Relock bootloader"
    Write-Host "  slot [get|a|b]                Check or switch A/B slot"
    Write-Host "  install <apk_path>            Install or update APK"
    Write-Host "  sideload <zip_path>           ADB sideload ZIP package"
    Write-Host "  flash <partition> <img_path>  Flash IMG file to partition"
    Write-Host "  tcpip [port]                  Enable ADB over TCP/IP (default: 5555)"
    Write-Host "  wifi-ip                       Read device Wi-Fi IP"
    Write-Host "  wifi-connect <ip:port>        Connect Wireless ADB"
    Write-Host "  wifi-disconnect [ip:port]     Disconnect Wireless ADB"
    Write-Host "  shell <cmd...>                Run ADB shell command"
    Write-Host "  battery                       Show battery status"
    Write-Host "  info                          Show device properties"
    Write-Host "  screencap [output_dir]        Save device screenshot"
    Write-Host "  mirror                        Start scrcpy screen mirror"
    Write-Host "  apps [filter]                 List system packages"
    Write-Host "  disable-app <package>         Disable system app for user 0"
    Write-Host "  enable-app <package>          Enable system app"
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

function Invoke-CliRun {
    param(
        [string]$ToolType,
        [string]$Arguments
    )
    $exe = Resolve-ToolExecutable -ToolType $ToolType
    Write-Host "* Susie used $ToolType $Arguments!" -ForegroundColor Magenta
    $res = Invoke-ToolProcess -ExePath $exe -Arguments $Arguments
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
    $c = if ($Cmd) { $Cmd.ToLowerInvariant() } else { "" }
    switch ($c) {
        { $_ -in @("help", "-h", "--help", "/?") } {
            Write-CliHelp
        }
        { $_ -in @("status", "scan") } {
            $conn = Get-ConnectionStatus
            Write-Host ("* ADB: " + $(if ($conn.AdbConnected) { "Connected" } else { "Not connected" })) -ForegroundColor Cyan
            foreach ($d in $conn.AdbDevices) { Write-Host "  - $d" -ForegroundColor White }
            Write-Host ("* Fastboot: " + $(if ($conn.FastbootConnected) { "Connected" } else { "Not connected" })) -ForegroundColor Yellow
            foreach ($d in $conn.FastbootDevices) { Write-Host "  - $d" -ForegroundColor White }
        }
        "reboot" {
            $mode = if ($CmdArgs.Count -gt 0) { $CmdArgs[0].ToLowerInvariant() } else { "system" }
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
            $target = if ($CmdArgs.Count -gt 0) { $CmdArgs[0].ToLowerInvariant() } else { "get" }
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
            if ($CmdArgs.Count -lt 1) {
                Write-Host "* Usage: susie-adb install <apk_path>" -ForegroundColor Yellow
                return
            }
            $apk = ($CmdArgs -join " ").Trim('"')
            if (-not (Test-Path $apk)) {
                Write-Host "* File not found: $apk" -ForegroundColor Red
                return
            }
            [void](Invoke-CliRun "adb" ('install -r "' + $apk + '"'))
        }
        "sideload" {
            if ($CmdArgs.Count -lt 1) {
                Write-Host "* Usage: susie-adb sideload <zip_path>" -ForegroundColor Yellow
                return
            }
            $zip = ($CmdArgs -join " ").Trim('"')
            if (-not (Test-Path $zip)) {
                Write-Host "* File not found: $zip" -ForegroundColor Red
                return
            }
            [void](Invoke-CliRun "adb" ('sideload "' + $zip + '"'))
        }
        "flash" {
            if ($CmdArgs.Count -lt 2) {
                Write-Host "* Usage: susie-adb flash <partition> <img_path>" -ForegroundColor Yellow
                return
            }
            $part = $CmdArgs[0]
            $img = (($CmdArgs | Select-Object -Skip 1) -join " ").Trim('"')
            if (-not (Test-Path $img)) {
                Write-Host "* File not found: $img" -ForegroundColor Red
                return
            }
            $imgName = [System.IO.Path]::GetFileName($img)
            if (Confirm-CliAction "Flash $imgName to [$part] partition?") {
                [void](Invoke-CliRun "fastboot" ('flash ' + $part + ' "' + $img + '"'))
            } else {
                Write-Host "* Cancelled." -ForegroundColor DarkGray
            }
        }
        "tcpip" {
            $port = if ($CmdArgs.Count -gt 0) { $CmdArgs[0] } else { "5555" }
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
            if ($CmdArgs.Count -lt 1) {
                Write-Host "* Usage: susie-adb wifi-connect <ip:port>" -ForegroundColor Yellow
                return
            }
            [void](Invoke-CliRun "adb" "connect $($CmdArgs[0])")
        }
        "wifi-disconnect" {
            $target = if ($CmdArgs.Count -gt 0) { $CmdArgs[0] } else { "" }
            $argStr = if ([string]::IsNullOrWhiteSpace($target)) { "disconnect" } else { "disconnect $target" }
            [void](Invoke-CliRun "adb" $argStr)
        }
        "shell" {
            if ($CmdArgs.Count -lt 1) {
                Write-Host "* Usage: susie-adb shell <command>" -ForegroundColor Yellow
                return
            }
            [void](Invoke-CliRun "adb" ("shell " + ($CmdArgs -join " ")))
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
        "screencap" {
            $outDir = if ($CmdArgs.Count -gt 0) { ($CmdArgs -join " ").Trim('"') } else { "" }
            $res = Invoke-ScreenCapture -OutputDir $outDir
            $col = if ($res.Success) { "Yellow" } else { "Red" }
            Write-Host "* $($res.Message)" -ForegroundColor $col
        }
        "mirror" {
            $res = Start-PhoneMirror
            $col = if ($res.Success) { "Cyan" } else { "Yellow" }
            Write-Host "* $($res.Message)" -ForegroundColor $col
        }
        "apps" {
            $filter = if ($CmdArgs.Count -gt 0) { $CmdArgs -join " " } else { "" }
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
            if ($CmdArgs.Count -lt 1) {
                Write-Host "* Usage: susie-adb disable-app <package>" -ForegroundColor Yellow
                return
            }
            $pkg = $CmdArgs[0]
            if (Confirm-CliAction "Disable system app [$pkg] for user 0?") {
                [void](Invoke-CliRun "adb" "shell pm disable-user --user 0 $pkg")
            }
        }
        "enable-app" {
            if ($CmdArgs.Count -lt 1) {
                Write-Host "* Usage: susie-adb enable-app <package>" -ForegroundColor Yellow
                return
            }
            [void](Invoke-CliRun "adb" "shell pm enable $($CmdArgs[0])")
        }
        default {
            Write-Host "* Unknown command: $Cmd" -ForegroundColor Yellow
            Write-Host "* Run 'susie-adb help' to see available commands." -ForegroundColor DarkGray
        }
    }
}

function Start-CliMenu {
    $hasGui = Test-Path (Join-Path $PSScriptRoot "gui.ps1")
    while ($true) {
        Write-CliBanner
        Write-Host "  [1]  Scan ADB & Fastboot" -ForegroundColor Cyan
        Write-Host "  [2]  Reboot (System / Recovery / Bootloader / Fastbootd / FB)" -ForegroundColor Yellow
        Write-Host "  [3]  Bootloader & Slots (Status / Unlock / Lock / Slot A-B)" -ForegroundColor Magenta
        Write-Host "  [4]  Install APK" -ForegroundColor White
        Write-Host "  [5]  ADB Sideload ZIP" -ForegroundColor White
        Write-Host "  [6]  Flash IMG to Partition" -ForegroundColor White
        Write-Host "  [7]  Wireless ADB (TCP/IP 5555 / Get IP / Connect / Disconnect)" -ForegroundColor White
        Write-Host "  [8]  Run ADB Shell Command" -ForegroundColor White
        Write-Host "  [9]  Device Info & Battery" -ForegroundColor Cyan
        Write-Host "  [10] Screen Capture & Mirror" -ForegroundColor Cyan
        Write-Host "  [11] System Apps (List / Disable / Enable)" -ForegroundColor White
        if ($hasGui) {
            Write-Host "  [G]  Switch to DELTARUNE GUI" -ForegroundColor Green
        }
        Write-Host "  [0]  MERCY (Exit)" -ForegroundColor DarkGray
        Write-Host ""

        $sel = (Read-Host "* Select ACT").Trim()
        switch ($sel.ToUpperInvariant()) {
            "1" {
                Invoke-CliDispatch "status" @()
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
            "8" {
                $shellCmd = (Read-Host "adb shell").Trim()
                if (-not [string]::IsNullOrWhiteSpace($shellCmd)) { Invoke-CliDispatch "shell" @($shellCmd) }
            }
            "9" {
                Invoke-CliDispatch "info" @()
                Invoke-CliDispatch "battery" @()
            }
            "10" {
                Write-Host "  [1] Screen Capture  [2] Launch Mirror (scrcpy)" -ForegroundColor Cyan
                $m = (Read-Host "Action").Trim()
                if ($m -eq "1") { Invoke-CliDispatch "screencap" @() }
                elseif ($m -eq "2") { Invoke-CliDispatch "mirror" @() }
            }
            "11" {
                Write-Host "  [1] List System Apps  [2] Disable App  [3] Enable App" -ForegroundColor White
                $a = (Read-Host "Action").Trim()
                switch ($a) {
                    "1" {
                        $flt = (Read-Host "Filter keyword (blank for all)").Trim()
                        Invoke-CliDispatch "apps" @($flt)
                    }
                    "2" {
                        $pkg = (Read-Host "Package name").Trim()
                        if (-not [string]::IsNullOrWhiteSpace($pkg)) { Invoke-CliDispatch "disable-app" @($pkg) }
                    }
                    "3" {
                        $pkg = (Read-Host "Package name").Trim()
                        if (-not [string]::IsNullOrWhiteSpace($pkg)) { Invoke-CliDispatch "enable-app" @($pkg) }
                    }
                }
            }
            "G" {
                if ($hasGui) {
                    & (Join-Path $PSScriptRoot "gui.ps1")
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
    Invoke-CliDispatch -Cmd $Command -CmdArgs $ExtraArgs
}
