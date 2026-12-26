Import-Module `
    "D:\AFTER BCA STUDY\Github-enabled\Identity LifeCycle Automation\DemoCompany-Automation\modules\Roboidentity\RoboIdentity.psm1" -Force

Get-EmployeeUPN `
    -FirstName "Jörg" `
    -LastName "Müller" `
    -EmployeeId "RB1009" `
    -Domain "lab.example"