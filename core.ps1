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
$script:CurrentDir = ($script:CandidateDirs | Where-Object { Test-Path (Join-Path $_ "adb.exe") -ErrorAction SilentlyContinue } | Select-Object -First 1)
if (-not $script:CurrentDir) {
    $script:CurrentDir = if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) { $PSScriptRoot } else { $locPath }
}

$script:AdbPath = Join-Path $script:CurrentDir "adb.exe"
if (-not (Test-Path $script:AdbPath -ErrorAction SilentlyContinue)) {
    $adbCmd = Get-Command "adb.exe" -ErrorAction SilentlyContinue
    if ($adbCmd) { $script:AdbPath = $adbCmd.Source }
}

$script:FastbootPath = Join-Path $script:CurrentDir "fastboot.exe"
if (-not (Test-Path $script:FastbootPath -ErrorAction SilentlyContinue)) {
    $fbCmd = Get-Command "fastboot.exe" -ErrorAction SilentlyContinue
    if ($fbCmd) { $script:FastbootPath = $fbCmd.Source }
}

$script:ScrcpyLocal = Join-Path $script:CurrentDir "scrcpy.exe"
if (-not (Get-Variable -Name CachedPowerShellHost -Scope Script -ErrorAction SilentlyContinue)) { $script:CachedPowerShellHost = $null }
if (-not (Get-Variable -Name SelectedAdbSerial -Scope Script -ErrorAction SilentlyContinue)) { $script:SelectedAdbSerial = "" }
if (-not (Get-Variable -Name SelectedFastbootSerial -Scope Script -ErrorAction SilentlyContinue)) { $script:SelectedFastbootSerial = "" }

function Format-QuotedPath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return '""' }
    $clean = $Path.Trim().Trim('"')
    if ($clean -match '^[A-Za-z]:\\$') {
        return '"' + $clean + '\' + '"'
    }
    $clean = $clean.TrimEnd('\')
    return '"' + $clean + '"'
}

function Test-PowerShellScriptSyntax {
    param([string]$FilePath)
    $tokens = $null
    $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($FilePath, [ref]$tokens, [ref]$errors)
    if ($errors -and $errors.Count -gt 0) {
        return [PSCustomObject]@{ Valid = $false; Error = $errors[0].Message }
    }
    return [PSCustomObject]@{ Valid = $true; Error = "" }
}

function Get-KnownToolFailurePattern {
    param(
        [string]$ToolType,
        [string]$Arguments
    )
    if ([string]::IsNullOrWhiteSpace($Arguments)) { return "" }
    $clean = $Arguments.Trim()
    # Remove leading -s <serial> if present
    $clean = ($clean -replace '^\s*-s\s+("[^"]*"|\S+)\s*', '').Trim()

    if ($ToolType -eq "adb") {
        if ($clean -match '^install(\s|$)') {
            return '(?m)^Failure\s*\['
        }
        if ($clean -match '^(connect|pair)(\s|$)') {
            return '(?i)(cannot connect|unable to connect|failed to connect|failed to pair|protocol fault|error:)'
        }
    } elseif ($ToolType -eq "fastboot") {
        if ($clean -notmatch '^getvar\s+all(\s|$)') {
            return '(?m)^FAILED\s*\('
        }
    }
    return ""
}

function Resolve-PowerShellHost {
    if ($script:CachedPowerShellHost) { return $script:CachedPowerShellHost }
    if ($PSVersionTable.PSVersion.Major -ge 7) {
        if (-not [string]::IsNullOrWhiteSpace($script:ExePathSelf) -and ($script:ExePathSelf -notmatch "\\WindowsApps\\") -and (Test-Path $script:ExePathSelf -ErrorAction SilentlyContinue)) {
            $script:CachedPowerShellHost = $script:ExePathSelf
            return $script:CachedPowerShellHost
        }
        $aliasCmd = Get-Command "pwsh.exe" -ErrorAction SilentlyContinue
        if ($aliasCmd -and $aliasCmd.Source) {
            $script:CachedPowerShellHost = $aliasCmd.Source
            return $script:CachedPowerShellHost
        }
        $script:CachedPowerShellHost = "pwsh.exe"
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
    if (Test-Path $script:ScrcpyLocal -ErrorAction SilentlyContinue) { return $script:ScrcpyLocal }
    if (-not [string]::IsNullOrWhiteSpace($script:ToolHomeDir)) {
        $homeScrcpy = Join-Path $script:ToolHomeDir "scrcpy.exe"
        if (Test-Path $homeScrcpy -ErrorAction SilentlyContinue) { return $homeScrcpy }
    }
    $cmd = Get-Command "scrcpy.exe" -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return ""
}

function Install-ScrcpyPackage {
    param([string]$TargetDir = "")
    $destDir = if (-not [string]::IsNullOrWhiteSpace($TargetDir)) {
        $TargetDir
    } elseif (-not [string]::IsNullOrWhiteSpace($script:ToolHomeDir)) {
        $script:ToolHomeDir
    } else {
        $script:CurrentDir
    }
    if (-not (Test-Path $destDir)) {
        [void](New-Item -ItemType Directory -Path $destDir -Force)
    }

    $zipPath = Join-Path $env:TEMP ("thinhsusie_scrcpy_" + [guid]::NewGuid().ToString("N") + ".zip")
    $extractDir = Join-Path $env:TEMP ("thinhsusie_scrcpy_extract_" + [guid]::NewGuid().ToString("N"))

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $release = Invoke-RestMethod -Uri "https://api.github.com/repos/Genymobile/scrcpy/releases/latest" -Headers @{ "User-Agent" = "ThinhSusieADB" }
        $asset = $release.assets | Where-Object { $_.name -match "^scrcpy-win64-.*\.zip$" } | Select-Object -First 1
        if (-not $asset -or [string]::IsNullOrWhiteSpace($asset.browser_download_url)) {
            return [PSCustomObject]@{ Success = $false; Path = ""; Message = "Could not find scrcpy-win64 asset in latest release." }
        }

        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zipPath -UseBasicParsing
        Expand-Archive -Path $zipPath -DestinationPath $extractDir -Force

        $scrcpyExeFound = Get-ChildItem -Path $extractDir -Filter "scrcpy.exe" -Recurse | Select-Object -First 1
        if (-not $scrcpyExeFound) {
            return [PSCustomObject]@{ Success = $false; Path = ""; Message = "scrcpy.exe not found inside downloaded archive." }
        }

        $srcFolder = $scrcpyExeFound.DirectoryName
        $preserveIfExist = @("adb.exe", "AdbWinApi.dll", "AdbWinUsbApi.dll", "fastboot.exe")
        foreach ($item in (Get-ChildItem -Path $srcFolder)) {
            $dstItem = Join-Path $destDir $item.Name
            if (($preserveIfExist -contains $item.Name) -and (Test-Path $dstItem)) { continue }
            Copy-Item -Path $item.FullName -Destination $dstItem -Recurse -Force
        }

        $finalExe = Join-Path $destDir "scrcpy.exe"
        $script:ScrcpyLocal = $finalExe
        return [PSCustomObject]@{
            Success = $true
            Path    = $finalExe
            Message = "Installed scrcpy $($release.tag_name) to $destDir"
        }
    } catch {
        return [PSCustomObject]@{
            Success = $false
            Path    = ""
            Message = "Failed to install scrcpy: $($_.Exception.Message)"
        }
    } finally {
        Remove-Item -Path $zipPath, $extractDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Build-ToolArguments {
    param(
        [string]$ToolType,
        [string]$Arguments,
        [string]$SerialOverride = ""
    )
    $cleanArgs = if ($null -eq $Arguments) { "" } else { $Arguments.Trim() }
    if ($cleanArgs -match "^(devices|connect|disconnect|pair|kill-server|start-server|version)(\s|$)") {
        return $cleanArgs
    }
    if ($cleanArgs -match "^\s*-s\s+") {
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
        [int]$TimeoutMs = 5000
    )
    if ([string]::IsNullOrWhiteSpace($ExePath) -or -not (Test-Path $ExePath -ErrorAction SilentlyContinue)) { return "" }
    $proc = $null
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
        [void][System.Threading.Tasks.Task]::WaitAll(@([System.Threading.Tasks.Task]$outTask, [System.Threading.Tasks.Task]$errTask), 500)
        $outStr = if ($outTask.IsCompleted) { $outTask.Result } else { "" }
        $errStr = if ($errTask.IsCompleted) { $errTask.Result } else { "" }
        return ($outStr + "`r`n" + $errStr).Trim()
    } catch {
        return ""
    } finally {
        if ($proc) { $proc.Dispose() }
    }
}

function Start-AdbDaemon {
    if ([string]::IsNullOrWhiteSpace($script:AdbPath) -or -not (Test-Path $script:AdbPath -ErrorAction SilentlyContinue)) {
        return $false
    }
    $proc = $null
    try {
        $pinfo = New-Object System.Diagnostics.ProcessStartInfo
        $pinfo.FileName = $script:AdbPath
        $pinfo.Arguments = "start-server"
        $pinfo.UseShellExecute = $false
        $pinfo.CreateNoWindow = $true
        $proc = [System.Diagnostics.Process]::Start($pinfo)
        if ($proc) { [void]$proc.WaitForExit(8000) }
        return $true
    } catch {
        return $false
    } finally {
        if ($proc) { $proc.Dispose() }
    }
}

function Stop-AdbDaemon {
    if (-not [string]::IsNullOrWhiteSpace($script:AdbPath) -and (Test-Path $script:AdbPath -ErrorAction SilentlyContinue)) {
        $proc = $null
        try {
            $pinfo = New-Object System.Diagnostics.ProcessStartInfo
            $pinfo.FileName = $script:AdbPath
            $pinfo.Arguments = "kill-server"
            $pinfo.UseShellExecute = $false
            $pinfo.CreateNoWindow = $true
            $proc = [System.Diagnostics.Process]::Start($pinfo)
            if ($proc) { [void]$proc.WaitForExit(3000) }
        } catch {} finally {
            if ($proc) { $proc.Dispose() }
        }
    }
    try {
        $adbTarget = $script:AdbPath
        foreach ($p in @(Get-Process -Name "adb" -ErrorAction SilentlyContinue)) {
            $matched = $false
            try {
                if (-not [string]::IsNullOrWhiteSpace($adbTarget) -and $p.Path -and ($p.Path -ieq $adbTarget)) {
                    $matched = $true
                }
            } catch {
                $matched = $false
            }
            if ($matched) {
                Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
            }
        }
    } catch {}
}

function Invoke-AdbDoctor {
    $report = New-Object System.Collections.Generic.List[string]
    $adbExists = (-not [string]::IsNullOrWhiteSpace($script:AdbPath)) -and (Test-Path $script:AdbPath -ErrorAction SilentlyContinue)
    $report.Add("ADB Path: $script:AdbPath (Exists: $adbExists)")
    if (-not $adbExists) {
        $report.Add("Missing adb.exe. Re-run install.ps1 or place adb.exe in tool folder.")
        return [PSCustomObject]@{ Success = $false; Report = ($report -join "`r`n") }
    }

    Stop-AdbDaemon
    [void](Start-AdbDaemon)

    $devOut = Invoke-QuickProbe -ExePath $script:AdbPath -Arguments "devices -l" -TimeoutMs 6000
    $report.Add("adb devices -l:`r`n$(if ($devOut) { $devOut } else { '(empty output)' })")

    try {
        $pnp = @(Get-CimInstance -ClassName Win32_PnPEntity -ErrorAction SilentlyContinue | Where-Object {
            $_.Name -match "ADB|Android|Fastboot|Bootloader|MTP" -or $_.Service -match "WinUsb|adb"
        })
        if ($pnp.Count -gt 0) {
            $report.Add("Windows USB/ADB Devices:")
            foreach ($dev in $pnp) {
                $errTxt = if ($dev.ConfigManagerErrorCode -ne 0) { " [DRIVER ERROR Code $($dev.ConfigManagerErrorCode)]" } else { " [OK]" }
                $report.Add("  - $($dev.Name) ($($dev.Status))$errTxt")
            }
        } else {
            $report.Add("Windows USB/ADB Devices: None detected (check cable, USB port, or set USB mode to File Transfer/MTP).")
        }
    } catch {
        $report.Add("Windows PnP check unavailable.")
    }

    return [PSCustomObject]@{ Success = $true; Report = ($report -join "`r`n") }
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
        AdbConnected        = ($adbOnline.Count -gt 0)
        AdbDevices          = @($adbEntries.ToArray())
        AdbOnlineDevices    = $adbOnline
        AdbSummaryText      = $adbSummary
        AdbSeverity         = $adbSeverity
        FastbootConnected   = ($fbEntries.Count -gt 0)
        FastbootDevices     = @($fbEntries.ToArray())
        FastbootSummaryText = $fbSummary
    }
}

function Invoke-ToolProcess {
    param(
        [string]$ExePath,
        [string]$Arguments,
        [scriptblock]$OnTick = $null,
        [string]$FailurePattern = "",
        [int]$TimeoutMs = 0
    )
    if ([string]::IsNullOrWhiteSpace($ExePath) -or -not (Test-Path $ExePath)) {
        return [PSCustomObject]@{
            Success  = $false
            ExitCode = -1
            Output   = "Error: File not found at $ExePath"
        }
    }

    $process = $null
    try {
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

        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $prog = 30
        $timedOut = $false

        while (-not $process.HasExited) {
            if ($TimeoutMs -gt 0 -and $sw.ElapsedMilliseconds -ge $TimeoutMs) {
                $timedOut = $true
                try { $process.Kill() } catch {}
                break
            }
            if ($null -ne $OnTick) {
                if ($prog -lt 90) { $prog += 4 }
                & $OnTick $prog
            }
            Start-Sleep -Milliseconds 45
        }

        if ($timedOut) {
            return [PSCustomObject]@{
                Success  = $false
                ExitCode = -1
                Output   = "Command timed out after $([math]::Round($TimeoutMs / 1000, 1))s."
            }
        }

        $process.WaitForExit()
        [void][System.Threading.Tasks.Task]::WaitAll(@([System.Threading.Tasks.Task]$stdoutTask, [System.Threading.Tasks.Task]$stderrTask), 2000)
        $outText = if ($stdoutTask.IsCompleted) { $stdoutTask.Result } else { "" }
        $errText = if ($stderrTask.IsCompleted) { $stderrTask.Result } else { "" }
        $combined = ($outText + "`r`n" + $errText).Trim()

        $patternHit = (-not [string]::IsNullOrWhiteSpace($FailurePattern)) -and ($combined -match $FailurePattern)
        $hasError = ($process.ExitCode -ne 0) -or $patternHit

        return [PSCustomObject]@{
            Success  = (-not $hasError)
            ExitCode = $process.ExitCode
            Output   = $combined
        }
    } finally {
        if ($process) { $process.Dispose() }
    }
}

function Invoke-TargetedTool {
    param(
        [string]$ToolType,
        [string]$Arguments,
        [string]$SerialOverride = "",
        [scriptblock]$OnTick = $null,
        [int]$TimeoutMs = 0
    )
    $exe = Resolve-ToolExecutable -ToolType $ToolType
    $finalArgs = Build-ToolArguments -ToolType $ToolType -Arguments $Arguments -SerialOverride $SerialOverride
    $failPattern = Get-KnownToolFailurePattern -ToolType $ToolType -Arguments $finalArgs
    return Invoke-ToolProcess -ExePath $exe -Arguments $finalArgs -OnTick $OnTick -FailurePattern $failPattern -TimeoutMs $TimeoutMs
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
    $cleanLocal = if ($null -eq $LocalPath) { "" } else { $LocalPath.Trim().Trim('"') }
    if ([string]::IsNullOrWhiteSpace($cleanLocal) -or -not (Test-Path $cleanLocal)) {
        return [PSCustomObject]@{ Success = $false; ExitCode = -1; Output = "Local file not found: $cleanLocal" }
    }
    $targetRemote = if ([string]::IsNullOrWhiteSpace($RemoteDir)) { "/sdcard/Download/" } else { $RemoteDir.Trim().Trim('"') }
    $quotedLocal = Format-QuotedPath -Path $cleanLocal
    return Invoke-TargetedTool -ToolType "adb" -Arguments ('push ' + $quotedLocal + ' "' + $targetRemote + '"') -OnTick $OnTick
}

function Invoke-PullFile {
    param(
        [string]$RemotePath,
        [string]$LocalDir = "",
        [scriptblock]$OnTick = $null
    )
    $cleanRemote = if ($null -eq $RemotePath) { "" } else { $RemotePath.Trim().Trim('"') }
    if ([string]::IsNullOrWhiteSpace($cleanRemote)) {
        return [PSCustomObject]@{ Success = $false; ExitCode = -1; Output = "Remote path is required." }
    }
    $targetLocal = if ([string]::IsNullOrWhiteSpace($LocalDir)) { Join-Path $script:CurrentDir "PulledFiles" } else { $LocalDir.Trim().Trim('"') }
    if (-not (Test-Path $targetLocal)) {
        [void](New-Item -ItemType Directory -Path $targetLocal -Force)
    }
    $quotedLocal = Format-QuotedPath -Path $targetLocal
    return Invoke-TargetedTool -ToolType "adb" -Arguments ('pull "' + $cleanRemote + '" ' + $quotedLocal) -OnTick $OnTick
}

function Invoke-LogcatDump {
    param(
        [string]$OutputDir = "",
        [scriptblock]$OnTick = $null
    )
    $targetDir = if ([string]::IsNullOrWhiteSpace($OutputDir)) { Join-Path $script:CurrentDir "Logs" } else { $OutputDir.Trim().Trim('"') }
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

    $targetDir = if ([string]::IsNullOrWhiteSpace($OutputDir)) { Join-Path $script:CurrentDir "Screenshots" } else { $OutputDir.Trim().Trim('"') }
    if (-not (Test-Path $targetDir)) {
        [void](New-Item -ItemType Directory -Path $targetDir -Force)
    }

    $fileName = "Screen_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".png"
    $outPng = Join-Path $targetDir $fileName
    $capArgs = Build-ToolArguments -ToolType "adb" -Arguments "exec-out screencap -p"

    $proc = $null
    $ms = $null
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

        $errTask = $proc.StandardError.ReadToEndAsync()
        $ms = New-Object System.IO.MemoryStream
        $proc.StandardOutput.BaseStream.CopyTo($ms)
        $proc.WaitForExit()
        [void]$errTask.Wait(2000)
        $errText = if ($errTask.IsCompleted) { $errTask.Result.Trim() } else { "" }

        $bytes = $ms.ToArray()
        $isPng = ($bytes.Length -gt 8) -and ($bytes[0] -eq 0x89) -and ($bytes[1] -eq 0x50) -and ($bytes[2] -eq 0x4E) -and ($bytes[3] -eq 0x47)
        if ($proc.ExitCode -eq 0 -and $isPng) {
            [System.IO.File]::WriteAllBytes($outPng, $bytes)
            return [PSCustomObject]@{
                Success = $true
                Path    = $outPng
                Message = "Saved screenshot: $outPng"
            }
        }
        $detail = if (-not [string]::IsNullOrWhiteSpace($errText)) { $errText } else { "Check ADB connection." }
        return [PSCustomObject]@{
            Success = $false
            Path    = ""
            Message = "Screenshot failed: $detail"
        }
    } catch {
        return [PSCustomObject]@{
            Success = $false
            Path    = ""
            Message = "Screenshot error: $($_.Exception.Message)"
        }
    } finally {
        if ($ms) { $ms.Dispose() }
        if ($proc) { $proc.Dispose() }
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
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        foreach ($f in $toUpdate) {
            $tmpFile = Join-Path $stageDir $f
            Invoke-WebRequest -Uri "$script:RepoRawUrl/$f" -OutFile $tmpFile -UseBasicParsing
            if ((Get-Item $tmpFile).Length -lt 10) {
                throw "Downloaded file $f is unexpectedly empty."
            }
            $syntax = Test-PowerShellScriptSyntax -FilePath $tmpFile
            if (-not $syntax.Valid) {
                throw "Syntax check failed for ${f}: $($syntax.Error)"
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
    Stop-AdbDaemon
    $shortcutDirs = @(
        [Environment]::GetFolderPath("Desktop"),
        [Environment]::GetFolderPath("Programs")
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }

    foreach ($dir in $shortcutDirs) {
        $lnk = Join-Path $dir "ADB Fastboot AIO (Thinh.Susie).lnk"
        if (Test-Path $lnk) { Remove-Item $lnk -Force -ErrorAction SilentlyContinue }
    }

    if (-not [string]::IsNullOrWhiteSpace($script:ToolHomeDir)) {
        $normHome = $script:ToolHomeDir.TrimEnd('\')
        $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
        $segments = @($userPath -split ";" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and ($_.TrimEnd('\') -ine $normHome) })
        [Environment]::SetEnvironmentVariable("Path", ($segments -join ";"), "User")

        $leaf = Split-Path -Leaf $normHome
        if ($leaf -eq "ThinhSusieADB" -and (Test-Path $normHome)) {
            $cmdLine = "/c ping 127.0.0.1 -n 3 >nul & rmdir /s /q `"$normHome`""
            Start-Process -FilePath "cmd.exe" -ArgumentList $cmdLine -WindowStyle Hidden
        }
    }

    return [PSCustomObject]@{
        Success = $true
        Message = "Uninstalled shortcuts and PATH entry. Install folder cleanup scheduled."
    }
}