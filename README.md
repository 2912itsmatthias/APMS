# APMS — Advanced Performance Management Suite

## Version 1.3.0

[![Download](https://img.shields.io/github/v/release/2912itsmatthias/APMS?label=Download&style=for-the-badge&logo=github)](https://github.com/2912itsmatthias/APMS/releases/latest/download/Clean.zip)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg?style=for-the-badge)](Licence.md)
[![Platform](https://img.shields.io/badge/Platform-Windows%2010%2F11-informational?style=for-the-badge&logo=windows)](https://github.com/2912itsmatthias/APMS)

A Windows cleanup, debloat and maintenance tool with a native dark-mode GUI. Select exactly what you want to clean or tweak, run it, and get a full HTML report — no installation required.

---

## What's new in 1.3.0

- **Preview mode** — use `-WhatIf` or select Preview in the GUI to list modules without running them.
- **Confirmation prompts** — CLI commands support `-Confirm`; app removal also requires confirmation in the GUI.
- **Reversible privacy changes** — registry and service settings are recorded and can be restored. Removed Store apps are listed but cannot be reinstalled automatically.
- **JSON profiles** — load and edit profiles in `Profiles\`; choose one in the GUI or use `-Profile safe`.
- **Execution controls** — view progress, stop after the current module, and see an outcome summary.
- **Diagnostics export** — bundle logs and reports into a local ZIP; inspect it before sharing because it may contain system details.
- **Structured JSON report** — every run exports module statuses and errors alongside the HTML report.

---

## What's new in 1.2.9

- **WPF GUI** — native dark-mode window with 3-page wizard (Cleanup, Debloat, Tools)
- **Debloat module** — disable telemetry, suggestions, lock screen tips, Edge ads, and remove pre-installed apps
- **WinToys-inspired tools** — Boost Mode, Repair Tools, and Startup Manager
- **Async execution** — modules run on a background thread; the UI stays responsive
- **Results screen** — per-module status, time, space freed, and a direct link to the HTML report
- **English / Spanish** — language selector with persistent preference
- **Draggable custom title bar** with minimize and close controls
- **Tooltips** on every option explaining what it does and any caveats

---

## Requirements

- Windows 10 / 11
- PowerShell 5.1 or later
- Administrator privileges (the script requests elevation automatically)

---

## Installation

1. Download `Clean.zip` from the latest release and extract it anywhere.
2. Run `Launch_APMS.bat` to open the GUI, or `CreateShortcut.ps1` to add a desktop shortcut.

No additional installation or external dependencies required.

---

## Usage

### GUI mode

```bat
Launch_APMS.bat
```

Opens the 3-page wizard. Select modules on each page, click **Run** on page 3, and watch the progress screen. When done, open the HTML report or click **Run Again** to go back.

### Silent mode (automated / scheduled)

```bat
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "APMS.ps1" -Silent -Full
```

`Launch_APMS.vbs` does the same with no visible window — used by the scheduled task.

### Available parameters

| Parameter           | Description                                              |
|---------------------|----------------------------------------------------------|
| `-Full`             | Runs all cleanup modules                                 |
| `-Temp`             | Cleans temporary files only                              |
| `-Browser`          | Cleans browser cache only                                |
| `-WindowsUpdate`    | Cleans Windows Update cache only                         |
| `-DISM`             | Runs DISM scan only                                      |
| `-SFC`              | Runs SFC scan only                                       |
| `-Telemetry`        | Generates hardware snapshot only                         |
| `-Debloat`          | Runs all debloat modules only                            |
| `-Silent`           | No console output (ideal for scheduled tasks)            |
| `-SkipRestorePoint` | Skips system restore point creation                      |
| `-Profile <name>`   | Runs the module selections in a JSON profile             |
| `-Rollback`         | Restores registry and service changes from the latest APMS backup |
| `-ExportDiagnostics`| Creates a local ZIP with logs and reports; can be combined with a run |
| `-WhatIf`           | Previews selected CLI modules without running them        |
| `-Confirm`          | Prompts before each CLI module                           |

---

## Pages

### Page 1 — Cleanup

| Module                | Description                                                          |
|-----------------------|----------------------------------------------------------------------|
| Temporary Files       | Empties `%TEMP%`, `C:\Windows\Temp`, and `C:\Temp`                  |
| DNS Cache             | Flushes the DNS resolver cache                                       |
| Recycle Bin           | Empties the recycle bin                                              |
| Prefetch              | Clears application prefetch files                                    |
| Memory Dumps          | Deletes `MEMORY.DMP` and minidumps                                   |
| Browser Cache         | Chrome, Edge, and Firefox (all profiles)                             |
| Windows Update        | Cleans `SoftwareDistribution\Download`, restarts required services   |
| Delivery Optimization | Removes peer-to-peer update sharing cache                            |
| WER Reports           | Deletes Windows Error Reporting data                                 |
| GPU Shader Cache      | Clears D3D and NVIDIA cache (DXCache / GLCache)                      |
| Defender History      | Removes Windows Defender scan history                                |
| WinSxS                | Compresses the component store via DISM (requires 10 GB free)        |
| DISM                  | Repairs the Windows image with `RestoreHealth`                       |
| SFC                   | Verifies and repairs system files with `sfc /scannow`                |

### Page 2 — Debloat

| Module                       | Description                                              |
|------------------------------|----------------------------------------------------------|
| Disable Telemetry            | Registry keys to stop telemetry and ad tracking          |
| Disable Suggestions          | Turns off tips and suggested content in Start / Settings |
| Disable Lock Screen Tips     | Removes Windows Spotlight ads on the lock screen         |
| Disable Edge Ads             | Disables Edge news feed and personalization reporting    |
| Disable Delivery Opt. Service| Permanently disables the DoSvc service                   |
| Remove Bloatware Apps        | Removes 23 pre-installed Microsoft apps                  |

### Page 3 — Tools

| Module               | Description                                                          |
|----------------------|----------------------------------------------------------------------|
| Hardware Snapshot    | Saves CPU, RAM, and free space to a `.json` file                     |
| Driver Inventory     | Exports installed drivers to a `.txt` file                           |
| Scheduled Task       | Registers a weekly silent run every Sunday at 3:00 AM               |
| Restore Point        | Creates a system restore point before running                        |
| Boost Mode           | High Performance plan + raised GPU scheduling priority               |
| Restore Power Plan   | Reverts to Balanced plan                                             |
| Repair Tools         | Re-registers Store apps, resets Store cache, rebuilds icon cache     |
| Startup Manager      | View and disable registry-based startup entries                      |

---

## Generated paths

```text
APMS/
├── Logs/
│   ├── APMS_YYYYMMDD_HHmmss.log         ← Execution log
│   ├── Transcript_YYYYMMDD_HHmmss.log   ← Console transcript
│   └── drivers_YYYYMMDD_HHmmss.txt      ← Driver inventory
├── Reports/
│   ├── Report_YYYYMMDD_HHmmss.html      ← HTML report
│   ├── Report_YYYYMMDD_HHmmss.json      ← Structured results
│   └── Telemetry_YYYYMMDD_HHmmss.json   ← Hardware snapshot
├── Backups/
│   └── Changes_YYYYMMDD_HHmmss.jsonl    ← Reversible registry and service settings
└── settings.json                        ← Persisted preferences
```

Logs and reports older than 30 days are deleted automatically on each run.

### Profiles

Profiles are JSON files in `Profiles\`. Copy `safe.json` or `maintenance.json` and edit the boolean `Selections` to create a custom profile. Only known module names and boolean values are accepted.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "APMS.ps1" -Profile safe -Silent
```

### Restore changes and export diagnostics

The GUI's **Restore Last Changes** button or `-Rollback` restores registry values and service state recorded by APMS's privacy modules. App packages removed by the debloat module are recorded, but Windows does not provide a reliable automatic reinstall path for every package.

Diagnostics archives are created locally under `APMS\Reports\`. They contain logs, reports and OS/PowerShell version details; review the archive for private information before sending it to anyone. APMS does not upload diagnostics.

---

## Scheduled task

Enable it from the GUI (Page 3 > Automation) or register it manually:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "APMS.ps1"
# Enable "Register weekly scheduled task" on Page 3 and click Run
```

To remove it:

```powershell
Unregister-ScheduledTask -TaskName "APMS" -Confirm:$false
```

---

## Security

- Creates a **system restore point** before running (toggle in Page 3, persists across sessions).
- Registry and service changes are saved in `APMS\Backups\` so they can be reverted.
- `-WhatIf` does not run cleanup or debloat modules.
- Diagnostics export is local-only; review its contents before sharing.
- Never touches protected paths: `System32`, `WinSxS`, `Program Files`.
- Skips files locked by the system (`.etl`, `.blf`) and symbolic links.
- DISM and WinSxS require at least **10 GB of free space** before running.
- Runs at **BelowNormal** process priority to avoid interfering with other applications.

---

## Project structure

```text
Clean/
├── APMS.ps1              ← Main script (GUI + all modules)
├── APMS.Core.psm1        ← Validated profiles, protected paths and result helpers
├── Profiles/             ← Editable module selection profiles
├── Launch_APMS.bat       ← GUI launcher
├── Launch_APMS.vbs       ← Silent background launcher
├── CreateShortcut.ps1    ← Creates a desktop shortcut
├── APMS.lnk              ← Pre-configured shortcut
├── README.md
├── Licence.md
├── .gitignore
├── .github/
│   └── workflows/
│       └── powershell.yml
├── tests/
│   └── APMS.Core.Tests.ps1
└── APMS/
    ├── Logs/
    ├── Reports/
    └── settings.json
```

---

## Code sample

The async execution engine runs all selected modules on a background `Runspace` and reports progress to the UI thread via `Dispatcher.Invoke`:

```powershell
$runspace = [runspacefactory]::CreateRunspace()
$runspace.ApartmentState = "STA"
$runspace.Open()

$ps = [powershell]::Create()
$ps.Runspace = $runspace

[void]$ps.AddScript({
    foreach ($mod in $modulesCopy) {
        $dispatcher.Invoke([action]{
            $prgMain.Value      = $pct
            $txtCurrentMod.Text = $mod.Name
        })
        try { & $mod.Script } catch { $status = "ERROR" }
    }
})

[void]$ps.BeginInvoke()
```

---

## Attributions

Debloat approach inspired by [Win11Debloat by Raphire](https://github.com/Raphire/Win11Debloat). Registry keys and implementation are original. WinToys-inspired modules (Boost Mode, Repair Tools, Startup Manager) are original implementations.

---

## License

This project is licensed under the **MIT License**.

You are free to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of this software, as long as the original copyright notice is included.

**Author:** <pdcstudios.team@gmail.com>
