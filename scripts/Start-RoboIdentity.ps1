[CmdletBinding()]
param(

    [ValidateSet("Delegated", "AppOnly")]
    [string]$AuthenticationMode = "Delegated"
)

$ErrorActionPreference = "Stop"

try {

    & "$PSScriptRoot\Connect-Graph.ps1" `
        -Mode $AuthenticationMode

    & "$PSScriptRoot\Invoke-EmployeeLifecycle.ps1" `
        -DirectorySource Graph

}
finally {

    if (Get-MgContext) {

        Disconnect-MgGraph | Out-Null
    }
}