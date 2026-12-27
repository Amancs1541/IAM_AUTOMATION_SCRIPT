[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"

$Root = Split-Path $PSScriptRoot -Parent

$Config = Get-Content (
    Join-Path $Root "config/GraphSettings.local.json"
) -Raw | ConvertFrom-Json

if (
    -not (Get-MgContext) -or
    (Get-MgContext).TenantId -ne $Config.TenantId
) {
    throw "Approved tenant connection required"
}

$ReportFolder = Join-Path $Root "reports"

New-Item -ItemType Directory `
    -Path $ReportFolder -Force | Out-Null

$Timestamp = (Get-Date).ToUniversalTime().ToString(
    "yyyyMMdd-HHmmss"
)

$Inventory = foreach ($Sku in Get-MgSubscribedSku -All) {

    $Enabled = [int]$Sku.PrepaidUnits.Enabled
    $Consumed = [int]$Sku.ConsumedUnits

    [pscustomobject]@{
        Product = $Sku.SkuPartNumber
        SkuId = $Sku.SkuId
        Status = $Sku.CapabilityStatus

        Enabled = $Enabled
        Consumed = $Consumed

        EstimatedAvailable = [math]::Max(
            0,
            $Enabled - $Consumed
        )
    }
}

$Inventory |
    Export-Csv (
        Join-Path $ReportFolder "LicenceInventory-$Timestamp.csv"
    ) -NoTypeInformation

$Users = Get-MgUser -All `
    -Property "id,displayName,employeeId,department,accountEnabled,userPrincipalName,userType,assignedLicenses,licenseAssignmentStates"

$Assignments = foreach ($User in $Users) {

    foreach ($Assignment in $User.LicenseAssignmentStates) {

        if (-not $Assignment) {
            continue
        }

        [pscustomobject]@{
            EmployeeId = $User.EmployeeId
            Name = $User.DisplayName
            UPN = $User.UserPrincipalName
            Department = $User.Department
            Enabled = $User.AccountEnabled
            SkuId = $Assignment.SkuId

            Source = if ($Assignment.AssignedByGroup) {
                "Group"
            }
            else {
                "Direct"
            }

            GroupId = $Assignment.AssignedByGroup
            State = $Assignment.State
            Error = $Assignment.Error
        }
    }
}

$Assignments |
    Export-Csv (
        Join-Path $ReportFolder "LicenceAssignments-$Timestamp.csv"
    ) -NoTypeInformation

$Assignments |
    Where-Object {
        $_.State -in @("Error", "ActiveWithError")
    } |
    Export-Csv (
        Join-Path $ReportFolder "LicenceErrors-$Timestamp.csv"
    ) -NoTypeInformation

$Inventory | Format-Table

Write-Host "Licensing reports generated."