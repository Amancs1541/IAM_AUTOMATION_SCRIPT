[CmdletBinding(
    SupportsShouldProcess = $true,
    ConfirmImpact = "High"
)]
param(
    [Parameter(Mandatory)]
    [string]$EmployeeId,

    [switch]$Apply
)

$ErrorActionPreference = "Stop"
$Root = Split-Path $PSScriptRoot -Parent

Import-Module "$Root\modules\RoboIdentity\RoboLifecycle.psm1" -Force
Import-Module "$Root\modules\RoboIdentity\RoboIdentity.psm1" -Force

$Config = Get-Content `
    "$Root\config\LifecycleSettings.local.json" -Raw |
    ConvertFrom-Json -AsHashtable

$Mapping = Get-Content `
    "$Root\config\AccessMapping.local.json" -Raw |
    ConvertFrom-Json -AsHashtable

$Rows = @(
    Import-Csv "$Root\data\Movers.csv" |
        Where-Object { $_.EmployeeId -eq $EmployeeId }
)

if ($Rows.Count -ne 1) {
    throw "Expected exactly one transfer event."
}

$Event = $Rows[0]

Assert-RoboLifecycleEvent -Event $Event

if ($Mapping.TenantId -ne $Config.TenantId) {
    throw "Access mapping tenant mismatch."
}

if (
    -not $Mapping.Departments.Contains($Event.OldDepartment) -or
    -not $Mapping.Departments.Contains($Event.NewDepartment) -or
    $Event.OldDepartment -eq $Event.NewDepartment
) {
    throw "Invalid department transfer."
}

if ([string]::IsNullOrWhiteSpace($Event.NewJobTitle)) {
    throw "New job title is required."
}

$User = Get-RoboLabUser `
    -EmployeeId $EmployeeId `
    -Configuration $Config

if ($User.AccountEnabled -ne $true) {
    throw "Disabled employees require manual review."
}

if ($User.Department -notin @(
    $Event.OldDepartment,
    $Event.NewDepartment
)) {
    throw "Unexpected department. Review HR data."
}

if ($Event.ManagerEmployeeId -notmatch '^RB\d{4}$' -or
    $Event.ManagerEmployeeId -eq $EmployeeId) {
    throw "Invalid manager employee ID."
}

$Managers = @(
    Get-MgUser `
        -Filter "employeeId eq '$($Event.ManagerEmployeeId)'" `
        -All `
        -Property Id, DisplayName, AccountEnabled, UserType
)

if (
    $Managers.Count -ne 1 -or
    $Managers[0].AccountEnabled -ne $true -or
    $Managers[0].UserType -ne "Member"
) {
    throw "Manager validation failed."
}

$Manager = $Managers[0]

$Managed = @(
    $Mapping.Departments.Values |
        ForEach-Object { $_.GroupId }
)

$Desired = @(
    $Mapping.Departments[$Event.NewDepartment].GroupId
)

foreach ($GroupId in $Managed) {
    Assert-RoboLifecycleGroup -GroupId $GroupId
}

$Current = @(Get-RoboMemberIds -UserId $User.Id)

$Delta = Get-RoboLifecycleDelta `
    -Current $Current `
    -Desired $Desired `
    -Managed $Managed

$Plan = [PSCustomObject]@{
    EmployeeId      = $EmployeeId
    UserId          = $User.Id
    CurrentDept     = $User.Department
    DesiredDept     = $Event.NewDepartment
    DesiredJobTitle = $Event.NewJobTitle
    DesiredManager  = $Manager.DisplayName
    AddGroups       = $Delta.Add
    RemoveGroups    = $Delta.Remove
    PreserveGroups  = $Delta.Preserve
    LicenceAction   = "Separate review"
    TicketId        = $Event.TicketId
}

$Plan

if (-not $Apply) {
    return
}

if (-not $PSCmdlet.ShouldProcess(
    $User.UserPrincipalName,
    "Apply approved employee transfer"
)) {
    return
}

$RunId = [guid]::NewGuid().ToString()
$LogPath = "$Root\logs\lifecycle.jsonl"

function Write-TransferLog {
    param([string]$Message, [string]$Level = "INFO")

    Write-AuditLog `
        -LogPath $LogPath `
        -RunId $RunId `
        -EmployeeId $EmployeeId `
        -Message "$($Event.TicketId): $Message" `
        -Level $Level
}

try {

    Write-TransferLog "Transfer started."

    foreach ($GroupId in $Delta.Remove) {

        Write-TransferLog "Removing group $GroupId"

        Remove-MgGroupMemberByRef `
            -GroupId $GroupId `
            -DirectoryObjectId $User.Id

        Wait-RoboMembership `
            -UserId $User.Id `
            -GroupId $GroupId `
            -Present $false

        Write-TransferLog "Removal verified: $GroupId"
    }

    Update-MgUser `
        -UserId $User.Id `
        -Department $Event.NewDepartment `
        -JobTitle $Event.NewJobTitle

    Write-TransferLog "Employee attributes updated."

    Set-MgUserManagerByRef `
        -UserId $User.Id `
        -OdataId "https://graph.microsoft.com/v1.0/users/$($Manager.Id)"

    Write-TransferLog "Manager assignment submitted."

    foreach ($GroupId in $Delta.Add) {

        Write-TransferLog "Adding group $GroupId"

        New-MgGroupMemberByRef `
            -GroupId $GroupId `
            -BodyParameter @{
                "@odata.id" =
                  "https://graph.microsoft.com/v1.0/directoryObjects/$($User.Id)"
            }

        Wait-RoboMembership `
            -UserId $User.Id `
            -GroupId $GroupId `
            -Present $true

        Write-TransferLog "Addition verified: $GroupId"
    }

    $Verified = Get-MgUser `
        -UserId $User.Id `
        -Property Department, JobTitle

    $VerifiedManager = Get-MgUserManager -UserId $User.Id

    $FinalDelta = Get-RoboLifecycleDelta `
        -Current @(Get-RoboMemberIds -UserId $User.Id) `
        -Desired $Desired `
        -Managed $Managed

    if (
        $Verified.Department -ne $Event.NewDepartment -or
        $Verified.JobTitle -ne $Event.NewJobTitle -or
        $VerifiedManager.Id -ne $Manager.Id -or
        $FinalDelta.HasChanges
    ) {
        throw "Final verification failed."
    }

    Write-TransferLog "Core transfer verified. Licence and app review pending."

}
catch {

    Write-TransferLog `
        -Message $_.Exception.Message `
        -Level "ERROR"

    throw
}