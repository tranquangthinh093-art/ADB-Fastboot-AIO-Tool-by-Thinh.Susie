. (Join-Path $PSScriptRoot "core.ps1")

$needSta = ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne [System.Threading.ApartmentState]::STA)
$preferredHost = Resolve-PowerShellHost
$isPwsh7Available = ($preferredHost -match "pwsh\.exe$")
$needPwsh = ($PSVersionTable.PSVersion.Major -lt 7) -and $isPwsh7Available
if (($needSta -or $needPwsh) -and -not $env:SUSIE_GUI_RELAUNCHED) {
    $env:SUSIE_GUI_RELAUNCHED = "1"
    if (-not [string]::IsNullOrWhiteSpace($script:SelectedAdbSerial)) {
        $env:SUSIE_TARGET_SERIAL = "ADB:$($script:SelectedAdbSerial)"
    } elseif (-not [string]::IsNullOrWhiteSpace($script:SelectedFastbootSerial)) {
        $env:SUSIE_TARGET_SERIAL = "FB:$($script:SelectedFastbootSerial)"
    }
    $argStr = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$PSCommandPath`""
    try {
        Start-Process -FilePath $preferredHost -ArgumentList $argStr -WindowStyle Hidden
        return
    } catch {}
}

if (-not [string]::IsNullOrWhiteSpace($env:SUSIE_TARGET_SERIAL)) {
    if ($env:SUSIE_TARGET_SERIAL -match "^ADB:(.+)$") {
        $script:SelectedAdbSerial = $Matches[1]
        $script:SelectedFastbootSerial = ""
    } elseif ($env:SUSIE_TARGET_SERIAL -match "^FB:(.+)$") {
        $script:SelectedFastbootSerial = $Matches[1]
        $script:SelectedAdbSerial = ""
    } else {
        $script:SelectedAdbSerial = $env:SUSIE_TARGET_SERIAL
        $script:SelectedFastbootSerial = ""
    }
    Remove-Item Env:SUSIE_TARGET_SERIAL -ErrorAction SilentlyContinue
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

if (-not ("DwmApi" -as [type])) {
    $dwmCode = @"
using System;
using System.Runtime.InteropServices;
public class DwmApi {
    [DllImport("dwmapi.dll")]
    public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);
}
"@
    Add-Type -TypeDefinition $dwmCode -Language CSharp
}

if (-not ("SusieAudio" -as [type])) {
    $audioCode = @"
using System;
using System.Threading.Tasks;
public class SusieAudio {
    public static void PlayNotesAsync(int[] freqs, int[] durations) {
        if (freqs == null || durations == null || freqs.Length == 0) return;
        int count = freqs.Length < durations.Length ? freqs.Length : durations.Length;
        Task.Run(delegate {
            try {
                for (int i = 0; i < count; i++) {
                    Console.Beep(freqs[i], durations[i]);
                }
            } catch { }
        });
    }
}
"@
    Add-Type -TypeDefinition $audioCode -Language CSharp
}

$cBlack    = [System.Drawing.Color]::FromArgb(8, 8, 12)
$cPanelBg  = [System.Drawing.Color]::FromArgb(14, 14, 20)
$cWhite    = [System.Drawing.Color]::White
$cDimText  = [System.Drawing.Color]::FromArgb(165, 165, 185)
$cYellow   = [System.Drawing.Color]::FromArgb(255, 238, 0)
$cOrange   = [System.Drawing.Color]::FromArgb(255, 165, 20)
$cSusie    = [System.Drawing.Color]::FromArgb(234, 121, 200)
$cWeird    = [System.Drawing.Color]::FromArgb(100, 220, 255)
$cDarkRed  = [System.Drawing.Color]::FromArgb(75, 10, 28)
$cHoverBg  = [System.Drawing.Color]::FromArgb(28, 24, 38)

$fontGame  = New-Object System.Drawing.Font("Consolas", 9.5, [System.Drawing.FontStyle]::Bold)
$fontSmall = New-Object System.Drawing.Font("Consolas", 8.5, [System.Drawing.FontStyle]::Bold)
$fontLog   = New-Object System.Drawing.Font("Consolas", 9.5)

$penWhite  = New-Object System.Drawing.Pen($cWhite, 3)
$penSusie  = New-Object System.Drawing.Pen($cSusie, 2)
$penWeird  = New-Object System.Drawing.Pen($cWeird, 2)
$penSubtle = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(65, 255, 255, 255), 1)

$script:uiState = @{
    HpPercent           = 100
    HpColor             = $cSusie
    IsBusy              = $false
    LastMoveSfxTick     = 0L
    SuppressTargetEvent = $false
}

function Enable-DoubleBuffer ($ctrl) {
    $prop = $ctrl.GetType().GetProperty("DoubleBuffered", [System.Reflection.BindingFlags] "Instance,NonPublic")
    if ($prop) { $prop.SetValue($ctrl, $true, $null) }
}

function Play-Sfx ($type) {
    if ($type -eq "move") {
        $nowTick = [DateTime]::UtcNow.Ticks
        if (($nowTick - $script:uiState.LastMoveSfxTick) -lt 600000L) { return }
        $script:uiState.LastMoveSfxTick = $nowTick
    }
    switch ($type) {
        "move"   { [SusieAudio]::PlayNotesAsync([int[]]@(440), [int[]]@(18)) }
        "select" { [SusieAudio]::PlayNotesAsync([int[]]@(660, 880), [int[]]@(32, 42)) }
        "save"   { [SusieAudio]::PlayNotesAsync([int[]]@(523, 659, 784, 1046), [int[]]@(38, 38, 48, 75)) }
        "warn"   { [SusieAudio]::PlayNotesAsync([int[]]@(220, 160), [int[]]@(65, 100)) }
        "weird"  { [SusieAudio]::PlayNotesAsync([int[]]@(330, 247, 185), [int[]]@(55, 55, 110)) }
    }
}

$form = New-Object System.Windows.Forms.Form
$form.Text = "DELTARUNE // ADB & Fastboot AIO - Thinh.Susie"
$form.ClientSize = New-Object System.Drawing.Size(940, 646)
$form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = "FixedDialog"
$form.MaximizeBox = $false
$form.KeyPreview = $true
$form.BackColor = $cBlack
$form.ForeColor = $cWhite
$form.AllowDrop = $true
Enable-DoubleBuffer $form

$form.Add_HandleCreated({
    $useDarkMode = 1
    [void][DwmApi]::DwmSetWindowAttribute($form.Handle, 20, [ref]$useDarkMode, 4)
})

$form.Add_Paint({
    param($s, $e)
    $g = $e.Graphics
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::None

    $g.DrawRectangle($penWhite, 12, 12, 492, 622)
    $g.DrawLine($penSubtle, 22, 184, 494, 184)
    $g.DrawLine($penSubtle, 22, 262, 494, 262)
    $g.DrawLine($penSubtle, 22, 338, 494, 338)
    $g.DrawLine($penSubtle, 22, 380, 494, 380)
    $g.DrawLine($penSubtle, 22, 458, 494, 458)
    $g.DrawLine($penSubtle, 22, 534, 494, 534)

    $g.DrawRectangle($penWeird, 514, 12, 414, 70)
    $g.DrawRectangle($penSusie, 514, 90, 414, 34)
    $g.DrawRectangle($penWhite, 514, 132, 414, 502)
})

$txtOutput = New-Object System.Windows.Forms.RichTextBox
$txtOutput.Location = New-Object System.Drawing.Point(522, 140)
$txtOutput.Size = New-Object System.Drawing.Size(398, 486)
$txtOutput.ReadOnly = $true
$txtOutput.BorderStyle = "None"
$txtOutput.BackColor = $cBlack
$txtOutput.ForeColor = $cWhite
$txtOutput.Font = $fontLog
$txtOutput.DetectUrls = $false
$txtOutput.ScrollBars = [System.Windows.Forms.RichTextBoxScrollBars]::Vertical
$txtOutput.Text = "* You encountered ADB & Fastboot AIO Tool!`r`n* Shell: PowerShell $($PSVersionTable.PSVersion)`r`n* Dir: $script:CurrentDir`r`n* Shortcuts: [F5] Scan | [Ctrl+S] Save | [Ctrl+L] Mercy`r`n`r`n"
$form.Controls.Add($txtOutput)

function Append-Log ($text, $color = $cWhite) {
    if ($txtOutput.IsDisposed) { return }
    $txtOutput.SelectionStart = $txtOutput.TextLength
    $txtOutput.SelectionLength = 0
    $txtOutput.SelectionColor = $color
    $txtOutput.AppendText($text)
    $txtOutput.SelectionColor = $cWhite
    $txtOutput.ScrollToCaret()
}

$lblParty = New-Object System.Windows.Forms.Label
$lblParty.Text = "SUSIE   LV 2   STATUS: READY"
$lblParty.Location = New-Object System.Drawing.Point(522, 99)
$lblParty.Size = New-Object System.Drawing.Size(214, 18)
$lblParty.Font = $fontGame
$lblParty.ForeColor = $cSusie
$lblParty.BackColor = $cBlack
$form.Controls.Add($lblParty)

$lblHpText = New-Object System.Windows.Forms.Label
$lblHpText.Text = "HP"
$lblHpText.Location = New-Object System.Drawing.Point(738, 99)
$lblHpText.Size = New-Object System.Drawing.Size(24, 18)
$lblHpText.Font = $fontGame
$lblHpText.ForeColor = $cYellow
$lblHpText.BackColor = $cBlack
$form.Controls.Add($lblHpText)

$hpPanel = New-Object System.Windows.Forms.Panel
$hpPanel.Location = New-Object System.Drawing.Point(766, 99)
$hpPanel.Size = New-Object System.Drawing.Size(152, 16)
$hpPanel.BackColor = $cDarkRed
Enable-DoubleBuffer $hpPanel
$hpPanel.Add_Paint({
    param($s, $e)
    $g = $e.Graphics
    $fillWidth = [int](($hpPanel.Width * $script:uiState.HpPercent) / 100)
    if ($fillWidth -gt 0) {
        $brush = New-Object System.Drawing.SolidBrush($script:uiState.HpColor)
        $g.FillRectangle($brush, 0, 0, $fillWidth, $hpPanel.Height)
        $brush.Dispose()
    }
    $borderPen = New-Object System.Drawing.Pen($cWhite, 1)
    $g.DrawRectangle($borderPen, 0, 0, $hpPanel.Width - 1, $hpPanel.Height - 1)
    $borderPen.Dispose()
})
$form.Controls.Add($hpPanel)

function Update-HpBar ($percent, $color) {
    if ($hpPanel.IsDisposed) { return }
    $script:uiState.HpPercent = [Math]::Max(0, [Math]::Min(100, $percent))
    $script:uiState.HpColor = $color
    $hpPanel.Invalidate()
}

$lblAdbConn = New-Object System.Windows.Forms.Label
$lblAdbConn.Text = "ADB: Not connected"
$lblAdbConn.Location = New-Object System.Drawing.Point(522, 20)
$lblAdbConn.Size = New-Object System.Drawing.Size(200, 18)
$lblAdbConn.Font = $fontSmall
$lblAdbConn.ForeColor = $cDimText
$lblAdbConn.BackColor = $cBlack
$form.Controls.Add($lblAdbConn)

$lblFbConn = New-Object System.Windows.Forms.Label
$lblFbConn.Text = "Fastboot: Not connected"
$lblFbConn.Location = New-Object System.Drawing.Point(724, 20)
$lblFbConn.Size = New-Object System.Drawing.Size(196, 18)
$lblFbConn.Font = $fontSmall
$lblFbConn.ForeColor = $cDimText
$lblFbConn.BackColor = $cBlack
$form.Controls.Add($lblFbConn)

$lblTarget = New-Object System.Windows.Forms.Label
$lblTarget.Text = "TARGET:"
$lblTarget.Location = New-Object System.Drawing.Point(522, 48)
$lblTarget.Size = New-Object System.Drawing.Size(58, 18)
$lblTarget.Font = $fontSmall
$lblTarget.ForeColor = $cWhite
$lblTarget.BackColor = $cBlack
$form.Controls.Add($lblTarget)

$cmbTarget = New-Object System.Windows.Forms.ComboBox
$cmbTarget.Location = New-Object System.Drawing.Point(582, 45)
$cmbTarget.Size = New-Object System.Drawing.Size(198, 24)
$cmbTarget.Font = $fontSmall
$cmbTarget.BackColor = $cPanelBg
$cmbTarget.ForeColor = $cWeird
$cmbTarget.FlatStyle = "Flat"
$cmbTarget.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
[void]$cmbTarget.Items.Add("Auto (Default)")
$cmbTarget.SelectedIndex = 0
$cmbTarget.Add_SelectedIndexChanged({
    if ($script:uiState.SuppressTargetEvent) { return }
    $sel = [string]$cmbTarget.SelectedItem
    if ([string]::IsNullOrWhiteSpace($sel) -or $sel -eq "Auto (Default)") {
        $script:SelectedAdbSerial = ""
        $script:SelectedFastbootSerial = ""
    } elseif ($sel -match "^\[(ADB|FB)\]\s+(\S+)") {
        if ($Matches[1] -eq "ADB") {
            $script:SelectedAdbSerial = $Matches[2]
            $script:SelectedFastbootSerial = ""
        } else {
            $script:SelectedFastbootSerial = $Matches[2]
            $script:SelectedAdbSerial = ""
        }
    }
})
$form.Controls.Add($cmbTarget)

function Refresh-TargetDropdown ($conn) {
    $targetPrefix = ""
    $targetSerial = ""
    if (-not [string]::IsNullOrWhiteSpace($script:SelectedAdbSerial)) {
        $targetPrefix = "ADB"
        $targetSerial = $script:SelectedAdbSerial
    } elseif (-not [string]::IsNullOrWhiteSpace($script:SelectedFastbootSerial)) {
        $targetPrefix = "FB"
        $targetSerial = $script:SelectedFastbootSerial
    }

    $desired = New-Object System.Collections.Generic.List[string]
    $desired.Add("Auto (Default)")
    foreach ($d in $conn.AdbDevices) {
        $desired.Add("[ADB] $($d.Serial) ($($d.State))")
    }
    foreach ($d in $conn.FastbootDevices) {
        $desired.Add("[FB] $($d.Serial) ($($d.State))")
    }

    $matchedIdx = 0
    if (-not [string]::IsNullOrWhiteSpace($targetSerial)) {
        for ($i = 1; $i -lt $desired.Count; $i++) {
            $entry = $desired[$i]
            if ($targetPrefix -and $entry -match ("^\[" + [regex]::Escape($targetPrefix) + "\]\s+" + [regex]::Escape($targetSerial) + "\s")) {
                $matchedIdx = $i
                break
            }
        }
        if ($matchedIdx -eq 0) {
            $desired.Add("[$targetPrefix] $targetSerial (offline)")
            $matchedIdx = $desired.Count - 1
        }
    }

    $same = ($cmbTarget.Items.Count -eq $desired.Count)
    if ($same) {
        for ($i = 0; $i -lt $desired.Count; $i++) {
            if ([string]$cmbTarget.Items[$i] -ne $desired[$i]) {
                $same = $false
                break
            }
        }
    }

    $script:uiState.SuppressTargetEvent = $true
    try {
        if (-not $same) {
            $cmbTarget.BeginUpdate()
            $cmbTarget.Items.Clear()
            foreach ($item in $desired) { [void]$cmbTarget.Items.Add($item) }
            $cmbTarget.EndUpdate()
        }
        if ($cmbTarget.SelectedIndex -ne $matchedIdx) {
            $cmbTarget.SelectedIndex = $matchedIdx
        }
    } finally {
        $script:uiState.SuppressTargetEvent = $false
    }
}

function Update-ConnectionStatus ($logResult = $false) {
    if ($form.IsDisposed) { return }
    $conn = Get-ConnectionStatus
    $lblAdbConn.Text = "ADB: $($conn.AdbSummaryText)"
    $lblAdbConn.ForeColor = switch ($conn.AdbSeverity) {
        "ok" { $cWeird }
        "warn" { $cYellow }
        default { $cDimText }
    }

    $lblFbConn.Text = "Fastboot: $($conn.FastbootSummaryText)"
    $lblFbConn.ForeColor = if ($conn.FastbootConnected) { $cYellow } else { $cDimText }

    Refresh-TargetDropdown $conn

    if ($logResult) {
        Append-Log "* Scan -> $($lblAdbConn.Text) | $($lblFbConn.Text)`r`n`r`n" $cWeird
    }
}

function Show-DeltaruneDialog ($titleText, $bodyText, $isWeird = $false) {
    if ($isWeird) { Play-Sfx "weird" } else { Play-Sfx "warn" }
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = $titleText
    $dlg.Size = New-Object System.Drawing.Size(440, 224)
    $dlg.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
    $dlg.StartPosition = "CenterParent"
    $dlg.FormBorderStyle = "None"
    $dlg.KeyPreview = $true
    $dlg.BackColor = $cBlack
    $dlg.ForeColor = $cWhite
    Enable-DoubleBuffer $dlg

    $borderCol = if ($isWeird) { $cWeird } else { $cWhite }
    $dlg.Add_Paint({
        param($s, $e)
        $pen = New-Object System.Drawing.Pen($borderCol, 3)
        $e.Graphics.DrawRectangle($pen, 2, 2, $dlg.Width - 5, $dlg.Height - 5)
        $pen.Dispose()
    }.GetNewClosure())

    $lblHeader = New-Object System.Windows.Forms.Label
    $lblHeader.Text = "[ $titleText ]"
    $lblHeader.Location = New-Object System.Drawing.Point(20, 14)
    $lblHeader.Size = New-Object System.Drawing.Size(400, 18)
    $lblHeader.Font = $fontSmall
    $lblHeader.ForeColor = if ($isWeird) { $cWeird } else { $cYellow }
    $lblHeader.BackColor = $cBlack
    $dlg.Controls.Add($lblHeader)

    $lblMsg = New-Object System.Windows.Forms.Label
    $lblMsg.Text = "* " + $bodyText
    $lblMsg.Location = New-Object System.Drawing.Point(20, 36)
    $lblMsg.Size = New-Object System.Drawing.Size(400, 118)
    $lblMsg.Font = $fontGame
    $lblMsg.ForeColor = if ($isWeird) { $cWeird } else { $cWhite }
    $lblMsg.BackColor = $cBlack
    $dlg.Controls.Add($lblMsg)

    $btnProceed = New-Object System.Windows.Forms.Button
    $btnProceed.Text = "Proceed"
    $btnProceed.Location = New-Object System.Drawing.Point(68, 166)
    $btnProceed.Size = New-Object System.Drawing.Size(130, 36)
    $btnProceed.BackColor = $cBlack
    $btnProceed.FlatStyle = "Flat"
    $btnProceed.FlatAppearance.BorderColor = $cYellow
    $btnProceed.FlatAppearance.BorderSize = 2
    $btnProceed.FlatAppearance.MouseOverBackColor = $cHoverBg
    $btnProceed.ForeColor = $cYellow
    $btnProceed.Font = $fontGame
    $btnProceed.DialogResult = [System.Windows.Forms.DialogResult]::Yes
    $btnProceed.Add_MouseEnter({ Play-Sfx "move" })
    $dlg.Controls.Add($btnProceed)

    $btnCancel = New-Object System.Windows.Forms.Button
    $btnCancel.Text = "Do not"
    $btnCancel.Location = New-Object System.Drawing.Point(242, 166)
    $btnCancel.Size = New-Object System.Drawing.Size(130, 36)
    $btnCancel.BackColor = $cBlack
    $btnCancel.FlatStyle = "Flat"
    $btnCancel.FlatAppearance.BorderColor = $cWhite
    $btnCancel.FlatAppearance.BorderSize = 2
    $btnCancel.FlatAppearance.MouseOverBackColor = $cHoverBg
    $btnCancel.ForeColor = $cWhite
    $btnCancel.Font = $fontGame
    $btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::No
    $btnCancel.Add_MouseEnter({ Play-Sfx "move" })
    $dlg.Controls.Add($btnCancel)

    $dlg.AcceptButton = $btnProceed
    $dlg.CancelButton = $btnCancel
    $dlg.Add_KeyDown({
        param($s, $e)
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape) {
            $e.SuppressKeyPress = $true
            $dlg.DialogResult = [System.Windows.Forms.DialogResult]::No
            $dlg.Close()
        }
    })

    $confirmed = ($dlg.ShowDialog($form) -eq [System.Windows.Forms.DialogResult]::Yes)
    $dlg.Dispose()
    return $confirmed
}

function Show-DeltaruneInputDialog ($titleText, $promptText, $defaultText = "") {
    Play-Sfx "select"
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = $titleText
    $dlg.Size = New-Object System.Drawing.Size(440, 194)
    $dlg.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
    $dlg.StartPosition = "CenterParent"
    $dlg.FormBorderStyle = "None"
    $dlg.KeyPreview = $true
    $dlg.BackColor = $cBlack
    $dlg.ForeColor = $cWhite
    Enable-DoubleBuffer $dlg

    $dlg.Add_Paint({
        param($s, $e)
        $pen = New-Object System.Drawing.Pen($cWeird, 3)
        $e.Graphics.DrawRectangle($pen, 2, 2, $dlg.Width - 5, $dlg.Height - 5)
        $pen.Dispose()
    })

    $lblHeader = New-Object System.Windows.Forms.Label
    $lblHeader.Text = "[ $titleText ]"
    $lblHeader.Location = New-Object System.Drawing.Point(20, 14)
    $lblHeader.Size = New-Object System.Drawing.Size(400, 18)
    $lblHeader.Font = $fontSmall
    $lblHeader.ForeColor = $cWeird
    $lblHeader.BackColor = $cBlack
    $dlg.Controls.Add($lblHeader)

    $lblPrompt = New-Object System.Windows.Forms.Label
    $lblPrompt.Text = "* " + $promptText
    $lblPrompt.Location = New-Object System.Drawing.Point(20, 38)
    $lblPrompt.Size = New-Object System.Drawing.Size(400, 42)
    $lblPrompt.Font = $fontGame
    $lblPrompt.ForeColor = $cWhite
    $lblPrompt.BackColor = $cBlack
    $dlg.Controls.Add($lblPrompt)

    $txtIn = New-Object System.Windows.Forms.TextBox
    $txtIn.Text = $defaultText
    $txtIn.Location = New-Object System.Drawing.Point(20, 88)
    $txtIn.Size = New-Object System.Drawing.Size(400, 24)
    $txtIn.Font = $fontGame
    $txtIn.BackColor = $cPanelBg
    $txtIn.ForeColor = $cYellow
    $txtIn.BorderStyle = "FixedSingle"
    $dlg.Controls.Add($txtIn)

    $btnOk = New-Object System.Windows.Forms.Button
    $btnOk.Text = "Confirm"
    $btnOk.Location = New-Object System.Drawing.Point(68, 134)
    $btnOk.Size = New-Object System.Drawing.Size(130, 36)
    $btnOk.BackColor = $cBlack
    $btnOk.FlatStyle = "Flat"
    $btnOk.FlatAppearance.BorderColor = $cYellow
    $btnOk.FlatAppearance.BorderSize = 2
    $btnOk.FlatAppearance.MouseOverBackColor = $cHoverBg
    $btnOk.ForeColor = $cYellow
    $btnOk.Font = $fontGame
    $btnOk.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $dlg.Controls.Add($btnOk)

    $btnCancel = New-Object System.Windows.Forms.Button
    $btnCancel.Text = "Cancel"
    $btnCancel.Location = New-Object System.Drawing.Point(242, 134)
    $btnCancel.Size = New-Object System.Drawing.Size(130, 36)
    $btnCancel.BackColor = $cBlack
    $btnCancel.FlatStyle = "Flat"
    $btnCancel.FlatAppearance.BorderColor = $cWhite
    $btnCancel.FlatAppearance.BorderSize = 2
    $btnCancel.FlatAppearance.MouseOverBackColor = $cHoverBg
    $btnCancel.ForeColor = $cWhite
    $btnCancel.Font = $fontGame
    $btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $dlg.Controls.Add($btnCancel)

    $dlg.AcceptButton = $btnOk
    $dlg.CancelButton = $btnCancel

    $resText = $null
    if ($dlg.ShowDialog($form) -eq [System.Windows.Forms.DialogResult]::OK) {
        $resText = $txtIn.Text.Trim()
    }
    $dlg.Dispose()
    return $resText
}

function Execute-ProcessWithProgress ($exePath, $arguments, $failurePattern = "") {
    if (-not (Test-Path $exePath)) {
        Append-Log "* Error: File not found at $exePath`r`n`r`n" $cYellow
        $lblParty.Text = "SUSIE   LV 2   STATUS: ERROR"
        $lblParty.ForeColor = $cYellow
        Update-HpBar 15 $cYellow
        return [PSCustomObject]@{ Success = $false; ExitCode = -1; Output = "" }
    }

    $script:uiState.IsBusy = $true
    $cmbTarget.Enabled = $false
    $lblParty.Text = "SUSIE   LV 2   STATUS: ACTING..."
    $lblParty.ForeColor = $cSusie
    Update-HpBar 30 $cOrange
    [System.Windows.Forms.Application]::DoEvents()

    try {
        $tickCallback = {
            param($prog)
            if (-not $form.IsDisposed) {
                Update-HpBar $prog $cOrange
                [System.Windows.Forms.Application]::DoEvents()
            }
        }
        $res = Invoke-ToolProcess -ExePath $exePath -Arguments $arguments -OnTick $tickCallback -FailurePattern $failurePattern

        if (-not $res.Success) {
            $lblParty.Text = "SUSIE   LV 2   STATUS: HURT!"
            $lblParty.ForeColor = $cYellow
            Update-HpBar 25 $cYellow
        } else {
            $lblParty.Text = "SUSIE   LV 2   STATUS: READY"
            $lblParty.ForeColor = $cSusie
            Update-HpBar 100 $cSusie
        }
        if (-not $form.IsDisposed) {
            [System.Windows.Forms.Application]::DoEvents()
        }
        return $res
    } finally {
        $script:uiState.IsBusy = $false
        if (-not $cmbTarget.IsDisposed) { $cmbTarget.Enabled = $true }
    }
}

function Run-LocalCommand ($toolType, $argsList, $showRawOutput = $true) {
    $exeToRun = Resolve-ToolExecutable -ToolType $toolType
    $finalArgs = Build-ToolArguments -ToolType $toolType -Arguments $argsList
    $failPattern = Get-KnownToolFailurePattern -ToolType $toolType -Arguments $finalArgs
    Append-Log "* Susie used $toolType $finalArgs!`r`n" $cSusie

    $res = Execute-ProcessWithProgress $exeToRun $finalArgs $failPattern
    if ($showRawOutput) {
        if ([string]::IsNullOrWhiteSpace($res.Output)) {
            if ($res.Success) {
                Append-Log "* Done.`r`n`r`n" $cDimText
            } else {
                Append-Log "* Command failed (exit code $($res.ExitCode)).`r`n`r`n" $cYellow
            }
        } else {
            $logCol = if ($res.Success) { $cWhite } else { $cYellow }
            Append-Log "$($res.Output)`r`n`r`n" $logCol
        }
    }
    if ($toolType -eq "adb" -or $toolType -eq "fastboot") {
        Update-ConnectionStatus $false
    }
    return $res.Output
}

function Save-CurrentLog {
    $sfd = New-Object System.Windows.Forms.SaveFileDialog
    $sfd.Filter = "Text Log (*.txt)|*.txt"
    $sfd.FileName = "Deltarune_ADB_Log_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".txt"
    if ($sfd.ShowDialog() -eq "OK") {
        [System.IO.File]::WriteAllText($sfd.FileName, $txtOutput.Text)
        Play-Sfx "save"
        Append-Log "* File saved.`r`n`r`n" $cYellow
    }
}

function Clear-MercyLog {
    $txtOutput.Clear()
    Append-Log "* You spared the log output.`r`n* Select an ACT to begin.`r`n`r`n" $cWhite
    $lblParty.Text = "SUSIE   LV 2   STATUS: READY"
    $lblParty.ForeColor = $cSusie
    Update-HpBar 100 $cSusie
    Update-ConnectionStatus $false
}

function Create-Button ($text, $x, $y, $w, $h, $action, $styleType = "normal", $useSmallFont = $false) {
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = $text
    $btn.Location = New-Object System.Drawing.Point($x, $y)
    $btn.Size = New-Object System.Drawing.Size($w, $h)
    $btn.BackColor = $cBlack

    $baseColor = switch ($styleType) {
        "danger" { $cSusie }
        "weird"  { $cWeird }
        "save"   { $cYellow }
        default  { $cOrange }
    }

    $btn.ForeColor = $baseColor
    $btn.Font = if ($useSmallFont) { $fontSmall } else { $fontGame }
    $btn.FlatStyle = "Flat"
    $btn.FlatAppearance.BorderSize = 2
    $btn.FlatAppearance.BorderColor = $baseColor
    $btn.FlatAppearance.MouseOverBackColor = $cHoverBg
    $btn.Tag = $baseColor

    $uiState = $script:uiState

    $btn.Add_MouseEnter({
        Play-Sfx "move"
        $this.ForeColor = $cYellow
        $this.FlatAppearance.BorderColor = $cYellow
    })
    $btn.Add_MouseLeave({
        $this.ForeColor = $this.Tag
        $this.FlatAppearance.BorderColor = $this.Tag
    })
    $btn.Add_Click({
        if ($uiState.IsBusy) {
            Play-Sfx "warn"
            return
        }
        if ($styleType -ne "save") { Play-Sfx "select" }
        & $action
    }.GetNewClosure())

    $form.Controls.Add($btn)
    return $btn
}

Create-Button "Scan" 786 44 62 26 {
    Update-ConnectionStatus $true
} "weird" $true

Create-Button "Fix ADB" 854 44 66 26 {
    $script:uiState.IsBusy = $true
    $cmbTarget.Enabled = $false
    Append-Log "* Running ADB Doctor (restart server & check USB drivers)...`r`n" $cWeird
    $lblParty.Text = "SUSIE   LV 2   STATUS: ACTING..."
    $lblParty.ForeColor = $cWeird
    Update-HpBar 45 $cWeird
    [System.Windows.Forms.Application]::DoEvents()
    try {
        $doc = Invoke-AdbDoctor
        Append-Log "$($doc.Report)`r`n`r`n" $cWhite
        Update-ConnectionStatus $false
        $lblParty.Text = "SUSIE   LV 2   STATUS: READY"
        $lblParty.ForeColor = $cSusie
        Update-HpBar 100 $cSusie
    } finally {
        $script:uiState.IsBusy = $false
        if (-not $cmbTarget.IsDisposed) { $cmbTarget.Enabled = $true }
    }
} "normal" $true

Create-Button "Reboot Sys" 22  22 113 34 { [void](Run-LocalCommand "adb" "reboot") }
Create-Button "Recovery"   141 22 113 34 { [void](Run-LocalCommand "adb" "reboot recovery") }
Create-Button "Bootloader" 260 22 113 34 { [void](Run-LocalCommand "adb" "reboot bootloader") }
Create-Button "Fastbootd"  379 22 115 34 { [void](Run-LocalCommand "adb" "reboot fastboot") }

Create-Button "FB Reboot"  22  62 232 34 { [void](Run-LocalCommand "fastboot" "reboot") }
Create-Button "BL Status"  262 62 232 34 { [void](Run-LocalCommand "fastboot" "getvar all") }

Create-Button "UNLOCK BOOTLOADER" 22 102 232 34 {
    if (Show-DeltaruneDialog "WARNING" "Unlocking the bootloader will ERASE ALL DATA on your device.`r`n`r`nAre you sure you want to continue?") {
        [void](Run-LocalCommand "fastboot" "flashing unlock")
    }
} "danger"
Create-Button "RELOCK BOOTLOADER" 262 102 232 34 {
    if (Show-DeltaruneDialog "WARNING" "Relocking the bootloader may BRICK your device if modified firmware is installed.`r`n`r`nProceed anyway?") {
        [void](Run-LocalCommand "fastboot" "flashing lock")
    }
} "danger"

Create-Button "Check Slot" 22 142 116 34 {
    [void](Run-LocalCommand "fastboot" "getvar current-slot")
}
Create-Button "Slot A (Normal)" 146 142 170 34 {
    if (Show-DeltaruneDialog "SAVE FILE 1" "Switch active partition to SLOT A (Normal Route)?") {
        [void](Run-LocalCommand "fastboot" "--set-active=a")
    }
}
Create-Button "Slot B (Weird)" 324 142 170 34 {
    if (Show-DeltaruneDialog "WEIRD ROUTE" "Switch active partition to SLOT B (Weird Route)?`r`n`r`nProceed?" $true) {
        [void](Run-LocalCommand "fastboot" "--set-active=b")
    }
} "weird"

Create-Button "Install APK" 22 192 112 28 {
    $ofd = New-Object System.Windows.Forms.OpenFileDialog
    $ofd.Filter = "APK Files (*.apk)|*.apk"
    if ($ofd.ShowDialog() -eq "OK") {
        [void](Run-LocalCommand "adb" ("install -r " + (Format-QuotedPath -Path $ofd.FileName)))
    }
} "normal" $true

Create-Button "ADB Sideload" 140 192 112 28 {
    $ofd = New-Object System.Windows.Forms.OpenFileDialog
    $ofd.Filter = "ZIP Packages (*.zip)|*.zip"
    if ($ofd.ShowDialog() -eq "OK") {
        [void](Run-LocalCommand "adb" ("sideload " + (Format-QuotedPath -Path $ofd.FileName)))
    }
} "normal" $true

$cmbPart = New-Object System.Windows.Forms.ComboBox
$cmbPart.Location = New-Object System.Drawing.Point(258, 193)
$cmbPart.Size = New-Object System.Drawing.Size(114, 26)
$cmbPart.Font = $fontSmall
$cmbPart.BackColor = $cPanelBg
$cmbPart.ForeColor = $cWhite
$cmbPart.FlatStyle = "Flat"
$cmbPart.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
[void]$cmbPart.Items.AddRange(@("recovery", "boot", "init_boot", "vbmeta", "vendor_boot", "system", "super"))
$cmbPart.SelectedIndex = 0
$form.Controls.Add($cmbPart)

Create-Button "Flash IMG" 378 192 116 28 {
    $ofd = New-Object System.Windows.Forms.OpenFileDialog
    $ofd.Filter = "Image Files (*.img)|*.img"
    if ($ofd.ShowDialog() -eq "OK") {
        $part = $cmbPart.Text
        if (Show-DeltaruneDialog "FLASH IMAGE" "Flash $($ofd.SafeFileName) to [$part] partition?`r`n`r`nProceed?") {
            [void](Run-LocalCommand "fastboot" ("flash $part " + (Format-QuotedPath -Path $ofd.FileName)))
        }
    }
} "normal" $true

Create-Button "Push File" 22 226 152 28 {
    $ofd = New-Object System.Windows.Forms.OpenFileDialog
    $ofd.Filter = "All Files (*.*)|*.*"
    if ($ofd.ShowDialog() -eq "OK") {
        $remoteDest = Show-DeltaruneInputDialog "PUSH FILE" "Target folder on Android device:" "/sdcard/Download/"
        if (-not [string]::IsNullOrWhiteSpace($remoteDest)) {
            [void](Run-LocalCommand "adb" ("push " + (Format-QuotedPath -Path $ofd.FileName) + ' "' + $remoteDest.Trim().Trim('"') + '"'))
        }
    }
} "normal" $true

Create-Button "Pull File" 182 226 152 28 {
    $remoteSrc = Show-DeltaruneInputDialog "PULL FILE" "Enter full path on device to pull:" "/sdcard/Download/"
    if (-not [string]::IsNullOrWhiteSpace($remoteSrc)) {
        $pullDir = Join-Path $script:CurrentDir "PulledFiles"
        if (-not (Test-Path $pullDir)) { [void](New-Item -ItemType Directory -Path $pullDir -Force) }
        [void](Run-LocalCommand "adb" ('pull "' + $remoteSrc.Trim().Trim('"') + '" ' + (Format-QuotedPath -Path $pullDir)))
    }
} "normal" $true

Create-Button "Dump Logcat" 342 226 152 28 {
    $script:uiState.IsBusy = $true
    $cmbTarget.Enabled = $false
    Append-Log "* Susie dumped system logcat...`r`n" $cSusie
    $lblParty.Text = "SUSIE   LV 2   STATUS: DUMPING..."
    $lblParty.ForeColor = $cSusie
    Update-HpBar 50 $cOrange
    [System.Windows.Forms.Application]::DoEvents()
    try {
        $res = Invoke-LogcatDump
        if ($res.Success) {
            Append-Log "* $($res.Message)`r`n`r`n" $cYellow
            $lblParty.Text = "SUSIE   LV 2   STATUS: READY"
            $lblParty.ForeColor = $cSusie
            Update-HpBar 100 $cSusie
        } else {
            Append-Log "* $($res.Message)`r`n`r`n" $cYellow
            $lblParty.Text = "SUSIE   LV 2   STATUS: HURT!"
            $lblParty.ForeColor = $cYellow
            Update-HpBar 25 $cYellow
        }
    } finally {
        $script:uiState.IsBusy = $false
        if (-not $cmbTarget.IsDisposed) { $cmbTarget.Enabled = $true }
    }
} "weird" $true

$lblWifi = New-Object System.Windows.Forms.Label
$lblWifi.Text = "WI-FI IP:"
$lblWifi.Location = New-Object System.Drawing.Point(22, 274)
$lblWifi.Size = New-Object System.Drawing.Size(72, 18)
$lblWifi.Font = $fontSmall
$lblWifi.ForeColor = $cWhite
$lblWifi.BackColor = $cBlack
$form.Controls.Add($lblWifi)

$txtIp = New-Object System.Windows.Forms.TextBox
$txtIp.Text = "192.168.1.x:5555"
$txtIp.Location = New-Object System.Drawing.Point(96, 271)
$txtIp.Size = New-Object System.Drawing.Size(178, 24)
$txtIp.Font = $fontSmall
$txtIp.BackColor = $cPanelBg
$txtIp.ForeColor = $cYellow
$txtIp.BorderStyle = "FixedSingle"
$txtIp.Add_KeyDown({
    param($s, $e)
    if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) {
        $e.SuppressKeyPress = $true
        if ($script:uiState.IsBusy) { Play-Sfx "warn"; return }
        $ipVal = $txtIp.Text.Trim()
        if ([string]::IsNullOrWhiteSpace($ipVal) -or $ipVal -eq "192.168.1.x:5555") {
            Play-Sfx "warn"
            Append-Log "* Enter a valid Wi-Fi IP:Port first.`r`n`r`n" $cYellow
            return
        }
        Play-Sfx "select"
        [void](Run-LocalCommand "adb" "connect $ipVal")
    }
})
$form.Controls.Add($txtIp)

Create-Button "Connect" 280 270 104 26 {
    $ipVal = $txtIp.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($ipVal) -or $ipVal -eq "192.168.1.x:5555") {
        Play-Sfx "warn"
        Append-Log "* Enter a valid Wi-Fi IP:Port first.`r`n`r`n" $cYellow
        return
    }
    [void](Run-LocalCommand "adb" "connect $ipVal")
} "normal" $true

Create-Button "Disconnect" 390 270 104 26 {
    $ipVal = $txtIp.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($ipVal) -or $ipVal -eq "192.168.1.x:5555") {
        [void](Run-LocalCommand "adb" "disconnect")
    } else {
        [void](Run-LocalCommand "adb" "disconnect $ipVal")
    }
} "normal" $true

Create-Button "Enable TCP/IP 5555" 22 302 232 28 {
    [void](Run-LocalCommand "adb" "tcpip 5555")
} "normal" $true

Create-Button "Get Wi-Fi IP" 262 302 232 28 {
    $out = Run-LocalCommand "adb" "shell ip route"
    if ($out -match "src\s+(\d+\.\d+\.\d+\.\d+)") {
        $txtIp.Text = $Matches[1] + ":5555"
        Append-Log "* Auto-filled IP: $($txtIp.Text)`r`n`r`n" $cYellow
    }
} "normal" $true

$lblShell = New-Object System.Windows.Forms.Label
$lblShell.Text = "SHELL CMD:"
$lblShell.Location = New-Object System.Drawing.Point(22, 350)
$lblShell.Size = New-Object System.Drawing.Size(80, 18)
$lblShell.Font = $fontSmall
$lblShell.ForeColor = $cWhite
$lblShell.BackColor = $cBlack
$form.Controls.Add($lblShell)

$txtCmd = New-Object System.Windows.Forms.TextBox
$txtCmd.Text = "getprop ro.product.model"
$txtCmd.Location = New-Object System.Drawing.Point(104, 347)
$txtCmd.Size = New-Object System.Drawing.Size(280, 24)
$txtCmd.Font = $fontSmall
$txtCmd.BackColor = $cPanelBg
$txtCmd.ForeColor = $cYellow
$txtCmd.BorderStyle = "FixedSingle"
$txtCmd.Add_KeyDown({
    param($s, $e)
    if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) {
        $e.SuppressKeyPress = $true
        if ($script:uiState.IsBusy) { Play-Sfx "warn"; return }
        if (-not [string]::IsNullOrWhiteSpace($txtCmd.Text)) {
            Play-Sfx "select"
            [void](Run-LocalCommand "adb" "shell $($txtCmd.Text)")
        }
    }
})
$form.Controls.Add($txtCmd)

Create-Button "ACT" 390 346 104 26 {
    if (-not [string]::IsNullOrWhiteSpace($txtCmd.Text)) {
        [void](Run-LocalCommand "adb" "shell $($txtCmd.Text)")
    }
} "normal" $true

Create-Button "Get Battery" 22 388 113 28 {
    $raw = Run-LocalCommand "adb" "shell dumpsys battery" $false
    if (-not [string]::IsNullOrWhiteSpace($raw)) {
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
        Append-Log "* Battery: $level | Status: $statusText | Temp: $tempC`r`n`r`n" $cYellow
    }
} "normal" $true

Create-Button "Dev Info" 141 388 113 28 {
    $model = (Run-LocalCommand "adb" "shell getprop ro.product.model" $false).Trim()
    $brand = (Run-LocalCommand "adb" "shell getprop ro.product.brand" $false).Trim()
    $ver   = (Run-LocalCommand "adb" "shell getprop ro.build.version.release" $false).Trim()
    $patch = (Run-LocalCommand "adb" "shell getprop ro.build.version.security_patch" $false).Trim()
    $bl    = (Run-LocalCommand "adb" "shell getprop ro.boot.vbmeta.device_state" $false).Trim()
    $infoBlock = "Brand: $brand | Model: $model`r`nAndroid: $ver | Patch: $patch`r`nBootloader State: $bl"
    Append-Log "* Device Info:`r`n$infoBlock`r`n`r`n" $cWeird
} "weird" $true

Create-Button "Screen Cap" 260 388 113 28 {
    $script:uiState.IsBusy = $true
    $cmbTarget.Enabled = $false
    Append-Log "* Susie captured screen...`r`n" $cSusie
    $lblParty.Text = "SUSIE   LV 2   STATUS: CAPTURING..."
    $lblParty.ForeColor = $cSusie
    Update-HpBar 50 $cOrange
    [System.Windows.Forms.Application]::DoEvents()

    try {
        $res = Invoke-ScreenCapture
        if ($res.Success) {
            Append-Log "* $($res.Message)`r`n`r`n" $cYellow
            $lblParty.Text = "SUSIE   LV 2   STATUS: READY"
            $lblParty.ForeColor = $cSusie
            Update-HpBar 100 $cSusie
        } else {
            Append-Log "* $($res.Message)`r`n`r`n" $cYellow
            $lblParty.Text = "SUSIE   LV 2   STATUS: HURT!"
            $lblParty.ForeColor = $cYellow
            Update-HpBar 25 $cYellow
        }
    } finally {
        $script:uiState.IsBusy = $false
        if (-not $cmbTarget.IsDisposed) { $cmbTarget.Enabled = $true }
    }
} "normal" $true

Create-Button "Mirror" 379 388 115 28 {
    $scrcpyExe = Resolve-ScrcpyPath
    if ([string]::IsNullOrWhiteSpace($scrcpyExe)) {
        if (Show-DeltaruneDialog "MIRROR TOOL" "scrcpy.exe was not found.`r`n`r`nDownload latest official scrcpy from GitHub now?" $true) {
            $script:uiState.IsBusy = $true
            $cmbTarget.Enabled = $false
            Append-Log "* Downloading official scrcpy...`r`n" $cWeird
            $lblParty.Text = "SUSIE  LV 2  STATUS: LOADING"
            $lblParty.ForeColor = $cWeird
            Update-HpBar 45 $cWeird
            [System.Windows.Forms.Application]::DoEvents()
            try {
                $inst = Install-ScrcpyPackage
                if ($inst.Success) {
                    Append-Log "* $($inst.Message)`r`n" $cYellow
                    $lblParty.Text = "SUSIE   LV 2   STATUS: READY"
                    $lblParty.ForeColor = $cSusie
                    Update-HpBar 100 $cSusie
                } else {
                    Play-Sfx "warn"
                    Append-Log "* $($inst.Message)`r`n`r`n" $cYellow
                    $lblParty.Text = "SUSIE   LV 2   STATUS: HURT!"
                    $lblParty.ForeColor = $cYellow
                    Update-HpBar 25 $cYellow
                    return
                }
            } finally {
                $script:uiState.IsBusy = $false
                if (-not $cmbTarget.IsDisposed) { $cmbTarget.Enabled = $true }
            }
        } else {
            return
        }
    }
    $res = Start-PhoneMirror
    if ($res.Success) {
        Append-Log "* $($res.Message)`r`n`r`n" $cWeird
    } else {
        Play-Sfx "warn"
        Append-Log "* $($res.Message)`r`n`r`n" $cYellow
    }
} "weird" $true

Create-Button "Display Info" 22 422 152 28 {
    $sz = (Run-LocalCommand "adb" "shell wm size" $false).Trim()
    $dn = (Run-LocalCommand "adb" "shell wm density" $false).Trim()
    Append-Log "* Display:`r`n$sz`r`n$dn`r`n`r`n" $cWeird
} "weird" $true

Create-Button "Set DPI" 182 422 152 28 {
    $dpiVal = Show-DeltaruneInputDialog "DISPLAY DPI" "Enter new DPI (e.g. 420) or 'reset':" "reset"
    if (-not [string]::IsNullOrWhiteSpace($dpiVal)) {
        if ($dpiVal -ieq "reset") {
            [void](Run-LocalCommand "adb" "shell wm density reset")
        } elseif ($dpiVal -match "^\d+$") {
            [void](Run-LocalCommand "adb" "shell wm density $dpiVal")
        } else {
            Append-Log "* Invalid DPI value: $dpiVal`r`n`r`n" $cYellow
        }
    }
} "normal" $true

Create-Button "Set Resolution" 342 422 152 28 {
    $resVal = Show-DeltaruneInputDialog "DISPLAY SIZE" "Enter resolution WxH (e.g. 1080x2400) or 'reset':" "reset"
    if (-not [string]::IsNullOrWhiteSpace($resVal)) {
        if ($resVal -ieq "reset") {
            [void](Run-LocalCommand "adb" "shell wm size reset")
        } elseif ($resVal -match "^\d+x\d+$") {
            [void](Run-LocalCommand "adb" "shell wm size $resVal")
        } else {
            Append-Log "* Invalid resolution format: $resVal`r`n`r`n" $cYellow
        }
    }
} "normal" $true

Create-Button "List Sys Apps" 22 466 120 26 {
    $raw = Run-LocalCommand "adb" "shell pm list packages -s" $false
    if (-not [string]::IsNullOrWhiteSpace($raw)) {
        $pkgs = ($raw -split "`r?`n" | ForEach-Object { ($_ -replace "^package:", "").Trim() } | Where-Object { $_ -ne "" } | Sort-Object)
        $filterText = $txtFilter.Text.Trim()
        if (-not [string]::IsNullOrWhiteSpace($filterText)) {
            $pkgs = @($pkgs | Where-Object { $_ -like "*$filterText*" })
        }
        if ($pkgs.Count -gt 0) {
            $joined = ($pkgs -join "`r`n")
            $header = if ($filterText) { "* Found $($pkgs.Count) system apps matching [$filterText]:" } else { "* Found $($pkgs.Count) system apps:" }
            Append-Log "$header`r`n$joined`r`n`r`n" $cWhite
        } else {
            Append-Log "* No system apps matched filter.`r`n`r`n" $cYellow
        }
    }
} "normal" $true

$txtFilter = New-Object System.Windows.Forms.TextBox
$txtFilter.Text = ""
$txtFilter.Location = New-Object System.Drawing.Point(148, 467)
$txtFilter.Size = New-Object System.Drawing.Size(130, 24)
$txtFilter.Font = $fontSmall
$txtFilter.BackColor = $cPanelBg
$txtFilter.ForeColor = $cWeird
$txtFilter.BorderStyle = "FixedSingle"
$form.Controls.Add($txtFilter)

$txtPkg = New-Object System.Windows.Forms.TextBox
$txtPkg.Text = "com.android.chrome"
$txtPkg.Location = New-Object System.Drawing.Point(284, 467)
$txtPkg.Size = New-Object System.Drawing.Size(210, 24)
$txtPkg.Font = $fontSmall
$txtPkg.BackColor = $cPanelBg
$txtPkg.ForeColor = $cSusie
$txtPkg.BorderStyle = "FixedSingle"
$form.Controls.Add($txtPkg)

Create-Button "Disable" 22 498 90 28 {
    $pkg = $txtPkg.Text.Trim()
    if (-not [string]::IsNullOrWhiteSpace($pkg)) {
        if (Show-DeltaruneDialog "SYS APP" "Disable system app [$pkg] for user 0?`r`n`r`nProceed?") {
            [void](Run-LocalCommand "adb" "shell pm disable-user --user 0 $pkg")
        }
    }
} "danger" $true

Create-Button "Enable" 118 498 90 28 {
    $pkg = $txtPkg.Text.Trim()
    if (-not [string]::IsNullOrWhiteSpace($pkg)) {
        [void](Run-LocalCommand "adb" "shell pm enable $pkg")
    }
} "weird" $true

Create-Button "Uninstall U0" 214 498 94 28 {
    $pkg = $txtPkg.Text.Trim()
    if (-not [string]::IsNullOrWhiteSpace($pkg)) {
        if (Show-DeltaruneDialog "UNINSTALL APP" "Uninstall [$pkg] for user 0 (keeps data)?`r`n`r`nProceed?") {
            [void](Run-LocalCommand "adb" "shell pm uninstall -k --user 0 $pkg")
        }
    }
} "danger" $true

Create-Button "Clear Data" 314 498 88 28 {
    $pkg = $txtPkg.Text.Trim()
    if (-not [string]::IsNullOrWhiteSpace($pkg)) {
        if (Show-DeltaruneDialog "CLEAR DATA" "Erase all app data and cache for [$pkg]?`r`n`r`nProceed?") {
            [void](Run-LocalCommand "adb" "shell pm clear $pkg")
        }
    }
} "danger" $true

Create-Button "Force Stop" 408 498 86 28 {
    $pkg = $txtPkg.Text.Trim()
    if (-not [string]::IsNullOrWhiteSpace($pkg)) {
        [void](Run-LocalCommand "adb" "shell am force-stop $pkg")
    }
} "normal" $true

Create-Button "Open CMD" 22 544 113 38 {
    Start-Process "cmd.exe" -ArgumentList ('/k cd /d ' + (Format-QuotedPath -Path $script:CurrentDir))
}

Create-Button "Update" 141 544 113 38 {
    if (Show-DeltaruneDialog "UPDATE TOOL" "Download latest scripts from GitHub?`r`n`r`nProceed?" $true) {
        $script:uiState.IsBusy = $true
        $cmbTarget.Enabled = $false
        Append-Log "* Checking GitHub for updates...`r`n" $cWeird
        [System.Windows.Forms.Application]::DoEvents()
        try {
            $res = Invoke-SelfUpdate
            $col = if ($res.Success) { $cYellow } else { $cSusie }
            Append-Log "* $($res.Message)`r`n`r`n" $col
            if ($res.Success) { Play-Sfx "save" }
        } finally {
            $script:uiState.IsBusy = $false
            if (-not $cmbTarget.IsDisposed) { $cmbTarget.Enabled = $true }
        }
    }
} "weird"

Create-Button "SAVE" 260 544 113 38 {
    Save-CurrentLog
} "save"

Create-Button "MERCY" 379 544 115 38 {
    Clear-MercyLog
}

$lblDropHint = New-Object System.Windows.Forms.Label
$lblDropHint.Text = "* Drag & Drop .apk / .zip / .img anywhere on this window"
$lblDropHint.Location = New-Object System.Drawing.Point(22, 594)
$lblDropHint.Size = New-Object System.Drawing.Size(472, 24)
$lblDropHint.Font = $fontSmall
$lblDropHint.ForeColor = $cDimText
$lblDropHint.BackColor = $cBlack
$form.Controls.Add($lblDropHint)

$form.Add_KeyDown({
    param($s, $e)
    if ($e.KeyCode -eq [System.Windows.Forms.Keys]::F5) {
        $e.SuppressKeyPress = $true
        if (-not $script:uiState.IsBusy) { Update-ConnectionStatus $true }
    } elseif ($e.Control -and $e.KeyCode -eq [System.Windows.Forms.Keys]::S) {
        $e.SuppressKeyPress = $true
        Save-CurrentLog
    } elseif ($e.Control -and $e.KeyCode -eq [System.Windows.Forms.Keys]::L) {
        $e.SuppressKeyPress = $true
        if (-not $script:uiState.IsBusy) { Clear-MercyLog }
    }
})

$form.Add_DragEnter({
    param($s, $e)
    if ($e.Data.GetDataPresent([System.Windows.Forms.DataFormats]::FileDrop)) {
        $e.Effect = [System.Windows.Forms.DragDropEffects]::Copy
    }
})

$form.Add_DragDrop({
    param($s, $e)
    if ($script:uiState.IsBusy) {
        Play-Sfx "warn"
        return
    }
    $files = $e.Data.GetData([System.Windows.Forms.DataFormats]::FileDrop)
    if ($files -and $files.Count -gt 0) {
        $filePath = $files[0]
        $ext = [System.IO.Path]::GetExtension($filePath).ToLower()
        $fileName = [System.IO.Path]::GetFileName($filePath)
        $quotedPath = Format-QuotedPath -Path $filePath
        if ($ext -eq ".apk") {
            if (Show-DeltaruneDialog "ITEM FOUND" "Install dropped APK [$fileName]?`r`n`r`nProceed?") {
                [void](Run-LocalCommand "adb" ("install -r " + $quotedPath))
            }
        } elseif ($ext -eq ".zip") {
            if (Show-DeltaruneDialog "ITEM FOUND" "Sideload dropped ZIP [$fileName]?`r`n`r`nProceed?") {
                [void](Run-LocalCommand "adb" ("sideload " + $quotedPath))
            }
        } elseif ($ext -eq ".img") {
            $part = $cmbPart.Text
            if (Show-DeltaruneDialog "ITEM FOUND" "Flash dropped IMG [$fileName] to [$part]?`r`n`r`nProceed?") {
                [void](Run-LocalCommand "fastboot" ("flash $part " + $quotedPath))
            }
        } else {
            Play-Sfx "warn"
            Append-Log "* Unsupported item: $fileName (Only .apk, .zip, .img)`r`n`r`n" $cYellow
        }
    }
})

$connTimer = New-Object System.Windows.Forms.Timer
$connTimer.Interval = 4000
$connTimer.Add_Tick({
    if (-not $script:uiState.IsBusy -and $form.Visible -and -not $form.IsDisposed) {
        Update-ConnectionStatus $false
    }
})

$form.Add_Shown({
    $lblParty.Text = "SUSIE  LV 2  STATUS: ADB INIT"
    $lblParty.ForeColor = $cWeird
    [System.Windows.Forms.Application]::DoEvents()
    [void](Start-AdbDaemon)
    $lblParty.Text = "SUSIE   LV 2   STATUS: READY"
    $lblParty.ForeColor = $cSusie
    Update-ConnectionStatus $false
    $connTimer.Start()
})

$form.Add_FormClosing({
    param($s, $e)
    if ($script:uiState.IsBusy) {
        $e.Cancel = $true
        Play-Sfx "warn"
        Append-Log "* Wait for the current action to finish before closing.`r`n" $cYellow
    }
})

$form.Add_FormClosed({
    $connTimer.Stop()
    $connTimer.Dispose()
    $fontGame.Dispose()
    $fontSmall.Dispose()
    $fontLog.Dispose()
    $penWhite.Dispose()
    $penSusie.Dispose()
    $penWeird.Dispose()
    $penSubtle.Dispose()
})

[void]$form.ShowDialog()