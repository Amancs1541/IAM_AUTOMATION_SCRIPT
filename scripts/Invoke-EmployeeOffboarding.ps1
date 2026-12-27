[CmdletBinding(
    SupportsShouldProcess = $true,
    ConfirmImpact = "High"
)]
param(
    [Parameter(Mandatory)]
    [string]$EmployeeId,

    [ValidateSet("Contain", "RemoveAccess")]
    [string]$Stage = "Contain",

    [switch]$Apply
)

$ErrorActionPreference = "Stop"
$Root = Split-Path $PSScriptRoot -Parent

Import-Module "$Root\modules\RoboIdentity\RoboLifecycle.psm1" -Force
Import-Module "$Root\modules\RoboIdentity\RoboIdentity.psm1" -Force

$Config = Get-Content `
    "$Root\config\LifecycleSettings.local.json" -Raw |
    ConvertFrom-Json -AsHashtable

$Events = @(
    Import-Csv "$Root\data\Leavers.csv" |
        Where-Object { $_.EmployeeId -eq $EmployeeId }
)

if ($Events.Count -ne 1) {
    throw "Expected exactly one termination event."
}

$Event = $Events[0]

Assert-RoboLifecycleEvent -Event $Event

if ($Event.DataDisposition -ne "Retain") {
    throw "Unsupported data disposition."
}

$User = Get-RoboLabUser `
    -EmployeeId $EmployeeId `
    -Configuration $Config

$RunId = [guid]::NewGuid().ToString()

$LogPath = "$Root\logs\lifecycle.jsonl"

function Write-OffboardingLog {

    param(
        [string]$Message,
        [string]$Level = "INFO"
    )

    Write-AuditLog `
        -LogPath $LogPath `
        -RunId $RunId `
        -EmployeeId $EmployeeId `
        -Message "$($Event.TicketId): $Message" `
        -Level $Level
}

if ($Stage -eq "Contain") {

    [PSCustomObject]@{
        EmployeeId     = $EmployeeId
        DisplayName    = $User.DisplayName
        AccountEnabled = $User.AccountEnabled
        DisableAccount = $User.AccountEnabled
        RevokeSessions = $true
        RemoveLicences = $false
        DeleteAccount  = $false
        TicketId       = $Event.TicketId
    }

    if (-not $Apply) {
        return
    }

    if (-not $PSCmdlet.ShouldProcess(
        $User.UserPrincipalName,
        "Disable account and revoke sign-in sessions"
    )) {
        return
    }

    try {

        Write-OffboardingLog "Containment started."

        if ($User.AccountEnabled -eq $true) {

            Update-MgUser `
                -UserId $User.Id `
                -AccountEnabled:$false

            Write-OffboardingLog "Account disable submitted."
        }

      $Revoked = Revoke-MgUserSignInSession `
            -UserId $User.Id `
            -ErrorAction Stop

        if (-not ($Revoked -eq $true -or $Revoked.Value -eq $true)) {
            throw "Session revocation did not report success."
        }

        Write-OffboardingLog "Session revocation accepted."

        $Verified = Get-MgUser `
            -UserId $User.Id `
            -Property AccountEnabled

        if ($Verified.AccountEnabled -ne $false) {
            throw "Account disable verification failed."
        }

        Write-OffboardingLog `
            "Account disabled. Application session review required."

    }
    catch {

        Write-OffboardingLog `
            -Message $_.Exception.Message `
            -Level "ERROR"

        throw
    }

    return
}

# Stage 2: Remove approved group memberships

if ($User.AccountEnabled -ne $false) {
    throw "Containment must be completed first."
}

if ($Event.AccessCleanupApproval -ne "Approved") {
    throw "Group cleanup is not approved."
}

$Mapping = Get-Content `
    "$Root\config\AccessMapping.local.json" -Raw |
    ConvertFrom-Json -AsHashtable

if ($Mapping.TenantId -ne $Config.TenantId) {
    throw "Access mapping tenant mismatch."
}

$Managed = @(
    $Mapping.Departments.Values |
        ForEach-Object { $_.GroupId }
)

$Managed += @($Config.OffboardingAccessGroupIds)

$Managed = @($Managed | Sort-Object -Unique)

$Current = @(Get-RoboMemberIds -UserId $User.Id)

$Delta = Get-RoboLifecycleDelta `
    -Current $Current `
    -Desired @() `
    -Managed $Managed

foreach ($GroupId in $Delta.Remove) {

    Assert-RoboLifecycleGroup -GroupId $GroupId
}

[PSCustomObject]@{
    EmployeeId            = $EmployeeId
    Stage                 = "RemoveAccess"
    RemoveGroups          = $Delta.Remove
    MembershipsForReview = $Delta.Preserve
    PreserveLicences      = $true
    PreserveAccount       = $true
    TicketId              = $Event.TicketId
}

if (-not $Apply) {
    return
}

if (-not $PSCmdlet.ShouldProcess(
    $User.UserPrincipalName,
    "Remove approved access group memberships"
)) {
    return
}

try {

    foreach ($GroupId in $Delta.Remove) {

        Write-OffboardingLog "Removing group $GroupId"

        Remove-MgGroupMemberByRef `
            -GroupId $GroupId `
            -DirectoryObjectId $User.Id

        Wait-RoboMembership `
            -UserId $User.Id `
            -GroupId $GroupId `
            -Present $false

        Write-OffboardingLog "Removal verified: $GroupId"
    }

    $Remaining = @(
        Get-RoboMemberIds -UserId $User.Id
    )

    if (@($Remaining | Where-Object {
        $_ -in $Managed
    }).Count -gt 0) {
        throw "Approved group cleanup is incomplete."
    }

    Write-OffboardingLog `
        "Managed access removed. Residual access and data review pending."

}
catch {

    Write-OffboardingLog `
        -Message $_.Exception.Message `
        -Level "ERROR"

    throw
}