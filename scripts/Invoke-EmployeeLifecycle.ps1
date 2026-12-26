[CmdletBinding()]
param(

    [ValidateSet("CSV", "Graph")]
    [string]$DirectorySource = "CSV"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# -----------------------------------------
# 1. Initialize environment
# -----------------------------------------

$ProjectRoot = Split-Path $PSScriptRoot -Parent

$RunId = [guid]::NewGuid().ToString()

$LogDirectory = Join-Path $ProjectRoot "logs"
$ReportDirectory = Join-Path $ProjectRoot "reports"

New-Item -ItemType Directory `
    -Path $LogDirectory, $ReportDirectory `
    -Force | Out-Null

$LogPath = Join-Path `
    $LogDirectory "Lifecycle-$RunId.jsonl"

$ReportPath = Join-Path `
    $ReportDirectory "LifecyclePlan-$RunId.csv"

Import-Module (
    Join-Path $ProjectRoot `
        "modules/RoboIdentity/RoboIdentity.psm1"
) -Force

Write-AuditLog `
    -LogPath $LogPath `
    -RunId $RunId `
    -Message "Lifecycle planning started"

# -----------------------------------------
# 2. Import employee data and configuration
# -----------------------------------------

try {

    $Employees = @(
        Import-Csv (
            Join-Path $ProjectRoot "data/Employees.csv"
        )
    )

    if ($DirectorySource -eq "Graph") {

        $AllDirectoryUsers = @(
            Get-RoboDirectoryUsers
        )

        $Directory = @(
            $AllDirectoryUsers |
                Where-Object {
                    $_.EmployeeId -match '^RB\d{4}$'
                }
        )

        Write-AuditLog `
            -LogPath $LogPath `
            -RunId $RunId `
            -Message "Live Graph directory retrieved"

    }
    else {

        $Directory = @(
            Import-Csv (
                Join-Path $ProjectRoot "data/CurrentDirectory.csv"
            )
        )

        $AllDirectoryUsers = $Directory
    }

    $Settings = Get-Content (
        Join-Path $ProjectRoot "config/Settings.json"
    ) -Raw | ConvertFrom-Json -AsHashtable

    $DepartmentMapping = Get-Content (
        Join-Path $ProjectRoot `
            "config/DepartmentMapping.json"
    ) -Raw | ConvertFrom-Json -AsHashtable

    if ($Employees.Count -eq 0) {
        throw "HR employee file is empty"
    }

}
catch {

    Write-AuditLog `
        -LogPath $LogPath `
        -RunId $RunId `
        -Level "ERROR" `
        -Message "Unable to initialize lifecycle engine"

    throw
}

# -----------------------------------------
# 3. Validate input uniqueness
# -----------------------------------------

$DuplicateHR = @(
    $Employees |
        Group-Object EmployeeId |
        Where-Object Count -gt 1
)

$DuplicateDirectory = @(
    $Directory |
        Group-Object EmployeeId |
        Where-Object Count -gt 1
)

if ($DuplicateHR.Count -gt 0 -or
    $DuplicateDirectory.Count -gt 0) {

    Write-AuditLog `
        -LogPath $LogPath `
        -RunId $RunId `
        -Level "ERROR" `
        -Message "Duplicate employee identifiers detected"

    throw "Duplicate employee identifiers require review"
}

# -----------------------------------------
# 4. Build efficient directory lookup
# -----------------------------------------

$DirectoryIndex = @{}
$CurrentUser = $null
foreach ($User in $Directory) {

    if ([string]::IsNullOrWhiteSpace($User.EmployeeId)) {
        throw "Directory record is missing EmployeeId"
    }

    $DirectoryIndex[$User.EmployeeId] = $User
}

$ExistingUPNs = @(
    $AllDirectoryUsers |
        Select-Object -ExpandProperty UserPrincipalName
)

$Results = [System.Collections.Generic.List[object]]::new()

# -----------------------------------------
# 5. Process each employee
# -----------------------------------------

foreach ($Employee in $Employees) {

    try {

        $Validation = Test-EmployeeRecord `
            -Employee $Employee `
            -DepartmentMapping $DepartmentMapping `
            -Settings $Settings

        if (-not $Validation.IsValid) {

            $ErrorMessage = $Validation.Errors -join "; "

            Write-AuditLog `
                -LogPath $LogPath `
                -RunId $RunId `
                -EmployeeId $Employee.EmployeeId `
                -Level "WARNING" `
                -Message $ErrorMessage

            $Results.Add([pscustomobject]@{
                EmployeeId = $Employee.EmployeeId
                UPN        = ""
                Department = $Employee.Department
                Action     = "Reject"
                Groups     = ""
                Result     = "ValidationFailed"
                Message    = $ErrorMessage
            })

            continue
        }

        # Retrieve current directory record

        $CurrentUser = $DirectoryIndex[
            $Employee.EmployeeId
        ]

        # Determine lifecycle action

        $Action = Get-LifecyclePlan `
            -Employee $Employee `
            -CurrentUser $CurrentUser

        if (
            $DirectorySource -eq "Graph" -and
            $null -ne $CurrentUser
        ) {

            if (
                $CurrentUser.UserType -ne "Member" -or
                $CurrentUser.IsSynced -eq $true
            ) {
                $Action = "Review"
            }
        }

        # Preserve existing UPN

        $UPN = ""

        if ($null -ne $CurrentUser) {

            $UPN = $CurrentUser.UserPrincipalName

        }
        elseif ($Action -eq "Joiner") {

            $UPN = Get-EmployeeUPN `
                -FirstName $Employee.FirstName `
                -LastName $Employee.LastName `
                -EmployeeId $Employee.EmployeeId `
                -Domain $Settings.TenantDomain `
                -ExistingUPNs $ExistingUPNs

            $ExistingUPNs += $UPN
        }

        # Calculate desired managed groups

        $Groups = @()

        if ($Action -in @("Joiner", "Mover", "NoChange")) {

            $Groups = @(
                Get-DesiredGroups `
                    -Employee $Employee `
                    -DepartmentMapping $DepartmentMapping `
                    -Settings $Settings
            )
        }

        # Record proposed action

        $Results.Add([pscustomobject]@{
            EmployeeId = $Employee.EmployeeId
            UPN        = $UPN
            Department = $Employee.Department
            Action     = $Action
            Groups     = ($Groups -join ";")
            Result     = "Planned"
            Message    = "No directory changes performed"
        })

        Write-AuditLog `
            -LogPath $LogPath `
            -RunId $RunId `
            -EmployeeId $Employee.EmployeeId `
            -Message "Lifecycle action planned: $Action"

    }
    catch {

        Write-AuditLog `
            -LogPath $LogPath `
            -RunId $RunId `
            -EmployeeId $Employee.EmployeeId `
            -Level "ERROR" `
            -Message "Employee planning failed"

        $Results.Add([pscustomobject]@{
            EmployeeId = $Employee.EmployeeId
            UPN        = ""
            Department = $Employee.Department
            Action     = "Error"
            Groups     = ""
            Result     = "Failed"
            Message    = "Manual investigation required"
        })
    }
}

# -----------------------------------------
# 6. Export lifecycle report
# -----------------------------------------

$Results |
    Export-Csv `
        -LiteralPath $ReportPath `
        -NoTypeInformation `
        -Encoding utf8

Write-AuditLog `
    -LogPath $LogPath `
    -RunId $RunId `
    -Message "Lifecycle planning completed"

# -----------------------------------------
# 7. Display execution summary
# -----------------------------------------

Write-Host "`nRoboIdentity Lifecycle Summary"

Write-Host "Run ID: $RunId"

$Results |
    Group-Object Action |
    Select-Object Name, Count |
    Format-Table

Write-Host "Report: $ReportPath"

Write-Host "Audit log: $LogPath"

Write-Host "Planning only. No directory changes performed."