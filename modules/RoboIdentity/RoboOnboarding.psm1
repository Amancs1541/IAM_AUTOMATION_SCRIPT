function Test-JoinerRecord {

    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Employee,

        [Parameter(Mandatory)]
        [hashtable]$DepartmentMapping,

        [Parameter(Mandatory)]
        [hashtable]$Settings,

        [datetime]$Today = (Get-Date).Date,

        [ValidateRange(0, 90)]
        [int]$LeadDays = 30
    )

    $Errors = [System.Collections.Generic.List[string]]::new()

    $Base = Test-EmployeeRecord `
        -Employee $Employee `
        -DepartmentMapping $DepartmentMapping `
        -Settings $Settings

    foreach ($ErrorMessage in $Base.Errors) {
        $Errors.Add($ErrorMessage)
    }

    if ($Employee.Status -ne "Active") {
        $Errors.Add("Employee is not active")
    }

    if ($Employee.ApprovalStatus -ne "Approved") {
        $Errors.Add("Onboarding request is not approved")
    }

    if ($Employee.TicketId -notmatch '^HR-\d{4}-\d{3,}$') {
        $Errors.Add("Invalid HR ticket reference")
    }

    if ($Employee.ManagerEmployeeId -notmatch '^RB\d{4}$') {
        $Errors.Add("Invalid manager employee ID")
    }

    if ($Employee.ManagerEmployeeId -eq $Employee.EmployeeId) {
        $Errors.Add("Employee cannot be their own manager")
    }

    $StartDate = [datetime]::MinValue

    $ValidDate = [datetime]::TryParseExact(
        [string]$Employee.StartDate,
        "yyyy-MM-dd",
        [System.Globalization.CultureInfo]::InvariantCulture,
        [System.Globalization.DateTimeStyles]::None,
        [ref]$StartDate
    )

    if (-not $ValidDate) {
        $Errors.Add("Invalid start date; use yyyy-MM-dd")
    }
    elseif ($StartDate.Date -gt $Today.Date.AddDays($LeadDays)) {
        $Errors.Add("Start date outside preboarding window")
    }

    [pscustomobject]@{
        EmployeeId  = $Employee.EmployeeId
        IsValid     = ($Errors.Count -eq 0)
        Errors      = $Errors.ToArray()
        StartDate   = $StartDate
        CanActivate = (
            $Errors.Count -eq 0 -and
            $StartDate.Date -le $Today.Date
        )
    }
}

Export-ModuleMember -Function Test-JoinerRecord