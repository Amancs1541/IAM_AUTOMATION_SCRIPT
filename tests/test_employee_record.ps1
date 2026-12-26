Import-Module `
    "D:\AFTER BCA STUDY\Github-enabled\Identity LifeCycle Automation\DemoCompany-Automation\modules\RoboIdentity\RoboIdentity.psm1" -Force




Get-DesiredGroups `
    -Employee $Employees `
    -DepartmentMapping $DepartmentMapping `
    -Settings $Settings