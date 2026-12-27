$User = Get-MgUser `
    -UserId $LabUser.Id `
    -Property "id,employeeId,accountEnabled,licenseAssignmentStates"

$DirectAssignments = @(
    $User.LicenseAssignmentStates |
        Where-Object {
            [string]$_.SkuId -eq [string]$SkuId -and
            -not $_.AssignedByGroup
        }
)

if (
    $User.EmployeeId -ne "RB9002" -or
    $User.AccountEnabled -ne $false -or
    $DirectAssignments.Count -ne 1
) {
    throw "Approved direct licence removal target not verified"
}