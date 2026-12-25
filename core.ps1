$script:ToolHomeDir = $PSScriptRoot
$script:RepoRawUrl = "https://raw.githubusercontent.com/tranquangthinh093-art/ADB-Fastboot-AIO-Tool-by-Thinh.Susie/main"
$script:ExePathSelf = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName

$rawCandidates = New-Object System.Collections.Generic.List[string]
if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) { $rawCandidates.Add($PSScriptRoot) }
$locPath = (Get-Location).Path
if (-not [string]::IsNullOrWhiteSpace($locPath)) { $rawCandidates.Add($locPath) }
if (-not [string]::IsNullOrWhiteSpace($script:ExePathSelf)) {
    $exeDir = Split-Path -Parent $script:ExePathSelf
    if (-not [string]::IsNullOrWhiteSpace($exeDir)) { $rawCandidates.Add($exeDir) }
}
if (-not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
    $rawCandidates.Add((Join-Path $env:LOCALAPPDATA "ThinhSusieADB"))
}
$docsDir = [Environment]::GetFolderPath("MyDocuments")
if (-not [string]::IsNullOrWhiteSpace($docsDir)) {
    $rawCandidates.Add((Join-Path $docsDir "Adb and Fastboot AIO by Thinh.Susie"))
}

$script:CandidateDirs = @($rawCandidates | Select-Object -Unique)
$script:CurrentDir = ($script:CandidateDirs | Where-Object { Test-Path (Join-Path $_ "adb.exe") } | Select-Object -First 1)
if (-not $script:CurrentDir) {
    $script:CurrentDir = if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) { $PSScriptRoot } else { $locPath }
}

$script:AdbPath = Join-Path $script:CurrentDir "adb.exe"
if (-not (Test-Path $script:AdbPath)) {
    $adbCmd = Get-Command "adb.exe" -ErrorAction SilentlyContinue
    if ($adbCmd) { $script:AdbPath = $adbCmd.Source }
}

$script:FastbootPath = Join-Path $script:CurrentDir "fastboot.exe"
if (-not (Test-Path $script:FastbootPath)) {
    $fbCmd = Get-Command "fastboot.exe" -ErrorAction SilentlyContinue
    if ($fbCmd) { $script:FastbootPath = $fbCmd.Source }
}

$script:ScrcpyLocal = Join-Path $script:CurrentDir "scrcpy.exe"
if (-not (Get-Variable -Name CachedPowerShellHost -Scope Script -ErrorAction SilentlyContinue)) { $script:CachedPowerShellHost = $null }
if (-not (Get-Variable -Name SelectedAdbSerial -Scope Script -ErrorAction SilentlyContinue)) { $script:SelectedAdbSerial = "" }
if (-not (Get-Variable -Name SelectedFastbootSerial -Scope Script -ErrorAction SilentlyContinue)) { $script:SelectedFastbootSerial = "" }

function Resolve-PowerShellHost {
    if ($script:CachedPowerShellHost) { return $script:CachedPowerShellHost }
    if ($PSVersionTable.PSVersion.Major -ge 7 -and -not [string]::IsNullOrWhiteSpace($script:ExePathSelf) -and (Test-Path $script:ExePathSelf)) {
        $script:CachedPowerShellHost = $script:ExePathSelf
        return $script:CachedPowerShellHost
    }

    $candidates = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($env:ProgramFiles)) {
        $pf7 = Join-Path $env:ProgramFiles "PowerShell\7\pwsh.exe"
        if (Test-Path $pf7) { $candidates.Add($pf7) }
    }
    foreach ($cmd in @(Get-Command "pwsh.exe" -All -ErrorAction SilentlyContinue)) {
        if ($cmd.Source -and (Test-Path $cmd.Source)) { $candidates.Add($cmd.Source) }
    }

    foreach ($cand in ($candidates | Select-Object -Unique)) {
        try {
            $verOut = & $cand -NoProfile -Command '$PSVersionTable.PSVersion.Major' 2>$null
            $verText = ([string]$verOut).Trim()
            if ($LASTEXITCODE -eq 0 -and $verText -match '^\d+$' -and [int]$verText -ge 7) {
                $script:CachedPowerShellHost = $cand
                return $cand
            }
        } catch {}
    }

    $ps5 = Get-Command "powershell.exe" -ErrorAction SilentlyContinue
    if ($ps5 -and (Test-Path $ps5.Source)) {
        $script:CachedPowerShellHost = $ps5.Source
        return $script:CachedPowerShellHost
    }
    $script:CachedPowerShellHost = "powershell.exe"
    return $script:CachedPowerShellHost
}

function Resolve-ToolExecutable {
    param([string]$ToolType)
    if ($ToolType -eq "adb") { return $script:AdbPath }
    return $script:FastbootPath
}

function Resolve-ScrcpyPath {
    if (Test-Path $script:ScrcpyLocal) { return $script:ScrcpyLocal }
    $cmd = Get-Command "scrcpy.exe" -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return ""
}

function Build-ToolArguments {
    param(
        [string]$ToolType,
        [string]$Arguments,
        [string]$SerialOverride = ""
    )
    $cleanArgs = if ($null -eq $Arguments) { "" } else { $Arguments.Trim() }
    if ($cleanArgs -match "^(devices|connect|disconnect|kill-server|start-server|version)(\s|$)") {
        return $cleanArgs
    }
    if ($cleanArgs -match "(^|\s)-s\s+") {
        return $cleanArgs
    }
    $targetSerial = if (-not [string]::IsNullOrWhiteSpace($SerialOverride)) {
        $SerialOverride.Trim()
    } elseif ($ToolType -eq "adb") {
        $script:SelectedAdbSerial
    } else {
        $script:SelectedFastbootSerial
    }
    if (-not [string]::IsNullOrWhiteSpace($targetSerial)) {
        return "-s `"$targetSerial`" $cleanArgs"
    }
    return $cleanArgs
}

function Invoke-QuickProbe {
    param(
        [string]$ExePath,
        [string]$Arguments,
        [int]$TimeoutMs = 1500
    )
    if ([string]::IsNullOrWhiteSpace($ExePath) -or -not (Test-Path $ExePath)) { return "" }
    try {
        $pinfo = New-Object System.Diagnostics.ProcessStartInfo
        $pinfo.FileName = $ExePath
        $pinfo.Arguments = $Arguments
        $pinfo.RedirectStandardOutput = $true
        $pinfo.RedirectStandardError = $true
        $pinfo.UseShellExecute = $false
        $pinfo.CreateNoWindow = $true
        $proc = New-Object System.Diagnostics.Process
        $proc.StartInfo = $pinfo
        [void]$proc.Start()
        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()
        if (-not $proc.WaitForExit($TimeoutMs)) {
            try { $proc.Kill() } catch {}
            return ""
        }
        $proc.WaitForExit()
        return ($outTask.Result + "`r`n" + $errTask.Result).Trim()
    } catch {
        return ""
    }
}

function Get-ConnectionStatus {
    $adbOut = Invoke-QuickProbe -ExePath $script:AdbPath -Arguments "devices"
    $adbEntries = New-Object System.Collections.Generic.List[object]
    foreach ($line in ($adbOut -split "`r?`n")) {
        $trimmed = $line.Trim()
        if (-not $trimmed -or $trimmed -match "^List of devices attached" -or $trimmed -match "^\*") { continue }
        if ($trimmed -match "^(\S+)\s+(\S+)") {
            $adbEntries.Add([PSCustomObject]@{
                Serial = $Matches[1]
                State  = $Matches[2].ToLowerInvariant()
                Raw    = $trimmed
            })
        }
    }

    $adbOnline = @($adbEntries | Where-Object { $_.State -in @("device", "recovery", "sideload") })
    $adbUnauth = @($adbEntries | Where-Object { $_.State -eq "unauthorized" })
    $adbOffline = @($adbEntries | Where-Object { $_.State -eq "offline" })
    $adbRecovery = @($adbEntries | Where-Object { $_.State -eq "recovery" })
    $adbSideload = @($adbEntries | Where-Object { $_.State -eq "sideload" })

    $adbSummary = "Not connected"
    $adbSeverity = "none"
    if ($adbOnline.Count -gt 0) {
        if ($adbSideload.Count -eq $adbOnline.Count) {
            $adbSummary = if ($adbOnline.Count -gt 1) { "Sideload ($($adbOnline.Count))" } else { "Sideload mode" }
        } elseif ($adbRecovery.Count -eq $adbOnline.Count) {
            $adbSummary = if ($adbOnline.Count -gt 1) { "Recovery ($($adbOnline.Count))" } else { "Recovery mode" }
        } else {
            $adbSummary = if ($adbOnline.Count -gt 1) { "Connected ($($adbOnline.Count))" } else { "Connected" }
        }
        $adbSeverity = "ok"
    } elseif ($adbUnauth.Count -gt 0) {
        $adbSummary = "Unauthorized (Check phone)"
        $adbSeverity = "warn"
    } elseif ($adbOffline.Count -gt 0) {
        $adbSummary = "Offline"
        $adbSeverity = "warn"
    } elseif ($adbEntries.Count -gt 0) {
        $adbSummary = $adbEntries[0].State
        $adbSeverity = "warn"
    }

    $fbOut = Invoke-QuickProbe -ExePath $script:FastbootPath -Arguments "devices"
    $fbEntries = New-Object System.Collections.Generic.List[object]
    foreach ($line in ($fbOut -split "`r?`n")) {
        $trimmed = $line.Trim()
        if (-not $trimmed) { continue }
        if ($trimmed -match "^(\S+)\s+(fastboot|rescue)(\s|$)") {
            $fbEntries.Add([PSCustomObject]@{
                Serial = $Matches[1]
                State  = $Matches[2].ToLowerInvariant()
                Raw    = $trimmed
            })
        }
    }

    $fbSummary = "Not connected"
    if ($fbEntries.Count -gt 0) {
        $fbSummary = if ($fbEntries.Count -gt 1) { "Connected ($($fbEntries.Count))" } else { "Connected" }
    }

    return [PSCustomObject]@{
        AdbConnected       = ($adbOnline.Count -gt 0)
        AdbDevices         = @($adbEntries.ToArray())
        AdbOnlineDevices   = $adbOnline
        AdbSummaryText     = $adbSummary
        AdbSeverity        = $adbSeverity
        FastbootConnected  = ($fbEntries.Count -gt 0)
        FastbootDevices    = @($fbEntries.ToArray())
        FastbootSummaryText = $fbSummary
    }
}

function Invoke-ToolProcess {
    param(
        [string]$ExePath,
        [string]$Arguments,
        [scriptblock]$OnTick = $null
    )
    if ([string]::IsNullOrWhiteSpace($ExePath) -or -not (Test-Path $ExePath)) {
        return [PSCustomObject]@{
            Success  = $false
            ExitCode = -1
            Output   = "Error: File not found at $ExePath"
        }
    }

    $pinfo = New-Object System.Diagnostics.ProcessStartInfo
    $pinfo.FileName = $ExePath
    $pinfo.Arguments = $Arguments
    $pinfo.RedirectStandardOutput = $true
    $pinfo.RedirectStandardError = $true
    $pinfo.UseShellExecute = $false
    $pinfo.CreateNoWindow = $true

    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $pinfo
    [void]$process.Start()

    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()

    $prog = 30
    if ($null -ne $OnTick) {
        while (-not $process.HasExited) {
            if ($prog -lt 90) { $prog += 4 }
            & $OnTick $prog
            Start-Sleep -Milliseconds 45
        }
    }

    $process.WaitForExit()
    $combined = ($stdoutTask.Result + "`r`n" + $stderrTask.Result).Trim()
    $hasError = ($process.ExitCode -ne 0) -or ($combined -match "error:|failed|cannot")

    return [PSCustomObject]@{
        Success  = (-not $hasError)
        ExitCode = $process.ExitCode
        Output   = $combined
    }
}

function Invoke-TargetedTool {
    param(
        [string]$ToolType,
        [string]$Arguments,
        [string]$SerialOverride = "",
        [scriptblock]$OnTick = $null
    )
    $exe = Resolve-ToolExecutable -ToolType $ToolType
    $finalArgs = Build-ToolArguments -ToolType $ToolType -Arguments $Arguments -SerialOverride $SerialOverride
    return Invoke-ToolProcess -ExePath $exe -Arguments $finalArgs -OnTick $OnTick
}

function Get-BatterySummary {
    param([scriptblock]$OnTick = $null)
    $res = Invoke-TargetedTool -ToolType "adb" -Arguments "shell dumpsys battery" -OnTick $OnTick
    if (-not $res.Success -or [string]::IsNullOrWhiteSpace($res.Output)) {
        return [PSCustomObject]@{
            Success = $false
            Summary = if ($res.Output) { $res.Output } else { "Failed to read battery info." }
            Output  = $res.Output
        }
    }

    $raw = $res.Output
    $level = if ($raw -match "level:\s*(\d+)") { "$($Matches[1])%" } else { "N/A" }
    $tempC = if ($raw -match "temperature:\s*(\d+)") { "$([math]::Round([int]$Matches[1] / 10, 1)) C" } else { "N/A" }
    $statusCode = if ($raw -match "status:\s*(\d+)") { [int]$Matches[1] } else { 0 }
    $statusText = switch ($statusCode) {
        2 { "Charging" }
        3 { "Discharging" }
        4 { "Not charging" }
        5 { "Full" }
        default { "Unknown ($statusCode)" }
    }

    return [PSCustomObject]@{
        Success = $true
        Summary = "Battery: $level | Status: $statusText | Temp: $tempC"
        Output  = $raw
    }
}

function Get-DeviceSummary {
    param([scriptblock]$OnTick = $null)
    $modelRes = Invoke-TargetedTool -ToolType "adb" -Arguments "shell getprop ro.product.model" -OnTick $OnTick
    if (-not $modelRes.Success) {
        return [PSCustomObject]@{
            Success = $false
            Summary = if ($modelRes.Output) { $modelRes.Output } else { "Failed to query device info." }
        }
    }

    $brand = (Invoke-TargetedTool -ToolType "adb" -Arguments "shell getprop ro.product.brand" -OnTick $OnTick).Output.Trim()
    $ver   = (Invoke-TargetedTool -ToolType "adb" -Arguments "shell getprop ro.build.version.release" -OnTick $OnTick).Output.Trim()
    $patch = (Invoke-TargetedTool -ToolType "adb" -Arguments "shell getprop ro.build.version.security_patch" -OnTick $OnTick).Output.Trim()
    $bl    = (Invoke-TargetedTool -ToolType "adb" -Arguments "shell getprop ro.boot.vbmeta.device_state" -OnTick $OnTick).Output.Trim()
    $model = $modelRes.Output.Trim()

    return [PSCustomObject]@{
        Success = $true
        Summary = "Brand: $brand | Model: $model`r`nAndroid: $ver | Patch: $patch`r`nBootloader State: $bl"
    }
}

function Get-DisplayMetrics {
    param([scriptblock]$OnTick = $null)
    $sizeRes = Invoke-TargetedTool -ToolType "adb" -Arguments "shell wm size" -OnTick $OnTick
    if (-not $sizeRes.Success) {
        return [PSCustomObject]@{
            Success = $false
            Summary = if ($sizeRes.Output) { $sizeRes.Output } else { "Failed to query display metrics." }
        }
    }
    $densityRes = Invoke-TargetedTool -ToolType "adb" -Arguments "shell wm density" -OnTick $OnTick
    $combined = ($sizeRes.Output.Trim() + "`r`n" + $densityRes.Output.Trim()).Trim()
    return [PSCustomObject]@{
        Success = $true
        Summary = $combined
    }
}

function Get-WifiIpFromDevice {
    param([scriptblock]$OnTick = $null)
    $res = Invoke-TargetedTool -ToolType "adb" -Arguments "shell ip route" -OnTick $OnTick
    if ($res.Output -match "src\s+(\d+\.\d+\.\d+\.\d+)") {
        return [PSCustomObject]@{
            Success = $true
            Address = $Matches[1] + ":5555"
            Output  = $res.Output
        }
    }
    return [PSCustomObject]@{
        Success = $false
        Address = ""
        Output  = $res.Output
    }
}

function Get-SystemAppList {
    param(
        [string]$FilterText = "",
        [scriptblock]$OnTick = $null
    )
    $res = Invoke-TargetedTool -ToolType "adb" -Arguments "shell pm list packages -s" -OnTick $OnTick
    if (-not $res.Success -or [string]::IsNullOrWhiteSpace($res.Output)) {
        return [PSCustomObject]@{
            Success  = $false
            Packages = @()
            Output   = $res.Output
        }
    }

    $pkgs = @($res.Output -split "`r?`n" | ForEach-Object { ($_ -replace "^package:", "").Trim() } | Where-Object { $_ -ne "" } | Sort-Object)
    $cleanFilter = if ($null -ne $FilterText) { $FilterText.Trim() } else { "" }
    if (-not [string]::IsNullOrWhiteSpace($cleanFilter)) {
        $pkgs = @($pkgs | Where-Object { $_ -like "*$cleanFilter*" })
    }

    return [PSCustomObject]@{
        Success  = $true
        Packages = $pkgs
        Output   = $res.Output
    }
}

function Invoke-PushFile {
    param(
        [string]$LocalPath,
        [string]$RemoteDir = "/sdcard/Download/",
        [scriptblock]$OnTick = $null
    )
    if ([string]::IsNullOrWhiteSpace($LocalPath) -or -not (Test-Path $LocalPath)) {
        return [PSCustomObject]@{ Success = $false; ExitCode = -1; Output = "Local file not found: $LocalPath" }
    }
    $targetRemote = if ([string]::IsNullOrWhiteSpace($RemoteDir)) { "/sdcard/Download/" } else { $RemoteDir.Trim() }
    return Invoke-TargetedTool -ToolType "adb" -Arguments ('push "' + $LocalPath + '" "' + $targetRemote + '"') -OnTick $OnTick
}

function Invoke-PullFile {
    param(
        [string]$RemotePath,
        [string]$LocalDir = "",
        [scriptblock]$OnTick = $null
    )
    if ([string]::IsNullOrWhiteSpace($RemotePath)) {
        return [PSCustomObject]@{ Success = $false; ExitCode = -1; Output = "Remote path is required." }
    }
    $targetLocal = if ([string]::IsNullOrWhiteSpace($LocalDir)) { Join-Path $script:CurrentDir "PulledFiles" } else { $LocalDir }
    if (-not (Test-Path $targetLocal)) {
        [void](New-Item -ItemType Directory -Path $targetLocal -Force)
    }
    return Invoke-TargetedTool -ToolType "adb" -Arguments ('pull "' + $RemotePath.Trim() + '" "' + $targetLocal + '"') -OnTick $OnTick
}

function Invoke-LogcatDump {
    param(
        [string]$OutputDir = "",
        [scriptblock]$OnTick = $null
    )
    $targetDir = if ([string]::IsNullOrWhiteSpace($OutputDir)) { Join-Path $script:CurrentDir "Logs" } else { $OutputDir }
    if (-not (Test-Path $targetDir)) {
        [void](New-Item -ItemType Directory -Path $targetDir -Force)
    }
    $res = Invoke-TargetedTool -ToolType "adb" -Arguments "logcat -d" -OnTick $OnTick
    if (-not $res.Success -or [string]::IsNullOrWhiteSpace($res.Output)) {
        return [PSCustomObject]@{
            Success = $false
            Path    = ""
            Message = if ($res.Output) { $res.Output } else { "Failed to dump logcat." }
        }
    }
    $fileName = "Logcat_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".txt"
    $outTxt = Join-Path $targetDir $fileName
    [System.IO.File]::WriteAllText($outTxt, $res.Output)
    return [PSCustomObject]@{
        Success = $true
        Path    = $outTxt
        Message = "Saved logcat: $outTxt"
    }
}

function Invoke-ScreenCapture {
    param([string]$OutputDir = "")
    if (-not (Test-Path $script:AdbPath)) {
        return [PSCustomObject]@{
            Success = $false
            Path    = ""
            Message = "Error: adb.exe not found."
        }
    }

    $targetDir = if ([string]::IsNullOrWhiteSpace($OutputDir)) { Join-Path $script:CurrentDir "Screenshots" } else { $OutputDir }
    if (-not (Test-Path $targetDir)) {
        [void](New-Item -ItemType Directory -Path $targetDir -Force)
    }

    $fileName = "Screen_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".png"
    $outPng = Join-Path $targetDir $fileName
    $capArgs = Build-ToolArguments -ToolType "adb" -Arguments "exec-out screencap -p"

    try {
        $pinfo = New-Object System.Diagnostics.ProcessStartInfo
        $pinfo.FileName = $script:AdbPath
        $pinfo.Arguments = $capArgs
        $pinfo.RedirectStandardOutput = $true
        $pinfo.RedirectStandardError = $true
        $pinfo.UseShellExecute = $false
        $pinfo.CreateNoWindow = $true

        $proc = New-Object System.Diagnostics.Process
        $proc.StartInfo = $pinfo
        [void]$proc.Start()
        $ms = New-Object System.IO.MemoryStream
        $proc.StandardOutput.BaseStream.CopyTo($ms)
        $proc.WaitForExit()

        if ($proc.ExitCode -eq 0 -and $ms.Length -gt 100) {
            [System.IO.File]::WriteAllBytes($outPng, $ms.ToArray())
            $ms.Dispose()
            return [PSCustomObject]@{
                Success = $true
                Path    = $outPng
                Message = "Saved screenshot: $outPng"
            }
        }
        $ms.Dispose()
        return [PSCustomObject]@{
            Success = $false
            Path    = ""
            Message = "Screenshot failed. Check ADB connection."
        }
    } catch {
        return [PSCustomObject]@{
            Success = $false
            Path    = ""
            Message = "Screenshot error: $($_.Exception.Message)"
        }
    }
}

function Start-PhoneMirror {
    $scrcpyExe = Resolve-ScrcpyPath
    if ([string]::IsNullOrWhiteSpace($scrcpyExe)) {
        return [PSCustomObject]@{
            Success = $false
            Message = "Mirror needs scrcpy.exe (put scrcpy.exe in tool folder or PATH)."
        }
    }

    $mirrorArgs = '--window-title "DELTARUNE // Phone Mirror" --stay-awake'
    if (-not [string]::IsNullOrWhiteSpace($script:SelectedAdbSerial)) {
        $mirrorArgs = "-s `"$($script:SelectedAdbSerial)`" $mirrorArgs"
    }

    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $scrcpyExe
        $psi.Arguments = $mirrorArgs
        $psi.WorkingDirectory = (Split-Path -Parent $scrcpyExe)
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $false
        [void][System.Diagnostics.Process]::Start($psi)
        return [PSCustomObject]@{
            Success = $true
            Message = "Launched phone screen mirror."
        }
    } catch {
        return [PSCustomObject]@{
            Success = $false
            Message = "Mirror failed: $($_.Exception.Message)"
        }
    }
}

function Invoke-SelfUpdate {
    if ([string]::IsNullOrWhiteSpace($script:ToolHomeDir) -or -not (Test-Path $script:ToolHomeDir)) {
        return [PSCustomObject]@{ Success = $false; Message = "Tool directory not found." }
    }

    $candidates = @("core.ps1", "susie-adb.ps1", "cli.ps1", "gui.ps1", "install.ps1")
    $toUpdate = @($candidates | Where-Object { Test-Path (Join-Path $script:ToolHomeDir $_) })
    if ($toUpdate.Count -eq 0) {
        return [PSCustomObject]@{ Success = $false; Message = "No updatable scripts found." }
    }

    $stageDir = Join-Path $env:TEMP ("thinhsusie_update_" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $stageDir -Force | Out-Null

    try {
        foreach ($f in $toUpdate) {
            $tmpFile = Join-Path $stageDir $f
            Invoke-WebRequest -Uri "$script:RepoRawUrl/$f" -OutFile $tmpFile -UseBasicParsing
            if ((Get-Item $tmpFile).Length -lt 10) {
                throw "Downloaded file $f is unexpectedly empty."
            }
        }
        foreach ($f in $toUpdate) {
            Copy-Item -Path (Join-Path $stageDir $f) -Destination (Join-Path $script:ToolHomeDir $f) -Force
        }
        return [PSCustomObject]@{
            Success = $true
            Message = "Updated $($toUpdate.Count) file(s): $($toUpdate -join ', '). Restart tool to apply changes."
        }
    } catch {
        return [PSCustomObject]@{
            Success = $false
            Message = "Update failed: $($_.Exception.Message)"
        }
    } finally {
        Remove-Item -Path $stageDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Invoke-UninstallTool {
    $shortcutDirs = @(
        [Environment]::GetFolderPath("Desktop"),
        [Environment]::GetFolderPath("Programs")
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }

    foreach ($dir in $shortcutDirs) {
        $lnk = Join-Path $dir "ADB Fastboot AIO (Thinh.Susie).lnk"
        if (Test-Path $lnk) { Remove-Item $lnk -Force -ErrorAction SilentlyContinue }
    }

    if (-not [string]::IsNullOrWhiteSpace($script:ToolHomeDir)) {
        $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
        $segments = @($userPath -split ";" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and ($_ -ine $script:ToolHomeDir) })
        [Environment]::SetEnvironmentVariable("Path", ($segments -join ";"), "User")

        $leaf = Split-Path -Leaf $script:ToolHomeDir
        if ($leaf -eq "ThinhSusieADB" -and (Test-Path $script:ToolHomeDir)) {
            $cmdLine = "/c ping 127.0.0.1 -n 3 >nul & rmdir /s /q `"$script:ToolHomeDir`""
            Start-Process -FilePath "cmd.exe" -ArgumentList $cmdLine -WindowStyle Hidden
        }
    }

    return [PSCustomObject]@{
        Success = $true
        Message = "Uninstalled shortcuts and PATH entry. Install folder cleanup scheduled."
    }
}
