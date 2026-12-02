<# =====================================================================
 APMS
 Advanced Performance Management Suite
 Version: 1.3.0

 Debloat approach inspired by:
   Win11Debloat by Raphire (https://github.com/Raphire/Win11Debloat)
 WinToys-inspired modules (Boost, Repair, Startup) are original.
 ===================================================================== #>

[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "High")]
param(
    [switch]$Silent,
    [switch]$SkipRestorePoint,
    [switch]$Full,
    [switch]$Temp,
    [switch]$Browser,
    [switch]$WindowsUpdate,
    [switch]$DISM,
    [switch]$SFC,
    [switch]$Telemetry,
    [switch]$Debloat,
    [string]$Profile,
    [switch]$Rollback,
    [switch]$ExportDiagnostics
)

Set-StrictMode -Version Latest

# =====================================================================
# AUTO ELEVATION
# =====================================================================

$currentIdentity  = [Security.Principal.WindowsIdentity]::GetCurrent()
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal($currentIdentity)

if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $forwardedArguments = @(
        "-NoProfile",
        "-ExecutionPolicy", "Bypass",
        "-File", "`"$PSCommandPath`""
    )
    foreach ($argumentName in $PSBoundParameters.Keys) {
        $argumentValue = $PSBoundParameters[$argumentName]
        if ($argumentValue -is [System.Management.Automation.SwitchParameter]) {
            if ($argumentValue.IsPresent) { $forwardedArguments += "-$argumentName" }
        } else {
            $forwardedArguments += @("-$argumentName", "`"$argumentValue`"")
        }
    }

    Start-Process powershell.exe -Verb RunAs `
        -ArgumentList ($forwardedArguments -join " ") `
        -Wait
    exit
}

# =====================================================================
# CONFIGURATION
# =====================================================================

$ErrorActionPreference = "Stop"
$ScriptStart           = Get-Date
$Date                  = Get-Date -Format "yyyyMMdd_HHmmss"

$RootPath    = Join-Path $PSScriptRoot "APMS"
$LogsPath    = Join-Path $RootPath "Logs"
$ReportsPath = Join-Path $RootPath "Reports"
$BackupsPath = Join-Path $RootPath "Backups"
$ProfilesPath = Join-Path $PSScriptRoot "Profiles"
$CoreModulePath = Join-Path $PSScriptRoot "APMS.Core.psm1"

@($RootPath, $LogsPath, $ReportsPath, $BackupsPath) | ForEach-Object {
    if (!(Test-Path $_)) { New-Item -ItemType Directory -Path $_ -Force | Out-Null }
}

if (!(Test-Path -LiteralPath $CoreModulePath -PathType Leaf)) {
    throw "Required core module is missing: $CoreModulePath"
}
Import-Module $CoreModulePath -Force -ErrorAction Stop

$TranscriptFile = Join-Path $LogsPath    "Transcript_$Date.log"
$LogFile        = Join-Path $LogsPath    "APMS_$Date.log"
$ReportFile     = Join-Path $ReportsPath "Report_$Date.html"
$JsonReportFile = Join-Path $ReportsPath "Report_$Date.json"
$ChangeManifestFile = Join-Path $BackupsPath "Changes_$Date.jsonl"
$RestoreName    = "APMS_$Date"

$Global:TotalFreedBytes = 0
$Global:ModuleResults   = [System.Collections.Generic.List[PSCustomObject]]::new()
$Global:APMSPreview     = [bool]$WhatIfPreference
$Global:APMSScriptPath  = $PSCommandPath
$Global:ChangeManifestFile = $ChangeManifestFile
$Global:ExcludedPaths   = @(
    "C:\Windows\System32",
    "C:\Windows\WinSxS",
    "C:\Program Files",
    "C:\Program Files (x86)"
)

# Settings file for persisted preferences (restore point toggle, language)
$SettingsFile = Join-Path $RootPath "settings.json"

function Read-Settings {
    if (Test-Path $SettingsFile) {
        try { return Get-Content $SettingsFile -Raw | ConvertFrom-Json }
        catch { Write-Warning "Unable to read settings file '$SettingsFile': $_" }
    }
    return [PSCustomObject]@{ RestorePoint = $true; Language = "en" }
}

function Save-Settings {
    param($Settings)
    try { $Settings | ConvertTo-Json | Set-Content $SettingsFile -Encoding UTF8 -ErrorAction Stop }
    catch {
        Write-Warning "Unable to save settings file '$SettingsFile': $_"
        throw
    }
}

$Global:Settings = Read-Settings

Start-Transcript -Path $TranscriptFile -Append | Out-Null

# =====================================================================
# PROCESS PRIORITY
# =====================================================================

try { (Get-Process -Id $PID).PriorityClass = "BelowNormal" }
catch { Write-Host "Unable to change process priority" }

# =====================================================================
# LOCALISATION
# =====================================================================

$Strings = @{
    en = @{
        AppTitle       = "APMS - Advanced Performance Management Suite"
        SubCleanup     = "Select which cleanup modules you want to run"
        SubDebloat     = "Select which debloat options to apply"
        SubTools       = "Tools, automation and safety options"
        SubProgress    = "Running selected modules..."
        SubResults     = "Run complete"
        SelectAll      = "Select All"
        ClearSel       = "Clear Selection"
        SafeDef        = "Safe Defaults"
        ProfileLabel   = "Profile"
        LoadProfile    = "Load Profile"
        PreviewOnly    = "Preview only (no changes)"
        RollbackChanges= "Restore Last Changes"
        CancelRun      = "Stop after current module"
        ExportDiagnostics = "Export Diagnostics"
        ConfirmDebloat = "App removal cannot be automatically undone. Continue?"
        NoModules      = "Select at least one module to run."
        PreviewResult  = "Preview complete"
        Cancelled      = "Stopped after the current module"
        Back           = "Back"
        Next           = "Next"
        Run            = "Run"
        RunAgain       = "Run Again"
        Close          = "Close"
        OpenReport     = "Open Report"
        TempFiles      = "Temporary Files"
        BrowserCache   = "Browser Cache"
        WindowsUpdate  = "Windows Update"
        SystemCache    = "System Cache"
        SystemRepair   = "System Repair"
        Privacy        = "Privacy"
        Browser        = "Browser"
        WinServices    = "Windows Services"
        BloatApps      = "Bloatware Apps"
        BloatNote      = "Removes pre-installed apps. Most can be reinstalled from the Store."
        SystemInfo     = "System Info"
        Automation     = "Automation"
        Safety         = "Safety"
        Performance    = "Performance"
        Repair         = "Repair Tools"
        Startup        = "Startup Manager"
        Language       = "Language"
        OK             = "OK"
        ERROR          = "ERROR"
        ModuleCol      = "Module"
        StatusCol      = "Status"
        FreedCol       = "Space Freed"
        ElapsedCol     = "Elapsed"
        ResultsTitle   = "Results"
        FreedTotal     = "Total space freed"
        ElapsedTotal   = "Total time"
        TipTemp        = "Cleans %TEMP%, C:\Windows\Temp and C:\Temp. Safe to run at any time."
        TipDNS         = "Flushes the DNS resolver cache. Fixes name resolution issues."
        TipRecycle     = "Permanently empties the Recycle Bin for all drives."
        TipPrefetch    = "Removes Windows prefetch files. May slow first app launches temporarily."
        TipMemDumps    = "Deletes crash dump files (MEMORY.DMP and Minidump). Safe to remove."
        TipBrowser     = "Clears cache for Chrome, Edge and Firefox (all profiles)."
        TipWinUpdate   = "Clears the Windows Update download cache. Updates will re-download when needed."
        TipDelivOpt    = "Removes Delivery Optimization cache used for peer-to-peer update sharing."
        TipWER         = "Deletes Windows Error Reporting crash reports stored on disk."
        TipGPU         = "Clears D3D and NVIDIA shader caches. They rebuild automatically on next use."
        TipDefender    = "Removes Windows Defender scan history. Does not affect protection."
        TipWinSxS      = "Runs DISM to compress the component store. Requires 10 GB free. Takes time."
        TipDISM        = "Repairs the Windows image using DISM /RestoreHealth. Requires internet."
        TipSFC         = "Scans and repairs protected system files with sfc /scannow."
        TipTelemetry   = "Disables Windows telemetry and targeted ad tracking via registry."
        TipSuggestions = "Turns off tips, tricks and app suggestions in the Start menu and Settings."
        TipLockscreen  = "Removes Windows Spotlight tips and ads on the lock screen."
        TipEdgeAds     = "Disables the Edge news feed, sidebar and personalization reporting."
        TipDoSvc       = "Permanently disables the Delivery Optimization service (DoSvc)."
        TipBloat       = "Removes 23 pre-installed Microsoft apps. Most can be reinstalled from the Store."
        TipHwSnap      = "Saves CPU model, RAM size and free disk space to a JSON file in Reports."
        TipDrivers     = "Exports the full list of installed drivers to a TXT file in Logs."
        TipTask        = "Registers a Windows Task Scheduler entry to run APMS silently every Sunday at 3 AM."
        TipRestore     = "Creates a System Restore point before running any modules."
        TipBoostOn     = "Activates High Performance power plan and raises GPU scheduling priority."
        TipBoostOff    = "Reverts to the Balanced power plan and removes GPU priority overrides."
        TipRepair      = "Re-registers all Store apps, resets the Store cache and rebuilds the icon cache."
    }
    es = @{
        AppTitle       = "APMS - Advanced Performance Management Suite"
        SubCleanup     = "Selecciona los modulos de limpieza a ejecutar"
        SubDebloat     = "Selecciona las opciones de debloat a aplicar"
        SubTools       = "Herramientas, automatizacion y seguridad"
        SubProgress    = "Ejecutando modulos seleccionados..."
        SubResults     = "Ejecucion completa"
        SelectAll      = "Seleccionar todo"
        ClearSel       = "Limpiar seleccion"
        SafeDef        = "Valores seguros"
        ProfileLabel   = "Perfil"
        LoadProfile    = "Cargar perfil"
        PreviewOnly    = "Solo vista previa (sin cambios)"
        RollbackChanges= "Revertir ultimos cambios"
        CancelRun      = "Detener despues del modulo actual"
        ExportDiagnostics = "Exportar diagnostico"
        ConfirmDebloat = "La eliminacion de aplicaciones no se puede revertir automaticamente. Continuar?"
        NoModules      = "Selecciona al menos un modulo."
        PreviewResult  = "Vista previa completada"
        Cancelled      = "Detenido despues del modulo actual"
        Back           = "Atras"
        Next           = "Siguiente"
        Run            = "Ejecutar"
        RunAgain       = "Ejecutar de nuevo"
        Close          = "Cerrar"
        OpenReport     = "Abrir reporte"
        TempFiles      = "Archivos temporales"
        BrowserCache   = "Cache del navegador"
        WindowsUpdate  = "Windows Update"
        SystemCache    = "Cache del sistema"
        SystemRepair   = "Reparacion del sistema"
        Privacy        = "Privacidad"
        Browser        = "Navegador"
        WinServices    = "Servicios de Windows"
        BloatApps      = "Apps preinstaladas"
        BloatNote      = "Elimina apps preinstaladas. La mayoria se pueden reinstalar desde la Tienda."
        SystemInfo     = "Info del sistema"
        Automation     = "Automatizacion"
        Safety         = "Seguridad"
        Performance    = "Rendimiento"
        Repair         = "Herramientas de reparacion"
        Startup        = "Inicio de Windows"
        Language       = "Idioma"
        OK             = "OK"
        ERROR          = "ERROR"
        ModuleCol      = "Modulo"
        StatusCol      = "Estado"
        FreedCol       = "Espacio liberado"
        ElapsedCol     = "Tiempo"
        ResultsTitle   = "Resultados"
        FreedTotal     = "Espacio total liberado"
        ElapsedTotal   = "Tiempo total"
        TipTemp        = "Limpia %TEMP%, C:\Windows\Temp y C:\Temp. Seguro ejecutar en cualquier momento."
        TipDNS         = "Vacia la cache del resolvedor DNS. Soluciona problemas de resolucion de nombres."
        TipRecycle     = "Vacia permanentemente la Papelera de reciclaje en todas las unidades."
        TipPrefetch    = "Elimina archivos de precarga de Windows. Puede ralentizar el primer inicio de apps."
        TipMemDumps    = "Elimina archivos de volcado (MEMORY.DMP y Minidump). Seguro de eliminar."
        TipBrowser     = "Limpia la cache de Chrome, Edge y Firefox (todos los perfiles)."
        TipWinUpdate   = "Limpia la cache de descarga de Windows Update. Las actualizaciones se vuelven a descargar."
        TipDelivOpt    = "Elimina la cache de Optimizacion de entrega usada para compartir actualizaciones."
        TipWER         = "Elimina los informes de errores de Windows almacenados en disco."
        TipGPU         = "Limpia las caches de shaders D3D y NVIDIA. Se reconstruyen automaticamente."
        TipDefender    = "Elimina el historial de analisis de Windows Defender. No afecta la proteccion."
        TipWinSxS      = "Ejecuta DISM para comprimir el almacen de componentes. Requiere 10 GB libres."
        TipDISM        = "Repara la imagen de Windows con DISM /RestoreHealth. Requiere internet."
        TipSFC         = "Analiza y repara archivos del sistema protegidos con sfc /scannow."
        TipTelemetry   = "Desactiva la telemetria de Windows y el seguimiento de anuncios via registro."
        TipSuggestions = "Desactiva consejos, trucos y sugerencias de apps en el menu Inicio y Configuracion."
        TipLockscreen  = "Elimina los consejos y anuncios de Windows Spotlight en la pantalla de bloqueo."
        TipEdgeAds     = "Desactiva el feed de noticias, barra lateral y reportes de personalizacion de Edge."
        TipDoSvc       = "Deshabilita permanentemente el servicio de Optimizacion de entrega (DoSvc)."
        TipBloat       = "Elimina 23 apps preinstaladas de Microsoft. La mayoria se pueden reinstalar desde la Tienda."
        TipHwSnap      = "Guarda modelo de CPU, RAM y espacio libre en un archivo JSON en Reports."
        TipDrivers     = "Exporta la lista completa de drivers instalados a un archivo TXT en Logs."
        TipTask        = "Registra una tarea en el Programador de tareas para ejecutar APMS cada domingo a las 3 AM."
        TipRestore     = "Crea un punto de restauracion del sistema antes de ejecutar cualquier modulo."
        TipBoostOn     = "Activa el plan de energia Alto rendimiento y aumenta la prioridad de GPU."
        TipBoostOff    = "Vuelve al plan de energia Equilibrado y elimina las prioridades de GPU."
        TipRepair      = "Re-registra apps de la Tienda, resetea su cache y reconstruye la cache de iconos."
    }
}

function Get-S { param([string]$Key)
    $lang = if ($Global:Settings.Language -in @("en","es")) { $Global:Settings.Language } else { "en" }
    return $Strings[$lang][$Key]
}

# =====================================================================
# CORE
# =====================================================================

function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    $time = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $line = "[$time] [$Level] $Message"
    try {
        [System.IO.File]::AppendAllText($LogFile, $line + [Environment]::NewLine)
        if (!$Silent) {
            switch ($Level) {
                "ERROR" { Write-Host $line -ForegroundColor Red    }
                "WARN"  { Write-Host $line -ForegroundColor Yellow }
                default { Write-Host $line -ForegroundColor Cyan   }
            }
        }
    } catch { Write-Host "Logging failure: $_" }
}

function Add-APMSChangeRecord {
    param([Parameter(Mandatory)][hashtable]$Record)

    if ($WhatIfPreference -or $Global:APMSPreview) { return }
    $line = $Record | ConvertTo-Json -Compress -Depth 8
    [System.IO.File]::AppendAllText(
        $Global:ChangeManifestFile,
        $line + [Environment]::NewLine
    )
}

function Set-APMSRegistryValue {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)]$Value,
        [ValidateSet("String", "ExpandString", "Binary", "DWord", "MultiString", "QWord")]
        [string]$Type = "DWord"
    )

    if ($WhatIfPreference -or $Global:APMSPreview) {
        Write-Log "What if: set registry value $Path\$Name to $Value"
        return
    }

    $keyExisted = Test-Path -LiteralPath $Path
    $valueExisted = $false
    $previousValue = $null
    $previousType = $null
    if ($keyExisted) {
        $key = Get-Item -LiteralPath $Path -ErrorAction Stop
        $valueExisted = $key.GetValueNames() -contains $Name
        if ($valueExisted) {
            $previousType = $key.GetValueKind($Name).ToString()
            $previousValue = $key.GetValue(
                $Name,
                $null,
                [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames
            )
        }
    }

    Add-APMSChangeRecord @{
        Kind = "RegistryValue"
        Path = $Path
        Name = $Name
        KeyExisted = $keyExisted
        ValueExisted = $valueExisted
        Value = $previousValue
        ValueType = $previousType
    }

    if (!$keyExisted) { New-Item -Path $Path -Force -ErrorAction Stop | Out-Null }
    New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value `
        -PropertyType $Type -Force -ErrorAction Stop | Out-Null
}

function Set-APMSServiceStartup {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][ValidateSet("Automatic", "Manual", "Disabled")]
        [string]$StartupType
    )

    if ($WhatIfPreference -or $Global:APMSPreview) {
        Write-Log "What if: set service $Name startup type to $StartupType"
        return
    }

    $service = Get-CimInstance -ClassName Win32_Service -Filter "Name='$Name'" -ErrorAction Stop
    if ($null -eq $service) { throw "Service not found: $Name" }
    Add-APMSChangeRecord @{
        Kind = "Service"
        Name = $Name
        StartupType = $service.StartMode
        State = $service.State
    }
    Set-Service -Name $Name -StartupType $StartupType -ErrorAction Stop
}

function Restore-APMSChanges {
    param([string]$ManifestPath)

    if ($WhatIfPreference -or $Global:APMSPreview) {
        Write-Log "What if: restore previous APMS registry and service changes"
        return [PSCustomObject]@{ Restored = 0; IrreversiblePackages = @(); Manifest = $ManifestPath }
    }

    if ([string]::IsNullOrWhiteSpace($ManifestPath)) {
        $manifest = Get-ChildItem -LiteralPath $BackupsPath -Filter "Changes_*.jsonl" -File |
            Sort-Object LastWriteTime -Descending |
            Select-Object -First 1
        if ($null -eq $manifest) { throw "No APMS change manifest was found." }
        $ManifestPath = $manifest.FullName
    }
    if (!(Test-Path -LiteralPath $ManifestPath -PathType Leaf)) {
        throw "Change manifest not found: $ManifestPath"
    }

    $records = @(Get-Content -LiteralPath $ManifestPath -ErrorAction Stop |
        Where-Object { ![string]::IsNullOrWhiteSpace($_) } |
        ForEach-Object { $_ | ConvertFrom-Json -ErrorAction Stop })
    $restored = 0
    $irreversible = [System.Collections.Generic.List[string]]::new()

    for ($index = $records.Count - 1; $index -ge 0; $index--) {
        $record = $records[$index]
        switch ($record.Kind) {
            "RegistryValue" {
                if ($record.ValueExisted) {
                    if (!(Test-Path -LiteralPath $record.Path)) {
                        New-Item -Path $record.Path -Force -ErrorAction Stop | Out-Null
                    }
                    $value = $record.Value
                    if ($record.ValueType -eq "Binary") { $value = [byte[]]$value }
                    if ($record.ValueType -eq "MultiString") { $value = [string[]]$value }
                    New-ItemProperty -LiteralPath $record.Path -Name $record.Name -Value $value `
                        -PropertyType $record.ValueType -Force -ErrorAction Stop | Out-Null
                } elseif (Test-Path -LiteralPath $record.Path) {
                    Remove-ItemProperty -LiteralPath $record.Path -Name $record.Name `
                        -ErrorAction SilentlyContinue
                    if (!$record.KeyExisted) {
                        $key = Get-Item -LiteralPath $record.Path -ErrorAction SilentlyContinue
                        if (
                            $null -ne $key -and
                            $key.GetValueNames().Count -eq 0 -and
                            $key.GetSubKeyNames().Count -eq 0
                        ) {
                            Remove-Item -LiteralPath $record.Path -Force -ErrorAction Stop
                        }
                    }
                }
                $restored++
            }
            "Service" {
                $startupType = switch ($record.StartupType) {
                    "Auto" { "Automatic" }
                    "Manual" { "Manual" }
                    "Disabled" { "Disabled" }
                    default { throw "Unknown startup type '$($record.StartupType)' for service $($record.Name)." }
                }
                Set-Service -Name $record.Name -StartupType $startupType -ErrorAction Stop
                if ($record.State -eq "Running") {
                    Start-Service -Name $record.Name -ErrorAction Stop
                } elseif ($record.State -eq "Stopped") {
                    Stop-Service -Name $record.Name -Force -ErrorAction Stop
                }
                $restored++
            }
            "IrreversiblePackage" {
                $irreversible.Add([string]$record.Package)
            }
            default {
                throw "Unsupported change record kind '$($record.Kind)' in $ManifestPath."
            }
        }
    }

    Write-Log "Restored $restored change(s) from $ManifestPath"
    if ($irreversible.Count -gt 0) {
        Write-Log ("App packages removed by APMS cannot be automatically restored: " +
            ($irreversible -join ", ")) "WARN"
    }
    $restoredManifestPath = "$ManifestPath.restored"
    Rename-Item -LiteralPath $ManifestPath `
        -NewName ([System.IO.Path]::GetFileName($restoredManifestPath)) `
        -ErrorAction Stop
    return [PSCustomObject]@{
        Restored = $restored
        IrreversiblePackages = @($irreversible)
        Manifest = $restoredManifestPath
    }
}

function Export-JSONReport {
    $summary = Get-APMSResultSummary -Results @($Global:ModuleResults)
    [ordered]@{
        AppVersion = "1.3.0"
        GeneratedAt = (Get-Date).ToString("o")
        DurationSeconds = [math]::Round(((Get-Date) - $ScriptStart).TotalSeconds, 2)
        TotalFreedBytes = [Int64]$Global:TotalFreedBytes
        Summary = $summary
        Modules = @($Global:ModuleResults)
    } | ConvertTo-Json -Depth 8 |
        Set-Content -LiteralPath $JsonReportFile -Encoding UTF8
}

function Export-APMSDiagnostics {
    if ($WhatIfPreference) {
        Write-Log "What if: export a local diagnostics archive"
        return $null
    }

    $archivePath = Join-Path $ReportsPath "Diagnostics_$Date.zip"
    $stagingPath = Join-Path $RootPath "DiagnosticsStaging_$([guid]::NewGuid().ToString('N'))"
    New-Item -ItemType Directory -Path $stagingPath -Force -ErrorAction Stop | Out-Null
    try {
        $logsDestination = Join-Path $stagingPath "Logs"
        $reportsDestination = Join-Path $stagingPath "Reports"
        New-Item -ItemType Directory -Path $logsDestination, $reportsDestination -Force -ErrorAction Stop | Out-Null

        foreach ($source in @($LogFile, $TranscriptFile)) {
            if (Test-Path -LiteralPath $source -PathType Leaf) {
                Copy-Item -LiteralPath $source -Destination $logsDestination -ErrorAction Stop
            }
        }
        $latestHtmlReport = Get-ChildItem -LiteralPath $ReportsPath -Filter "Report_*.html" -File |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
        $latestJsonReport = Get-ChildItem -LiteralPath $ReportsPath -Filter "Report_*.json" -File |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
        $reportSources = @($ReportFile, $JsonReportFile)
        if ($null -ne $latestHtmlReport) { $reportSources += $latestHtmlReport.FullName }
        if ($null -ne $latestJsonReport) { $reportSources += $latestJsonReport.FullName }
        foreach ($source in @($reportSources | Select-Object -Unique)) {
            if (Test-Path -LiteralPath $source -PathType Leaf) {
                Copy-Item -LiteralPath $source -Destination $reportsDestination -ErrorAction Stop
            }
        }
        $diagnostics = [PSCustomObject]@{
            AppVersion = "1.3.0"
            PowerShellVersion = $PSVersionTable.PSVersion.ToString()
            WindowsVersion = [Environment]::OSVersion.Version.ToString()
            CreatedAt = (Get-Date).ToString("o")
        }
        $diagnostics | ConvertTo-Json |
            Set-Content -LiteralPath (Join-Path $stagingPath "Environment.json") -Encoding UTF8

        if (Test-Path -LiteralPath $archivePath) {
            Remove-Item -LiteralPath $archivePath -Force -ErrorAction Stop
        }
        Compress-Archive -Path (Join-Path $stagingPath "*") -DestinationPath $archivePath -Force -ErrorAction Stop
        Write-Log "Diagnostics archive created: $archivePath"
        return $archivePath
    } finally {
        Remove-Item -LiteralPath $stagingPath -Recurse -Force -ErrorAction Stop
    }
}

function Convert-Bytes {
    param([Int64]$Bytes)
    switch ($Bytes) {
        { $_ -ge 1TB } { return "{0:N2} TB" -f ($Bytes / 1TB) }
        { $_ -ge 1GB } { return "{0:N2} GB" -f ($Bytes / 1GB) }
        { $_ -ge 1MB } { return "{0:N2} MB" -f ($Bytes / 1MB) }
        { $_ -ge 1KB } { return "{0:N2} KB" -f ($Bytes / 1KB) }
        default        { return "$Bytes Bytes" }
    }
}

function Stop-ServiceSafe {
    param([string]$Name)
    try {
        $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
        if ($null -eq $svc) { Write-Log "Service not found: $Name" "WARN"; return }
        if ($svc.Status -ne "Stopped") {
            Write-Log "Stopping service: $Name"
            Stop-Service -Name $Name -Force -ErrorAction Stop
            $svc.WaitForStatus("Stopped", "00:00:10")
        }
    } catch {
        Write-Log "Unable to stop service: $Name | $_" "ERROR"
        throw
    }
}

function Start-ServiceSafe {
    param([string]$Name)
    try {
        $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
        if ($null -eq $svc) { return }
        if ($svc.Status -ne "Running") {
            Write-Log "Starting service: $Name"
            Start-Service -Name $Name -ErrorAction Stop
            $svc.WaitForStatus("Running", "00:00:10")
        }
    } catch {
        Write-Log "Unable to start service: $Name | $_" "ERROR"
        throw
    }
}

function Test-FreeSpace {
    param([int]$MinimumGB = 5)
    try {
        $freeGB = [math]::Round((Get-PSDrive C).Free / 1GB, 2)
        if ($freeGB -lt $MinimumGB) { Write-Log "Low free space: $freeGB GB" "WARN"; return $false }
        return $true
    } catch {
        Write-Log "Free space check failed: $_" "ERROR"
        throw
    }
}

# Thread-safe progress reporting for async execution
$Global:ProgressQueue = [System.Collections.Concurrent.ConcurrentQueue[string]]::new()

function Invoke-ModuleSafe {
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    param([string]$Name, [scriptblock]$Script)
    $sw = [System.Diagnostics.Stopwatch]::StartNew()

    if (!$PSCmdlet.ShouldProcess($Name, "Run APMS module")) {
        $sw.Stop()
        $status = if ($WhatIfPreference) { "PREVIEW" } else { "CANCELLED" }
        $Global:ModuleResults.Add([PSCustomObject]@{
            Module = $Name
            Status = $status
            Error = $null
            Elapsed = $sw.Elapsed
            ElapsedStr = "$($sw.Elapsed.TotalSeconds.ToString('N1'))s"
            StatusColor = if ($status -eq "PREVIEW") { "#D7A600" } else { "#777777" }
        })
        Write-Log "$status`: $Name"
        return
    }

    try {
        Write-Log "Executing module: $Name"
        $Global:ProgressQueue.Enqueue("START:$Name")
        $moduleOutput = @(& $Script)
        $skipResult = $moduleOutput |
            Where-Object {
                $statusProperty = $_.PSObject.Properties["APMSStatus"]
                $null -ne $statusProperty -and $statusProperty.Value -eq "SKIPPED"
            } |
            Select-Object -First 1
        if ($null -ne $skipResult) {
            $sw.Stop()
            $Global:ModuleResults.Add([PSCustomObject]@{
                Module = $Name
                Status = "SKIPPED"
                Error = [string]$skipResult.Reason
                Elapsed = $sw.Elapsed
                ElapsedStr = "$($sw.Elapsed.TotalSeconds.ToString('N1'))s"
                StatusColor = "#777777"
            })
            $Global:ProgressQueue.Enqueue("SKIPPED:$Name")
            Write-Log "Skipped module: $Name | $($skipResult.Reason)" "WARN"
            return
        }
        $sw.Stop()
        $Global:ModuleResults.Add([PSCustomObject]@{
            Module  = $Name
            Status  = "OK"
            Error   = $null
            Elapsed = $sw.Elapsed
            ElapsedStr = "$($sw.Elapsed.TotalSeconds.ToString('N1'))s"
            StatusColor = "#4CAF50"
        })
        $Global:ProgressQueue.Enqueue("OK:$Name")
        Write-Log "Module completed: $Name ($($sw.Elapsed.TotalSeconds.ToString('N1'))s)"
    } catch {
        $sw.Stop()
        $Global:ModuleResults.Add([PSCustomObject]@{
            Module  = $Name
            Status  = "ERROR"
            Error   = $_.Exception.Message
            Elapsed = $sw.Elapsed
            ElapsedStr = "$($sw.Elapsed.TotalSeconds.ToString('N1'))s"
            StatusColor = "#F44336"
        })
        $Global:ProgressQueue.Enqueue("ERROR:$Name")
        Write-Log "Module failed: $Name | $_" "ERROR"
    }
}

# =====================================================================
# RESTORE POINT
# =====================================================================

function New-RestorePoint {
    if ($SkipRestorePoint -or -not $Global:Settings.RestorePoint) {
        Write-Log "Restore point skipped"; return
    }
    try {
        Write-Log "Creating restore point"
        Enable-ComputerRestore -Drive "C:\" | Out-Null
        Checkpoint-Computer -Description $RestoreName -RestorePointType "MODIFY_SETTINGS"
        Write-Log "Restore point created"
    } catch {
        Write-Log "Restore point creation failed: $_" "ERROR"
        throw
    }
}

# =====================================================================
# CLEANUP ENGINE
# =====================================================================

function Remove-FolderContent {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return }
    if (Test-APMSProtectedPath -Path $Path -ExcludedPaths $Global:ExcludedPaths) {
        Write-Log "Blocked protected path: $Path" "WARN"
        return
    }
    if (!(Test-Path $Path)) { Write-Log "Path not found: $Path" "WARN"; return }
    try {
        $items = Get-ChildItem -Path $Path -Force -Recurse -ErrorAction SilentlyContinue |
            Where-Object { ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0 } |
            Sort-Object -Property @{ Expression = { $_.FullName.Length }; Descending = $true }
        $removedSize = [Int64]0
        foreach ($item in $items) {
            try {
                if ($item.Extension -in @(".etl", ".blf")) { continue }
                $itemSize = if ($item.PSIsContainer) { 0 } else { [Int64]$item.Length }
                Remove-Item -LiteralPath $item.FullName -Force -Recurse -ErrorAction Stop
                $removedSize += $itemSize
            } catch { Write-Log "Skipped locked file: $($item.FullName)" "WARN" }
        }
        $Global:TotalFreedBytes += $removedSize
        Write-Log "Cleaned: $Path | Freed: $(Convert-Bytes $removedSize)"
    } catch {
        Write-Log "Cleanup failed: $Path | $_" "ERROR"
        throw
    }
}

# =====================================================================
# CLEANUP MODULES
# =====================================================================

function Clear-OldLogs {
    Write-Log "Cleaning old logs"
    $maxAge = (Get-Date).AddDays(-30)
    @($LogsPath, $ReportsPath) | ForEach-Object {
        Get-ChildItem -Path $_ -File -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -lt $maxAge } |
            Remove-Item -Force -ErrorAction SilentlyContinue
    }
}

function Clear-TempFiles {
    Write-Log "Cleaning temporary files"
    @($env:TEMP, "C:\Windows\Temp", "C:\Temp") | ForEach-Object { Remove-FolderContent $_ }
}

function Clear-DNS {
    Write-Log "Flushing DNS cache"
    & ipconfig.exe /flushdns | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "DNS flush failed with exit code $LASTEXITCODE." }
}

function Clear-Recycle {
    Write-Log "Emptying recycle bin"
    Clear-RecycleBin -Force -ErrorAction Stop
}

function Clear-WindowsUpdateCache {
    Write-Log "Cleaning Windows Update cache"
    $serviceStates = @{}
    foreach ($name in @("wuauserv", "bits")) {
        $service = Get-Service -Name $name -ErrorAction SilentlyContinue
        if ($null -ne $service) { $serviceStates[$name] = $service.Status }
    }
    try {
        Stop-ServiceSafe "wuauserv"
        Stop-ServiceSafe "bits"
        Remove-FolderContent "C:\Windows\SoftwareDistribution\Download"
    } finally {
        foreach ($name in @("wuauserv", "bits")) {
            if ($serviceStates[$name] -eq "Running") { Start-ServiceSafe $name }
        }
    }
}

function Clear-WER {
    Write-Log "Cleaning WER reports"
    Remove-FolderContent "C:\ProgramData\Microsoft\Windows\WER"
}

function Clear-BrowserCache {
    Write-Log "Cleaning browser cache"
    @(
        "$env:LOCALAPPDATA\Google\Chrome\User Data",
        "$env:LOCALAPPDATA\Microsoft\Edge\User Data"
    ) | ForEach-Object {
        Get-ChildItem $_ -Directory -ErrorAction SilentlyContinue |
            ForEach-Object { Remove-FolderContent (Join-Path $_.FullName "Cache") }
    }
    Get-ChildItem "$env:LOCALAPPDATA\Mozilla\Firefox\Profiles" -Directory -ErrorAction SilentlyContinue |
        ForEach-Object { Remove-FolderContent (Join-Path $_.FullName "cache2") }
}

function Clear-DeliveryOptimization {
    Write-Log "Cleaning Delivery Optimization cache"
    Remove-FolderContent "C:\Windows\SoftwareDistribution\DeliveryOptimization"
}

function Clear-GPUShaderCache {
    Write-Log "Cleaning GPU shader cache"
    @(
        "$env:LOCALAPPDATA\D3DSCache",
        "$env:LOCALAPPDATA\NVIDIA\DXCache",
        "$env:LOCALAPPDATA\NVIDIA\GLCache"
    ) | ForEach-Object { Remove-FolderContent $_ }
}

function Clear-DefenderHistory {
    Write-Log "Cleaning Defender history"
    Remove-FolderContent "C:\ProgramData\Microsoft\Windows Defender\Scans\History"
}

function Clear-MemoryDumps {
    Write-Log "Cleaning memory dumps"
    @("C:\Windows\Minidump", "C:\Windows\MEMORY.DMP") | ForEach-Object { Remove-FolderContent $_ }
}

function Clear-Prefetch {
    Write-Log "Cleaning Prefetch"
    Remove-FolderContent "C:\Windows\Prefetch"
}

function Optimize-WinSxS {
    if (!(Test-FreeSpace 10)) {
        return [PSCustomObject]@{
            APMSStatus = "SKIPPED"
            Reason = "Requires at least 10 GB of free space."
        }
    }
    Write-Log "Optimizing WinSxS"
    & dism.exe /Online /Cleanup-Image /StartComponentCleanup /ResetBase
    if ($LASTEXITCODE -ne 0) { throw "DISM WinSxS cleanup failed with exit code $LASTEXITCODE." }
}

function Invoke-DISMScan {
    if (!(Test-FreeSpace 10)) {
        return [PSCustomObject]@{
            APMSStatus = "SKIPPED"
            Reason = "Requires at least 10 GB of free space."
        }
    }
    Write-Log "Running DISM"
    & dism.exe /Online /Cleanup-Image /RestoreHealth /StartComponentCleanup /NoRestart
    if ($LASTEXITCODE -ne 0) { throw "DISM repair failed with exit code $LASTEXITCODE." }
}

function Invoke-SFCScan {
    Write-Log "Running SFC"
    & sfc.exe /scannow
    if ($LASTEXITCODE -ne 0) { throw "SFC scan failed with exit code $LASTEXITCODE." }
}

function Export-DriverInventory {
    Write-Log "Exporting driver inventory"
    & pnputil.exe /enum-drivers 2>&1 |
        Set-Content -LiteralPath (Join-Path $LogsPath "drivers_$Date.txt") -Encoding UTF8
    if ($LASTEXITCODE -ne 0) { throw "Driver inventory export failed with exit code $LASTEXITCODE." }
}

function Get-SystemTelemetry {
    Write-Log "Collecting hardware snapshot"
    $cpu  = Get-CimInstance Win32_Processor | Select-Object -ExpandProperty Name
    $ram  = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 2)
    $disk = Get-PSDrive C
    [PSCustomObject]@{ CPU=$cpu; RAM_GB=$ram; FreeSpace=Convert-Bytes $disk.Free; Date=Get-Date } |
        ConvertTo-Json | Set-Content (Join-Path $ReportsPath "Telemetry_$Date.json")
}

function Install-ScheduledTask {
    Write-Log "Installing scheduled task"
    $action  = New-ScheduledTaskAction -Execute "powershell.exe" `
        -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$Global:APMSScriptPath`" -Silent -Full"
    $trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At 3am
    Register-ScheduledTask -TaskName "APMS" -Action $action -Trigger $trigger -RunLevel Highest -Force
}

# =====================================================================
# DEBLOAT MODULES
# Debloat approach inspired by Win11Debloat by Raphire
# https://github.com/Raphire/Win11Debloat
# Registry keys and implementation are original.
# =====================================================================

function Disable-Telemetry {
    Write-Log "Disabling telemetry and tracking"
    $keys = @{
        "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection" = @{ "AllowTelemetry"=0 }
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection" = @{
            "AllowTelemetry"=0; "MaxTelemetryAllowed"=0
        }
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Privacy" = @{
            "TailoredExperiencesWithDiagnosticDataEnabled"=0
        }
        "HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo" = @{ "DisabledByGroupPolicy"=1 }
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\AdvertisingInfo" = @{ "Enabled"=0 }
    }
    foreach ($p in $keys.Keys) {
        foreach ($n in $keys[$p].Keys) {
            Set-APMSRegistryValue -Path $p -Name $n -Value $keys[$p][$n] -Type DWord
        }
    }
    Write-Log "Telemetry disabled"
}

function Disable-Suggestions {
    Write-Log "Disabling tips and suggested content"
    $keys = @{
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager" = @{
            "SubscribedContent-338388Enabled"=0; "SubscribedContent-338389Enabled"=0
            "SubscribedContent-353698Enabled"=0; "SystemPaneSuggestionsEnabled"=0
            "SilentInstalledAppsEnabled"=0
        }
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced" = @{
            "ShowSyncProviderNotifications"=0
        }
    }
    foreach ($p in $keys.Keys) {
        foreach ($n in $keys[$p].Keys) {
            Set-APMSRegistryValue -Path $p -Name $n -Value $keys[$p][$n] -Type DWord
        }
    }
    Write-Log "Suggestions disabled"
}

function Disable-LockscreenTips {
    Write-Log "Disabling lock screen tips"
    $p = "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"
    Set-APMSRegistryValue -Path $p -Name "RotatingLockScreenOverlayEnabled" -Value 0 -Type DWord
    Set-APMSRegistryValue -Path $p -Name "SubscribedContent-338387Enabled" -Value 0 -Type DWord
    Write-Log "Lock screen tips disabled"
}

function Disable-EdgeAds {
    Write-Log "Disabling Edge ads and newsfeed"
    $keys = @{
        "HKLM:\SOFTWARE\Policies\Microsoft\Edge" = @{
            "HubsSidebarEnabled"=0; "ShowRecommendationsEnabled"=0
        }
        "HKCU:\SOFTWARE\Policies\Microsoft\Edge" = @{ "PersonalizationReportingEnabled"=0 }
    }
    foreach ($p in $keys.Keys) {
        foreach ($n in $keys[$p].Keys) {
            Set-APMSRegistryValue -Path $p -Name $n -Value $keys[$p][$n] -Type DWord
        }
    }
    Write-Log "Edge ads disabled"
}

function Disable-DeliveryOptimization {
    Write-Log "Disabling Delivery Optimization service"
    $p = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization"
    Set-APMSRegistryValue -Path $p -Name "DODownloadMode" -Value 0 -Type DWord
    Set-APMSServiceStartup -Name "DoSvc" -StartupType Disabled
    Stop-ServiceSafe "DoSvc"
    Write-Log "Delivery Optimization disabled"
}

$Global:DefaultBloatApps = @(
    "Microsoft.BingNews","Microsoft.BingWeather","Microsoft.BingFinance",
    "Microsoft.BingSports","Microsoft.GetHelp","Microsoft.Getstarted",
    "Microsoft.MicrosoftSolitaireCollection","Microsoft.MicrosoftOfficeHub",
    "Microsoft.People","Microsoft.SkypeApp","Microsoft.Todos",
    "Microsoft.WindowsFeedbackHub","Microsoft.WindowsMaps",
    "Microsoft.ZuneMusic","Microsoft.ZuneVideo","Microsoft.YourPhone",
    "Microsoft.Xbox.TCUI","Microsoft.XboxGameOverlay","Microsoft.XboxGamingOverlay",
    "Microsoft.XboxIdentityProvider","Clipchamp.Clipchamp","MicrosoftTeams",
    "Microsoft.MixedReality.Portal"
)

function Remove-BloatApps {
    param([string[]]$Apps = $Global:DefaultBloatApps)
    Write-Log "Removing bloatware apps"
    $failedApps = [System.Collections.Generic.List[string]]::new()
    foreach ($app in $Apps) {
        try {
            $pkg = Get-AppxPackage -Name $app -AllUsers -ErrorAction SilentlyContinue
            if ($null -ne $pkg) {
                Write-Log "Removing: $app"
                foreach ($installedPackage in $pkg) {
                    Remove-AppxPackage -Package $installedPackage.PackageFullName -AllUsers -ErrorAction Stop
                    Add-APMSChangeRecord @{
                        Kind = "IrreversiblePackage"
                        Package = $installedPackage.PackageFullName
                    }
                }
            }
            $prov = Get-AppxProvisionedPackage -Online | Where-Object { $_.DisplayName -eq $app }
            if ($null -ne $prov) {
                foreach ($provisionedPackage in $prov) {
                    Remove-AppxProvisionedPackage -Online -PackageName $provisionedPackage.PackageName -ErrorAction Stop
                    Add-APMSChangeRecord @{
                        Kind = "IrreversiblePackage"
                        Package = $provisionedPackage.PackageName
                    }
                }
            }
        } catch {
            $failedApps.Add($app)
            Write-Log "Failed to remove: $app | $_" "ERROR"
        }
    }
    if ($failedApps.Count -gt 0) { throw "Failed to remove app(s): $($failedApps -join ', ')" }
    Write-Log "Bloatware removal complete"
}

# =====================================================================
# WINTOYS-INSPIRED MODULES
# =====================================================================

function Enable-BoostMode {
    Write-Log "Enabling Boost Mode"
    try {
        # Set High Performance power plan
        powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c

        # Boost GPU priority via registry
        $gpuPath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games"
        if (!(Test-Path $gpuPath)) { New-Item -Path $gpuPath -Force | Out-Null }
        Set-ItemProperty -Path $gpuPath -Name "GPU Priority"       -Value 8    -Type DWord -Force
        Set-ItemProperty -Path $gpuPath -Name "Priority"           -Value 6    -Type DWord -Force
        Set-ItemProperty -Path $gpuPath -Name "Scheduling Category"-Value "High" -Force

        # Disable CPU throttling
        $throttle = "HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling"
        if (!(Test-Path $throttle)) { New-Item -Path $throttle -Force | Out-Null }
        Set-ItemProperty -Path $throttle -Name "PowerThrottlingOff" -Value 1 -Type DWord -Force

        Write-Log "Boost Mode enabled"
    } catch {
        Write-Log "Boost Mode failed: $_" "ERROR"
        throw
    }
}

function Disable-BoostMode {
    Write-Log "Disabling Boost Mode (restoring defaults)"
    try {
        powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e
        $throttle = "HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling"
        if (Test-Path $throttle) {
            Set-ItemProperty -Path $throttle -Name "PowerThrottlingOff" -Value 0 -Type DWord -Force
        }
        Write-Log "Boost Mode disabled"
    } catch {
        Write-Log "Disable Boost Mode failed: $_" "ERROR"
        throw
    }
}

function Invoke-RepairTools {
    Write-Log "Running repair tools"
    try {
        # Re-register all Store apps for current user
        Write-Log "Re-registering Store apps"
        Get-AppxPackage -AllUsers | ForEach-Object {
            Add-AppxPackage -DisableDevelopmentMode -Register "$($_.InstallLocation)\AppXManifest.xml" `
                -ErrorAction SilentlyContinue
        }
        # Reset Windows Store cache
        Write-Log "Resetting Store cache"
        wsreset.exe
        # Rebuild icon cache
        Write-Log "Rebuilding icon cache"
        Stop-ServiceSafe "IconCache" 2>$null
        $iconCache = "$env:LOCALAPPDATA\Microsoft\Windows\Explorer"
        Get-ChildItem $iconCache -Filter "iconcache*" -ErrorAction SilentlyContinue |
            Remove-Item -Force -ErrorAction SilentlyContinue
        # Restart Explorer to apply
        Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
        Write-Log "Repair tools complete"
    } catch {
        Write-Log "Repair tools failed: $_" "ERROR"
        throw
    }
}

function Get-StartupItems {
    $items = @()
    $regPaths = @(
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run",
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run"
    )
    foreach ($path in $regPaths) {
        if (Test-Path $path) {
            Get-ItemProperty -Path $path -ErrorAction SilentlyContinue |
                Get-Member -MemberType NoteProperty |
                Where-Object { $_.Name -notmatch "^PS" } |
                ForEach-Object {
                    $items += [PSCustomObject]@{
                        Name    = $_.Name
                        Path    = $path
                        Command = (Get-ItemProperty -Path $path).$($_.Name)
                        Source  = "Registry"
                        Enabled = $true
                    }
                }
        }
    }
    return $items
}

function Disable-StartupItem {
    param([string]$Name, [string]$RegPath)
    if ($Global:APMSPreview) {
        Write-Log "What if: disable startup item $Name from $RegPath"
        return
    }
    try {
        $backupPath = $RegPath -replace "\\Run$", "\Run-Disabled"
        if (!(Test-Path $backupPath)) { New-Item -Path $backupPath -Force | Out-Null }
        $value = (Get-ItemProperty -Path $RegPath -Name $Name -ErrorAction Stop).$Name
        Set-ItemProperty -Path $backupPath -Name $Name -Value $value -Force
        Remove-ItemProperty -Path $RegPath -Name $Name -Force
        Write-Log "Startup item disabled: $Name"
    } catch { Write-Log "Failed to disable startup item: $Name | $_" "ERROR" }
}

function Enable-StartupItem {
    param([string]$Name, [string]$RegPath)
    if ($Global:APMSPreview) {
        Write-Log "What if: enable startup item $Name in $RegPath"
        return
    }
    try {
        $backupPath = $RegPath -replace "\\Run$", "\Run-Disabled"
        $value = (Get-ItemProperty -Path $backupPath -Name $Name -ErrorAction Stop).$Name
        Set-ItemProperty -Path $RegPath -Name $Name -Value $value -Force
        Remove-ItemProperty -Path $backupPath -Name $Name -Force
        Write-Log "Startup item enabled: $Name"
    } catch { Write-Log "Failed to enable startup item: $Name | $_" "ERROR" }
}

# =====================================================================
# REPORT
# =====================================================================

function Export-HTMLReport {
    Add-Type -AssemblyName System.Web
    $freed      = Convert-Bytes $Global:TotalFreedBytes
    $logContent = Get-Content $LogFile | Out-String
    $encodedLog = [System.Web.HttpUtility]::HtmlEncode($logContent)
    $elapsed    = New-TimeSpan -Start $ScriptStart -End (Get-Date)
    $summary = Get-APMSResultSummary -Results @($Global:ModuleResults)
    $rows = ($Global:ModuleResults | ForEach-Object {
        $moduleName = [System.Web.HttpUtility]::HtmlEncode([string]$_.Module)
        $status = [System.Web.HttpUtility]::HtmlEncode([string]$_.Status)
        $errorText = [System.Web.HttpUtility]::HtmlEncode([string]$_.Error)
        $elapsedText = if ($null -ne $_.Elapsed) {
            "$($_.Elapsed.TotalSeconds.ToString('N1'))s"
        } else {
            [System.Web.HttpUtility]::HtmlEncode([string]$_.ElapsedStr)
        }
        "<tr><td>$moduleName</td><td>$status</td><td>$elapsedText</td><td>$errorText</td></tr>"
    }) -join "`n"
$html = @"
<!DOCTYPE html><html><head><title>APMS Report</title>
<style>
body{background:#111;color:#eee;font-family:Arial;padding:30px}
h1{color:#fff}table{border-collapse:collapse;width:100%}
td,th{border:1px solid #555;padding:8px}
.ok{color:#4caf50}.err{color:#f44336}
pre{background:#222;padding:20px;white-space:pre-wrap;font-size:12px}
</style></head><body>
<h1>APMS Report</h1>
<p><b>Date:</b> $(Get-Date)</p>
<p><b>Total Freed Space:</b> $freed</p>
<p><b>Execution Time:</b> $elapsed</p>
<p><b>Modules:</b> $($summary.Succeeded) succeeded, $($summary.Failed) failed, $($summary.Planned) previewed, $($summary.Skipped) skipped</p>
<h2>Module Results</h2>
<table><tr><th>Module</th><th>Status</th><th>Time</th><th>Details</th></tr>$rows</table>
<h2>Logs</h2><pre>$encodedLog</pre>
</body></html>
"@
    Set-Content -Path $ReportFile -Value $html -Encoding UTF8
}

# =====================================================================
# EXIT ENGINE
# =====================================================================

function Stop-APMS {
    Export-HTMLReport
    Export-JSONReport
    if ($ExportDiagnostics) { [void](Export-APMSDiagnostics) }
    $elapsed = New-TimeSpan -Start $ScriptStart -End (Get-Date)
    Write-Log "Execution Time: $elapsed"
    Write-Log "Total Freed Space: $(Convert-Bytes $Global:TotalFreedBytes)"
    [GC]::Collect()
    [GC]::WaitForPendingFinalizers()
    try { Stop-Transcript -ErrorAction Stop | Out-Null }
    catch { Write-Log "Unable to stop transcript: $_" "WARN" }
    $summary = Get-APMSResultSummary -Results @($Global:ModuleResults)
    if ($summary.Failed -gt 0) { exit 1 }
    if ($summary.Cancelled -gt 0) { exit 2 }
    exit 0
}

# =====================================================================
# FULL CLEANUP (CLI)
# =====================================================================

function Invoke-FullCleanup {
    Invoke-ModuleSafe "Restore Point"       { New-RestorePoint }
    Invoke-ModuleSafe "Old Logs"             { Clear-OldLogs }
    Invoke-ModuleSafe "Temp Files"           { Clear-TempFiles }
    Invoke-ModuleSafe "DNS Cache"            { Clear-DNS }
    Invoke-ModuleSafe "Recycle Bin"          { Clear-Recycle }
    Invoke-ModuleSafe "Windows Update"       { Clear-WindowsUpdateCache }
    Invoke-ModuleSafe "WER Reports"          { Clear-WER }
    Invoke-ModuleSafe "Browser Cache"        { Clear-BrowserCache }
    Invoke-ModuleSafe "Delivery Opt."        { Clear-DeliveryOptimization }
    Invoke-ModuleSafe "GPU Shader Cache"     { Clear-GPUShaderCache }
    Invoke-ModuleSafe "Defender History"     { Clear-DefenderHistory }
    Invoke-ModuleSafe "Memory Dumps"         { Clear-MemoryDumps }
    Invoke-ModuleSafe "WinSxS"              { Optimize-WinSxS }
    Invoke-ModuleSafe "DISM"                { Invoke-DISMScan }
    Invoke-ModuleSafe "SFC"                 { Invoke-SFCScan }
    Invoke-ModuleSafe "Driver Inventory"    { Export-DriverInventory }
}

function Invoke-DebloatAll {
    Invoke-ModuleSafe "Disable Telemetry"       { Disable-Telemetry }
    Invoke-ModuleSafe "Disable Suggestions"     { Disable-Suggestions }
    Invoke-ModuleSafe "Disable Lockscreen Tips" { Disable-LockscreenTips }
    Invoke-ModuleSafe "Disable Edge Ads"        { Disable-EdgeAds }
    Invoke-ModuleSafe "Disable DO Service"      { Disable-DeliveryOptimization }
    Invoke-ModuleSafe "Remove Bloat Apps"       { Remove-BloatApps }
}

function Invoke-APMSProfile {
    param([Parameter(Mandatory)][object]$ProfileData)

    $selection = $ProfileData.Selections
    if ($selection.PSObject.Properties.Name -contains "RestorePoint" -and $selection.RestorePoint) {
        Invoke-ModuleSafe "Restore Point" { New-RestorePoint }
    }

    $moduleMap = [ordered]@{
        Temp          = @{ Name = "Temp Files"; Script = { Clear-TempFiles } }
        DNS           = @{ Name = "DNS Cache"; Script = { Clear-DNS } }
        Recycle       = @{ Name = "Recycle Bin"; Script = { Clear-Recycle } }
        Prefetch      = @{ Name = "Prefetch"; Script = { Clear-Prefetch } }
        MemDumps      = @{ Name = "Memory Dumps"; Script = { Clear-MemoryDumps } }
        Browser       = @{ Name = "Browser Cache"; Script = { Clear-BrowserCache } }
        WinUpdate     = @{ Name = "Windows Update"; Script = { Clear-WindowsUpdateCache } }
        DelivOpt      = @{ Name = "Delivery Opt."; Script = { Clear-DeliveryOptimization } }
        WER           = @{ Name = "WER Reports"; Script = { Clear-WER } }
        GPU           = @{ Name = "GPU Shader Cache"; Script = { Clear-GPUShaderCache } }
        Defender      = @{ Name = "Defender History"; Script = { Clear-DefenderHistory } }
        WinSxS        = @{ Name = "WinSxS"; Script = { Optimize-WinSxS } }
        DISM          = @{ Name = "DISM"; Script = { Invoke-DISMScan } }
        SFC           = @{ Name = "SFC"; Script = { Invoke-SFCScan } }
        Telemetry     = @{ Name = "Disable Telemetry"; Script = { Disable-Telemetry } }
        Suggestions   = @{ Name = "Disable Suggestions"; Script = { Disable-Suggestions } }
        Lockscreen    = @{ Name = "Disable Lockscreen Tips"; Script = { Disable-LockscreenTips } }
        EdgeAds       = @{ Name = "Disable Edge Ads"; Script = { Disable-EdgeAds } }
        DoSvc         = @{ Name = "Disable DO Service"; Script = { Disable-DeliveryOptimization } }
        Bloat         = @{ Name = "Remove Bloat Apps"; Script = { Remove-BloatApps } }
        HwSnap        = @{ Name = "HW Snapshot"; Script = { Get-SystemTelemetry } }
        Drivers       = @{ Name = "Driver Inventory"; Script = { Export-DriverInventory } }
        Task          = @{ Name = "Scheduled Task"; Script = { Install-ScheduledTask } }
        BoostEnable   = @{ Name = "Enable Boost Mode"; Script = { Enable-BoostMode } }
        BoostDisable  = @{ Name = "Restore Power Plan"; Script = { Disable-BoostMode } }
        Repair        = @{ Name = "Repair Tools"; Script = { Invoke-RepairTools } }
    }

    foreach ($key in $moduleMap.Keys) {
        if ($selection.PSObject.Properties.Name -contains $key -and $selection.$key) {
            Invoke-ModuleSafe $moduleMap[$key].Name $moduleMap[$key].Script
        }
    }
    Invoke-ModuleSafe "Old Logs" { Clear-OldLogs }
}

# =====================================================================
# MAIN
# =====================================================================

Write-Log "========================================="
Write-Log "START APMS"
Write-Log "========================================="
Write-Log "Execution Path: $PSScriptRoot"
Write-Log "Silent Mode: $Silent"
Write-Log "PowerShell Version: $($PSVersionTable.PSVersion)"

# =====================================================================
# CLI MODE
# =====================================================================

$cliModes = @($Full, $Temp, $Browser, $WindowsUpdate, $DISM, $SFC, $Telemetry, $Debloat) |
   Where-Object { $_ }
if ($Profile -and $cliModes.Count -gt 0) {
   throw "Use -Profile by itself; do not combine it with an individual CLI module switch."
}
if ($cliModes.Count -gt 1) {
   throw "Select only one CLI mode at a time."
}
if ($Rollback -and ($Profile -or $cliModes.Count -gt 0)) {
   throw "-Rollback cannot be combined with a profile or cleanup module switch."
}

if ($Rollback) {
   Invoke-ModuleSafe "Restore Previous Changes" { Restore-APMSChanges }
   Stop-APMS
}

if ($ExportDiagnostics -and !$Profile -and !$Rollback -and $cliModes.Count -eq 0) {
   $archive = Export-APMSDiagnostics
   Write-Log "Diagnostics archive: $archive"
   try { Stop-Transcript -ErrorAction Stop | Out-Null }
   catch { Write-Log "Unable to stop transcript: $_" "WARN" }
   exit
}

if ($Profile) {
   $profileData = Read-APMSProfile -Path $Profile -ProfilesDirectory $ProfilesPath
   Invoke-APMSProfile -ProfileData $profileData
   Stop-APMS
}

if ($Full) {
   Invoke-FullCleanup
   Stop-APMS
}
if ($Temp) {
   Invoke-ModuleSafe "Restore Point" { New-RestorePoint }
   Invoke-ModuleSafe "Temp Files" { Clear-TempFiles }
   Stop-APMS
}
if ($Browser) {
   Invoke-ModuleSafe "Restore Point" { New-RestorePoint }
   Invoke-ModuleSafe "Browser Cache" { Clear-BrowserCache }
   Stop-APMS
}
if ($WindowsUpdate) {
   Invoke-ModuleSafe "Restore Point" { New-RestorePoint }
   Invoke-ModuleSafe "Windows Update" { Clear-WindowsUpdateCache }
   Stop-APMS
}
if ($DISM) {
   Invoke-ModuleSafe "Restore Point" { New-RestorePoint }
   Invoke-ModuleSafe "DISM" { Invoke-DISMScan }
   Stop-APMS
}
if ($SFC) {
   Invoke-ModuleSafe "Restore Point" { New-RestorePoint }
   Invoke-ModuleSafe "SFC" { Invoke-SFCScan }
   Stop-APMS
}
if ($Telemetry) {
   Invoke-ModuleSafe "HW Snapshot" { Get-SystemTelemetry }
   Stop-APMS
}
if ($Debloat) {
   Invoke-DebloatAll
   Stop-APMS
}

# =====================================================================
# WPF GUI
# =====================================================================

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

# DWM dark title bar via P/Invoke
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class DwmHelper {
    [DllImport("dwmapi.dll")]
    public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);
    public static void SetDarkTitleBar(IntPtr hwnd) {
        int dark = 1;
        DwmSetWindowAttribute(hwnd, 20, ref dark, sizeof(int)); // DWMWA_USE_IMMERSIVE_DARK_MODE
    }
}
"@

[xml]$xaml = @"
<Window
    xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
    Title="APMS - Advanced Performance Management Suite"
    Height="660" Width="960"
    MinHeight="600" MinWidth="860"
    WindowStartupLocation="CenterScreen"
    Background="#1A1A1A"
    FontFamily="Segoe UI">

    <WindowChrome.WindowChrome>
        <WindowChrome CaptionHeight="0" ResizeBorderThickness="6"
                      CornerRadius="0" GlassFrameThickness="0,0,0,1"/>
    </WindowChrome.WindowChrome>

    <Window.Resources>

        <Style x:Key="SectionHeader" TargetType="TextBlock">
            <Setter Property="FontSize"   Value="13"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Foreground" Value="#F0F0F0"/>
            <Setter Property="Margin"     Value="0,0,0,8"/>
        </Style>

        <Style x:Key="OptionCheck" TargetType="CheckBox">
            <Setter Property="Margin"     Value="0,3,0,3"/>
            <Setter Property="FontSize"   Value="12"/>
            <Setter Property="Foreground" Value="#D0D0D0"/>
        </Style>

        <Style x:Key="NavButton" TargetType="Button">
            <Setter Property="Height"          Value="36"/>
            <Setter Property="MinWidth"        Value="100"/>
            <Setter Property="Padding"         Value="16,0"/>
            <Setter Property="FontSize"        Value="13"/>
            <Setter Property="Cursor"          Value="Hand"/>
            <Setter Property="BorderThickness" Value="1"/>
        </Style>

        <Style x:Key="PrimaryButton" TargetType="Button" BasedOn="{StaticResource NavButton}">
            <Setter Property="Background"  Value="#0067C0"/>
            <Setter Property="Foreground"  Value="White"/>
            <Setter Property="BorderBrush" Value="#0067C0"/>
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#005BA1"/>
                </Trigger>
                <Trigger Property="IsEnabled" Value="False">
                    <Setter Property="Background" Value="#444"/>
                    <Setter Property="Foreground"  Value="#888"/>
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style x:Key="SecondaryButton" TargetType="Button" BasedOn="{StaticResource NavButton}">
            <Setter Property="Background"  Value="#2A2A2A"/>
            <Setter Property="Foreground"  Value="#F0F0F0"/>
            <Setter Property="BorderBrush" Value="#555555"/>
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#333"/>
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style x:Key="PresetButton" TargetType="Button" BasedOn="{StaticResource NavButton}">
            <Setter Property="Background"  Value="#2A2A2A"/>
            <Setter Property="Foreground"  Value="#F0F0F0"/>
            <Setter Property="BorderBrush" Value="#555555"/>
            <Setter Property="FontSize"    Value="12"/>
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#333"/>
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style x:Key="TitleBarButton" TargetType="Button">
            <Setter Property="Width"           Value="46"/>
            <Setter Property="Height"          Value="32"/>
            <Setter Property="Background"      Value="Transparent"/>
            <Setter Property="Foreground"      Value="#CCCCCC"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="FontSize"        Value="11"/>
            <Setter Property="Cursor"          Value="Hand"/>
            <Setter Property="WindowChrome.IsHitTestVisibleInChrome" Value="True"/>
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#333333"/>
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style x:Key="CloseButton" TargetType="Button" BasedOn="{StaticResource TitleBarButton}">
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#C42B1C"/>
                    <Setter Property="Foreground"  Value="White"/>
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style x:Key="SectionCard" TargetType="Border">
            <Setter Property="Background"      Value="#242424"/>
            <Setter Property="BorderBrush"     Value="#3A3A3A"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="CornerRadius"    Value="6"/>
            <Setter Property="Padding"         Value="16"/>
            <Setter Property="Margin"          Value="6"/>
        </Style>

        <Style TargetType="ComboBoxItem">
            <Setter Property="Background"  Value="#2A2A2A"/>
            <Setter Property="Foreground"  Value="#F0F0F0"/>
            <Setter Property="Padding"     Value="8,5"/>
            <Setter Property="FontSize"    Value="12"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBoxItem">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsHighlighted" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#0067C0"/>
                                <Setter Property="Foreground" Value="White"/>
                            </Trigger>
                            <Trigger Property="IsSelected" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="#333333"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style TargetType="ComboBox">
            <Setter Property="Background"      Value="#2A2A2A"/>
            <Setter Property="Foreground"      Value="#F0F0F0"/>
            <Setter Property="BorderBrush"     Value="#555555"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="FontSize"        Value="12"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBox">
                        <Grid>
                            <ToggleButton x:Name="ToggleButton"
                                          Background="#2A2A2A" BorderBrush="#555555"
                                          BorderThickness="1" Foreground="#F0F0F0"
                                          Focusable="False" IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}"
                                          ClickMode="Press">
                                <ToggleButton.Template>
                                    <ControlTemplate TargetType="ToggleButton">
                                        <Border Background="{TemplateBinding Background}"
                                                BorderBrush="{TemplateBinding BorderBrush}"
                                                BorderThickness="{TemplateBinding BorderThickness}"
                                                CornerRadius="2">
                                            <Grid>
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="20"/>
                                                </Grid.ColumnDefinitions>
                                                <ContentPresenter Grid.Column="0" Margin="8,0,0,0"
                                                                  VerticalAlignment="Center"/>
                                                <Path Grid.Column="1" Data="M 0 0 L 4 4 L 8 0 Z"
                                                      Fill="#AAAAAA" HorizontalAlignment="Center"
                                                      VerticalAlignment="Center"/>
                                            </Grid>
                                        </Border>
                                        <ControlTemplate.Triggers>
                                            <Trigger Property="IsMouseOver" Value="True">
                                                <Setter Property="Background" Value="#333333"/>
                                            </Trigger>
                                        </ControlTemplate.Triggers>
                                    </ControlTemplate>
                                </ToggleButton.Template>
                            </ToggleButton>
                            <ContentPresenter x:Name="ContentSite"
                                              IsHitTestVisible="False"
                                              Content="{TemplateBinding SelectionBoxItem}"
                                              ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"
                                              Margin="8,0,24,0"
                                              VerticalAlignment="Center"
                                              HorizontalAlignment="Left"
                                              TextElement.Foreground="#F0F0F0"/>
                            <Popup x:Name="Popup" Placement="Bottom"
                                   IsOpen="{TemplateBinding IsDropDownOpen}"
                                   AllowsTransparency="True" Focusable="False"
                                   PopupAnimation="Slide">
                                <Grid MinWidth="{TemplateBinding ActualWidth}" MaxHeight="200">
                                    <Border Background="#2A2A2A" BorderBrush="#555555" BorderThickness="1"
                                            CornerRadius="2">
                                        <ScrollViewer>
                                            <ItemsPresenter/>
                                        </ScrollViewer>
                                    </Border>
                                </Grid>
                            </Popup>
                        </Grid>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="DotIndicator" TargetType="Ellipse">
            <Setter Property="Width"  Value="8"/>
            <Setter Property="Height" Value="8"/>
            <Setter Property="Margin" Value="4,0"/>
        </Style>

        <Style x:Key="ResultRow" TargetType="Grid">
            <Setter Property="Margin" Value="0,3"/>
        </Style>


        <!-- Page fade animations -->
        <Storyboard x:Key="FadeIn">
            <DoubleAnimation Storyboard.TargetProperty="Opacity"
                             From="0" To="1" Duration="0:0:0.18"
                             EasingFunction="{x:Null}"/>
        </Storyboard>

        <Storyboard x:Key="SlideInRight">
            <DoubleAnimation Storyboard.TargetProperty="(UIElement.RenderTransform).(TranslateTransform.X)"
                             From="30" To="0" Duration="0:0:0.18">
                <DoubleAnimation.EasingFunction>
                    <CubicEase EasingMode="EaseOut"/>
                </DoubleAnimation.EasingFunction>
            </DoubleAnimation>
            <DoubleAnimation Storyboard.TargetProperty="Opacity"
                             From="0" To="1" Duration="0:0:0.18"/>
        </Storyboard>

        <Storyboard x:Key="SlideInLeft">
            <DoubleAnimation Storyboard.TargetProperty="(UIElement.RenderTransform).(TranslateTransform.X)"
                             From="-30" To="0" Duration="0:0:0.18">
                <DoubleAnimation.EasingFunction>
                    <CubicEase EasingMode="EaseOut"/>
                </DoubleAnimation.EasingFunction>
            </DoubleAnimation>
            <DoubleAnimation Storyboard.TargetProperty="Opacity"
                             From="0" To="1" Duration="0:0:0.18"/>
        </Storyboard>

    </Window.Resources>

    <Grid>
        <Grid.RowDefinitions>
            <RowDefinition Height="38"/>   <!-- Custom title bar -->
            <RowDefinition Height="Auto"/> <!-- Subtitle + toolbar -->
            <RowDefinition Height="Auto"/> <!-- Preset buttons -->
            <RowDefinition Height="*"/>    <!-- Page content -->
            <RowDefinition Height="Auto"/> <!-- Bottom bar -->
        </Grid.RowDefinitions>

        <!-- CUSTOM TITLE BAR -->
        <Border Grid.Row="0" Background="#111111"
                BorderBrush="#2A2A2A" BorderThickness="0,0,0,1">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>

                <!-- App name in title bar -->
                <TextBlock Grid.Column="0"
                           Foreground="#AAAAAA" FontSize="12"
                           VerticalAlignment="Center" Margin="14,0,0,0">
                    <Run Text="APMS"/>
                    <Run x:Name="RunVersion" Text="" Foreground="#555555"/>
                </TextBlock>

                <!-- Drag area — double-click to maximize, drag to move -->
                <Rectangle Grid.Column="1" x:Name="DragArea"
                           WindowChrome.IsHitTestVisibleInChrome="True"
                           Fill="Transparent" Cursor="SizeAll"/>

                <!-- Window controls -->
                <StackPanel Grid.Column="2" Orientation="Horizontal">
                    <Button x:Name="BtnMinimize" Content="&#x2014;"
                            Style="{StaticResource TitleBarButton}"/>
                    <Button x:Name="BtnClose" Content="&#x2715;"
                            Style="{StaticResource CloseButton}"/>
                </StackPanel>
            </Grid>
        </Border>

        <!-- SUBTITLE -->
        <Border Grid.Row="1" Background="#1A1A1A" Padding="24,14,24,10">
            <StackPanel>
                <TextBlock x:Name="PageTitle" Text="APMS"
                           FontSize="20" FontWeight="Bold" Foreground="#FFFFFF"/>
                <TextBlock x:Name="PageSubtitle"
                           FontSize="12" Foreground="#999999"
                           Text="Select which modules you want to run" Margin="0,2,0,0"/>
            </StackPanel>
        </Border>

        <!-- PRESET TOOLBAR -->
        <Border Grid.Row="2" Background="#1E1E1E"
                BorderBrush="#2A2A2A" BorderThickness="0,0,0,1" Padding="16,10">
            <WrapPanel Orientation="Horizontal">
                <Button x:Name="BtnSelectAll"  Content="Select All"     Style="{StaticResource PresetButton}" Margin="0,0,8,0"/>
                <Button x:Name="BtnSelectNone" Content="Clear Selection" Style="{StaticResource PresetButton}" Margin="0,0,8,0"/>
                <Button x:Name="BtnSelectSafe" Content="Safe Defaults"   Style="{StaticResource PresetButton}" Margin="0,0,8,0"/>

                <TextBlock x:Name="TxtProfileLabel" Text="Profile"
                           Foreground="#BBBBBB" VerticalAlignment="Center" Margin="12,0,6,0"/>
                <ComboBox x:Name="CmbProfile" Width="140" Height="30"
                          Background="#2A2A2A" Foreground="#F0F0F0"
                          BorderBrush="#555" Margin="0,0,8,0"
                          VerticalContentAlignment="Center" FontSize="12"/>
                <Button x:Name="BtnLoadProfile" Content="Load Profile"
                        Style="{StaticResource PresetButton}" Margin="0,0,12,0"/>

                <!-- Language selector (right-aligned) -->
                <ComboBox x:Name="CmbLanguage" Width="90" Height="30"
                          Background="#2A2A2A" Foreground="#F0F0F0"
                          BorderBrush="#555" Margin="0,0,0,0"
                          HorizontalAlignment="Right"
                          VerticalContentAlignment="Center"
                          FontSize="12">
                    <ComboBoxItem Content="English" Tag="en"/>
                    <ComboBoxItem Content="Espanol" Tag="es"/>
                </ComboBox>
            </WrapPanel>
        </Border>

        <!-- PAGE CONTAINER -->
        <Grid Grid.Row="3">

            <!-- PAGE 1: CLEANUP -->
            <ScrollViewer x:Name="Page1" VerticalScrollBarVisibility="Auto" Padding="12,12,12,0" Opacity="1">
                <ScrollViewer.RenderTransform><TranslateTransform x:Name="Xf1"/></ScrollViewer.RenderTransform>
                <WrapPanel Orientation="Horizontal">

                    <Border Style="{StaticResource SectionCard}" Width="265">
                        <StackPanel>
                            <TextBlock x:Name="HdrTempFiles" Style="{StaticResource SectionHeader}" Text="Temporary Files"/>
                            <CheckBox x:Name="ChkTemp"
                                      ToolTip="Cleans %TEMP%, C:\Windows\Temp and C:\Temp. Safe to run at any time."     Style="{StaticResource OptionCheck}" Content="Temporary files (%TEMP%, C:\Temp)" IsChecked="True"/>
                            <CheckBox x:Name="ChkDNS"
                                      ToolTip="Flushes the DNS resolver cache. Fixes name resolution issues."      Style="{StaticResource OptionCheck}" Content="DNS cache"      IsChecked="True"/>
                            <CheckBox x:Name="ChkRecycle"
                                      ToolTip="Permanently empties the Recycle Bin for all drives."  Style="{StaticResource OptionCheck}" Content="Recycle bin"    IsChecked="True"/>
                            <CheckBox x:Name="ChkPrefetch"
                                      ToolTip="Removes Windows prefetch files. May slow first app launches temporarily." Style="{StaticResource OptionCheck}" Content="Prefetch files"/>
                            <CheckBox x:Name="ChkMemDumps"
                                      ToolTip="Deletes crash dump files (MEMORY.DMP and Minidump). Safe to remove." Style="{StaticResource OptionCheck}" Content="Memory dumps"/>
                        </StackPanel>
                    </Border>

                    <Border Style="{StaticResource SectionCard}" Width="265">
                        <StackPanel>
                            <TextBlock x:Name="HdrBrowserCache" Style="{StaticResource SectionHeader}" Text="Browser Cache"/>
                            <CheckBox x:Name="ChkBrowser"
                                      ToolTip="Clears cache for Chrome, Edge and Firefox (all profiles)." Style="{StaticResource OptionCheck}" Content="Chrome, Edge, Firefox cache" IsChecked="True"/>
                        </StackPanel>
                    </Border>

                    <Border Style="{StaticResource SectionCard}" Width="265">
                        <StackPanel>
                            <TextBlock x:Name="HdrWinUpdate" Style="{StaticResource SectionHeader}" Text="Windows Update"/>
                            <CheckBox x:Name="ChkWinUpdate"
                                      ToolTip="Clears the Windows Update download cache. Updates will re-download when needed." Style="{StaticResource OptionCheck}" Content="Windows Update cache" IsChecked="True"/>
                            <CheckBox x:Name="ChkDelivOpt"
                                      ToolTip="Removes Delivery Optimization cache used for peer-to-peer update sharing."  Style="{StaticResource OptionCheck}" Content="Delivery Optimization cache"/>
                            <CheckBox x:Name="ChkWER"
                                      ToolTip="Deletes Windows Error Reporting crash reports stored on disk."       Style="{StaticResource OptionCheck}" Content="Error reports (WER)"/>
                        </StackPanel>
                    </Border>

                    <Border Style="{StaticResource SectionCard}" Width="265">
                        <StackPanel>
                            <TextBlock x:Name="HdrSysCache" Style="{StaticResource SectionHeader}" Text="System Cache"/>
                            <CheckBox x:Name="ChkGPU"
                                      ToolTip="Clears D3D and NVIDIA shader caches. They rebuild automatically on next use."      Style="{StaticResource OptionCheck}" Content="GPU shader cache (D3D, NVIDIA)"/>
                            <CheckBox x:Name="ChkDefender"
                                      ToolTip="Removes Windows Defender scan history. Does not affect protection." Style="{StaticResource OptionCheck}" Content="Windows Defender history"/>
                            <CheckBox x:Name="ChkWinSxS"
                                      ToolTip="Runs DISM to compress the component store. Requires 10 GB free. Takes time."   Style="{StaticResource OptionCheck}" Content="WinSxS component store (DISM)"/>
                        </StackPanel>
                    </Border>

                    <Border Style="{StaticResource SectionCard}" Width="265">
                        <StackPanel>
                            <TextBlock x:Name="HdrSysRepair" Style="{StaticResource SectionHeader}" Text="System Repair"/>
                            <CheckBox x:Name="ChkDISM"
                                      ToolTip="Repairs the Windows image using DISM /RestoreHealth. Requires internet." Style="{StaticResource OptionCheck}" Content="DISM - Repair Windows image"/>
                            <CheckBox x:Name="ChkSFC"
                                      ToolTip="Scans and repairs protected system files with sfc /scannow."  Style="{StaticResource OptionCheck}" Content="SFC - Scan system files"/>
                        </StackPanel>
                    </Border>

                </WrapPanel>
            </ScrollViewer>

            <!-- PAGE 2: DEBLOAT -->
            <ScrollViewer x:Name="Page2" VerticalScrollBarVisibility="Auto" Visibility="Collapsed" Padding="12,12,12,0" Opacity="1">
                <ScrollViewer.RenderTransform><TranslateTransform x:Name="Xf2"/></ScrollViewer.RenderTransform>
                <WrapPanel Orientation="Horizontal">

                    <Border Style="{StaticResource SectionCard}" Width="265">
                        <StackPanel>
                            <TextBlock x:Name="HdrPrivacy" Style="{StaticResource SectionHeader}" Text="Privacy"/>
                            <CheckBox x:Name="ChkTelemetry"
                                      ToolTip="Disables Windows telemetry and targeted ad tracking via registry."   Style="{StaticResource OptionCheck}" Content="Disable telemetry and tracking"    IsChecked="True"/>
                            <CheckBox x:Name="ChkSuggestions"
                                      ToolTip="Turns off tips, tricks and app suggestions in the Start menu and Settings." Style="{StaticResource OptionCheck}" Content="Disable tips and suggested content" IsChecked="True"/>
                            <CheckBox x:Name="ChkLockscreen"
                                      ToolTip="Removes Windows Spotlight tips and ads on the lock screen."  Style="{StaticResource OptionCheck}" Content="Disable lock screen tips"           IsChecked="True"/>
                        </StackPanel>
                    </Border>

                    <Border Style="{StaticResource SectionCard}" Width="265">
                        <StackPanel>
                            <TextBlock x:Name="HdrBrowser" Style="{StaticResource SectionHeader}" Text="Browser"/>
                            <CheckBox x:Name="ChkEdgeAds"
                                      ToolTip="Disables the Edge news feed, sidebar and personalization reporting." Style="{StaticResource OptionCheck}" Content="Disable Edge ads and newsfeed" IsChecked="True"/>
                        </StackPanel>
                    </Border>

                    <Border Style="{StaticResource SectionCard}" Width="265">
                        <StackPanel>
                            <TextBlock x:Name="HdrWinSvc" Style="{StaticResource SectionHeader}" Text="Windows Services"/>
                            <CheckBox x:Name="ChkDoSvc"
                                      ToolTip="Permanently disables the Delivery Optimization service (DoSvc)." Style="{StaticResource OptionCheck}" Content="Disable Delivery Optimization service"/>
                        </StackPanel>
                    </Border>

                    <Border Style="{StaticResource SectionCard}" Width="265">
                        <StackPanel>
                            <TextBlock x:Name="HdrBloat" Style="{StaticResource SectionHeader}" Text="Bloatware Apps"/>
                            <TextBlock x:Name="TxtBloatNote" FontSize="11" Foreground="#777777" TextWrapping="Wrap" Margin="0,0,0,8"
                                       Text="Removes pre-installed apps. Most can be reinstalled from the Store."/>
                            <CheckBox x:Name="ChkBloat"
                                      ToolTip="Removes 23 pre-installed Microsoft apps. Most can be reinstalled from the Store." Style="{StaticResource OptionCheck}" Content="Remove default bloatware list"/>
                        </StackPanel>
                    </Border>

                </WrapPanel>
            </ScrollViewer>

            <!-- PAGE 3: TOOLS + WINTOYS -->
            <ScrollViewer x:Name="Page3" VerticalScrollBarVisibility="Auto" Visibility="Collapsed" Padding="12,12,12,0" Opacity="1">
                <ScrollViewer.RenderTransform><TranslateTransform x:Name="Xf3"/></ScrollViewer.RenderTransform>
                <WrapPanel Orientation="Horizontal">

                    <Border Style="{StaticResource SectionCard}" Width="265">
                        <StackPanel>
                            <TextBlock x:Name="HdrSysInfo" Style="{StaticResource SectionHeader}" Text="System Info"/>
                            <CheckBox x:Name="ChkHwSnap"
                                      ToolTip="Saves CPU model, RAM size and free disk space to a JSON file in Reports."  Style="{StaticResource OptionCheck}" Content="Hardware snapshot (CPU, RAM, disk)" IsChecked="True"/>
                            <CheckBox x:Name="ChkDrivers"
                                      ToolTip="Exports the full list of installed drivers to a TXT file in Logs." Style="{StaticResource OptionCheck}" Content="Export driver inventory"/>
                        </StackPanel>
                    </Border>

                    <Border Style="{StaticResource SectionCard}" Width="265">
                        <StackPanel>
                            <TextBlock x:Name="HdrAutomation" Style="{StaticResource SectionHeader}" Text="Automation"/>
                            <CheckBox x:Name="ChkTask"
                                      ToolTip="Registers a Windows Task Scheduler entry to run APMS silently every Sunday at 3 AM." Style="{StaticResource OptionCheck}" Content="Register weekly scheduled task (Sundays 3 AM)"/>
                        </StackPanel>
                    </Border>

                    <Border Style="{StaticResource SectionCard}" Width="265">
                        <StackPanel>
                            <TextBlock x:Name="HdrSafety" Style="{StaticResource SectionHeader}" Text="Safety"/>
                            <CheckBox x:Name="ChkRestorePoint"
                                      ToolTip="Creates a System Restore point before running any modules." Style="{StaticResource OptionCheck}" Content="Create restore point before running" IsChecked="True"/>
                            <CheckBox x:Name="ChkPreview"
                                      ToolTip="Lists selected modules without performing system changes." Style="{StaticResource OptionCheck}" Content="Preview only (no changes)"/>
                            <Button x:Name="BtnRollback" Content="Restore Last Changes"
                                    Style="{StaticResource SecondaryButton}" Height="30" FontSize="11" Margin="0,8,0,0"/>
                        </StackPanel>
                    </Border>

                    <Border Style="{StaticResource SectionCard}" Width="265">
                        <StackPanel>
                            <TextBlock x:Name="HdrPerf" Style="{StaticResource SectionHeader}" Text="Performance"/>
                            <CheckBox x:Name="ChkBoostEnable"
                                      ToolTip="Activates High Performance power plan and raises GPU scheduling priority."  Style="{StaticResource OptionCheck}" Content="Enable Boost Mode (High Performance + GPU priority)"/>
                            <CheckBox x:Name="ChkBoostDisable"
                                      ToolTip="Reverts to the Balanced power plan and removes GPU priority overrides." Style="{StaticResource OptionCheck}" Content="Restore default power plan"/>
                        </StackPanel>
                    </Border>

                    <Border Style="{StaticResource SectionCard}" Width="265">
                        <StackPanel>
                            <TextBlock x:Name="HdrRepair" Style="{StaticResource SectionHeader}" Text="Repair Tools"/>
                            <CheckBox x:Name="ChkRepair"
                                      ToolTip="Re-registers all Store apps, resets the Store cache and rebuilds the icon cache." Style="{StaticResource OptionCheck}" Content="Re-register Store apps + rebuild icon cache"/>
                        </StackPanel>
                    </Border>

                    <!-- STARTUP MANAGER -->
                    <Border Style="{StaticResource SectionCard}" Width="560">
                        <StackPanel>
                            <TextBlock x:Name="HdrStartup" Style="{StaticResource SectionHeader}" Text="Startup Manager"/>
                            <TextBlock FontSize="11" Foreground="#777777" Margin="0,0,0,8"
                                       Text="Registry-based startup entries. Disabled items are backed up and can be re-enabled."/>
                            <ListView x:Name="ListStartup" MaxHeight="180"
                                      Background="#1E1E1E" Foreground="#D0D0D0"
                                      BorderBrush="#3A3A3A" BorderThickness="1"
                                      FontSize="12">
                                <ListView.View>
                                    <GridView>
                                        <GridViewColumn Header="Name"    Width="160" DisplayMemberBinding="{Binding Name}"/>
                                        <GridViewColumn Header="Command" Width="300" DisplayMemberBinding="{Binding Command}"/>
                                        <GridViewColumn Header="Status"  Width="70"  DisplayMemberBinding="{Binding StatusLabel}"/>
                                    </GridView>
                                </ListView.View>
                            </ListView>
                            <StackPanel Orientation="Horizontal" Margin="0,8,0,0">
                                <Button x:Name="BtnStartupDisable" Content="Disable Selected"
                                        Style="{StaticResource SecondaryButton}" Margin="0,0,8,0" Height="30" FontSize="12"/>
                                <Button x:Name="BtnStartupRefresh" Content="Refresh"
                                        Style="{StaticResource SecondaryButton}" Height="30" FontSize="12"/>
                            </StackPanel>
                        </StackPanel>
                    </Border>

                </WrapPanel>
            </ScrollViewer>

            <!-- PAGE 4: PROGRESS + RESULTS -->
            <Grid x:Name="Page4" Visibility="Collapsed" Opacity="1">
                <Grid.RenderTransform><TranslateTransform x:Name="Xf4"/></Grid.RenderTransform>
                <Grid.RowDefinitions>
                    <RowDefinition Height="*"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>

                <ScrollViewer Grid.Row="0" VerticalScrollBarVisibility="Auto" Padding="24,16">
                    <StackPanel>
                        <!-- Progress bar -->
                        <Border Background="#242424" CornerRadius="6" Padding="16" Margin="0,0,0,12">
                            <StackPanel>
                                <TextBlock x:Name="TxtCurrentModule" Text="Starting..."
                                           Foreground="#AAAAAA" FontSize="12" Margin="0,0,0,6"/>
                                <ProgressBar x:Name="PrgMain" Height="6" Minimum="0" Maximum="100" Value="0"
                                             Background="#3A3A3A" Foreground="#0067C0" BorderThickness="0"/>
                                <TextBlock x:Name="TxtProgressPct" Text="0%" Foreground="#777"
                                           FontSize="11" Margin="0,4,0,0" HorizontalAlignment="Right"/>
                            </StackPanel>
                        </Border>

                        <!-- Results list (populated after run) -->
                        <Border x:Name="ResultsCard" Background="#242424" CornerRadius="6" Padding="16" Visibility="Collapsed">
                            <StackPanel>
                                <TextBlock x:Name="HdrResults" Text="Results" FontSize="14"
                                           FontWeight="SemiBold" Foreground="#F0F0F0" Margin="0,0,0,10"/>
                                <ItemsControl x:Name="ResultsList">
                                    <ItemsControl.ItemTemplate>
                                        <DataTemplate>
                                            <Grid Margin="0,3">
                                                <Grid.ColumnDefinitions>
                                                    <ColumnDefinition Width="*"/>
                                                    <ColumnDefinition Width="60"/>
                                                    <ColumnDefinition Width="60"/>
                                                </Grid.ColumnDefinitions>
                                                <TextBlock Grid.Column="0" Text="{Binding Module}" Foreground="#D0D0D0" FontSize="12"/>
                                                <TextBlock Grid.Column="1" Text="{Binding Status}" FontSize="12"
                                                           Foreground="{Binding StatusColor}" FontWeight="SemiBold" HorizontalAlignment="Center"/>
                                                <TextBlock Grid.Column="2" Text="{Binding ElapsedStr}" Foreground="#777" FontSize="11" HorizontalAlignment="Right"/>
                                            </Grid>
                                        </DataTemplate>
                                    </ItemsControl.ItemTemplate>
                                </ItemsControl>
                                <Separator Background="#3A3A3A" Margin="0,10"/>
                                <StackPanel Orientation="Horizontal">
                                    <TextBlock x:Name="TxtFreedTotal"   Foreground="#AAAAAA" FontSize="12" Margin="0,0,24,0"/>
                                    <TextBlock x:Name="TxtElapsedTotal" Foreground="#AAAAAA" FontSize="12"/>
                                </StackPanel>
                                <TextBlock x:Name="TxtModuleSummary" Foreground="#AAAAAA" FontSize="12" Margin="0,6,0,0"/>
                            </StackPanel>
                        </Border>

                    </StackPanel>
                </ScrollViewer>

                <!-- Results action buttons -->
                <StackPanel Grid.Row="1" Orientation="Horizontal" HorizontalAlignment="Right" Margin="20,10">
                    <Button x:Name="BtnCancelRun" Content="Stop after current module"
                            Style="{StaticResource SecondaryButton}" Margin="0,0,10,0" Visibility="Collapsed"/>
                    <Button x:Name="BtnOpenReport" Content="Open Report"
                            Style="{StaticResource SecondaryButton}" Margin="0,0,10,0" Visibility="Collapsed"/>
                    <Button x:Name="BtnExportDiagnostics" Content="Export Diagnostics"
                            Style="{StaticResource SecondaryButton}" Margin="0,0,10,0" Visibility="Collapsed"/>
                    <Button x:Name="BtnRunAgain"   Content="Run Again"
                            Style="{StaticResource SecondaryButton}" Margin="0,0,10,0" Visibility="Collapsed"/>
                    <Button x:Name="BtnCloseApp"   Content="Close"
                            Style="{StaticResource PrimaryButton}" Visibility="Collapsed"/>
                </StackPanel>
            </Grid>

        </Grid>

        <!-- BOTTOM BAR -->
        <Border Grid.Row="4" Background="#1A1A1A"
                BorderBrush="#2A2A2A" BorderThickness="0,1,0,0" Padding="20,14">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>

                <Button x:Name="BtnBack" Grid.Column="0" Content="Back"
                        Style="{StaticResource SecondaryButton}" Visibility="Collapsed"/>

                <StackPanel Grid.Column="1" Orientation="Horizontal"
                            HorizontalAlignment="Center" VerticalAlignment="Center">
                    <Ellipse x:Name="Dot1" Style="{StaticResource DotIndicator}" Fill="#0067C0"/>
                    <Ellipse x:Name="Dot2" Style="{StaticResource DotIndicator}" Fill="#444444"/>
                    <Ellipse x:Name="Dot3" Style="{StaticResource DotIndicator}" Fill="#444444"/>
                    <Ellipse x:Name="Dot4" Style="{StaticResource DotIndicator}" Fill="#444444"/>
                </StackPanel>

                <Button x:Name="BtnNext" Grid.Column="2" Content="Next"
                        Style="{StaticResource PrimaryButton}"/>
            </Grid>
        </Border>

    </Grid>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$window = [Windows.Markup.XamlReader]::Load($reader)

# Apply DWM dark title bar
$window.Add_SourceInitialized({
    $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($window)).Handle
    [DwmHelper]::SetDarkTitleBar($hwnd)
})

# Show version in title bar
$verMatch = [regex]::Match((Get-Content $PSCommandPath -Raw), 'Version:\s*([^\s#
]+)')
if ($verMatch.Success -and $verMatch.Groups[1].Value -ne '<SET_BY_MAINTAINER>') {
    $runVer = $window.FindName("RunVersion")
    if ($null -ne $runVer) { $runVer.Text = "  v$($verMatch.Groups[1].Value)" }
}

# Wire title bar buttons
$window.FindName("BtnMinimize").Add_Click({ $window.WindowState = "Minimized" })
$btnTitleClose = $window.FindName("BtnClose")
$btnTitleClose.Add_Click({ $window.Close() })

# Drag to move + double-click to maximize/restore
$dragArea = $window.FindName("DragArea")
$dragArea.Add_MouseLeftButtonDown({
    if ($_.ClickCount -eq 2) {
        $window.WindowState = if ($window.WindowState -eq "Maximized") { "Normal" } else { "Maximized" }
    } else {
        $window.DragMove()
    }
})

# Element refs
$page1          = $window.FindName("Page1")
$page2          = $window.FindName("Page2")
$page3          = $window.FindName("Page3")
$page4          = $window.FindName("Page4")
$btnBack        = $window.FindName("BtnBack")
$btnNext        = $window.FindName("BtnNext")
$btnSelectAll   = $window.FindName("BtnSelectAll")
$btnSelectNone  = $window.FindName("BtnSelectNone")
$btnSelectSafe  = $window.FindName("BtnSelectSafe")
$cmbProfile     = $window.FindName("CmbProfile")
$btnLoadProfile = $window.FindName("BtnLoadProfile")
$subtitle       = $window.FindName("PageSubtitle")
$dot1           = $window.FindName("Dot1")
$dot2           = $window.FindName("Dot2")
$dot3           = $window.FindName("Dot3")
$dot4           = $window.FindName("Dot4")
$cmbLang        = $window.FindName("CmbLanguage")
$listStartup    = $window.FindName("ListStartup")
$prgMain        = $window.FindName("PrgMain")
$txtCurrentMod  = $window.FindName("TxtCurrentModule")
$txtPct         = $window.FindName("TxtProgressPct")
$resultsCard    = $window.FindName("ResultsCard")
$resultsList    = $window.FindName("ResultsList")
$txtFreedTotal  = $window.FindName("TxtFreedTotal")
$txtElapsedTotal= $window.FindName("TxtElapsedTotal")
$txtModuleSummary = $window.FindName("TxtModuleSummary")
$btnCancelRun   = $window.FindName("BtnCancelRun")
$btnOpenReport  = $window.FindName("BtnOpenReport")
$btnExportDiagnostics = $window.FindName("BtnExportDiagnostics")
$btnRunAgain    = $window.FindName("BtnRunAgain")
$btnCloseApp    = $window.FindName("BtnCloseApp")

# Checkboxes
$chkTemp        = $window.FindName("ChkTemp")
$chkDNS         = $window.FindName("ChkDNS")
$chkRecycle     = $window.FindName("ChkRecycle")
$chkPrefetch    = $window.FindName("ChkPrefetch")
$chkMemDumps    = $window.FindName("ChkMemDumps")
$chkBrowser     = $window.FindName("ChkBrowser")
$chkWinUpdate   = $window.FindName("ChkWinUpdate")
$chkDelivOpt    = $window.FindName("ChkDelivOpt")
$chkWER         = $window.FindName("ChkWER")
$chkGPU         = $window.FindName("ChkGPU")
$chkDefender    = $window.FindName("ChkDefender")
$chkWinSxS      = $window.FindName("ChkWinSxS")
$chkDISM        = $window.FindName("ChkDISM")
$chkSFC         = $window.FindName("ChkSFC")
$chkTelemetry   = $window.FindName("ChkTelemetry")
$chkSuggestions = $window.FindName("ChkSuggestions")
$chkLockscreen  = $window.FindName("ChkLockscreen")
$chkEdgeAds     = $window.FindName("ChkEdgeAds")
$chkDoSvc       = $window.FindName("ChkDoSvc")
$chkBloat       = $window.FindName("ChkBloat")
$chkHwSnap      = $window.FindName("ChkHwSnap")
$chkDrivers     = $window.FindName("ChkDrivers")
$chkTask        = $window.FindName("ChkTask")
$chkRestorePoint= $window.FindName("ChkRestorePoint")
$chkPreview     = $window.FindName("ChkPreview")
$btnRollback    = $window.FindName("BtnRollback")
$chkBoostEnable = $window.FindName("ChkBoostEnable")
$chkBoostDisable= $window.FindName("ChkBoostDisable")
$chkRepair      = $window.FindName("ChkRepair")

# -----------------------------------------------------------------------
# Language selector
# -----------------------------------------------------------------------
$savedLang = if ($Global:Settings.Language -eq "es") { 1 } else { 0 }
$cmbLang.SelectedIndex = $savedLang

function Update-UILanguage {
    $btnSelectAll.Content  = Get-S "SelectAll"
    $btnSelectNone.Content = Get-S "ClearSel"
    $btnSelectSafe.Content = Get-S "SafeDef"
    $window.FindName("TxtProfileLabel").Text = Get-S "ProfileLabel"
    $btnLoadProfile.Content = Get-S "LoadProfile"
    $chkPreview.Content = Get-S "PreviewOnly"
    $btnRollback.Content = Get-S "RollbackChanges"
    $btnCancelRun.Content = Get-S "CancelRun"
    $btnExportDiagnostics.Content = Get-S "ExportDiagnostics"
    $window.FindName("HdrTempFiles").Text   = Get-S "TempFiles"
    $window.FindName("HdrBrowserCache").Text= Get-S "BrowserCache"
    $window.FindName("HdrWinUpdate").Text   = Get-S "WindowsUpdate"
    $window.FindName("HdrSysCache").Text    = Get-S "SystemCache"
    $window.FindName("HdrSysRepair").Text   = Get-S "SystemRepair"
    $window.FindName("HdrPrivacy").Text     = Get-S "Privacy"
    $window.FindName("HdrBrowser").Text     = Get-S "Browser"
    $window.FindName("HdrWinSvc").Text      = Get-S "WinServices"
    $window.FindName("HdrBloat").Text       = Get-S "BloatApps"
    $window.FindName("TxtBloatNote").Text   = Get-S "BloatNote"
    $window.FindName("HdrSysInfo").Text     = Get-S "SystemInfo"
    $window.FindName("HdrAutomation").Text  = Get-S "Automation"
    $window.FindName("HdrSafety").Text      = Get-S "Safety"
    $window.FindName("HdrPerf").Text        = Get-S "Performance"
    $window.FindName("HdrRepair").Text      = Get-S "Repair"
    $window.FindName("HdrStartup").Text     = Get-S "Startup"
    $window.FindName("HdrResults").Text     = Get-S "ResultsTitle"
    $btnOpenReport.Content  = Get-S "OpenReport"
    $btnRunAgain.Content    = Get-S "RunAgain"
    $btnCloseApp.Content    = Get-S "Close"
    # Update tooltips
    $window.FindName("ChkTemp").ToolTip      = Get-S "TipTemp"
    $window.FindName("ChkDNS").ToolTip       = Get-S "TipDNS"
    $window.FindName("ChkRecycle").ToolTip   = Get-S "TipRecycle"
    $window.FindName("ChkPrefetch").ToolTip  = Get-S "TipPrefetch"
    $window.FindName("ChkMemDumps").ToolTip  = Get-S "TipMemDumps"
    $window.FindName("ChkBrowser").ToolTip   = Get-S "TipBrowser"
    $window.FindName("ChkWinUpdate").ToolTip = Get-S "TipWinUpdate"
    $window.FindName("ChkDelivOpt").ToolTip  = Get-S "TipDelivOpt"
    $window.FindName("ChkWER").ToolTip       = Get-S "TipWER"
    $window.FindName("ChkGPU").ToolTip       = Get-S "TipGPU"
    $window.FindName("ChkDefender").ToolTip  = Get-S "TipDefender"
    $window.FindName("ChkWinSxS").ToolTip    = Get-S "TipWinSxS"
    $window.FindName("ChkDISM").ToolTip      = Get-S "TipDISM"
    $window.FindName("ChkSFC").ToolTip       = Get-S "TipSFC"
    $window.FindName("ChkTelemetry").ToolTip   = Get-S "TipTelemetry"
    $window.FindName("ChkSuggestions").ToolTip = Get-S "TipSuggestions"
    $window.FindName("ChkLockscreen").ToolTip  = Get-S "TipLockscreen"
    $window.FindName("ChkEdgeAds").ToolTip     = Get-S "TipEdgeAds"
    $window.FindName("ChkDoSvc").ToolTip       = Get-S "TipDoSvc"
    $window.FindName("ChkBloat").ToolTip       = Get-S "TipBloat"
    $window.FindName("ChkHwSnap").ToolTip       = Get-S "TipHwSnap"
    $window.FindName("ChkDrivers").ToolTip      = Get-S "TipDrivers"
    $window.FindName("ChkTask").ToolTip         = Get-S "TipTask"
    $window.FindName("ChkRestorePoint").ToolTip = Get-S "TipRestore"
    $window.FindName("ChkBoostEnable").ToolTip  = Get-S "TipBoostOn"
    $window.FindName("ChkBoostDisable").ToolTip = Get-S "TipBoostOff"
    $window.FindName("ChkRepair").ToolTip       = Get-S "TipRepair"
    # Update Next/Run/Back buttons
    Update-BtnNext
    $btnBack.Content = Get-S "Back"
}

$cmbLang.Add_SelectionChanged({
    $sel = $cmbLang.SelectedItem
    if ($null -ne $sel) {
        $Global:Settings.Language = $sel.Tag
        Save-Settings $Global:Settings
        Update-UILanguage
        # Refresh subtitle for current page
        $subtitle.Text = Get-S $script:PageSubtitleKeys[$script:CurrentPage]
    }
})

# -----------------------------------------------------------------------
# Page management
# -----------------------------------------------------------------------
$script:CurrentPage = 1
$script:PageSubtitleKeys = @{ 1="SubCleanup"; 2="SubDebloat"; 3="SubTools"; 4="SubProgress" }

function Update-Dots {
    @($dot1,$dot2,$dot3,$dot4) | ForEach-Object { $_.Fill = "#444444" }
    switch ($script:CurrentPage) {
        1 { $dot1.Fill = "#0067C0" }
        2 { $dot2.Fill = "#0067C0" }
        3 { $dot3.Fill = "#0067C0" }
        4 { $dot4.Fill = "#0067C0" }
    }
}

function Update-BtnNext {
    $btnNext.Content = if ($script:CurrentPage -eq 3) { Get-S "Run" } else { Get-S "Next" }
}

function Invoke-PageAnimation {
    param($Target, [bool]$Forward)
    $xf = $window.FindName("Xf$($script:CurrentPage)")
    # Animate in: slide from right if going forward, left if going back
    $from = if ($Forward) { 30 } else { -30 }
    $Target.Opacity    = 0
    if ($null -ne $xf) { $xf.X = $from }
    $da = [System.Windows.Media.Animation.DoubleAnimation]::new()
    $da.From     = $from
    $da.To       = 0
    $da.Duration = [System.Windows.Duration]::new([timespan]::FromMilliseconds(180))
    $da.EasingFunction = [System.Windows.Media.Animation.CubicEase]::new()
    $da.EasingFunction.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseOut
    $daOp = [System.Windows.Media.Animation.DoubleAnimation]::new()
    $daOp.From     = 0
    $daOp.To       = 1
    $daOp.Duration = [System.Windows.Duration]::new([timespan]::FromMilliseconds(180))
    if ($null -ne $xf) { $xf.BeginAnimation([System.Windows.Media.TranslateTransform]::XProperty, $da) }
    $Target.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $daOp)
}

function Set-Page {
    param([int]$Page)
    $forward = $Page -gt $script:CurrentPage
    $script:CurrentPage = $Page
    $pages = @{ 1=$page1; 2=$page2; 3=$page3; 4=$page4 }
    foreach ($kv in $pages.GetEnumerator()) {
        if ($kv.Key -eq $Page) {
            $kv.Value.Visibility = "Visible"
            Invoke-PageAnimation -Target $kv.Value -Forward $forward
        } else {
            $kv.Value.Visibility = "Collapsed"
        }
    }
    $btnBack.Visibility = if ($Page -in @(1,4)) { "Collapsed" } else { "Visible" }
    $btnNext.Visibility = if ($Page -eq 4) { "Collapsed" } else { "Visible" }
    $subtitle.Text = Get-S $script:PageSubtitleKeys[$Page]
    Update-BtnNext
    Update-Dots
}

# -----------------------------------------------------------------------
# Preset helpers
# -----------------------------------------------------------------------
function Set-AllChecks {
    param([bool]$Value)
    switch ($script:CurrentPage) {
        1 { $chkTemp.IsChecked=$Value;$chkDNS.IsChecked=$Value;$chkRecycle.IsChecked=$Value
            $chkPrefetch.IsChecked=$Value;$chkMemDumps.IsChecked=$Value;$chkBrowser.IsChecked=$Value
            $chkWinUpdate.IsChecked=$Value;$chkDelivOpt.IsChecked=$Value;$chkWER.IsChecked=$Value
            $chkGPU.IsChecked=$Value;$chkDefender.IsChecked=$Value;$chkWinSxS.IsChecked=$Value
            $chkDISM.IsChecked=$Value;$chkSFC.IsChecked=$Value }
        2 { $chkTelemetry.IsChecked=$Value;$chkSuggestions.IsChecked=$Value
            $chkLockscreen.IsChecked=$Value;$chkEdgeAds.IsChecked=$Value
            $chkDoSvc.IsChecked=$Value;$chkBloat.IsChecked=$Value }
        3 { $chkHwSnap.IsChecked=$Value;$chkDrivers.IsChecked=$Value
            $chkTask.IsChecked=$Value;$chkRestorePoint.IsChecked=$Value
            $chkBoostEnable.IsChecked=$Value;$chkBoostDisable.IsChecked=$false
            $chkRepair.IsChecked=$Value }
    }
}

function Set-SafeDefaults {
    $chkTemp.IsChecked=$true;$chkDNS.IsChecked=$true;$chkRecycle.IsChecked=$true
    $chkPrefetch.IsChecked=$false;$chkMemDumps.IsChecked=$false;$chkBrowser.IsChecked=$true
    $chkWinUpdate.IsChecked=$true;$chkDelivOpt.IsChecked=$false;$chkWER.IsChecked=$false
    $chkGPU.IsChecked=$false;$chkDefender.IsChecked=$false;$chkWinSxS.IsChecked=$false
    $chkDISM.IsChecked=$false;$chkSFC.IsChecked=$false
    $chkTelemetry.IsChecked=$true;$chkSuggestions.IsChecked=$true;$chkLockscreen.IsChecked=$true
    $chkEdgeAds.IsChecked=$true;$chkDoSvc.IsChecked=$false;$chkBloat.IsChecked=$false
    $chkHwSnap.IsChecked=$true;$chkDrivers.IsChecked=$false;$chkTask.IsChecked=$false
    $chkRestorePoint.IsChecked=$true;$chkBoostEnable.IsChecked=$false
    $chkBoostDisable.IsChecked=$false;$chkRepair.IsChecked=$false
    $chkPreview.IsChecked=[bool]$WhatIfPreference
        $Global:APMSPreview = [bool]$WhatIfPreference
}

function Set-GuiProfile {
    param([Parameter(Mandatory)][object]$ProfileData)

    $controls = @{
        RestorePoint=$chkRestorePoint;Temp=$chkTemp;DNS=$chkDNS;Recycle=$chkRecycle
        Prefetch=$chkPrefetch;MemDumps=$chkMemDumps;Browser=$chkBrowser
        WinUpdate=$chkWinUpdate;DelivOpt=$chkDelivOpt;WER=$chkWER;GPU=$chkGPU
        Defender=$chkDefender;WinSxS=$chkWinSxS;DISM=$chkDISM;SFC=$chkSFC
        Telemetry=$chkTelemetry;Suggestions=$chkSuggestions;Lockscreen=$chkLockscreen
        EdgeAds=$chkEdgeAds;DoSvc=$chkDoSvc;Bloat=$chkBloat;HwSnap=$chkHwSnap
        Drivers=$chkDrivers;Task=$chkTask;BoostEnable=$chkBoostEnable
        BoostDisable=$chkBoostDisable;Repair=$chkRepair
    }

    foreach ($control in $controls.Values) { $control.IsChecked = $false }
    foreach ($property in $ProfileData.Selections.PSObject.Properties) {
        $controls[$property.Name].IsChecked = [bool]$property.Value
    }
}

$cmbProfile.Items.Clear()
if (Test-Path -LiteralPath $ProfilesPath -PathType Container) {
    Get-ChildItem -LiteralPath $ProfilesPath -Filter "*.json" -File |
        Sort-Object Name |
        ForEach-Object {
            $item = [System.Windows.Controls.ComboBoxItem]::new()
            $item.Content = [System.IO.Path]::GetFileNameWithoutExtension($_.Name)
            $item.Tag = $_.FullName
            [void]$cmbProfile.Items.Add($item)
        }
}
$cmbProfile.SelectedIndex = -1

$btnLoadProfile.Add_Click({
    $selectedProfile = $cmbProfile.SelectedItem
    if ($null -eq $selectedProfile) {
        [void][System.Windows.MessageBox]::Show("Select a profile first.", "APMS")
        return
    }
    try {
        $profileData = Read-APMSProfile -Path $selectedProfile.Tag -ProfilesDirectory $ProfilesPath
        Set-GuiProfile -ProfileData $profileData
        Write-Log "Loaded profile: $($profileData.Name)"
    } catch {
        Write-Log "Unable to load profile: $_" "ERROR"
        [void][System.Windows.MessageBox]::Show($_.Exception.Message, "APMS profile error")
    }
})

$chkPreview.IsChecked = [bool]$WhatIfPreference
$chkPreview.Add_Checked({ $Global:APMSPreview = $true })
$chkPreview.Add_Unchecked({ $Global:APMSPreview = [bool]$WhatIfPreference })
$btnRollback.IsEnabled = [bool](Get-ChildItem -LiteralPath $BackupsPath -Filter "Changes_*.jsonl" -File -ErrorAction SilentlyContinue)
$btnRollback.Add_Click({
    $answer = [System.Windows.MessageBox]::Show(
        "Restore registry and service settings recorded by APMS? Removed Store apps cannot be restored automatically.",
        "APMS rollback",
        [System.Windows.MessageBoxButton]::YesNo,
        [System.Windows.MessageBoxImage]::Warning
    )
    if ($answer -ne [System.Windows.MessageBoxResult]::Yes) { return }
    try {
        $rollbackResult = Restore-APMSChanges
        [void][System.Windows.MessageBox]::Show(
            "Restored $($rollbackResult.Restored) change(s).",
            "APMS rollback"
        )
    } catch {
        Write-Log "Rollback failed: $_" "ERROR"
        [void][System.Windows.MessageBox]::Show($_.Exception.Message, "APMS rollback error")
    }
})

# -----------------------------------------------------------------------
# Startup manager helpers
# -----------------------------------------------------------------------
function Update-StartupList {
    $items = Get-StartupItems | ForEach-Object {
        $_ | Add-Member -NotePropertyName "StatusLabel" -NotePropertyValue "Enabled" -PassThru
    }
    $listStartup.ItemsSource = $items
}

$window.FindName("BtnStartupRefresh").Add_Click({ Update-StartupList })
$window.FindName("BtnStartupDisable").Add_Click({
    $sel = $listStartup.SelectedItem
    if ($null -ne $sel) {
        Disable-StartupItem -Name $sel.Name -RegPath $sel.Path
        Update-StartupList
    }
})

# -----------------------------------------------------------------------
# Async execution engine
# -----------------------------------------------------------------------
function Start-AsyncRun {
    param([hashtable]$Selections)

    Set-Page 4
    $btnTitleClose.IsEnabled = $false
    $prgMain.Value    = 0
    $txtCurrentMod.Text = Get-S "SubProgress"
    $resultsCard.Visibility = "Collapsed"
    $btnCancelRun.Visibility = "Visible"
    $btnCancelRun.IsEnabled = $true
    $btnOpenReport.Visibility = "Collapsed"
    $btnExportDiagnostics.Visibility = "Collapsed"
    $btnRunAgain.Visibility   = "Collapsed"
    $btnCloseApp.Visibility   = "Collapsed"
    $txtModuleSummary.Text = ""

    # Reset results for this run
    $Global:ModuleResults   = [System.Collections.Generic.List[PSCustomObject]]::new()
    $Global:TotalFreedBytes = 0
    $Global:ProgressQueue   = [System.Collections.Concurrent.ConcurrentQueue[string]]::new()
    $Global:CancellationRequested = [System.Threading.ManualResetEventSlim]::new($false)
    $previewMode = [bool]($Selections.Preview -or $WhatIfPreference)

    # Build module list from selections
    $modules = [System.Collections.Generic.List[hashtable]]::new()
    if ($Selections.RestorePoint)  { $modules.Add(@{ Name="Restore Point";      Script={ New-RestorePoint } }) }
    if ($Selections.Temp)          { $modules.Add(@{ Name="Temp Files";         Script={ Clear-TempFiles } }) }
    if ($Selections.DNS)           { $modules.Add(@{ Name="DNS Cache";          Script={ Clear-DNS } }) }
    if ($Selections.Recycle)       { $modules.Add(@{ Name="Recycle Bin";        Script={ Clear-Recycle } }) }
    if ($Selections.Prefetch)      { $modules.Add(@{ Name="Prefetch";           Script={ Clear-Prefetch } }) }
    if ($Selections.MemDumps)      { $modules.Add(@{ Name="Memory Dumps";       Script={ Clear-MemoryDumps } }) }
    if ($Selections.Browser)       { $modules.Add(@{ Name="Browser Cache";      Script={ Clear-BrowserCache } }) }
    if ($Selections.WinUpdate)     { $modules.Add(@{ Name="Windows Update";     Script={ Clear-WindowsUpdateCache } }) }
    if ($Selections.DelivOpt)      { $modules.Add(@{ Name="Delivery Opt.";      Script={ Clear-DeliveryOptimization } }) }
    if ($Selections.WER)           { $modules.Add(@{ Name="WER Reports";        Script={ Clear-WER } }) }
    if ($Selections.GPU)           { $modules.Add(@{ Name="GPU Shader Cache";   Script={ Clear-GPUShaderCache } }) }
    if ($Selections.Defender)      { $modules.Add(@{ Name="Defender History";   Script={ Clear-DefenderHistory } }) }
    if ($Selections.WinSxS)        { $modules.Add(@{ Name="WinSxS";            Script={ Optimize-WinSxS } }) }
    if ($Selections.DISM)          { $modules.Add(@{ Name="DISM";              Script={ Invoke-DISMScan } }) }
    if ($Selections.SFC)           { $modules.Add(@{ Name="SFC";               Script={ Invoke-SFCScan } }) }
    if ($Selections.Telemetry)     { $modules.Add(@{ Name="Disable Telemetry"; Script={ Disable-Telemetry } }) }
    if ($Selections.Suggestions)   { $modules.Add(@{ Name="Disable Suggestions";Script={ Disable-Suggestions } }) }
    if ($Selections.Lockscreen)    { $modules.Add(@{ Name="Disable Lockscreen Tips";Script={ Disable-LockscreenTips } }) }
    if ($Selections.EdgeAds)       { $modules.Add(@{ Name="Disable Edge Ads";  Script={ Disable-EdgeAds } }) }
    if ($Selections.DoSvc)         { $modules.Add(@{ Name="Disable DO Service";Script={ Disable-DeliveryOptimization } }) }
    if ($Selections.Bloat)         { $modules.Add(@{ Name="Remove Bloat Apps"; Script={ Remove-BloatApps } }) }
    if ($Selections.HwSnap)        { $modules.Add(@{ Name="HW Snapshot";       Script={ Get-SystemTelemetry } }) }
    if ($Selections.Drivers)       { $modules.Add(@{ Name="Driver Inventory";  Script={ Export-DriverInventory } }) }
    if ($Selections.Task)          { $modules.Add(@{ Name="Scheduled Task";    Script={ Install-ScheduledTask } }) }
    if ($Selections.BoostEnable)   { $modules.Add(@{ Name="Enable Boost Mode"; Script={ Enable-BoostMode } }) }
    if ($Selections.BoostDisable)  { $modules.Add(@{ Name="Restore Power Plan";Script={ Disable-BoostMode } }) }
    if ($Selections.Repair)        { $modules.Add(@{ Name="Repair Tools";      Script={ Invoke-RepairTools } }) }
    $modules.Add(@{ Name="Old Logs"; Script={ Clear-OldLogs } })

    $total = $modules.Count

    # Run on a background thread, dispatch UI updates to main thread
    $dispatcher = $window.Dispatcher
    $modulesCopy = $modules

    $workerFunctionNames = @(
        "Write-Log", "Add-APMSChangeRecord", "Set-APMSRegistryValue",
        "Set-APMSServiceStartup", "Convert-Bytes", "Stop-ServiceSafe",
        "Start-ServiceSafe", "Test-FreeSpace", "New-RestorePoint",
        "Remove-FolderContent", "Clear-OldLogs", "Clear-TempFiles",
        "Clear-DNS", "Clear-Recycle", "Clear-WindowsUpdateCache",
        "Clear-WER", "Clear-BrowserCache", "Clear-DeliveryOptimization",
        "Clear-GPUShaderCache", "Clear-DefenderHistory", "Clear-MemoryDumps",
        "Clear-Prefetch", "Optimize-WinSxS", "Invoke-DISMScan",
        "Invoke-SFCScan", "Export-DriverInventory", "Get-SystemTelemetry",
        "Install-ScheduledTask", "Disable-Telemetry", "Disable-Suggestions",
        "Disable-LockscreenTips", "Disable-EdgeAds",
        "Disable-DeliveryOptimization", "Remove-BloatApps",
        "Enable-BoostMode", "Disable-BoostMode", "Invoke-RepairTools"
    )
    $workerFunctions = @{}
    foreach ($functionName in $workerFunctionNames) {
        $workerFunctions[$functionName] = (
            Get-Command -Name $functionName -CommandType Function -ErrorAction Stop
        ).ScriptBlock.ToString()
    }

    $runspace = [runspacefactory]::CreateRunspace()
    $runspace.ApartmentState = "STA"
    $runspace.ThreadOptions  = "ReuseThread"
    $runspace.Open()

    # Pass needed variables into runspace
    $runspace.SessionStateProxy.SetVariable("modulesCopy",       $modulesCopy)
    $runspace.SessionStateProxy.SetVariable("HelperFunctions",  $workerFunctions)
    $runspace.SessionStateProxy.SetVariable("Global:ModuleResults",    $Global:ModuleResults)
    $runspace.SessionStateProxy.SetVariable("Global:TotalFreedBytes",  $Global:TotalFreedBytes)
    $runspace.SessionStateProxy.SetVariable("Global:ProgressQueue",    $Global:ProgressQueue)
    $runspace.SessionStateProxy.SetVariable("Global:ExcludedPaths",    $Global:ExcludedPaths)
    $runspace.SessionStateProxy.SetVariable("Global:DefaultBloatApps", $Global:DefaultBloatApps)
    $runspace.SessionStateProxy.SetVariable("Global:Settings",         $Global:Settings)
    $runspace.SessionStateProxy.SetVariable("Global:APMSScriptPath",   $Global:APMSScriptPath)
    $runspace.SessionStateProxy.SetVariable("Global:ChangeManifestFile", $ChangeManifestFile)
    $runspace.SessionStateProxy.SetVariable("Global:APMSPreview", $previewMode)
    $runspace.SessionStateProxy.SetVariable("WhatIfPreference", $previewMode)
    $runspace.SessionStateProxy.SetVariable("LogFile",           $LogFile)
    $runspace.SessionStateProxy.SetVariable("LogsPath",          $LogsPath)
    $runspace.SessionStateProxy.SetVariable("ReportsPath",       $ReportsPath)
    $runspace.SessionStateProxy.SetVariable("BackupsPath",       $BackupsPath)
    $runspace.SessionStateProxy.SetVariable("JsonReportFile",    $JsonReportFile)
    $runspace.SessionStateProxy.SetVariable("CoreModulePath",   $CoreModulePath)
    $runspace.SessionStateProxy.SetVariable("Date",              $Date)
    $runspace.SessionStateProxy.SetVariable("ScriptStart",       $ScriptStart)
    $runspace.SessionStateProxy.SetVariable("Language",          $Global:Settings.Language)
    $runspace.SessionStateProxy.SetVariable("Silent",            $Silent)
    $runspace.SessionStateProxy.SetVariable("dispatcher",        $dispatcher)
    $runspace.SessionStateProxy.SetVariable("prgMain",           $prgMain)
    $runspace.SessionStateProxy.SetVariable("txtCurrentMod",     $txtCurrentMod)
    $runspace.SessionStateProxy.SetVariable("txtPct",            $txtPct)
    $runspace.SessionStateProxy.SetVariable("total",             $total)
    $runspace.SessionStateProxy.SetVariable("resultsCard",       $resultsCard)
    $runspace.SessionStateProxy.SetVariable("resultsList",       $resultsList)
    $runspace.SessionStateProxy.SetVariable("txtFreedTotal",     $txtFreedTotal)
    $runspace.SessionStateProxy.SetVariable("txtElapsedTotal",   $txtElapsedTotal)
    $runspace.SessionStateProxy.SetVariable("txtModuleSummary",  $txtModuleSummary)
    $runspace.SessionStateProxy.SetVariable("btnCancelRun",      $btnCancelRun)
    $runspace.SessionStateProxy.SetVariable("btnTitleClose",     $btnTitleClose)
    $runspace.SessionStateProxy.SetVariable("btnExportDiagnostics", $btnExportDiagnostics)
    $runspace.SessionStateProxy.SetVariable("btnOpenReport",     $btnOpenReport)
    $runspace.SessionStateProxy.SetVariable("btnRunAgain",       $btnRunAgain)
    $runspace.SessionStateProxy.SetVariable("btnCloseApp",       $btnCloseApp)
    $runspace.SessionStateProxy.SetVariable("ReportFile",        $ReportFile)
    $runspace.SessionStateProxy.SetVariable("ScriptStart",       $ScriptStart)
    $runspace.SessionStateProxy.SetVariable("CancellationRequested", $Global:CancellationRequested)
    $runspace.SessionStateProxy.SetVariable("PreviewMode",        $previewMode)
    $runspace.SessionStateProxy.SetVariable("PSScriptRoot",      $PSScriptRoot)
    $runspace.SessionStateProxy.SetVariable("RestoreName",       $RestoreName)
    $runspace.SessionStateProxy.SetVariable("SkipRestorePoint",  $SkipRestorePoint)
    $runspace.SessionStateProxy.SetVariable("TranscriptFile",    $TranscriptFile)
    $ps = [powershell]::Create()
    $ps.Runspace = $runspace

    [void]$ps.AddScript({

        # Re-define functions needed in the runspace
        Import-Module $CoreModulePath -Force -ErrorAction Stop
        foreach ($functionName in $HelperFunctions.Keys) {
            Set-Item -Path "Function:\$functionName" `
                -Value ([scriptblock]::Create($HelperFunctions[$functionName])) `
                -ErrorAction Stop
        }

        $i = 0
        foreach ($mod in $modulesCopy) {
            $i++
            $pct = [int](($i - 1) / $total * 100)
            $name = $mod.Name
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $status = "OK"
            $errorMessage = $null

            $dispatcher.Invoke([action]{
                $prgMain.Value       = $pct
                $txtPct.Text         = "$pct%"
                $txtCurrentMod.Text  = $name
            })

            if ($CancellationRequested.IsSet) {
                $status = "CANCELLED"
            } elseif ($PreviewMode) {
                $status = "PREVIEW"
                Write-Log "What if: would run module $name"
            } else {
                try {
                    $moduleScript = [scriptblock]::Create($mod.Script.ToString())
                    $moduleOutput = @(& $moduleScript)
                    $skipResult = $moduleOutput |
                        Where-Object {
                            $statusProperty = $_.PSObject.Properties["APMSStatus"]
                            $null -ne $statusProperty -and $statusProperty.Value -eq "SKIPPED"
                        } |
                        Select-Object -First 1
                    if ($null -ne $skipResult) {
                        $status = "SKIPPED"
                        $errorMessage = [string]$skipResult.Reason
                        Write-Log "Skipped module: $name | $errorMessage" "WARN"
                    }
                } catch {
                    $status = "ERROR"
                    $errorMessage = $_.Exception.Message
                    Write-Log "Module failed: $name | $_" "ERROR"
                }
            }
            $sw.Stop()

            $elapsed = $sw.Elapsed
            $Global:ModuleResults.Add([PSCustomObject]@{
                Module     = $name
                Status     = $status
                Error      = $errorMessage
                StatusColor= switch ($status) {
                    "OK" { "#4CAF50" }
                    "ERROR" { "#F44336" }
                    "PREVIEW" { "#D7A600" }
                    "SKIPPED" { "#777777" }
                    default { "#777777" }
                }
                ElapsedStr = "$($elapsed.TotalSeconds.ToString('N1'))s"
                Elapsed    = $elapsed
            })

            if ($CancellationRequested.IsSet) {
                for ($pendingIndex = $i; $pendingIndex -lt $total; $pendingIndex++) {
                    $pendingModule = $modulesCopy[$pendingIndex]
                    $Global:ModuleResults.Add([PSCustomObject]@{
                        Module = $pendingModule.Name
                        Status = "CANCELLED"
                        Error = $null
                        StatusColor = "#777777"
                        ElapsedStr = "0.0s"
                        Elapsed = [TimeSpan]::Zero
                    })
                }
                break
            }
        }

        # Finalize on UI thread
        $freed   = Convert-Bytes $Global:TotalFreedBytes
        $elapsed = New-TimeSpan -Start $ScriptStart -End (Get-Date)
        $results = $Global:ModuleResults
        $summary = Get-APMSResultSummary -Results @($results)
        $summaryText = if ($Language -eq "es") {
            "$($summary.Succeeded) correctos, $($summary.Failed) errores, $($summary.Planned) previstos, $($summary.Skipped) omitidos, $($summary.Cancelled) cancelados"
        } else {
            "$($summary.Succeeded) succeeded, $($summary.Failed) failed, $($summary.Planned) previewed, $($summary.Skipped) skipped, $($summary.Cancelled) cancelled"
        }
        $completionText = if ($PreviewMode) {
            if ($Language -eq "es") { "Vista previa completada" } else { "Preview complete" }
        } elseif ($CancellationRequested.IsSet) {
            if ($Language -eq "es") { "Detenido despues del modulo actual" } else { "Stopped after current module" }
        } else {
            if ($Language -eq "es") { "Ejecucion completa" } else { "Run complete" }
        }

        $dispatcher.Invoke([action]{
            $prgMain.Value      = 100
            $txtPct.Text        = "100%"
            $txtCurrentMod.Text = $completionText
            $resultsList.ItemsSource  = $results
            $txtFreedTotal.Text       = "Space freed: $freed"
            $txtElapsedTotal.Text     = "Time: $($elapsed.ToString('mm\:ss'))"
            $txtModuleSummary.Text    = $summaryText
            $resultsCard.Visibility   = "Visible"
            $btnCancelRun.Visibility  = "Collapsed"
            $btnTitleClose.IsEnabled  = $true
            $btnOpenReport.Visibility = "Visible"
            $btnExportDiagnostics.Visibility = "Visible"
            $btnRunAgain.Visibility   = "Visible"
            $btnCloseApp.Visibility   = "Visible"
        })

        # Generate report
        try {
            Add-Type -AssemblyName System.Web
            $logContent = Get-Content $LogFile | Out-String
            $encodedLog = [System.Web.HttpUtility]::HtmlEncode($logContent)
            $rows = ($results | ForEach-Object {
                $moduleName = [System.Web.HttpUtility]::HtmlEncode([string]$_.Module)
                $statusText = [System.Web.HttpUtility]::HtmlEncode([string]$_.Status)
                $errorText = [System.Web.HttpUtility]::HtmlEncode([string]$_.Error)
                "<tr><td>$moduleName</td><td>$statusText</td><td>$($_.ElapsedStr)</td><td>$errorText</td></tr>"
            }) -join "`n"
            $html = "<!DOCTYPE html><html><head><title>APMS Report</title><style>body{background:#111;color:#eee;font-family:Arial;padding:30px}table{border-collapse:collapse;width:100%}td,th{border:1px solid #555;padding:8px}pre{background:#222;padding:20px;white-space:pre-wrap}</style></head><body><h1>APMS Report</h1><p><b>Date:</b> $(Get-Date)</p><p><b>Space freed:</b> $freed</p><p><b>Time:</b> $elapsed</p><p><b>Results:</b> $summaryText</p><h2>Modules</h2><table><tr><th>Module</th><th>Status</th><th>Time</th><th>Details</th></tr>$rows</table><h2>Logs</h2><pre>$encodedLog</pre></body></html>"
            Set-Content -Path $ReportFile -Value $html -Encoding UTF8
            [ordered]@{
                AppVersion = "1.3.0"
                GeneratedAt = (Get-Date).ToString("o")
                DurationSeconds = [math]::Round($elapsed.TotalSeconds, 2)
                TotalFreedBytes = [Int64]$Global:TotalFreedBytes
                Summary = $summary
                Modules = @($results)
            } | ConvertTo-Json -Depth 8 |
                Set-Content -LiteralPath $JsonReportFile -Encoding UTF8
        } catch {
            Write-Log "Unable to generate run reports: $_" "ERROR"
        }
    })

    $asyncHandle = $ps.BeginInvoke()
    $runTimer = [System.Windows.Threading.DispatcherTimer]::new()
    $runTimer.Interval = [TimeSpan]::FromMilliseconds(250)
    $runTimer.Add_Tick({
        if ($asyncHandle.IsCompleted) {
            $runTimer.Stop()
            try {
                [void]$ps.EndInvoke($asyncHandle)
                foreach ($streamError in $ps.Streams.Error) {
                    Write-Log "Background execution error: $streamError" "ERROR"
                }
            } catch {
                Write-Log "Background execution failed: $_" "ERROR"
                $btnTitleClose.IsEnabled = $true
                $btnCancelRun.Visibility = "Collapsed"
                $btnCloseApp.Visibility = "Visible"
            } finally {
                $ps.Dispose()
                $runspace.Close()
                $runspace.Dispose()
            }
        }
    })
    $runTimer.Start()
}

$btnOpenReport.Add_Click({
    if (Test-Path -LiteralPath $ReportFile -PathType Leaf) {
        Start-Process -FilePath $ReportFile -ErrorAction Stop
    } else {
        [void][System.Windows.MessageBox]::Show("The report file is not available.", "APMS")
    }
})
$btnExportDiagnostics.Add_Click({
    try {
        $archive = Export-APMSDiagnostics
        if ($null -eq $archive) {
            [void][System.Windows.MessageBox]::Show("Diagnostics export skipped by WhatIf.", "APMS")
            return
        }
        [void][System.Windows.MessageBox]::Show("Diagnostics saved to:`n$archive", "APMS")
    } catch {
        Write-Log "Diagnostics export failed: $_" "ERROR"
        [void][System.Windows.MessageBox]::Show($_.Exception.Message, "APMS diagnostics error")
    }
})
$btnCancelRun.Add_Click({
    $Global:CancellationRequested.Set()
    $btnCancelRun.IsEnabled = $false
    $txtCurrentMod.Text = Get-S "CancelRun"
})
$btnRunAgain.Add_Click({
    Set-Page 1
    $btnOpenReport.Visibility = "Collapsed"
    $btnExportDiagnostics.Visibility = "Collapsed"
    $btnRunAgain.Visibility = "Collapsed"
    $btnCloseApp.Visibility = "Collapsed"
})
$btnCloseApp.Add_Click({
    try { Stop-Transcript -ErrorAction Stop | Out-Null }
    catch { Write-Log "Unable to stop transcript: $_" "WARN" }
    $window.Close()
})

# -----------------------------------------------------------------------
# Wire navigation
# -----------------------------------------------------------------------
$btnBack.Add_Click({ Set-Page ($script:CurrentPage - 1) })

$btnNext.Add_Click({
    if ($script:CurrentPage -lt 3) {
        Set-Page ($script:CurrentPage + 1)
        if ($script:CurrentPage -eq 3) { Update-StartupList }
    } else {
        $sel = @{
            RestorePoint  = [bool]$chkRestorePoint.IsChecked
            Temp          = [bool]$chkTemp.IsChecked
            DNS           = [bool]$chkDNS.IsChecked
            Recycle       = [bool]$chkRecycle.IsChecked
            Prefetch      = [bool]$chkPrefetch.IsChecked
            MemDumps      = [bool]$chkMemDumps.IsChecked
            Browser       = [bool]$chkBrowser.IsChecked
            WinUpdate     = [bool]$chkWinUpdate.IsChecked
            DelivOpt      = [bool]$chkDelivOpt.IsChecked
            WER           = [bool]$chkWER.IsChecked
            GPU           = [bool]$chkGPU.IsChecked
            Defender      = [bool]$chkDefender.IsChecked
            WinSxS        = [bool]$chkWinSxS.IsChecked
            DISM          = [bool]$chkDISM.IsChecked
            SFC           = [bool]$chkSFC.IsChecked
            Telemetry     = [bool]$chkTelemetry.IsChecked
            Suggestions   = [bool]$chkSuggestions.IsChecked
            Lockscreen    = [bool]$chkLockscreen.IsChecked
            EdgeAds       = [bool]$chkEdgeAds.IsChecked
            DoSvc         = [bool]$chkDoSvc.IsChecked
            Bloat         = [bool]$chkBloat.IsChecked
            HwSnap        = [bool]$chkHwSnap.IsChecked
            Drivers       = [bool]$chkDrivers.IsChecked
            Task          = [bool]$chkTask.IsChecked
            BoostEnable   = [bool]$chkBoostEnable.IsChecked
            BoostDisable  = [bool]$chkBoostDisable.IsChecked
            Repair        = [bool]$chkRepair.IsChecked
            Preview       = [bool]($chkPreview.IsChecked -or $WhatIfPreference)
        }

        $selectedActions = @($sel.GetEnumerator() |
            Where-Object { $_.Key -notin @("RestorePoint", "Preview") -and $_.Value })
        if ($selectedActions.Count -eq 0) {
            [void][System.Windows.MessageBox]::Show((Get-S "NoModules"), "APMS")
            return
        }
        if ($sel.Bloat) {
            $answer = [System.Windows.MessageBox]::Show(
                (Get-S "ConfirmDebloat"),
                "APMS",
                [System.Windows.MessageBoxButton]::YesNo,
                [System.Windows.MessageBoxImage]::Warning
            )
            if ($answer -ne [System.Windows.MessageBoxResult]::Yes) { return }
        }
        Start-AsyncRun -Selections $sel
    }
})

$btnSelectAll.Add_Click({  Set-AllChecks $true  })
$btnSelectNone.Add_Click({ Set-AllChecks $false })
$btnSelectSafe.Add_Click({ Set-SafeDefaults })

# Apply language on startup
Update-UILanguage

[void]$window.ShowDialog()

Write-Log "========================================="
Write-Log "END APMS"
Write-Log "========================================="

try { Stop-Transcript | Out-Null } catch {}
