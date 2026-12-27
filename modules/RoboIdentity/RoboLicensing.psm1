function Get-RoboLicenceCapacity {

    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Sku
    )

    $Enabled = [int]$Sku.PrepaidUnits.Enabled
    $Consumed = [int]$Sku.ConsumedUnits

    if ($Sku.CapabilityStatus -ne "Enabled") {
        return 0
    }

    return [math]::Max(
        0,
        $Enabled - $Consumed
    )
}
function Test-RoboPlanSet {

    param(
        [AllowEmptyCollection()]
        [string[]]$Current = @(),

        [AllowEmptyCollection()]
        [string[]]$Desired = @()
    )

    $CurrentSet = @(
        $Current |
            Where-Object { $_ } |
            Sort-Object -Unique
    )

    $DesiredSet = @(
        $Desired |
            Where-Object { $_ } |
            Sort-Object -Unique
    )

    return (
        ($CurrentSet -join ";") -eq
        ($DesiredSet -join ";")
    )
}

function Get-RoboLicenceDecision {

    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$SkuId,

        [Parameter(Mandatory)]
        [string]$GroupId,

        [bool]$IsMember = $false,

        [AllowEmptyCollection()]
        [object[]]$AssignmentStates = @(),

        [AllowEmptyCollection()]
        [string[]]$EffectiveSkuIds = @(),

        [AllowEmptyCollection()]
        [string[]]$DisabledPlanIds = @(),

        [int]$AvailableSeats = 0
    )

    $OtherProducts = @(
        $EffectiveSkuIds |
            Where-Object { $_ -and $_ -ne $SkuId }
    )

    if ($OtherProducts.Count -gt 0) {
        return "ReviewExistingProduct"
    }

    $Assignments = @(
        $AssignmentStates |
            Where-Object {
                $_ -and [string]$_.SkuId -eq $SkuId
            }
    )

    $OtherSources = @(
        $Assignments |
            Where-Object {
                [string]$_.AssignedByGroup -ne $GroupId
            }
    )

    if ($OtherSources.Count -gt 0) {
        return "ReviewExistingSource"
    }

    $TargetAssignments = @(
        $Assignments |
            Where-Object {
                [string]$_.AssignedByGroup -eq $GroupId
            }
    )

    if ($TargetAssignments.Count -gt 1) {
        return "ReviewInconsistentState"
    }

    if ($TargetAssignments.Count -eq 1) {

        if (-not $IsMember) {
            return "ReviewInconsistentState"
        }

        $Target = $TargetAssignments[0]

        if (
            $Target.State -ne "Active" -or
            ($Target.Error -and $Target.Error -ne "None")
        ) {
            return "ReviewAssignmentError"
        }

        if (-not (Test-RoboPlanSet `
            -Current @($Target.DisabledPlans) `
            -Desired $DisabledPlanIds)) {

            return "ReviewPlanDrift"
        }

        if ($SkuId -notin $EffectiveSkuIds) {
            return "Pending"
        }

        return "Compliant"
    }

    if ($IsMember) {
        return "Pending"
    }

    if ($SkuId -in $EffectiveSkuIds) {
        return "ReviewExistingSource"
    }

    if ($AvailableSeats -lt 1) {
        return "CapacityBlocked"
    }

    return "AddGroupMembership"
}

Export-ModuleMember -Function @(
    "Get-RoboLicenceCapacity",
    "Test-RoboPlanSet",
    "Get-RoboLicenceDecision"
)