[CmdletBinding(SupportsShouldProcess)]
param()


$ErrorActionPreference = "Stop"

$Root = Split-Path $PSScriptRoot -Parent

$Config = Get-Content (Join-Path $Root "config/GraphSettings.local.json") -Raw |
 ConvertFrom-Json
if ((Get-MgContext).TenantId -ne $Config.TenantId) {
 throw "Unexpected tenant"
}

$Definitions = @(
 "SG-DEPT-Engineering","SG-DEPT-IT","SG-DEPT-HR",
 "SG-DEPT-Finance","SG-DEPT-Sales","SG-DEPT-Operations",
 "SG-ALL-Employees","SG-APP-RoboticsLab","SG-APP-ERP",
 "SG-APP-HRSystem","SG-LIC-M365-BusinessPremium",
 "SG-ROLE-Managers","SG-EXT-Vendors"
)

foreach ($Name in $Definitions) {
 $Existing = @(Get-MgGroup -Filter "displayName eq '$Name'" -All)
 if ($Existing.Count -gt 1) {
 throw "Duplicate group name: $Name"
 }
 if ($Existing.Count -eq 1) {
 Write-Host "Exists: $Name"
 continue
 }
 if ($PSCmdlet.ShouldProcess($Name, "Create group")) {
 $Params = @{
 DisplayName = $Name
 Description = "RoboIdentity lab: $Name"
 MailEnabled = $false
 MailNickname = $Name.ToLower() -replace '[^a-z0-9]', ''
 SecurityEnabled = $true
 GroupTypes = @()
 }
 New-MgGroup @Params | Out-Null
 Write-Host "Created: $Name"
 }
}