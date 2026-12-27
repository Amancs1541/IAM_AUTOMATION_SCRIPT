$ResourceGroupName     = "rg-roboidentity-lab"
$AutomationAccountName = "aa-roboidentity-planner"
$RuntimeVersion        = "7.2"

# Versions compatible with PowerShell 7.2
$PinnedModules = @(
    @{ Name = "Az.Accounts"; Version = "2.19.0" },
    @{ Name = "Az.Storage";  Version = "7.0.0"  },
    @{ Name = "Az.KeyVault"; Version = "6.0.0"  }
)

foreach ($Mod in $PinnedModules) {
    $ContentLink = "https://www.powershellgallery.com/api/v2/package/$($Mod.Name)/$($Mod.Version)"

    New-AzAutomationModule `
        -ResourceGroupName $ResourceGroupName `
        -AutomationAccountName $AutomationAccountName `
        -Name $Mod.Name `
        -ContentLinkUri $ContentLink `
        -RuntimeVersion $RuntimeVersion | Out-Null

    if ($Mod.Name -eq "Az.Accounts") {
        do {
            Start-Sleep -Seconds 15
            $State = (Get-AzAutomationModule `
                -ResourceGroupName $ResourceGroupName `
                -AutomationAccountName $AutomationAccountName `
                -Name $Mod.Name `
                -RuntimeVersion $RuntimeVersion).ProvisioningState
        } while ($State -in @("Creating", "ContentDownloaded", "ContentValidated", "RunningImportModuleRunbook", "Updating"))

        if ($State -ne "Succeeded") {
            throw "$($Mod.Name) failed: $State"
        }
    }
}