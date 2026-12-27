[CmdletBinding(SupportsShouldProcess)]
param(

    [Parameter(Mandatory)]
    [ValidatePattern('^RB\d{4}$')]
    [string]$EmployeeId,

    [switch]$Apply
)

$ErrorActionPreference = "Stop"
$Root = Split-Path $PSScriptRoot -Parent
$RunId = [guid]::NewGuid().Guid

foreach ($Name in @(
    "RoboIdentity",
    "RoboAccess",
    "RoboOnboarding",
    "RoboLicensing"
)) {

    Import-Module (
        Join-Path $Root "modules/RoboIdentity/$Name.psm1"
    ) -Force
}

$Config = Get-Content (
    Join-Path $Root "config/GraphSettings.local.json"
) -Raw | ConvertFrom-Json -AsHashtable

$Mapping = Get-Content (
    Join-Path $Root "config/LicenceMapping.local.json"
) -Raw | ConvertFrom-Json -AsHashtable

$Settings = Get-Content (
    Join-Path $Root "config/Settings.json"
) -Raw | ConvertFrom-Json -AsHashtable

$DepartmentMapping = Get-Content (
    Join-Path $Root "config/DepartmentMapping.json"
) -Raw | ConvertFrom-Json -AsHashtable

$AccessMapping = Get-Content (
    Join-Path $Root "config/AccessMapping.local.json"
) -Raw | ConvertFrom-Json -AsHashtable

$OnboardingSettings = Get-Content (
    Join-Path $Root "config/OnboardingSettings.local.json"
) -Raw | ConvertFrom-Json -AsHashtable

$Context = Get-MgContext

if (
    -not $Context -or
    $Context.TenantId -ne $Config.TenantId -or
    $Context.TenantId -ne $Mapping.TenantId -or
    $Context.TenantId -ne $AccessMapping.TenantId
) {
    throw "Approved test tenant required"
}

if ($Apply) {

    if ($Context.AuthType -ne "Delegated") {
        throw "Phase 6 writes require delegated authentication"
    }

    foreach ($Scope in @(
        "User.Read.All",
        "Group.Read.All",
        "LicenseAssignment.Read.All",
        "GroupMember.ReadWrite.All"
    )) {

        if ($Scope -notin $Context.Scopes) {
            throw "Required scope missing: $Scope"
        }
    }
}

$State = Get-Content (
    Join-Path $Root "state/$EmployeeId.json"
) -Raw | ConvertFrom-Json -AsHashtable

if (
    $State.TenantId -ne $Context.TenantId -or
    $State.EmployeeId -ne $EmployeeId -or
    $State.Stage -ne "ReadyForActivation" -or
    -not $State.UserId
) {
    throw "Verified Phase 5 onboarding state required"
}

$Employees = @(
    Import-Csv (
        Join-Path $Root "data/Joiners.csv"
    ) |
    Where-Object EmployeeId -eq $EmployeeId
)

if ($Employees.Count -ne 1) {
    throw "HR record missing or ambiguous"
}

$Employee = $Employees[0]

$Validation = Test-JoinerRecord `
    -Employee $Employee `
    -DepartmentMapping $DepartmentMapping `
    -Settings $Settings `
    -LeadDays $OnboardingSettings.PreboardingDays

if (-not $Validation.IsValid) {
    throw ($Validation.Errors -join "; ")
}

if (
    $Employee.TicketId -ne $State.TicketId -or
    $Employee.Department -ne $State.Department -or
    $Employee.StartDate -ne $State.StartDate
) {
    throw "HR request changed since onboarding"
}

if (-not $Mapping.Profiles.ContainsKey(
    $Employee.Department
)) {
    throw "No approved licensing profile for department"
}

$Profile = $Mapping.Profiles[$Employee.Department]

$SkuId = [string]$Profile.SkuId
$GroupId = [string]$Profile.GroupId

if (-not $SkuId -or -not $GroupId) {
    throw "Incomplete licensing configuration"
}

$DepartmentIds = @(
    $AccessMapping.Departments.Values |
        ForEach-Object { $_.GroupId }
)

if (
    $GroupId -in $DepartmentIds -or
    $GroupId -eq $OnboardingSettings.BaselineGroupId
) {
    throw "Licensing group must be separate from access groups"
}

function Get-CurrentLicencePlan {

    $Users = @(
        Get-MgUser -All `
            -Filter "employeeId eq '$EmployeeId'" `
            -Property @(
                "id",
                "employeeId",
                "userPrincipalName",
                "userType",
                "department",
                "usageLocation",
                "accountEnabled",
                "onPremisesSyncEnabled",
                "assignedLicenses",
                "licenseAssignmentStates"
            )
    )

    if (
        $Users.Count -ne 1 -or
        $Users[0].Id -ne $State.UserId
    ) {
        throw "Employee identity missing or ambiguous"
    }

    $User = $Users[0]

    if (
        $User.UserType -ne "Member" -or
        $User.AccountEnabled -ne $false -or
        $User.OnPremisesSyncEnabled -eq $true -or
        $User.UserPrincipalName -ne $State.UPN -or
        $User.Department -ne $Employee.Department -or
        $User.UsageLocation -ne $Employee.UsageLocation
    ) {
        throw "Employee eligibility or attributes changed"
    }

    $SkuMatches = @(
        Get-MgSubscribedSku -All |
            Where-Object {
                [string]$_.SkuId -eq $SkuId
            }
    )

    if ($SkuMatches.Count -ne 1) {
        throw "Approved SKU not found"
    }

    $Sku = $SkuMatches[0]

    if (
        $Sku.SkuPartNumber -ne $Profile.SkuPartNumber -or
        $Sku.CapabilityStatus -ne "Enabled"
    ) {
        throw "Product configuration or availability changed"
    }

    $Available = Get-RoboLicenceCapacity -Sku $Sku

    $Group = Get-MgGroup `
        -GroupId $GroupId `
        -Property @(
            "id",
            "displayName",
            "securityEnabled",
            "mailEnabled",
            "groupTypes",
            "isAssignableToRole",
            "onPremisesSyncEnabled",
            "assignedLicenses"
        )

    Assert-RoboManagedGroup -Group $Group

    $GroupLicences = @($Group.AssignedLicenses)

    if (
        $GroupLicences.Count -ne 1 -or
        [string]$GroupLicences[0].SkuId -ne $SkuId
    ) {
        throw "Group does not have the one approved SKU"
    }

    if (-not (Test-RoboPlanSet `
        -Current @($GroupLicences[0].DisabledPlans) `
        -Desired @($Profile.DisabledPlanIds))) {

        throw "Group disabled-plan configuration drifted"
    }

    $KnownPlanIds = @(
        $Sku.ServicePlans |
            ForEach-Object { [string]$_.ServicePlanId }
    )

    foreach ($PlanId in $Profile.DisabledPlanIds) {

        if ($PlanId -notin $KnownPlanIds) {
            throw "Unknown disabled service plan"
        }
    }

    $DirectIds = @(
        Get-MgUserMemberOf `
            -UserId $User.Id `
            -All |
            Select-Object -ExpandProperty Id
    )

    $EffectiveSkuIds = @(
        $User.AssignedLicenses |
            ForEach-Object { [string]$_.SkuId }
    )

    $Decision = Get-RoboLicenceDecision `
        -SkuId $SkuId `
        -GroupId $GroupId `
        -IsMember ($GroupId -in $DirectIds) `
        -AssignmentStates @($User.LicenseAssignmentStates) `
        -EffectiveSkuIds $EffectiveSkuIds `
        -DisabledPlanIds @($Profile.DisabledPlanIds) `
        -AvailableSeats $Available

    [pscustomobject]@{
        RunId       = $RunId
        EmployeeId  = $EmployeeId
        UserId      = $User.Id
        UPN         = $User.UserPrincipalName
        Department  = $Employee.Department
        SkuId       = $SkuId
        Product     = $Sku.SkuPartNumber
        GroupId     = $GroupId
        Group       = $Group.DisplayName
        Available   = $Available
        Decision    = $Decision
    }
}

$Plan = Get-CurrentLicencePlan

$Plan | Format-List | Out-Host

if (-not $Apply) {

    Write-Host "Dry-run completed. No directory changes."

    $Plan
    return
}

if ($Plan.Decision -ne "AddGroupMembership") {

    Write-Host "No automatic licence membership write required."

    $Plan
    return
}

if (-not $PSCmdlet.ShouldProcess(
    "$EmployeeId / $GroupId",
    "Add approved licensing membership"
)) {
    return
}

$Approval = Read-Host "Type LICENSE-$EmployeeId to confirm"

if ($Approval -cne "LICENSE-$EmployeeId") {
    throw "Licence allocation not approved"
}

# Recheck directory state after approval

$Plan = Get-CurrentLicencePlan

if ($Plan.Decision -ne "AddGroupMembership") {

    Write-Host "State changed. Review the current plan."

    $Plan
    return
}

$LogFolder = Join-Path $Root "logs"
$ReportFolder = Join-Path $Root "reports"

New-Item -ItemType Directory `
    -Path $LogFolder, $ReportFolder `
    -Force | Out-Null

$LogPath = Join-Path `
    $LogFolder "Licensing-$RunId.jsonl"

$ReportPath = Join-Path `
    $ReportFolder "Licensing-$RunId.csv"

try {

    Write-AuditLog `
        -LogPath $LogPath `
        -RunId $RunId `
        -EmployeeId $EmployeeId `
        -Message "Licence allocation approved"

    $Body = @{
        "@odata.id" = "https://graph.microsoft.com/v1.0/directoryObjects/$($Plan.UserId)"
    }

    New-MgGroupMemberByRef `
        -GroupId $GroupId `
        -BodyParameter $Body `
        -ErrorAction Stop

    Write-AuditLog `
        -LogPath $LogPath `
        -RunId $RunId `
        -EmployeeId $EmployeeId `
        -Message "Licence group membership submitted"

    # Bounded read-only verification
    # Group-based licensing can take considerably longer.

    for ($Attempt = 1; $Attempt -le 6; $Attempt++) {

        Start-Sleep -Seconds 10

        $Plan = Get-CurrentLicencePlan

        if ($Plan.Decision -eq "Compliant") {
            break
        }

        if ($Plan.Decision -like "Review*") {
            break
        }
    }

    if ($Plan.Decision -eq "AddGroupMembership") {

        # Membership write returned success, but the
        # directory view may not have converged yet.

        $Plan.Decision = "VerificationPending"
    }

    Write-AuditLog `
        -LogPath $LogPath `
        -RunId $RunId `
        -EmployeeId $EmployeeId `
        -Message "Licence verification: $($Plan.Decision)"

    $Plan |
        Export-Csv `
            -LiteralPath $ReportPath `
            -NoTypeInformation

    $Plan
}
catch {

    Write-AuditLog `
        -LogPath $LogPath `
        -RunId $RunId `
        -EmployeeId $EmployeeId `
        -Level "ERROR" `
        -Message "Licence operation incomplete or uncertain"

    throw "Inspect live membership and licensing state before retrying."
}