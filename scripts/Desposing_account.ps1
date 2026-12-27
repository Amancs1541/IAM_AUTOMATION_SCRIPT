$Users = @(
    Get-MgUser `
        -Filter "employeeId eq 'RB1007'" `
        -Property "id,displayName,employeeId,usageLocation,assignedLicenses,licenseAssignmentStates,accountEnabled,userType" `
        -All
)

if ($Users.Count -ne 1) {
    throw "Disposable lab identity missing or ambiguous"
}

$LabUser = $Users[0]

$LabUser |
    Select-Object Id,
                  DisplayName,
                  UsageLocation,
                  AccountEnabled,
                  AssignedLicenses