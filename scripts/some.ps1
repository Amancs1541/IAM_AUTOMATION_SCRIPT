[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"

$ProjectRoot = Split-Path $PSScriptRoot -Parent

Import-Module (
    Join-Path $ProjectRoot `
        "modules/RoboIdentity/RoboIdentity.psm1"
) -Force

$Users = @(Get-RoboDirectoryUsers)

$Timestamp = (Get-Date).ToUniversalTime().ToString(
    "yyyyMMdd-HHmmss"
)

$ReportPath = Join-Path $ProjectRoot `
    "reports/DirectorySnapshot-$Timestamp.csv"

$Users |
    Export-Csv `
        -LiteralPath $ReportPath `
        -NoTypeInformation `
        -Encoding utf8

Write-Host "Snapshot saved: $ReportPath"

Write-Host "Directory records: $($Users.Count)"