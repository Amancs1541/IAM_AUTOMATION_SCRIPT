$PlanName = Read-Host "Approved optional service plan name"

$PlanMatches = @(
    $Sku.ServicePlans |
        Where-Object ServicePlanName -eq $PlanName
)

if ($PlanMatches.Count -ne 1) {
    throw "Service plan missing or ambiguous"
}

$DisabledPlanId = $PlanMatches[0].ServicePlanId