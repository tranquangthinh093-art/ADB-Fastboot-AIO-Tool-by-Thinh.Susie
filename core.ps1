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
    $adbLines = @($adbOut -split "`r?`n" | Where-Object {
        $_ -and ($_ -notmatch "^List of devices attached") -and ($_ -match "\s+device(\s|$)")
    })

    $fbOut = Invoke-QuickProbe -ExePath $script:FastbootPath -Arguments "devices"
    $fbLines = @($fbOut -split "`r?`n" | Where-Object {
        $_ -and ($_ -match "\s+(fastboot|rescue)(\s|$)")
    })

    return [PSCustomObject]@{
        AdbConnected      = ($adbLines.Count -gt 0)
        AdbDevices        = $adbLines
        FastbootConnected = ($fbLines.Count -gt 0)
        FastbootDevices   = $fbLines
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

function Get-BatterySummary {
    param([scriptblock]$OnTick = $null)
    $res = Invoke-ToolProcess -ExePath $script:AdbPath -Arguments "shell dumpsys battery" -OnTick $OnTick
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
    $modelRes = Invoke-ToolProcess -ExePath $script:AdbPath -Arguments "shell getprop ro.product.model" -OnTick $OnTick
    if (-not $modelRes.Success) {
        return [PSCustomObject]@{
            Success = $false
            Summary = if ($modelRes.Output) { $modelRes.Output } else { "Failed to query device info." }
        }
    }

    $brand = (Invoke-ToolProcess -ExePath $script:AdbPath -Arguments "shell getprop ro.product.brand" -OnTick $OnTick).Output.Trim()
    $ver   = (Invoke-ToolProcess -ExePath $script:AdbPath -Arguments "shell getprop ro.build.version.release" -OnTick $OnTick).Output.Trim()
    $patch = (Invoke-ToolProcess -ExePath $script:AdbPath -Arguments "shell getprop ro.build.version.security_patch" -OnTick $OnTick).Output.Trim()
    $bl    = (Invoke-ToolProcess -ExePath $script:AdbPath -Arguments "shell getprop ro.boot.vbmeta.device_state" -OnTick $OnTick).Output.Trim()
    $model = $modelRes.Output.Trim()

    return [PSCustomObject]@{
        Success = $true
        Summary = "Brand: $brand | Model: $model`r`nAndroid: $ver | Patch: $patch`r`nBootloader State: $bl"
    }
}

function Get-WifiIpFromDevice {
    param([scriptblock]$OnTick = $null)
    $res = Invoke-ToolProcess -ExePath $script:AdbPath -Arguments "shell ip route" -OnTick $OnTick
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
    $res = Invoke-ToolProcess -ExePath $script:AdbPath -Arguments "shell pm list packages -s" -OnTick $OnTick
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

    try {
        $pinfo = New-Object System.Diagnostics.ProcessStartInfo
        $pinfo.FileName = $script:AdbPath
        $pinfo.Arguments = "exec-out screencap -p"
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

    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $scrcpyExe
        $psi.Arguments = '--window-title "DELTARUNE // Phone Mirror" --stay-awake'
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
