function Assert-RoboManagedGroup {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Group
    )

    if (
        $Group.SecurityEnabled -ne $true -or
        $Group.MailEnabled -eq $true -or
        $Group.IsAssignableToRole -eq $true -or
        $Group.OnPremisesSyncEnabled -eq $true -or
        $Group.GroupTypes -contains "DynamicMembership" -or
        $Group.GroupTypes -contains "Unified"
    ) {
        throw "Unsupported managed group: $($Group.Id)"
    }
}

function Test-RoboAccessUser {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$User
    )

    return (
        $User.UserType -eq "Member" -and
        $User.AccountEnabled -eq $true -and
        $User.OnPremisesSyncEnabled -ne $true -and
        $User.EmployeeId -match '^RB\d{4}$'
    )
}

function Get-RoboAccessDelta {
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [string[]]$CurrentGroupIds = @(),

        [AllowEmptyCollection()]
        [string[]]$DesiredGroupIds = @(),

        [Parameter(Mandatory)]
        [string[]]$ManagedGroupIds
    )

    $Current = @(
        $CurrentGroupIds |
            Where-Object { $_ } |
            Sort-Object -Unique
    )

    $Desired = @(
        $DesiredGroupIds |
            Where-Object { $_ } |
            Sort-Object -Unique
    )

    foreach ($Id in $Desired) {
        if ($Id -notin $ManagedGroupIds) {
            throw "Desired group is outside managed scope"
        }
    }

    $Add = @(
        $Desired |
            Where-Object { $_ -notin $Current }
    )

    $Remove = @(
        $Current |
            Where-Object {
                $_ -in $ManagedGroupIds -and
                $_ -notin $Desired
            }
    )

    $Preserve = @(
        $Current |
            Where-Object { $_ -notin $Remove }
    )

    return [pscustomobject]@{
        Add        = $Add
        Remove     = $Remove
        Preserve   = $Preserve
        HasChanges = ($Add.Count -gt 0 -or $Remove.Count -gt 0)
    }
}

function Get-RoboDirectGroupIds {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$UserId
    )

    $Uri = (
        'https://graph.microsoft.com/v1.0/users/{0}/' +
        'memberOf/microsoft.graph.group?$select=id&$count=true'
    ) -f $UserId

    do {
        $Response = Invoke-MgGraphRequest `
            -Method GET `
            -Uri $Uri `
            -Headers @{ ConsistencyLevel = "eventual" } `
            -ErrorAction Stop

        foreach ($Group in $Response.value) {
            $Group.id
        }

        $Uri = $Response.'@odata.nextLink'
    } while ($Uri)
}

Export-ModuleMember -Function @(
    "Assert-RoboManagedGroup",
    "Test-RoboAccessUser",
    "Get-RoboAccessDelta",
    "Get-RoboDirectGroupIds"
)