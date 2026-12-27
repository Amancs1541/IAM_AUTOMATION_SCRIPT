$ErrorActionPreference = "Stop"

$Root = Split-Path $PSScriptRoot -Parent

$Config = Get-Content `
    "$Root\config\LifecycleSettings.local.json" -Raw |
    ConvertFrom-Json -AsHashtable

if ((Get-MgContext).TenantId -ne $Config.TenantId) {
    throw "Wrong tenant."
}

$Users = Get-MgUser `
    -All `
    -Property @(
        "id",
        "displayName",
        "employeeId",
        "department",
        "jobTitle",
        "accountEnabled",
        "assignedLicenses"
    )

$Report = $Users |
    Where-Object {
        $_.EmployeeId -match '^RB\d{4}$'
    } |
    ForEach-Object {

        [PSCustomObject]@{
            EmployeeId     = $_.EmployeeId
            DisplayName    = $_.DisplayName
            Department     = $_.Department
            JobTitle       = $_.JobTitle
            AccountEnabled = $_.AccountEnabled
            LicenceCount   = @($_.AssignedLicenses |
                Where-Object { $_ }).Count
        }
    }

$Timestamp = Get-Date -Format "yyyyMMdd-HHmmss"

$Report | Export-Csv `
    "$Root\reports\Lifecycle-$Timestamp.csv" `
    -NoTypeInformation `
    -Encoding UTF8

$Report | Format-Table