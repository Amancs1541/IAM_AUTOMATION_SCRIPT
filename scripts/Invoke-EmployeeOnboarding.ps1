[CmdletBinding(SupportsShouldProcess)]
param(

    [Parameter(Mandatory)]
    [ValidatePattern('^RB\d{4}$')]
    [string]$EmployeeId,

    [switch]$Apply,

    [switch]$Resume
)

$ErrorActionPreference = "Stop"

$Root = Split-Path $PSScriptRoot -Parent

$RunId = [guid]::NewGuid().Guid

Import-Module (
    Join-Path $Root "modules/RoboIdentity/RoboIdentity.psm1"
) -Force

Import-Module (
    Join-Path $Root "modules/RoboIdentity/RoboAccess.psm1"
) -Force

Import-Module (
    Join-Path $Root "modules/RoboIdentity/RoboOnboarding.psm1"
) -Force

$Settings = Get-Content (
    Join-Path $Root "config/Settings.json"
) -Raw | ConvertFrom-Json -AsHashtable

$GraphConfig = Get-Content (
    Join-Path $Root "config/GraphSettings.local.json"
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
    $Context.TenantId -ne $GraphConfig.TenantId -or
    $Context.TenantId -ne $AccessMapping.TenantId
) {
    throw "Approved test tenant connection required"
}

if ($Apply) {

    if ($Context.AuthType -ne "Delegated") {
        throw "Phase 5 writes require delegated authentication"
    }

    foreach ($Scope in @(
        "User.ReadWrite.All",
        "Group.Read.All",
        "GroupMember.ReadWrite.All"
    )) {

        if ($Scope -notin $Context.Scopes) {
            throw "Required scope missing: $Scope"
        }
    }
}

$Domain = $GraphConfig.TenantDomain

if ($Domain -notmatch '^[a-z0-9-]+\.onmicrosoft\.com$') {
    throw "Use the approved managed lab tenant domain"
}

$Records = @(
    Import-Csv (
        Join-Path $Root "data/Joiners.csv"
    )
)

$Matches = @(
    $Records |
        Where-Object EmployeeId -eq $EmployeeId
)

if ($Matches.Count -ne 1) {
    throw "Employee missing or duplicate HR records found"
}

$Employee = $Matches[0]

$Validation = Test-JoinerRecord `
    -Employee $Employee `
    -DepartmentMapping $DepartmentMapping `
    -Settings $Settings `
    -LeadDays $OnboardingSettings.PreboardingDays

if (-not $Validation.IsValid) {
    throw ($Validation.Errors -join "; ")
}

$Managers = @(
    Get-MgUser `
        -Filter "employeeId eq '$($Employee.ManagerEmployeeId)'" `
        -Property "id,employeeId,displayName,userType,accountEnabled" `
        -All
)

if ($Managers.Count -ne 1) {
    throw "Approved manager is missing or ambiguous"
}

$Manager = $Managers[0]

if (
    $Manager.UserType -ne "Member" -or
    $Manager.AccountEnabled -ne $true
) {
    throw "Manager is not eligible"
}

if (-not $AccessMapping.Departments.ContainsKey(
    $Employee.Department
)) {
    throw "Department group mapping missing"
}

$DepartmentId = $AccessMapping.Departments[
    $Employee.Department
].GroupId

$BaselineId = $OnboardingSettings.BaselineGroupId

if (
    -not $DepartmentId -or
    -not $BaselineId -or
    $DepartmentId -eq $BaselineId
) {
    throw "Invalid group mapping"
}

$DepartmentIds = @(
    $AccessMapping.Departments.Values |
        ForEach-Object { $_.GroupId }
)

if ($BaselineId -in $DepartmentIds) {
    throw "Baseline group cannot be a department group"
}

$DesiredGroupIds = @(
    $BaselineId
    $DepartmentId
)

$GroupProperties = @(
    "id",
    "displayName",
    "securityEnabled",
    "mailEnabled",
    "groupTypes",
    "isAssignableToRole",
    "onPremisesSyncEnabled"
)

foreach ($GroupId in $DesiredGroupIds) {

    $Group = Get-MgGroup `
        -GroupId $GroupId `
        -Property $GroupProperties

    Assert-RoboManagedGroup -Group $Group
}

$StateFolder = Join-Path $Root "state"

$StatePath = Join-Path `
    $StateFolder "$EmployeeId.json"

$UserProperties = @(
    "id",
    "employeeId",
    "userPrincipalName",
    "displayName",
    "givenName",
    "surname",
    "department",
    "jobTitle",
    "usageLocation",
    "accountEnabled",
    "userType",
    "onPremisesSyncEnabled"
)

$Directory = @(
    Get-MgUser -All -Property $UserProperties
)

$Existing = @(
    $Directory |
        Where-Object EmployeeId -eq $EmployeeId
)

if ($Existing.Count -gt 1) {
    throw "Duplicate employee identities detected"
}

$State = $null
$User = $null

if (Test-Path -LiteralPath $StatePath) {

    $State = Get-Content `
        -LiteralPath $StatePath -Raw |
        ConvertFrom-Json -AsHashtable

    if (
        -not $State.UserId -or
        $State.Stage -eq "CreatePending"
    ) {
        throw "Uncertain previous creation. Manual review required."
    }

    if (
        $State.TenantId -ne $Context.TenantId -or
        $State.EmployeeId -ne $EmployeeId -or
        $State.TicketId -ne $Employee.TicketId -or
        $State.ManagerId -ne $Manager.Id -or
        $State.StartDate -ne $Employee.StartDate -or
        $State.Department -ne $Employee.Department -or
        (($State.GroupIds | Sort-Object) -join ";") -ne
        (($DesiredGroupIds | Sort-Object) -join ";")
    ) {
        throw "Provisioning request changed. Review required."
    }

    if (
        $Existing.Count -ne 1 -or
        $Existing[0].Id -ne $State.UserId
    ) {
        throw "Provisioning journal does not match directory"
    }

    $User = $Existing[0]

    if (
        $User.UserType -ne "Member" -or
        $User.OnPremisesSyncEnabled -eq $true -or
        $User.AccountEnabled -ne $false -or
        $User.UserPrincipalName -ne $State.UPN -or
        $User.GivenName -ne $Employee.FirstName -or
        $User.Surname -ne $Employee.LastName -or
        $User.Department -ne $Employee.Department -or
        $User.JobTitle -ne $Employee.JobTitle -or
        $User.UsageLocation -ne $Employee.UsageLocation
    ) {
        throw "Existing identity requires manual review"
    }

    $UPN = $State.UPN

    $Action = "ResumeVerifiedAccount"
}
else {

    if ($Existing.Count -gt 0) {
        throw "Employee already exists without a provisioning journal"
    }

    $ExistingUPNs = @(
        $Directory |
            Select-Object -ExpandProperty UserPrincipalName
    )

    $UPN = Get-EmployeeUPN `
        -FirstName $Employee.FirstName `
        -LastName $Employee.LastName `
        -EmployeeId $Employee.EmployeeId `
        -Domain $Domain `
        -ExistingUPNs $ExistingUPNs

    $Action = "CreateDisabledAccount"
}

$Plan = [pscustomobject]@{
    RunId        = $RunId
    EmployeeId   = $EmployeeId
    TicketId     = $Employee.TicketId
    UPN          = $UPN
    Department   = $Employee.Department
    Manager      = $Manager.DisplayName
    StartDate    = $Employee.StartDate
    Action       = $Action
    GroupIds     = ($DesiredGroupIds -join ";")
    Enabled      = $false
    Licence      = "Pending Phase 6"
}

$Plan | Format-List

if (-not $Apply) {

    Write-Host "`nDry-run completed." `
        -ForegroundColor Cyan

    Write-Host "No directory changes performed."
    return
}

if ($State -and -not $Resume) {
    throw "Existing provisioning journal. Use -Resume after review."
}

if (-not $PSCmdlet.ShouldProcess(
    "$EmployeeId / $UPN",
    "Provision disabled lab employee"
)) {
    return
}

$Approval = Read-Host "Type ONBOARD-$EmployeeId to confirm"

if ($Approval -cne "ONBOARD-$EmployeeId") {
    throw "Onboarding execution not approved"
}

New-Item `
    -ItemType Directory `
    -Path $StateFolder,
          (Join-Path $Root "logs"),
          (Join-Path $Root "reports") `
    -Force | Out-Null

$LogPath = Join-Path `
    $Root "logs/Onboarding-$RunId.jsonl"

function Save-ProvisioningState {

    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Record
    )

    $Record |
        ConvertTo-Json -Depth 10 |
        Set-Content `
            -LiteralPath $StatePath `
            -Encoding utf8 `
            -ErrorAction Stop
}

try {

    Write-AuditLog `
        -LogPath $LogPath `
        -RunId $RunId `
        -EmployeeId $EmployeeId `
        -Message "Approved onboarding started"

    if (-not $State) {

        # Recheck identity and UPN immediately before creation

        $FreshEmployee = @(
            Get-MgUser `
                -Filter "employeeId eq '$EmployeeId'" `
                -All
        )

        $FreshUPN = @(
            Get-MgUser `
                -Filter "userPrincipalName eq '$UPN'" `
                -All
        )

        if ($FreshEmployee.Count -gt 0 -or
            $FreshUPN.Count -gt 0) {
            throw "Identity or username changed since planning"
        }

        # Create a new journal without overwriting an existing one

        New-Item `
            -ItemType File `
            -Path $StatePath `
            -ErrorAction Stop |
            Out-Null

        $State = [ordered]@{
            TenantId   = $Context.TenantId
            EmployeeId = $EmployeeId
            TicketId   = $Employee.TicketId
            UserId     = ""
            UPN        = $UPN
            Department = $Employee.Department
            ManagerId  = $Manager.Id
            GroupIds   = $DesiredGroupIds
            StartDate  = $Employee.StartDate
            Stage      = "CreatePending"
        }

        Save-ProvisioningState -Record $State

        $Password = New-SecurePassword -Length 24

        $UserParams = @{
            AccountEnabled    = $false

            DisplayName       = (
                "$($Employee.FirstName) $($Employee.LastName)"
            )

            GivenName         = $Employee.FirstName
            Surname           = $Employee.LastName
            MailNickname      = ($UPN -split '@')[0]
            UserPrincipalName = $UPN

            EmployeeId        = $EmployeeId
            Department        = $Employee.Department
            JobTitle          = $Employee.JobTitle
            UsageLocation     = $Employee.UsageLocation

            PasswordProfile = @{
                Password = $Password
                ForceChangePasswordNextSignIn = $true
            }
        }

        try {

            $CreatedUser = New-MgUser `
                -BodyParameter $UserParams `
                -ErrorAction Stop

            if (-not $CreatedUser.Id) {
                throw "Creation returned no object ID"
            }

            $State.UserId = $CreatedUser.Id
            $State.Stage = "AccountCreated"

            Save-ProvisioningState -Record $State

        }
        finally {

            $UserParams.Remove("PasswordProfile")

            Remove-Variable Password `
                -ErrorAction SilentlyContinue
        }

        Write-AuditLog `
            -LogPath $LogPath `
            -RunId $RunId `
            -EmployeeId $EmployeeId `
            -Message "Disabled account created"
    }

    $UserId = $State.UserId
        $User = Get-MgUser `
        -UserId $UserId `
        -Property $UserProperties

    if (
        $User.EmployeeId -ne $EmployeeId -or
        $User.UserPrincipalName -ne $UPN -or
        $User.AccountEnabled -ne $false -or
        $User.UserType -ne "Member" -or
        $User.OnPremisesSyncEnabled -eq $true
    ) {
        throw "Created identity failed verification"
    }

    # Inspect existing direct memberships

    $CurrentIds = @(
        Get-MgUserMemberOf `
            -UserId $UserId `
            -All |
            Select-Object -ExpandProperty Id
    )

    $UnexpectedDepartmentIds = @(
        $CurrentIds |
            Where-Object {
                $_ -in $DepartmentIds -and
                $_ -ne $DepartmentId
            }
    )

    if ($UnexpectedDepartmentIds.Count -gt 0) {
        throw "Unexpected department access. Review required."
    }

    # Assign the manager when provisioning is incomplete

    if ($State.Stage -ne "ReadyForActivation") {

        $State.Stage = "Provisioning"

        Save-ProvisioningState -Record $State

        $ManagerBody = @{
            "@odata.id" = "https://graph.microsoft.com/v1.0/users/$($Manager.Id)"
        } | ConvertTo-Json

        $ManagerUri = 'https://graph.microsoft.com/v1.0/users/{0}/manager/$ref' `
            -f $UserId

        Invoke-MgGraphRequest `
            -Method PUT `
            -Uri $ManagerUri `
            -Body $ManagerBody `
            -ContentType "application/json"

        Write-AuditLog `
            -LogPath $LogPath `
            -RunId $RunId `
            -EmployeeId $EmployeeId `
            -Message "Manager assignment submitted"

        # Add only missing approved memberships

        foreach ($GroupId in $DesiredGroupIds) {

            $FreshGroup = Get-MgGroup `
                -GroupId $GroupId `
                -Property $GroupProperties

            Assert-RoboManagedGroup -Group $FreshGroup

            if ($GroupId -notin $CurrentIds) {

                $Body = @{
                    "@odata.id" = "https://graph.microsoft.com/v1.0/directoryObjects/$UserId"
                }

                New-MgGroupMemberByRef `
                    -GroupId $GroupId `
                    -BodyParameter $Body `
                    -ErrorAction Stop

                Write-AuditLog `
                    -LogPath $LogPath `
                    -RunId $RunId `
                    -EmployeeId $EmployeeId `
                    -Message "Approved group membership submitted"
            }
        }
    }

    # Verify final manager and group memberships

    $VerifiedManager = Get-MgUserManager `
        -UserId $UserId

    if ($VerifiedManager.Id -ne $Manager.Id) {
        throw "Manager verification pending or failed"
    }

    $VerifiedGroupIds = @(
        Get-MgUserMemberOf `
            -UserId $UserId `
            -All |
            Select-Object -ExpandProperty Id
    )

    foreach ($GroupId in $DesiredGroupIds) {

        if ($GroupId -notin $VerifiedGroupIds) {
            throw "Group membership verification pending or failed"
        }
    }

    $VerifiedUser = Get-MgUser `
        -UserId $UserId `
        -Property $UserProperties

    if (
        $VerifiedUser.AccountEnabled -ne $false -or
        $VerifiedUser.EmployeeId -ne $EmployeeId -or
        $VerifiedUser.UserPrincipalName -ne $UPN -or
        $VerifiedUser.Department -ne $Employee.Department -or
        $VerifiedUser.UsageLocation -ne $Employee.UsageLocation -or
        $VerifiedUser.JobTitle -ne $Employee.JobTitle
    ) {
        throw "Employee verification failed"
    }

    $State.Stage = "ReadyForActivation"

    Save-ProvisioningState -Record $State

    $Result = [pscustomobject]@{
        RunId       = $RunId
        EmployeeId  = $EmployeeId
        UserId      = $UserId
        UPN         = $UPN
        TicketId    = $Employee.TicketId
        Department  = $Employee.Department
        ManagerId   = $Manager.Id
        Status      = "ReadyForActivation"
        SignIn      = "Disabled"
        Licence     = "Pending Phase 6"
    }

    $ReportPath = Join-Path `
        $Root "reports/Onboarding-$RunId.csv"

    $Result |
        Export-Csv `
            -LiteralPath $ReportPath `
            -NoTypeInformation `
            -Encoding utf8

    Write-AuditLog `
        -LogPath $LogPath `
        -RunId $RunId `
        -EmployeeId $EmployeeId `
        -Message "Onboarding preparation verified"

    $Result | Format-List
}

catch {

    Write-AuditLog `
        -LogPath $LogPath `
        -RunId $RunId `
        -EmployeeId $EmployeeId `
        -Level "ERROR" `
        -Message "Onboarding incomplete or uncertain; review required"

    throw "Onboarding stopped. Inspect the journal and directory state."
}