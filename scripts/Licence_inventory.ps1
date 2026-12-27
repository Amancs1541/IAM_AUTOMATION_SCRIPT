$LicenceInventory = Get-MgSubscribedSku -All |
    ForEach-Object {

        $Enabled = [int]$_.PrepaidUnits.Enabled
        $Consumed = [int]$_.ConsumedUnits

        [pscustomobject]@{
            Product   = $_.SkuPartNumber
            SkuId     = $_.SkuId
            Status    = $_.CapabilityStatus
            Enabled   = $Enabled
            Consumed  = $Consumed

            Available = [math]::Max(
                0,
                $Enabled - $Consumed
            )

            Utilization = if ($Enabled -gt 0) {
                [math]::Round(
                    ($Consumed / $Enabled) * 100,
                    2
                )
            }
            else {
                0
            }
        }
    }

$LicenceInventory | Format-Table