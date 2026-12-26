BeforeAll {

    $ProjectRoot = Split-Path $PSScriptRoot -Parent

    Import-Module (
        Join-Path $ProjectRoot `
            "modules/RoboIdentity/RoboIdentity.psm1"
    ) -Force

    $Config = Get-Content (
        Join-Path $ProjectRoot `
            "config/GraphSettings.local.json"
    ) -Raw | ConvertFrom-Json

    & "$ProjectRoot\scripts\Connect-Graph.ps1" `
        -Mode AppOnly

    $Directory = @(Get-RoboDirectoryUsers)
}

Describe "RoboIdentity Graph integration" {

    It "Connects to the approved tenant" {

        (Get-MgContext).TenantId |
            Should -Be $Config.TenantId
    }

    It "Uses application authentication" {

        (Get-MgContext).AuthType |
            Should -Be "AppOnly"
    }

    It "Uses the expected client application" {

        (Get-MgContext).ClientId |
            Should -Be $Config.ClientId
    }

    It "Retrieves directory users" {

        $Directory.Count |
            Should -BeGreaterThan 0
    }

    It "Returns user object IDs" {

        @(
            $Directory |
                Where-Object {
                    [string]::IsNullOrWhiteSpace(
                        $_.ObjectId
                    )
                }
        ).Count | Should -Be 0
    }

    It "Finds the expected lab employee" {

        @(
            $Directory |
                Where-Object EmployeeId -eq "RB9001"
        ).Count | Should -Be 1
    }

    It "Finds no duplicate RoboIdentity employee IDs" {

        $Duplicates = @(
            $Directory |
                Where-Object {
                    $_.EmployeeId -match '^RB\d{4}$'
                } |
                Group-Object EmployeeId |
                Where-Object Count -gt 1
        )

        $Duplicates.Count | Should -Be 0
    }
}

AfterAll {

    if (Get-MgContext) {

        Disconnect-MgGraph | Out-Null
    }
}