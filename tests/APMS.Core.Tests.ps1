BeforeAll {
    Import-Module (Join-Path $PSScriptRoot "..\APMS.Core.psm1") -Force
}

Describe "Test-APMSProtectedPath" {
    It "blocks protected directories and their descendants" {
        Test-APMSProtectedPath -Path "C:\Windows\System32\drivers" -ExcludedPaths @("C:\Windows\System32") |
            Should -Be $true
    }

    It "does not block an adjacent path with a shared prefix" {
        Test-APMSProtectedPath -Path "C:\Windows\System32Backup" -ExcludedPaths @("C:\Windows\System32") |
            Should -Be $false
    }
}

Describe "Read-APMSProfile" {
    It "loads a valid profile and preserves its boolean selections" {
        $profile = Read-APMSProfile -Path "safe" -ProfilesDirectory (Join-Path $PSScriptRoot "..\Profiles")
        $profile.Name | Should -Be "Safe"
        $profile.Selections.Temp | Should -Be $true
    }

    It "rejects unknown selection names" {
        $profile = [PSCustomObject]@{
            Name = "Invalid"
            SchemaVersion = 1
            Selections = [PSCustomObject]@{ RunAnything = $true }
        }

        { Test-APMSProfileDefinition -Profile $profile } |
            Should -Throw -ExpectedMessage "Unknown profile selection: RunAnything"
    }

    It "rejects non-boolean selection values" {
        $profile = [PSCustomObject]@{
            Name = "Invalid"
            SchemaVersion = 1
            Selections = [PSCustomObject]@{ Temp = "true" }
        }

        { Test-APMSProfileDefinition -Profile $profile } |
            Should -Throw -ExpectedMessage "Profile selection 'Temp' must be true or false."
    }
}

Describe "Get-APMSResultSummary" {
    It "counts successful, failed, previewed, skipped, and cancelled modules" {
        $results = @(
            [PSCustomObject]@{ Status = "OK" },
            [PSCustomObject]@{ Status = "ERROR" },
            [PSCustomObject]@{ Status = "PREVIEW" },
            [PSCustomObject]@{ Status = "SKIPPED" },
            [PSCustomObject]@{ Status = "CANCELLED" }
        )

        $summary = Get-APMSResultSummary -Results $results
        $summary.Total | Should -Be 5
        $summary.Succeeded | Should -Be 1
        $summary.Failed | Should -Be 1
        $summary.Planned | Should -Be 1
        $summary.Skipped | Should -Be 1
        $summary.Cancelled | Should -Be 1
    }
}
