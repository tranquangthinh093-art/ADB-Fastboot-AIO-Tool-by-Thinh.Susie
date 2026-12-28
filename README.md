# ADB-Fastboot-AIO-Tool-by-Thinh.Susie

An all-in-one ADB & Fastboot toolkit for Windows featuring both a **DELTARUNE-styled GUI** and a full-featured **CLI**, built in PowerShell. Automatically uses **PowerShell 7 (`pwsh.exe`)** when available and falls back to **Windows PowerShell 5.1 (`powershell.exe`)**.

## Quick Install (PowerShell)
Run this command in PowerShell:

> [!IMPORTANT]
> **Administrator privileges** are NOT required for a regular installation, **BUT** you must run PowerShell as **Administrator** if you want to install the **Google USB Driver** (otherwise, the installer will automatically skip driver installation even if you select "yes").

```powershell
 & ([scriptblock]::Create((irm "https://raw.githubusercontent.com/tranquangthinh093-art/ADB-Fastboot-AIO-Tool-by-Thinh.Susie/main/Execution_Policies%20bypass-v2.ps1"))) -LaunchInstaller
```

During setup, choose your mode:
1. **CLI only** (`susie-adb` added to User `PATH`)
2. **GUI only** (DELTARUNE WinForms interface + Desktop/Start Menu shortcut)
3. **Both CLI and GUI** (Recommended)

## Features

- **Dual Mode (CLI + GUI):** Switch between terminal workflows and the DELTARUNE battle console anytime.
- **PowerShell 7 Priority:** Runs on `pwsh.exe` if installed and runnable, otherwise falls back cleanly to Windows PowerShell 5.1.
- **Multi-Device Support:** Detects `device`, `unauthorized`, `recovery`, `sideload`, and `offline` states, with target device selection (`-s <serial>` or GUI dropdown).
- **Bootloader & Partition Tools:** Unlock/Relock bootloader, Fastboot reboot, `getvar all`, check/switch A/B slots, flash `.img` partitions, ADB sideload `.zip`, and install `.apk`.
- **File & Debug Utilities:** Drag & drop `.apk` / `.zip` / `.img` directly onto the GUI, Push/Pull files, one-click `screencap`, `logcat` dump, `scrcpy` mirror launch, and Display DPI / Resolution control.
- **Wireless ADB:** Enable TCP/IP `5555`, auto-detect device Wi-Fi IP, connect, and disconnect.
- **App Manager:** List/filter system packages, Disable, Enable, Uninstall for user 0 (keep data), Clear Data, and Force Stop.
- **Self-Update & Uninstall:** Built-in `susie-adb update` and `susie-adb uninstall`.

## CLI Usage

```text
susie-adb [-s <serial>] <command> [args]
```

| Command | Description |
| :--- | :--- |
| `susie-adb` | Choose CLI or GUI (when both are installed) |
| `susie-adb gui` | Launch DELTARUNE GUI |
| `susie-adb cli` | Open interactive CLI menu |
| `susie-adb status` | Scan connected ADB and Fastboot devices |
| `susie-adb doctor` | Restart ADB server and check USB/ADB drivers |
| `susie-adb target <serial\|auto>` | Pin target serial or reset to Auto |
| `susie-adb reboot [mode]` | `system`, `recovery`, `bootloader`, `fastbootd`, `fb` |
| `susie-adb bl-status` | Show `fastboot getvar all` |
| `susie-adb unlock` / `lock` | Unlock or relock bootloader |
| `susie-adb slot [get\|a\|b]` | Query or switch active A/B slot |
| `susie-adb install <apk>` | Install or update APK |
| `susie-adb sideload <zip>` | Sideload ZIP package |
| `susie-adb flash <part> <img>` | Flash `.img` to partition |
| `susie-adb push <local> [remote]` | Push file to `/sdcard/Download/` |
| `susie-adb pull <remote> [dir]` | Pull file to `PulledFiles/` |
| `susie-adb tcpip [port]` | Enable ADB TCP/IP (`5555`) |
| `susie-adb wifi-ip` | Detect device Wi-Fi IP |
| `susie-adb wifi-connect <ip:port>` | Connect Wireless ADB |
| `susie-adb wifi-disconnect [ip]` | Disconnect Wireless ADB |
| `susie-adb shell <cmd...>` | Execute ADB shell command |
| `susie-adb battery` / `info` | Show battery stats or device properties |
| `susie-adb display` | Show current screen size and DPI |
| `susie-adb dpi <val\|reset>` | Change or reset display density |
| `susie-adb resolution <WxH\|reset>` | Change or reset display resolution |
| `susie-adb screencap [dir]` | Save screenshot PNG to `Screenshots/` |
| `susie-adb logcat [dir]` | Dump system logcat to `Logs/` |
| `susie-adb mirror` | Launch `scrcpy.exe` mirror (auto-installs if missing) |
| `susie-adb install-scrcpy` | Download latest official `scrcpy` for screen mirroring |
| `susie-adb apps [filter]` | List system packages |
| `susie-adb disable-app <pkg>` | Disable package for user 0 |
| `susie-adb enable-app <pkg>` | Re-enable package |
| `susie-adb uninstall-app <pkg>` | Uninstall package for user 0 |
| `susie-adb clear-app <pkg>` | Clear package data and cache |
| `susie-adb stop-app <pkg>` | Force stop package |
| `susie-adb update` | Update scripts from GitHub |
| `susie-adb uninstall` | Remove tool, PATH entry, and shortcuts |


- `F5`: Scan ADB & Fastboot devices
- `Ctrl + S`: Save console log
- `Ctrl + L`: Clear console log (`MERCY`)
- Drag & drop `.apk`, `.zip`, or `.img` files anywhere on the GUI window.

📦 Prefer offline ZIP / LTSC Edition? Download the standalone package from the Releases Page.
### Setup Shortcut
<img width="1919" height="1079" alt="image" src="https://github.com/user-attachments/assets/c900073f-8c54-4fd5-a7cc-0733404dbb3d" />

### GUI Shortcut
<img width="1919" height="1079" alt="image" src="https://github.com/user-attachments/assets/50835f4a-1e21-4d2b-9da1-9d09ecaa0678" />

### CLI Shortcut
<img width="1918" height="1079" alt="image" src="https://github.com/user-attachments/assets/9c55cf89-6391-4682-859a-f161d2fd0a24" />

### LTSC GUI Shortcut
<img width="1919" height="1079" alt="image" src="https://github.com/user-attachments/assets/8059a4a8-df22-4839-a3f5-919142dd6e8d" />

