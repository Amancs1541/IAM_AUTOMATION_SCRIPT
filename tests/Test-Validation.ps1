Import-Module `
    "D:\AFTER BCA STUDY\Github-enabled\Identity LifeCycle Automation\DemoCompany-Automation\modules\RoboIdentity\RoboIdentity.psm1" `
    -Force
$Path = "D:\AFTER BCA STUDY\Github-enabled\Identity LifeCycle Automation\DemoCompany-Automation\data\Employees.csv"

(Get-Content $Path) | ForEach-Object { $_.Trim('"') } | Set-Content $Path

$Employees = Import-Csv $Path

$DepartmentMapping = Get-Content `
    "D:\AFTER BCA STUDY\Github-enabled\Identity LifeCycle Automation\DemoCompany-Automation\config\DepartmentMapping.json" -Raw |
    ConvertFrom-Json -AsHashtable

$Settings = Get-Content `
    "D:\AFTER BCA STUDY\Github-enabled\Identity LifeCycle Automation\DemoCompany-Automation\config\Settings.json" -Raw |
    ConvertFrom-Json -AsHashtable

foreach ($Employee in $Employees) {

    Test-EmployeeRecord `
        -Employee $Employee `
        -DepartmentMapping $DepartmentMapping `
        -Settings $Settings
}