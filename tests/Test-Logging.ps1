Import-Module `
    "D:\AFTER BCA STUDY\Github-enabled\Identity LifeCycle Automation\DemoCompany-Automation\modules\RoboIdentity\RoboIdentity.psm1" -Force

$RunId = [guid]::NewGuid().ToString()

$LogPath = ".\logs\test-$RunId.jsonl"

Write-AuditLog `
    -LogPath $LogPath `
    -RunId $RunId `
    -EmployeeId "RB1001" `
    -Message "Employee validation completed"

Write-AuditLog `
    -LogPath $LogPath `
    -RunId $RunId `
    -EmployeeId "RB1008" `
    -Level "ERROR" `
    -Message "Unknown department"