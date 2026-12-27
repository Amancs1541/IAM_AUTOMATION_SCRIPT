New-Item -ItemType Directory `
    -Path ".\reports" -Force | Out-Null

$Skus |
    ForEach-Object {

        $Product = $_

        foreach ($Plan in $Product.ServicePlans) {

            [pscustomobject]@{
                SkuPartNumber = $Product.SkuPartNumber
                SkuId         = $Product.SkuId
                ServicePlan   = $Plan.ServicePlanName
                ServicePlanId = $Plan.ServicePlanId
                AppliesTo     = $Plan.AppliesTo
            }
        }
    } |
    Export-Csv ".\reports\ServicePlanInventory.csv" `
        -NoTypeInformation