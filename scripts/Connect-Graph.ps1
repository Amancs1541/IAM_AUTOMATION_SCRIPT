[CmdletBinding()]
param(

    [ValidateSet("Delegated", "AppOnly")]
    [string]$Mode = "Delegated"
)

$ErrorActionPreference = "Stop"

$ProjectRoot = Split-Path $PSScriptRoot -Parent

$Config = Get-Content (
    Join-Path $ProjectRoot "config/GraphSettings.local.json"
) -Raw | ConvertFrom-Json

if (Get-MgContext) {
    Disconnect-MgGraph | Out-Null
}

switch ($Mode) {

    "Delegated" {

        Connect-MgGraph `
            -TenantId $Config.TenantId `
            -Scopes "User.Read.All",
                    "Group.Read.All",
                    "Organization.Read.All" `
            -ContextScope Process `
            -NoWelcome
    }

    "AppOnly" {

        Connect-MgGraph `
            -TenantId $Config.TenantId `
            -ClientId $Config.ClientId `
            -CertificateThumbprint $Config.CertificateThumbprint `
            -ContextScope Process `
            -NoWelcome
    }
}

$Context = Get-MgContext

if ($Context.TenantId -ne $Config.TenantId) {

    Disconnect-MgGraph | Out-Null

    throw "Connected to unexpected tenant"
}

if ($Context.AuthType -ne $Mode) {

    Disconnect-MgGraph | Out-Null

    throw "Unexpected authentication type"
}

if (
    $Mode -eq "AppOnly" -and
    $Context.ClientId -ne $Config.ClientId
) {
    Disconnect-MgGraph | Out-Null
    throw "Connected using unexpected application"
}

Write-Host "Connected to approved lab tenant"

Write-Host "Authentication mode: $($Context.AuthType)"