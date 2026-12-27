param(
    [Parameter(Mandatory)]
    [string]$ResourceGroupName,

    [Parameter(Mandatory)]
    [string]$AutomationAccountName,

    [string]$RuntimeVersion = "7.4"
)

$ErrorActionPreference = "Stop"

# Modules in dependency order (Authentication / Accounts first)
$Modules = @(
    "Microsoft.Graph.Authentication",
    "Microsoft.Graph.Users",
    "Microsoft.Graph.Users.Actions",
    "Microsoft.Graph.Groups",
    "Microsoft.Graph.Identity.DirectoryManagement",
    "Az.Accounts",
    "Az.Storage",
    "Az.KeyVault"
)

foreach ($ModuleName in $Modules) {
    $GalleryModule = Find-Module -Name $ModuleName -ErrorAction Stop
    $ContentLink = "https://www.powershellgallery.com/api/v2/package/$($GalleryModule.Name)/$($GalleryModule.Version)"

    Write-Host "Importing $ModuleName v$($GalleryModule.Version) (Runtime $RuntimeVersion)..."

    New-AzAutomationModule `
        -ResourceGroupName $ResourceGroupName `
        -AutomationAccountName $AutomationAccountName `
        -Name $ModuleName `
        -ContentLinkUri $ContentLink `
        -RuntimeVersion $RuntimeVersion | Out-Null

    # Wait for base modules so dependent modules resolve cleanly
    if ($ModuleName -in @("Microsoft.Graph.Authentication", "Az.Accounts")) {
        do {
            Start-Sleep -Seconds 15
            $State = (Get-AzAutomationModule `
                -ResourceGroupName $ResourceGroupName `
                -AutomationAccountName $AutomationAccountName `
                -Name $ModuleName `
                -RuntimeVersion $RuntimeVersion).ProvisioningState
            Write-Host "  $ModuleName state: $State"
        } while ($State -in @("Creating", "ContentDownloaded", "ContentValidated", "RunningImportModuleRunbook", "Updating"))

        if ($State -ne "Succeeded") {
            throw "Module $ModuleName failed with state: $State"
        }
    }
}

Write-Host "All modules queued/imported."