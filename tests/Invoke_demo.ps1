function Invoke-DemoChange {

    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [string]$EmployeeId
    )

    if ($PSCmdlet.ShouldProcess(
        $EmployeeId,
        "Simulate employee account update"
    )) {

        Write-Output "Simulated update for $EmployeeId"
    }
}