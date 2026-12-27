[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [guid]$TenantId,

    [Parameter(Mandatory)]
    [guid]$PrincipalId,

    [Parameter(Mandatory)]
    [string[]]$Permissions
)

$ErrorActionPreference = "Stop"

if ((Get-MgContext).TenantId -ne $TenantId) {
    throw "Wrong Microsoft Entra tenant."
}

$Identity = Get-MgServicePrincipal `
    -ServicePrincipalId $PrincipalId

if ($Identity.ServicePrincipalType -ne "ManagedIdentity") {
    throw "Target is not a managed identity."
}

$GraphApps = @(
    Get-MgServicePrincipal `
        -Filter "appId eq '00000003-0000-0000-c000-000000000000'"
)

if ($GraphApps.Count -ne 1) {
    throw "Microsoft Graph service principal lookup failed."
}

$Graph = $GraphApps[0]

$Existing = @(
    Get-MgServicePrincipalAppRoleAssignment `
        -ServicePrincipalId $PrincipalId -All
)

foreach ($Permission in $Permissions) {

    $Roles = @(
        $Graph.AppRoles | Where-Object {
            $_.Value -eq $Permission -and
            $_.IsEnabled -eq $true -and
            "Application" -in $_.AllowedMemberTypes
        }
    )

    if ($Roles.Count -ne 1) {
        throw "Application permission not found: $Permission"
    }

    $Role = $Roles[0]

    $AlreadyAssigned = @(
        $Existing | Where-Object {
            $_.ResourceId -eq $Graph.Id -and
            $_.AppRoleId -eq $Role.Id
        }
    )

    if ($AlreadyAssigned.Count -gt 0) {
        Write-Output "Already assigned: $Permission"
        continue
    }

    if ($PSCmdlet.ShouldProcess(
        $Identity.DisplayName,
        "Grant application permission $Permission"
    )) {

        New-MgServicePrincipalAppRoleAssignment `
            -ServicePrincipalId $PrincipalId `
            -BodyParameter @{
                principalId = $PrincipalId
                resourceId  = $Graph.Id
                appRoleId   = $Role.Id
            } |
            Out-Null

        Write-Output "Granted: $Permission"
    }
}