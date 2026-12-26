$Path = "D:\AFTER BCA STUDY\Github-enabled\Identity LifeCycle Automation\DemoCompany-Automation\data\Employees.csv"

(Get-Content $Path) | ForEach-Object { $_.Trim('"') } | Set-Content $Path

$Employees = Import-Csv $Path

$Domain = "Cloverx123.onmicrosoft.com"

foreach ($Employee in $Employees) {

    $Username = (
        "$($Employee.FirstName).$($Employee.LastName)"
    ).ToLower()

    $UPN = "$Username@$Domain"

    Write-Host "Employee: $($Employee.EmployeeId)"
    Write-Host "Username: $UPN"
}