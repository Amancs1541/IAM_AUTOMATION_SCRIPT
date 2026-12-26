$Departments = @(
    "Engineering",
    "IT",
    "HR",
    "Finance",
    "Sales",
    "Operations"
)

foreach ($Department in $Departments) {

    $GroupName = "SG-DEPT-$Department"

    $ExistingGroups = @(
        Get-MgGroup -Filter "displayName eq '$GroupName'" -All
    )

    if ($ExistingGroups.Count -gt 1) {
        Write-Warning "Duplicate groups found: $GroupName"
        continue
    }

    if ($ExistingGroups.Count -eq 1) {
        Write-Host "$GroupName already exists" `
            -ForegroundColor Yellow
        continue
    }

    $GroupParams = @{
        DisplayName     = $GroupName
        Description     = "$Department department access"
        MailEnabled     = $false
        MailNickname    = "dept$Department"
        SecurityEnabled = $true
        GroupTypes      = @()
    }

    try {
        $Group = New-MgGroup @GroupParams -ErrorAction Stop

        Write-Host "Created: $($Group.DisplayName)" `
            -ForegroundColor Green
    }
    catch {
        Write-Warning "Failed to create $GroupName : $_"
    }
}