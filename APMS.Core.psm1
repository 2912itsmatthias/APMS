Set-StrictMode -Version Latest

$script:APMSSelectionNames = @(
    "RestorePoint",
    "Temp",
    "DNS",
    "Recycle",
    "Prefetch",
    "MemDumps",
    "Browser",
    "WinUpdate",
    "DelivOpt",
    "WER",
    "GPU",
    "Defender",
    "WinSxS",
    "DISM",
    "SFC",
    "Telemetry",
    "Suggestions",
    "Lockscreen",
    "EdgeAds",
    "DoSvc",
    "Bloat",
    "HwSnap",
    "Drivers",
    "Task",
    "BoostEnable",
    "BoostDisable",
    "Repair"
)

function Test-APMSProtectedPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path,
        [Parameter(Mandatory)]
        [string[]]$ExcludedPaths
    )

    try {
        $candidate = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
        foreach ($excludedPath in $ExcludedPaths) {
            $excluded = [System.IO.Path]::GetFullPath($excludedPath).TrimEnd('\')
            if (
                $candidate.Equals($excluded, [System.StringComparison]::OrdinalIgnoreCase) -or
                $candidate.StartsWith($excluded + '\', [System.StringComparison]::OrdinalIgnoreCase)
            ) {
                return $true
            }
        }
    } catch {
        return $true
    }

    return $false
}

function Test-APMSProfileDefinition {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Profile
    )

    if (
        $null -eq $Profile.PSObject.Properties["Name"] -or
        [string]::IsNullOrWhiteSpace([string]$Profile.Name)
    ) {
        throw "Profile must include a non-empty Name."
    }
    if ($null -eq $Profile.PSObject.Properties["SchemaVersion"] -or $Profile.SchemaVersion -ne 1) {
        throw "Unsupported profile schema version: $($Profile.SchemaVersion)"
    }
    if ($null -eq $Profile.PSObject.Properties["Selections"] -or $null -eq $Profile.Selections) {
        throw "Profile must include a Selections object."
    }

    foreach ($property in $Profile.Selections.PSObject.Properties) {
        if ($property.Name -notin $script:APMSSelectionNames) {
            throw "Unknown profile selection: $($property.Name)"
        }
        if ($property.Value -isnot [bool]) {
            throw "Profile selection '$($property.Name)' must be true or false."
        }
    }

    return $true
}

function Read-APMSProfile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path,
        [Parameter(Mandatory)]
        [string]$ProfilesDirectory
    )

    $resolvedPath = if ([System.IO.Path]::IsPathRooted($Path)) {
        $Path
    } else {
        Join-Path $ProfilesDirectory $Path
    }

    if ([System.IO.Path]::GetExtension($resolvedPath) -ne ".json") {
        $resolvedPath += ".json"
    }
    if (!(Test-Path -LiteralPath $resolvedPath -PathType Leaf)) {
        throw "Profile file not found: $resolvedPath"
    }

    try {
        $profile = Get-Content -LiteralPath $resolvedPath -Raw -ErrorAction Stop |
            ConvertFrom-Json -ErrorAction Stop
    } catch {
        throw "Unable to read profile '$resolvedPath': $_"
    }

    [void](Test-APMSProfileDefinition -Profile $profile)
    return $profile
}

function Get-APMSResultSummary {
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]]$Results = @()
    )

    $statuses = @($Results | ForEach-Object { [string]$_.Status })
    return [PSCustomObject]@{
        Total     = $statuses.Count
        Succeeded = @($statuses | Where-Object { $_ -eq "OK" }).Count
        Failed    = @($statuses | Where-Object { $_ -eq "ERROR" }).Count
        Planned   = @($statuses | Where-Object { $_ -eq "PREVIEW" }).Count
        Skipped   = @($statuses | Where-Object { $_ -eq "SKIPPED" }).Count
        Cancelled = @($statuses | Where-Object { $_ -eq "CANCELLED" }).Count
    }
}

Export-ModuleMember -Function @(
    "Test-APMSProtectedPath",
    "Test-APMSProfileDefinition",
    "Read-APMSProfile",
    "Get-APMSResultSummary"
)
