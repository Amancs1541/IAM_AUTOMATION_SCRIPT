BeforeAll {

    $ProjectRoot = Split-Path $PSScriptRoot -Parent

    Import-Module (
        Join-Path $ProjectRoot `
            "modules/RoboIdentity/RoboIdentity.psm1"
    ) -Force

    $Settings = @{
        AllowedStatuses       = @("Active", "Terminated")
        AllowedUsageLocations = @("DE")
        DefaultGroup          = "SG-ALL-Employees"
        LicenseGroup          = "SG-LIC-M365-BusinessPremium"
    }

    $Mapping = @{
        Engineering = @{
            SecurityGroup = "SG-DEPT-Engineering"
        }
        IT = @{
            SecurityGroup = "SG-DEPT-IT"
        }
    }

    $Employee = [pscustomobject]@{
        EmployeeId    = "RB1001"
        FirstName     = "Max"
        LastName      = "Mueller"
        Department    = "IT"
        JobTitle      = "System Administrator"
        UsageLocation = "DE"
        Status        = "Active"
    }
}

Describe "Employee validation" {

    It "Accepts a valid employee" {

        $Result = Test-EmployeeRecord `
            -Employee $Employee `
            -DepartmentMapping $Mapping `
            -Settings $Settings

        $Result.IsValid | Should -BeTrue
    }

    It "Rejects an unknown department" {

        $InvalidEmployee = $Employee.PSObject.Copy()
        $InvalidEmployee.Department = "Marketing"

        $Result = Test-EmployeeRecord `
            -Employee $InvalidEmployee `
            -DepartmentMapping $Mapping `
            -Settings $Settings

        $Result.IsValid | Should -BeFalse
    }
}

Describe "Username generation" {

    It "Generates a standard username" {

        Get-EmployeeUPN `
            -FirstName "Max" `
            -LastName "Mueller" `
            -EmployeeId "RB1001" `
            -Domain "lab.example" |
            Should -Be "max.mueller@lab.example"
    }

    It "Handles duplicate usernames" {

        Get-EmployeeUPN `
            -FirstName "Max" `
            -LastName "Mueller" `
            -EmployeeId "RB1001" `
            -Domain "lab.example" `
            -ExistingUPNs @("max.mueller@lab.example") |
            Should -Be "max.mueller.rb1001@lab.example"
    }

    It "Normalizes accented characters" {

        Get-EmployeeUPN `
            -FirstName "Jörg" `
            -LastName "Müller" `
            -EmployeeId "RB1001" `
            -Domain "lab.example" |
            Should -Be "jorg.muller@lab.example"
    }
}

Describe "Lifecycle decisions" {

    It "Identifies a new employee" {

        Get-LifecyclePlan `
            -Employee $Employee |
            Should -Be "Joiner"
    }

    It "Identifies a department change" {

        $CurrentUser = [pscustomobject]@{
            Department     = "Engineering"
            AccountEnabled = $true
        }

        Get-LifecyclePlan `
            -Employee $Employee `
            -CurrentUser $CurrentUser |
            Should -Be "Mover"
    }

    It "Does not automatically enable disabled accounts" {

        $CurrentUser = [pscustomobject]@{
            Department     = "IT"
            AccountEnabled = $false
        }

        Get-LifecyclePlan `
            -Employee $Employee `
            -CurrentUser $CurrentUser |
            Should -Be "Review"
    }

    It "Identifies a terminated employee" {

        $Leaver = $Employee.PSObject.Copy()
        $Leaver.Status = "Terminated"

        $CurrentUser = [pscustomobject]@{
            Department     = "IT"
            AccountEnabled = $true
        }

        Get-LifecyclePlan `
            -Employee $Leaver `
            -CurrentUser $CurrentUser |
            Should -Be "Leaver"
    }
}

Describe "Password generation" {

    It "Generates a password of the required length" {

        $Password = New-SecurePassword -Length 24

        $Password.Length | Should -Be 24
    }

    It "Includes the required character categories" {

        $Password = New-SecurePassword -Length 24

        ($Password -cmatch '[A-Z]') | Should -BeTrue
        ($Password -cmatch '[a-z]') | Should -BeTrue
        ($Password -match '\d') | Should -BeTrue
        ($Password -match '[^a-zA-Z0-9]') | Should -BeTrue
    }
}