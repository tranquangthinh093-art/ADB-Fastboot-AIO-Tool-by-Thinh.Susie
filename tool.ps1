Add-Type -AssemblyName System.Windows.Forms;
Add-Type -AssemblyName System.Drawing;

$dwmCode = @"
using System;
using System.Runtime.InteropServices;
public class DwmApi {
    [DllImport("dwmapi.dll")]
    public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);
}
"@
Add-Type -TypeDefinition $dwmCode -Language CSharp;

$exePathSelf = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName;
$candidateDirs = @(
    $PSScriptRoot,
    (Get-Location).Path,
    (Split-Path -Parent $exePathSelf),
    (Join-Path ([Environment]::GetFolderPath("MyDocuments")) "Adb and Fastboot AIO by Thinh.Susie")
) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) };

$currentDir = ($candidateDirs | Where-Object { Test-Path (Join-Path $_ "adb.exe") } | Select-Object -First 1);
if (-not $currentDir) {
    $currentDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path };
}

$adbPath = Join-Path $currentDir "adb.exe";
$fastbootPath = Join-Path $currentDir "fastboot.exe";
$scrcpyLocal = Join-Path $currentDir "scrcpy.exe";

# Bảng màu Deltarune & UI tối chuyên nghiệp
$cBlack    = [System.Drawing.Color]::FromArgb(8, 8, 12);
$cPanelBg  = [System.Drawing.Color]::FromArgb(14, 14, 20);
$cWhite    = [System.Drawing.Color]::White;
$cDimText  = [System.Drawing.Color]::FromArgb(165, 165, 185);
$cYellow   = [System.Drawing.Color]::FromArgb(255, 238, 0);
$cOrange   = [System.Drawing.Color]::FromArgb(255, 165, 20);
$cSusie    = [System.Drawing.Color]::FromArgb(234, 121, 200);
$cWeird    = [System.Drawing.Color]::FromArgb(100, 220, 255);
$cDarkRed  = [System.Drawing.Color]::FromArgb(75, 10, 28);
$cHoverBg  = [System.Drawing.Color]::FromArgb(28, 24, 38);

$fontGame  = New-Object System.Drawing.Font("Consolas", 9.5, [System.Drawing.FontStyle]::Bold);
$fontSmall = New-Object System.Drawing.Font("Consolas", 8.5, [System.Drawing.FontStyle]::Bold);
$fontLog   = New-Object System.Drawing.Font("Consolas", 9.5);

$penWhite  = New-Object System.Drawing.Pen($cWhite, 3);
$penSusie  = New-Object System.Drawing.Pen($cSusie, 2);
$penWeird  = New-Object System.Drawing.Pen($cWeird, 2);
$penSubtle = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(65, 255, 255, 255), 1);

$script:hpPercent = 100;
$script:hpColor = $cSusie;
$script:isBusy = $false;

function Enable-DoubleBuffer ($ctrl) {
    $prop = $ctrl.GetType().GetProperty("DoubleBuffered", [System.Reflection.BindingFlags] "Instance,NonPublic");
    if ($prop) { $prop.SetValue($ctrl, $true, $null); }
}

function Play-Sfx ($type) {
    $action = [Action]{
        try {
            switch ($type) {
                "move"   { [Console]::Beep(440, 18) }
                "select" { [Console]::Beep(660, 32); [Console]::Beep(880, 42) }
                "save"   { [Console]::Beep(523, 38); [Console]::Beep(659, 38); [Console]::Beep(784, 48); [Console]::Beep(1046, 75) }
                "warn"   { [Console]::Beep(220, 65); [Console]::Beep(160, 100) }
                "weird"  { [Console]::Beep(330, 55); [Console]::Beep(247, 55); [Console]::Beep(185, 110) }
            }
        } catch {}
    }.GetNewClosure();
    [void][System.Threading.Tasks.Task]::Run($action);
}

$form = New-Object System.Windows.Forms.Form;
$form.Text = "DELTARUNE // ADB & Fastboot AIO - Thinh.Susie";
$form.ClientSize = New-Object System.Drawing.Size(512, 854);
$form.StartPosition = "CenterScreen";
$form.FormBorderStyle = "FixedDialog";
$form.MaximizeBox = $false;
$form.KeyPreview = $true;
$form.BackColor = $cBlack;
$form.ForeColor = $cWhite;
$form.AllowDrop = $true;
Enable-DoubleBuffer $form;

$form.Add_HandleCreated({
    $useDarkMode = 1;
    [void][DwmApi]::DwmSetWindowAttribute($form.Handle, 20, [ref]$useDarkMode, 4);
});

# Vẽ khung giao diện sắc nét + đường chia nhóm gọn gàng
$form.Add_Paint({
    param($s, $e)
    $g = $e.Graphics;
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::None;

    # Khung ACT chính
    $g.DrawRectangle($penWhite, 12, 12, 488, 474);
    $g.DrawLine($penSubtle, 22, 198, 490, 198);
    $g.DrawLine($penSubtle, 22, 236, 490, 236);
    $g.DrawLine($penSubtle, 22, 310, 490, 310);
    $g.DrawLine($penSubtle, 22, 348, 490, 348);
    $g.DrawLine($penSubtle, 22, 388, 490, 388);
    $g.DrawLine($penSubtle, 22, 428, 490, 428);

    # Ô nhận diện kết nối ADB & Fastboot
    $g.DrawRectangle($penWeird, 12, 494, 488, 34);

    # Thanh Party / HP
    $g.DrawRectangle($penSusie, 12, 536, 488, 34);

    # Khung Console Log
    $g.DrawRectangle($penWhite, 12, 578, 488, 264);
});

$txtOutput = New-Object System.Windows.Forms.RichTextBox;
$txtOutput.Location = New-Object System.Drawing.Point(20, 586);
$txtOutput.Size = New-Object System.Drawing.Size(472, 248);
$txtOutput.ReadOnly = $true;
$txtOutput.BorderStyle = "None";
$txtOutput.BackColor = $cBlack;
$txtOutput.ForeColor = $cWhite;
$txtOutput.Font = $fontLog;
$txtOutput.DetectUrls = $false;
$txtOutput.ScrollBars = [System.Windows.Forms.RichTextBoxScrollBars]::Vertical;
$txtOutput.Text = "* You encountered ADB & Fastboot AIO Tool!`r`n* Dir: $currentDir`r`n* Shortcuts: [F5] Scan | [Ctrl+S] Save | [Ctrl+L] Mercy`r`n`r`n";
$form.Controls.Add($txtOutput);

function Append-Log ($text, $color = $cWhite) {
    $txtOutput.SelectionStart = $txtOutput.TextLength;
    $txtOutput.SelectionLength = 0;
    $txtOutput.SelectionColor = $color;
    $txtOutput.AppendText($text);
    $txtOutput.SelectionColor = $cWhite;
    $txtOutput.ScrollToCaret();
}

$lblParty = New-Object System.Windows.Forms.Label;
$lblParty.Text = "SUSIE   LV 2   STATUS: READY";
$lblParty.Location = New-Object System.Drawing.Point(22, 545);
$lblParty.Size = New-Object System.Drawing.Size(270, 18);
$lblParty.Font = $fontGame;
$lblParty.ForeColor = $cSusie;
$lblParty.BackColor = $cBlack;
$form.Controls.Add($lblParty);

$lblHpText = New-Object System.Windows.Forms.Label;
$lblHpText.Text = "HP";
$lblHpText.Location = New-Object System.Drawing.Point(296, 545);
$lblHpText.Size = New-Object System.Drawing.Size(26, 18);
$lblHpText.Font = $fontGame;
$lblHpText.ForeColor = $cYellow;
$lblHpText.BackColor = $cBlack;
$form.Controls.Add($lblHpText);

$hpPanel = New-Object System.Windows.Forms.Panel;
$hpPanel.Location = New-Object System.Drawing.Point(326, 545);
$hpPanel.Size = New-Object System.Drawing.Size(162, 16);
$hpPanel.BackColor = $cDarkRed;
Enable-DoubleBuffer $hpPanel;
$hpPanel.Add_Paint({
    param($s, $e)
    $g = $e.Graphics;
    $fillWidth = [int](($hpPanel.Width * $script:hpPercent) / 100);
    if ($fillWidth -gt 0) {
        $brush = New-Object System.Drawing.SolidBrush($script:hpColor);
        $g.FillRectangle($brush, 0, 0, $fillWidth, $hpPanel.Height);
        $brush.Dispose();
    }
    $borderPen = New-Object System.Drawing.Pen($cWhite, 1);
    $g.DrawRectangle($borderPen, 0, 0, $hpPanel.Width - 1, $hpPanel.Height - 1);
    $borderPen.Dispose();
});
$form.Controls.Add($hpPanel);

function Update-HpBar ($percent, $color) {
    $script:hpPercent = [Math]::Max(0, [Math]::Min(100, $percent));
    $script:hpColor = $color;
    $hpPanel.Invalidate();
}

# Ô nhận diện trạng thái kết nối ADB & Fastboot
$lblAdbConn = New-Object System.Windows.Forms.Label;
$lblAdbConn.Text = "ADB: Not connected";
$lblAdbConn.Location = New-Object System.Drawing.Point(20, 503);
$lblAdbConn.Size = New-Object System.Drawing.Size(172, 18);
$lblAdbConn.Font = $fontSmall;
$lblAdbConn.ForeColor = $cDimText;
$lblAdbConn.BackColor = $cBlack;
$form.Controls.Add($lblAdbConn);

$lblFbConn = New-Object System.Windows.Forms.Label;
$lblFbConn.Text = "Fastboot: Not connected";
$lblFbConn.Location = New-Object System.Drawing.Point(194, 503);
$lblFbConn.Size = New-Object System.Drawing.Size(222, 18);
$lblFbConn.Font = $fontSmall;
$lblFbConn.ForeColor = $cDimText;
$lblFbConn.BackColor = $cBlack;
$form.Controls.Add($lblFbConn);

function Invoke-QuickProbe ($exePath, $arguments) {
    if (-not (Test-Path $exePath)) { return ""; }
    try {
        $pinfo = New-Object System.Diagnostics.ProcessStartInfo;
        $pinfo.FileName = $exePath;
        $pinfo.Arguments = $arguments;
        $pinfo.RedirectStandardOutput = $true;
        $pinfo.RedirectStandardError = $true;
        $pinfo.UseShellExecute = $false;
        $pinfo.CreateNoWindow = $true;
        $proc = [System.Diagnostics.Process]::Start($pinfo);
        $out = $proc.StandardOutput.ReadToEnd();
        $err = $proc.StandardError.ReadToEnd();
        $proc.WaitForExit();
        return ($out + "`r`n" + $err).Trim();
    } catch {
        return "";
    }
}

function Update-ConnectionStatus ($logResult = $false) {
    $adbOut = Invoke-QuickProbe $adbPath "devices";
    $adbLines = ($adbOut -split "`r?`n" | Where-Object {
        $_ -and ($_ -notmatch "^List of devices attached") -and ($_ -match "\s+device(\s|$)")
    });
    if ($adbLines.Count -gt 0) {
        $lblAdbConn.Text = "ADB: Connected";
        $lblAdbConn.ForeColor = $cWeird;
    } else {
        $lblAdbConn.Text = "ADB: Not connected";
        $lblAdbConn.ForeColor = $cDimText;
    }

    $fbOut = Invoke-QuickProbe $fastbootPath "devices";
    $fbLines = ($fbOut -split "`r?`n" | Where-Object {
        $_ -and ($_ -match "\s+(fastboot|rescue)(\s|$)")
    });
    if ($fbLines.Count -gt 0) {
        $lblFbConn.Text = "Fastboot: Connected";
        $lblFbConn.ForeColor = $cYellow;
    } else {
        $lblFbConn.Text = "Fastboot: Not connected";
        $lblFbConn.ForeColor = $cDimText;
    }

    if ($logResult) {
        Append-Log "* Scan -> $($lblAdbConn.Text) | $($lblFbConn.Text)`r`n`r`n" $cWeird;
    }
}

function Resolve-ScrcpyPath {
    if (Test-Path $scrcpyLocal) { return $scrcpyLocal; }
    $cmd = Get-Command "scrcpy.exe" -ErrorAction SilentlyContinue;
    if ($cmd) { return $cmd.Source; }
    return "";
}

function Show-DeltaruneDialog ($titleText, $bodyText, $isWeird = $false) {
    if ($isWeird) { Play-Sfx "weird" } else { Play-Sfx "warn" }
    $dlg = New-Object System.Windows.Forms.Form;
    $dlg.Text = $titleText;
    $dlg.Size = New-Object System.Drawing.Size(440, 224);
    $dlg.StartPosition = "CenterParent";
    $dlg.FormBorderStyle = "None";
    $dlg.KeyPreview = $true;
    $dlg.BackColor = $cBlack;
    $dlg.ForeColor = $cWhite;
    Enable-DoubleBuffer $dlg;

    $borderCol = if ($isWeird) { $cWeird } else { $cWhite };
    $dlg.Add_Paint({
        param($s, $e)
        $pen = New-Object System.Drawing.Pen($borderCol, 3);
        $e.Graphics.DrawRectangle($pen, 2, 2, $dlg.Width - 5, $dlg.Height - 5);
        $pen.Dispose();
    }.GetNewClosure());

    $lblHeader = New-Object System.Windows.Forms.Label;
    $lblHeader.Text = "[ $titleText ]";
    $lblHeader.Location = New-Object System.Drawing.Point(20, 14);
    $lblHeader.Size = New-Object System.Drawing.Size(400, 18);
    $lblHeader.Font = $fontSmall;
    $lblHeader.ForeColor = if ($isWeird) { $cWeird } else { $cYellow };
    $lblHeader.BackColor = $cBlack;
    $dlg.Controls.Add($lblHeader);

    $lblMsg = New-Object System.Windows.Forms.Label;
    $lblMsg.Text = "* " + $bodyText;
    $lblMsg.Location = New-Object System.Drawing.Point(20, 36);
    $lblMsg.Size = New-Object System.Drawing.Size(400, 118);
    $lblMsg.Font = $fontGame;
    $lblMsg.ForeColor = if ($isWeird) { $cWeird } else { $cWhite };
    $lblMsg.BackColor = $cBlack;
    $dlg.Controls.Add($lblMsg);

    $btnProceed = New-Object System.Windows.Forms.Button;
    $btnProceed.Text = "Proceed";
    $btnProceed.Location = New-Object System.Drawing.Point(68, 166);
    $btnProceed.Size = New-Object System.Drawing.Size(130, 36);
    $btnProceed.BackColor = $cBlack;
    $btnProceed.FlatStyle = "Flat";
    $btnProceed.FlatAppearance.BorderColor = $cYellow;
    $btnProceed.FlatAppearance.BorderSize = 2;
    $btnProceed.FlatAppearance.MouseOverBackColor = $cHoverBg;
    $btnProceed.ForeColor = $cYellow;
    $btnProceed.Font = $fontGame;
    $btnProceed.DialogResult = [System.Windows.Forms.DialogResult]::Yes;
    $btnProceed.Add_MouseEnter({ Play-Sfx "move" });
    $dlg.Controls.Add($btnProceed);

    $btnCancel = New-Object System.Windows.Forms.Button;
    $btnCancel.Text = "Do not";
    $btnCancel.Location = New-Object System.Drawing.Point(242, 166);
    $btnCancel.Size = New-Object System.Drawing.Size(130, 36);
    $btnCancel.BackColor = $cBlack;
    $btnCancel.FlatStyle = "Flat";
    $btnCancel.FlatAppearance.BorderColor = $cWhite;
    $btnCancel.FlatAppearance.BorderSize = 2;
    $btnCancel.FlatAppearance.MouseOverBackColor = $cHoverBg;
    $btnCancel.ForeColor = $cWhite;
    $btnCancel.Font = $fontGame;
    $btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::No;
    $btnCancel.Add_MouseEnter({ Play-Sfx "move" });
    $dlg.Controls.Add($btnCancel);

    $dlg.AcceptButton = $btnProceed;
    $dlg.CancelButton = $btnCancel;
    $dlg.Add_KeyDown({
        param($s, $e)
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape) {
            $e.SuppressKeyPress = $true;
            $dlg.DialogResult = [System.Windows.Forms.DialogResult]::No;
            $dlg.Close();
        }
    });

    return ($dlg.ShowDialog($form) -eq [System.Windows.Forms.DialogResult]::Yes);
}

function Execute-ProcessWithProgress ($exePath, $arguments) {
    if (-not (Test-Path $exePath)) {
        Append-Log "* Error: File not found at $exePath`r`n`r`n" $cYellow;
        $lblParty.Text = "SUSIE   LV 2   STATUS: ERROR";
        $lblParty.ForeColor = $cYellow;
        Update-HpBar 15 $cYellow;
        return "";
    }

    $script:isBusy = $true;
    $lblParty.Text = "SUSIE   LV 2   STATUS: ACTING...";
    $lblParty.ForeColor = $cSusie;
    Update-HpBar 30 $cOrange;
    [System.Windows.Forms.Application]::DoEvents();

    try {
        $pinfo = New-Object System.Diagnostics.ProcessStartInfo;
        $pinfo.FileName = $exePath;
        $pinfo.Arguments = $arguments;
        $pinfo.RedirectStandardOutput = $true;
        $pinfo.RedirectStandardError = $true;
        $pinfo.UseShellExecute = $false;
        $pinfo.CreateNoWindow = $true;

        $process = New-Object System.Diagnostics.Process;
        $process.StartInfo = $pinfo;
        [void]$process.Start();

        $stdoutTask = $process.StandardOutput.ReadToEndAsync();
        $stderrTask = $process.StandardError.ReadToEndAsync();

        $prog = 30;
        while (-not $process.HasExited) {
            if ($prog -lt 90) {
                $prog += 4;
                Update-HpBar $prog $cOrange;
            }
            [System.Windows.Forms.Application]::DoEvents();
            Start-Sleep -Milliseconds 45;
        }

        $process.WaitForExit();
        $outText = $stdoutTask.Result;
        $errText = $stderrTask.Result;
        $combined = ($outText + "`r`n" + $errText).Trim();

        if ($process.ExitCode -ne 0 -or $combined -match "error:|failed|cannot") {
            $lblParty.Text = "SUSIE   LV 2   STATUS: HURT!";
            $lblParty.ForeColor = $cYellow;
            Update-HpBar 25 $cYellow;
        } else {
            $lblParty.Text = "SUSIE   LV 2   STATUS: READY";
            $lblParty.ForeColor = $cSusie;
            Update-HpBar 100 $cSusie;
        }
        [System.Windows.Forms.Application]::DoEvents();

        return $combined;
    } finally {
        $script:isBusy = $false;
    }
}

function Run-LocalCommand ($toolType, $argsList, $showRawOutput = $true) {
    $exeToRun = if ($toolType -eq "adb") { $adbPath } else { $fastbootPath };
    Append-Log "* Susie used $toolType $argsList!`r`n" $cSusie;

    $result = Execute-ProcessWithProgress $exeToRun $argsList;
    if ($showRawOutput) {
        if ([string]::IsNullOrWhiteSpace($result)) {
            Append-Log "* Done.`r`n`r`n" $cDimText;
        } else {
            $logCol = if ($result -match "error:|failed|cannot") { $cYellow } else { $cWhite };
            Append-Log "$result`r`n`r`n" $logCol;
        }
    }
    if ($toolType -eq "adb" -or $toolType -eq "fastboot") {
        Update-ConnectionStatus $false;
    }
    return $result;
}

function Save-CurrentLog {
    $sfd = New-Object System.Windows.Forms.SaveFileDialog;
    $sfd.Filter = "Text Log (*.txt)|*.txt";
    $sfd.FileName = "Deltarune_ADB_Log_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".txt";
    if ($sfd.ShowDialog() -eq "OK") {
        [System.IO.File]::WriteAllText($sfd.FileName, $txtOutput.Text);
        Play-Sfx "save";
        Append-Log "* File saved.`r`n`r`n" $cYellow;
    }
}

function Clear-MercyLog {
    $txtOutput.Clear();
    Append-Log "* You spared the log output.`r`n* Select an ACT to begin.`r`n`r`n" $cWhite;
    $lblParty.Text = "SUSIE   LV 2   STATUS: READY";
    $lblParty.ForeColor = $cSusie;
    Update-HpBar 100 $cSusie;
    Update-ConnectionStatus $false;
}

function Create-Button ($text, $x, $y, $w, $h, $action, $styleType = "normal", $useSmallFont = $false) {
    $btn = New-Object System.Windows.Forms.Button;
    $btn.Text = $text;
    $btn.Location = New-Object System.Drawing.Point($x, $y);
    $btn.Size = New-Object System.Drawing.Size($w, $h);
    $btn.BackColor = $cBlack;

    $baseColor = switch ($styleType) {
        "danger" { $cSusie }
        "weird"  { $cWeird }
        "save"   { $cYellow }
        default  { $cOrange }
    };

    $btn.ForeColor = $baseColor;
    $btn.Font = if ($useSmallFont) { $fontSmall } else { $fontGame };
    $btn.FlatStyle = "Flat";
    $btn.FlatAppearance.BorderSize = 2;
    $btn.FlatAppearance.BorderColor = $baseColor;
    $btn.FlatAppearance.MouseOverBackColor = $cHoverBg;
    $btn.Tag = $baseColor;

    $btn.Add_MouseEnter({
        Play-Sfx "move";
        $this.ForeColor = $cYellow;
        $this.FlatAppearance.BorderColor = $cYellow;
    });
    $btn.Add_MouseLeave({
        $this.ForeColor = $this.Tag;
        $this.FlatAppearance.BorderColor = $this.Tag;
    });
    $btn.Add_Click({
        if ($styleType -ne "save") { Play-Sfx "select"; }
        & $action;
    }.GetNewClosure());

    $form.Controls.Add($btn);
    return $btn;
}

# Nút Scan trạng thái trong ô ADB & Fastboot
Create-Button "Scan" 422 499 66 24 {
    Update-ConnectionStatus $true;
} "weird" $true;

# Hàng 1: Reboot & Modes
Create-Button "Reboot Sys" 22  22 112 34 { [void](Run-LocalCommand "adb" "reboot") };
Create-Button "Recovery"   142 22 112 34 { [void](Run-LocalCommand "adb" "reboot recovery") };
Create-Button "Bootloader" 262 22 112 34 { [void](Run-LocalCommand "adb" "reboot bootloader") };
Create-Button "Fastbootd"  382 22 106 34 { [void](Run-LocalCommand "adb" "reboot fastboot") };

# Hàng 2: Fastboot Actions
Create-Button "FB Reboot"  22  64 228 34 { [void](Run-LocalCommand "fastboot" "reboot") };
Create-Button "BL Status"  258 64 230 34 { [void](Run-LocalCommand "fastboot" "getvar all") };

# Hàng 3: Bootloader Unlock/Relock
Create-Button "UNLOCK BOOTLOADER" 22 106 232 34 {
    if (Show-DeltaruneDialog "WARNING" "Unlocking the bootloader will ERASE ALL DATA on your device.`r`n`r`nAre you sure you want to continue?") {
        [void](Run-LocalCommand "fastboot" "flashing unlock");
    }
} "danger";
Create-Button "RELOCK BOOTLOADER" 262 106 226 34 {
    if (Show-DeltaruneDialog "WARNING" "Relocking the bootloader may BRICK your device if modified firmware is installed.`r`n`r`nProceed anyway?") {
        [void](Run-LocalCommand "fastboot" "flashing lock");
    }
} "danger";

# Hàng 4: Slot A / Slot B
Create-Button "Check Slot" 22 148 112 34 {
    [void](Run-LocalCommand "fastboot" "getvar current-slot");
};
Create-Button "Slot A (Normal)" 142 148 168 34 {
    if (Show-DeltaruneDialog "SAVE FILE 1" "Switch active partition to SLOT A (Normal Route)?") {
        [void](Run-LocalCommand "fastboot" "--set-active=a");
    }
};
Create-Button "Slot B (Weird)" 318 148 170 34 {
    if (Show-DeltaruneDialog "WEIRD ROUTE" "Switch active partition to SLOT B (Weird Route)?`r`n`r`nProceed?" $true) {
        [void](Run-LocalCommand "fastboot" "--set-active=b");
    }
} "weird";

# Hàng 5: Install APK / Sideload / Partition / Flash IMG
Create-Button "Install APK" 22 204 112 28 {
    $ofd = New-Object System.Windows.Forms.OpenFileDialog;
    $ofd.Filter = "APK Files (*.apk)|*.apk";
    if ($ofd.ShowDialog() -eq "OK") {
        [void](Run-LocalCommand "adb" ('install -r "' + $ofd.FileName + '"'));
    }
} "normal" $true;

Create-Button "ADB Sideload" 140 204 112 28 {
    $ofd = New-Object System.Windows.Forms.OpenFileDialog;
    $ofd.Filter = "ZIP Packages (*.zip)|*.zip";
    if ($ofd.ShowDialog() -eq "OK") {
        [void](Run-LocalCommand "adb" ('sideload "' + $ofd.FileName + '"'));
    }
} "normal" $true;

$cmbPart = New-Object System.Windows.Forms.ComboBox;
$cmbPart.Location = New-Object System.Drawing.Point(258, 205);
$cmbPart.Size = New-Object System.Drawing.Size(112, 26);
$cmbPart.Font = $fontSmall;
$cmbPart.BackColor = $cPanelBg;
$cmbPart.ForeColor = $cWhite;
$cmbPart.FlatStyle = "Flat";
$cmbPart.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList;
[void]$cmbPart.Items.AddRange(@("recovery", "boot", "init_boot", "vbmeta", "vendor_boot", "system", "super"));
$cmbPart.SelectedIndex = 0;
$form.Controls.Add($cmbPart);

Create-Button "Flash IMG" 376 204 112 28 {
    $ofd = New-Object System.Windows.Forms.OpenFileDialog;
    $ofd.Filter = "Image Files (*.img)|*.img";
    if ($ofd.ShowDialog() -eq "OK") {
        $part = $cmbPart.Text;
        if (Show-DeltaruneDialog "FLASH IMAGE" "Flash $($ofd.SafeFileName) to [$part] partition?`r`n`r`nProceed?") {
            [void](Run-LocalCommand "fastboot" ('flash ' + $part + ' "' + $ofd.FileName + '"'));
        }
    }
} "normal" $true;

# Hàng 6: Wireless ADB
$lblWifi = New-Object System.Windows.Forms.Label;
$lblWifi.Text = "WI-FI IP:";
$lblWifi.Location = New-Object System.Drawing.Point(22, 246);
$lblWifi.Size = New-Object System.Drawing.Size(74, 20);
$lblWifi.Font = $fontSmall;
$lblWifi.ForeColor = $cWhite;
$lblWifi.BackColor = $cBlack;
$form.Controls.Add($lblWifi);

$txtIp = New-Object System.Windows.Forms.TextBox;
$txtIp.Text = "192.168.1.x:5555";
$txtIp.Location = New-Object System.Drawing.Point(98, 243);
$txtIp.Size = New-Object System.Drawing.Size(172, 24);
$txtIp.Font = $fontSmall;
$txtIp.BackColor = $cPanelBg;
$txtIp.ForeColor = $cYellow;
$txtIp.BorderStyle = "FixedSingle";
$txtIp.Add_KeyDown({
    param($s, $e)
    if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) {
        $e.SuppressKeyPress = $true;
        Play-Sfx "select";
        [void](Run-LocalCommand "adb" "connect $($txtIp.Text)");
    }
});
$form.Controls.Add($txtIp);

Create-Button "Connect" 276 242 102 26 {
    [void](Run-LocalCommand "adb" "connect $($txtIp.Text)");
} "normal" $true;

Create-Button "Disconnect" 384 242 104 26 {
    [void](Run-LocalCommand "adb" "disconnect $($txtIp.Text)");
} "normal" $true;

Create-Button "Enable TCP/IP 5555" 22 274 232 28 {
    [void](Run-LocalCommand "adb" "tcpip 5555");
} "normal" $true;

Create-Button "Get Wi-Fi IP" 262 274 226 28 {
    $out = Run-LocalCommand "adb" "shell ip route";
    if ($out -match "src\s+(\d+\.\d+\.\d+\.\d+)") {
        $txtIp.Text = $Matches[1] + ":5555";
        Append-Log "* Auto-filled IP: $($txtIp.Text)`r`n`r`n" $cYellow;
    }
} "normal" $true;

# Hàng 7: Shell CMD
$lblShell = New-Object System.Windows.Forms.Label;
$lblShell.Text = "SHELL CMD:";
$lblShell.Location = New-Object System.Drawing.Point(22, 318);
$lblShell.Size = New-Object System.Drawing.Size(80, 20);
$lblShell.Font = $fontSmall;
$lblShell.ForeColor = $cWhite;
$lblShell.BackColor = $cBlack;
$form.Controls.Add($lblShell);

$txtCmd = New-Object System.Windows.Forms.TextBox;
$txtCmd.Text = "getprop ro.product.model";
$txtCmd.Location = New-Object System.Drawing.Point(104, 315);
$txtCmd.Size = New-Object System.Drawing.Size(274, 24);
$txtCmd.Font = $fontSmall;
$txtCmd.BackColor = $cPanelBg;
$txtCmd.ForeColor = $cYellow;
$txtCmd.BorderStyle = "FixedSingle";
$txtCmd.Add_KeyDown({
    param($s, $e)
    if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) {
        $e.SuppressKeyPress = $true;
        if (-not [string]::IsNullOrWhiteSpace($txtCmd.Text)) {
            Play-Sfx "select";
            [void](Run-LocalCommand "adb" "shell $($txtCmd.Text)");
        }
    }
});
$form.Controls.Add($txtCmd);

Create-Button "ACT" 384 314 104 26 {
    if (-not [string]::IsNullOrWhiteSpace($txtCmd.Text)) {
        [void](Run-LocalCommand "adb" "shell $($txtCmd.Text)");
    }
} "normal" $true;

# Hàng 8: Battery / Dev Info / Screen Cap / Mirror
Create-Button "Get Battery" 22 354 114 26 {
    $raw = Run-LocalCommand "adb" "shell dumpsys battery" $false;
    if (-not [string]::IsNullOrWhiteSpace($raw)) {
        $level = if ($raw -match "level:\s*(\d+)") { "$($Matches[1])%" } else { "N/A" };
        $tempC = if ($raw -match "temperature:\s*(\d+)") { "$([math]::Round([int]$Matches[1] / 10, 1)) C" } else { "N/A" };
        $statusCode = if ($raw -match "status:\s*(\d+)") { [int]$Matches[1] } else { 0 };
        $statusText = switch ($statusCode) {
            2 { "Charging" }
            3 { "Discharging" }
            4 { "Not charging" }
            5 { "Full" }
            default { "Unknown ($statusCode)" }
        };
        Append-Log "* Battery: $level | Status: $statusText | Temp: $tempC`r`n`r`n" $cYellow;
    }
} "normal" $true;

Create-Button "Dev Info" 140 354 112 26 {
    $model = (Run-LocalCommand "adb" "shell getprop ro.product.model" $false).Trim();
    $brand = (Run-LocalCommand "adb" "shell getprop ro.product.brand" $false).Trim();
    $ver   = (Run-LocalCommand "adb" "shell getprop ro.build.version.release" $false).Trim();
    $patch = (Run-LocalCommand "adb" "shell getprop ro.build.version.security_patch" $false).Trim();
    $bl    = (Run-LocalCommand "adb" "shell getprop ro.boot.vbmeta.device_state" $false).Trim();
    $infoBlock = "Brand: $brand | Model: $model`r`nAndroid: $ver | Patch: $patch`r`nBootloader State: $bl";
    Append-Log "* Device Info:`r`n$infoBlock`r`n`r`n" $cWeird;
} "weird" $true;

Create-Button "Screen Cap" 256 354 116 26 {
    if (-not (Test-Path $adbPath)) {
        Append-Log "* Error: adb.exe not found.`r`n`r`n" $cYellow;
        return;
    }
    $shotDir = Join-Path $currentDir "Screenshots";
    if (-not (Test-Path $shotDir)) { [void](New-Item -ItemType Directory -Path $shotDir -Force); }
    $fileName = "Screen_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".png";
    $outPng = Join-Path $shotDir $fileName;

    Append-Log "* Susie captured screen -> $fileName`r`n" $cSusie;
    $lblParty.Text = "SUSIE   LV 2   STATUS: CAPTURING...";
    $lblParty.ForeColor = $cSusie;
    Update-HpBar 50 $cOrange;
    [System.Windows.Forms.Application]::DoEvents();

    try {
        $pinfo = New-Object System.Diagnostics.ProcessStartInfo;
        $pinfo.FileName = $adbPath;
        $pinfo.Arguments = "exec-out screencap -p";
        $pinfo.RedirectStandardOutput = $true;
        $pinfo.RedirectStandardError = $true;
        $pinfo.UseShellExecute = $false;
        $pinfo.CreateNoWindow = $true;

        $proc = New-Object System.Diagnostics.Process;
        $proc.StartInfo = $pinfo;
        [void]$proc.Start();
        $ms = New-Object System.IO.MemoryStream;
        $proc.StandardOutput.BaseStream.CopyTo($ms);
        $proc.WaitForExit();

        if ($proc.ExitCode -eq 0 -and $ms.Length -gt 100) {
            [System.IO.File]::WriteAllBytes($outPng, $ms.ToArray());
            Append-Log "* Saved screenshot: $outPng`r`n`r`n" $cYellow;
            $lblParty.Text = "SUSIE   LV 2   STATUS: READY";
            $lblParty.ForeColor = $cSusie;
            Update-HpBar 100 $cSusie;
        } else {
            Append-Log "* Screenshot failed. Check ADB connection.`r`n`r`n" $cYellow;
            $lblParty.Text = "SUSIE   LV 2   STATUS: HURT!";
            $lblParty.ForeColor = $cYellow;
            Update-HpBar 25 $cYellow;
        }
        $ms.Dispose();
    } catch {
        Append-Log "* Screenshot error: $($_.Exception.Message)`r`n`r`n" $cYellow;
    }
} "normal" $true;

Create-Button "Mirror" 376 354 112 26 {
    $scrcpyExe = Resolve-ScrcpyPath;
    if ([string]::IsNullOrWhiteSpace($scrcpyExe)) {
        Append-Log "* Mirror needs scrcpy.exe (put scrcpy.exe in tool folder or PATH).`r`n`r`n" $cYellow;
        Play-Sfx "warn";
        return;
    }
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo;
        $psi.FileName = $scrcpyExe;
        $psi.Arguments = "--window-title `"DELTARUNE // Phone Mirror`" --stay-awake";
        $psi.WorkingDirectory = (Split-Path -Parent $scrcpyExe);
        $psi.UseShellExecute = $false;
        $psi.CreateNoWindow = $false;
        [void][System.Diagnostics.Process]::Start($psi);
        Append-Log "* Susie launched phone screen mirror!`r`n`r`n" $cWeird;
    } catch {
        Append-Log "* Mirror failed: $($_.Exception.Message)`r`n`r`n" $cYellow;
    }
} "weird" $true;

# Hàng 9: System Apps List + Filter + Package Disable/Enable
Create-Button "List Sys Apps" 22 394 114 26 {
    $raw = Run-LocalCommand "adb" "shell pm list packages -s" $false;
    if (-not [string]::IsNullOrWhiteSpace($raw)) {
        $pkgs = ($raw -split "`r?`n" | ForEach-Object { ($_ -replace "^package:", "").Trim() } | Where-Object { $_ -ne "" } | Sort-Object);
        $filterText = $txtFilter.Text.Trim();
        if (-not [string]::IsNullOrWhiteSpace($filterText)) {
            $pkgs = @($pkgs | Where-Object { $_ -like "*$filterText*" });
        }
        if ($pkgs.Count -gt 0) {
            $joined = ($pkgs -join "`r`n");
            $header = if ($filterText) { "* Found $($pkgs.Count) system apps matching [$filterText]:" } else { "* Found $($pkgs.Count) system apps:" };
            Append-Log "$header`r`n$joined`r`n`r`n" $cWhite;
        } else {
            Append-Log "* No system apps matched filter.`r`n`r`n" $cYellow;
        }
    }
} "normal" $true;

$txtFilter = New-Object System.Windows.Forms.TextBox;
$txtFilter.Text = "";
$txtFilter.Location = New-Object System.Drawing.Point(140, 395);
$txtFilter.Size = New-Object System.Drawing.Size(96, 24);
$txtFilter.Font = $fontSmall;
$txtFilter.BackColor = $cPanelBg;
$txtFilter.ForeColor = $cWeird;
$txtFilter.BorderStyle = "FixedSingle";
$form.Controls.Add($txtFilter);

$txtPkg = New-Object System.Windows.Forms.TextBox;
$txtPkg.Text = "com.android.chrome";
$txtPkg.Location = New-Object System.Drawing.Point(240, 395);
$txtPkg.Size = New-Object System.Drawing.Size(136, 24);
$txtPkg.Font = $fontSmall;
$txtPkg.BackColor = $cPanelBg;
$txtPkg.ForeColor = $cSusie;
$txtPkg.BorderStyle = "FixedSingle";
$form.Controls.Add($txtPkg);

Create-Button "Disable" 380 394 52 26 {
    $pkg = $txtPkg.Text.Trim();
    if (-not [string]::IsNullOrWhiteSpace($pkg)) {
        if (Show-DeltaruneDialog "SYS APP" "Disable system app [$pkg] for user 0?`r`n`r`nProceed?") {
            [void](Run-LocalCommand "adb" "shell pm disable-user --user 0 $pkg");
        }
    }
} "danger" $true;

Create-Button "Enable" 436 394 52 26 {
    $pkg = $txtPkg.Text.Trim();
    if (-not [string]::IsNullOrWhiteSpace($pkg)) {
        [void](Run-LocalCommand "adb" "shell pm enable $pkg");
    }
} "weird" $true;

# Hàng 10: Open CMD / SAVE / MERCY
Create-Button "Open CMD" 22 436 148 38 {
    Start-Process "cmd.exe" -ArgumentList ('/k cd /d "' + $currentDir + '"');
};

Create-Button "SAVE" 178 436 148 38 {
    Save-CurrentLog;
} "save";

Create-Button "MERCY (Clear)" 334 436 154 38 {
    Clear-MercyLog;
};

# Phím tắt toàn form
$form.Add_KeyDown({
    param($s, $e)
    if ($e.KeyCode -eq [System.Windows.Forms.Keys]::F5) {
        $e.SuppressKeyPress = $true;
        Update-ConnectionStatus $true;
    } elseif ($e.Control -and $e.KeyCode -eq [System.Windows.Forms.Keys]::S) {
        $e.SuppressKeyPress = $true;
        Save-CurrentLog;
    } elseif ($e.Control -and $e.KeyCode -eq [System.Windows.Forms.Keys]::L) {
        $e.SuppressKeyPress = $true;
        Clear-MercyLog;
    }
});

# Kéo thả file APK / ZIP / IMG
$form.Add_DragEnter({
    param($s, $e)
    if ($e.Data.GetDataPresent([System.Windows.Forms.DataFormats]::FileDrop)) {
        $e.Effect = [System.Windows.Forms.DragDropEffects]::Copy;
    }
});

$form.Add_DragDrop({
    param($s, $e)
    $files = $e.Data.GetData([System.Windows.Forms.DataFormats]::FileDrop);
    if ($files -and $files.Count -gt 0) {
        $filePath = $files[0];
        $ext = [System.IO.Path]::GetExtension($filePath).ToLower();
        $fileName = [System.IO.Path]::GetFileName($filePath);
        if ($ext -eq ".apk") {
            if (Show-DeltaruneDialog "ITEM FOUND" "Install dropped APK [$fileName]?`r`n`r`nProceed?") {
                [void](Run-LocalCommand "adb" ('install -r "' + $filePath + '"'));
            }
        } elseif ($ext -eq ".zip") {
            if (Show-DeltaruneDialog "ITEM FOUND" "Sideload dropped ZIP [$fileName]?`r`n`r`nProceed?") {
                [void](Run-LocalCommand "adb" ('sideload "' + $filePath + '"'));
            }
        } elseif ($ext -eq ".img") {
            $part = $cmbPart.Text;
            if (Show-DeltaruneDialog "ITEM FOUND" "Flash dropped IMG [$fileName] to [$part]?`r`n`r`nProceed?") {
                [void](Run-LocalCommand "fastboot" ('flash ' + $part + ' "' + $filePath + '"'));
            }
        } else {
            Play-Sfx "warn";
            Append-Log "* Unsupported item: $fileName (Only .apk, .zip, .img)`r`n`r`n" $cYellow;
        }
    }
});

# Timer tự động quét kết nối định kỳ mỗi 4 giây
$connTimer = New-Object System.Windows.Forms.Timer;
$connTimer.Interval = 4000;
$connTimer.Add_Tick({
    if (-not $script:isBusy -and $form.Visible) {
        Update-ConnectionStatus $false;
    }
});

$form.Add_Shown({
    Update-ConnectionStatus $false;
    $connTimer.Start();
});

$form.Add_FormClosed({
    $connTimer.Stop();
    $connTimer.Dispose();
});

[void]$form.ShowDialog();