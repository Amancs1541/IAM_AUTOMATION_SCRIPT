Set-StrictMode -Version Latest

function Assert-RoboLifecycleEvent {

    param(
        [Parameter(Mandatory)]
        $Event,

        [datetimeoffset]$Now = [datetimeoffset]::UtcNow
    )

    if ($Event.EmployeeId -notmatch '^RB\d{4}$') {
        throw "Invalid employee ID."
    }

    if ($Event.ApprovalStatus -ne "Approved") {
        throw "HR event is not approved."
    }

    if ($Event.TicketId -notmatch '^HR-\d{4}-\d+$') {
        throw "Invalid HR ticket."
    }

    try {
        $EffectiveAt = [datetimeoffset]::ParseExact(
            $Event.EffectiveAtUtc,
            "yyyy-MM-ddTHH:mm:ss'Z'",
            [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::AssumeUniversal
        )
    }
    catch {
        throw "Invalid UTC effective date."
    }

    if ($EffectiveAt -gt $Now) {
        throw "HR event is not effective yet."
    }
}


function Get-RoboLifecycleDelta {

    param(
        [string[]]$Current = @(),
        [string[]]$Desired = @(),
        [string[]]$Managed = @()
    )

    foreach ($Id in $Desired) {
        if ($Id -notin $Managed) {
            throw "Desired group is outside management scope."
        }
    }

    $Add = @(
        $Desired |
            Where-Object { $_ -notin $Current } |
            Sort-Object -Unique
    )

    $Remove = @(
        $Current |
            Where-Object {
                $_ -in $Managed -and
                $_ -notin $Desired
            } |
            Sort-Object -Unique
    )

    $Preserve = @(
        $Current |
            Where-Object { $_ -notin $Remove } |
            Sort-Object -Unique
    )

    [PSCustomObject]@{
        Add        = $Add
        Remove     = $Remove
        Preserve   = $Preserve
        HasChanges = ($Add.Count + $Remove.Count) -gt 0
    }
}


function Get-RoboLabUser {

    param(
        [string]$EmployeeId,
        [hashtable]$Configuration
    )

    $Context = Get-MgContext

    if (-not $Context) {
        throw "Connect to Microsoft Graph first."
    }

    if ($Context.TenantId -ne $Configuration.TenantId) {
        throw "Wrong Microsoft Entra tenant."
    }

    if ($Context.AuthType -ne "Delegated") {
        throw "This lab requires delegated authentication."
    }

    if (-not $Configuration.Targets.Contains($EmployeeId)) {
        throw "Employee is not an approved lab target."
    }

    $User = Get-MgUser `
        -UserId $Configuration.Targets[$EmployeeId] `
        -Property @(
            "id",
            "employeeId",
            "displayName",
            "department",
            "jobTitle",
            "accountEnabled",
            "userType",
            "userPrincipalName",
            "onPremisesSyncEnabled"
        ) `
        -ErrorAction Stop

    if ($User.EmployeeId -ne $EmployeeId) {
        throw "Directory identity does not match HR identity."
    }

    if ($User.UserType -ne "Member" -or
        $User.OnPremisesSyncEnabled -eq $true) {
        throw "Unsupported identity type."
    }

    return $User
}


function Assert-RoboLifecycleGroup {

    param([string]$GroupId)

    $Group = Get-MgGroup `
        -GroupId $GroupId `
        -Property @(
            "id",
            "displayName",
            "groupTypes",
            "securityEnabled",
            "mailEnabled",
            "isAssignableToRole",
            "onPremisesSyncEnabled",
            "assignedLicenses"
        ) `
        -ErrorAction Stop

    if (
        $Group.SecurityEnabled -ne $true -or
        $Group.MailEnabled -ne $false -or
        "DynamicMembership" -in $Group.GroupTypes -or
        "Unified" -in $Group.GroupTypes -or
        $Group.IsAssignableToRole -eq $true -or
        $Group.OnPremisesSyncEnabled -eq $true -or
        $Group.AssignedLicenses.Count -gt 0
    ) {
        throw "Unsafe or unsupported group: $GroupId"
    }
}


function Get-RoboMemberIds {

    param([string]$UserId)

    Get-MgUserMemberOf `
        -UserId $UserId `
        -All `
        -ErrorAction Stop |
        Select-Object -ExpandProperty Id
}


function Wait-RoboMembership {

    param(
        [string]$UserId,
        [string]$GroupId,
        [bool]$Present
    )

    for ($i = 0; $i -lt 6; $i++) {

        $Ids = @(Get-RoboMemberIds -UserId $UserId)

        if (($GroupId -in $Ids) -eq $Present) {
            return
        }

        Start-Sleep -Seconds 5
    }

    throw "Membership verification timed out: $GroupId"
}

Export-ModuleMember -Function @(
    "Assert-RoboLifecycleEvent",
    "Get-RoboLifecycleDelta",
    "Get-RoboLabUser",
    "Assert-RoboLifecycleGroup",
    "Get-RoboMemberIds",
    "Wait-RoboMembership"
)