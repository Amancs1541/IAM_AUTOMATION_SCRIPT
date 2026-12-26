$Path = "D:\AFTER BCA STUDY\Github-enabled\Identity LifeCycle Automation\DemoCompany-Automation\data\Employees.csv"

(Get-Content $Path) | ForEach-Object { $_.Trim('"') } | Set-Content $Path

$Employees = Import-Csv $Path
foreach ($Employee in $Employees) {

    $Department = $Employee.Department

    if ($DepartmentMapping.ContainsKey($Department)) {

        $GroupName = $DepartmentMapping[$Department].SecurityGroup

        Write-Host "$($Employee.EmployeeId) -> $GroupName"
    }
    else {
        Write-Warning "Unknown department: $Department"
    }
}