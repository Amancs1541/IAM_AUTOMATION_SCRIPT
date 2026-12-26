$Domain = $Config.TenantDomain

$UPN = "graph.labuser@$Domain"

$Existing = @(
    Get-MgUser -Filter "userPrincipalName eq '$UPN'"
)

if ($Existing.Count -gt 0) {
    throw "Test account already exists. Review before continuing."
}

$Password = New-SecurePassword -Length 24

$UserParams = @{
    AccountEnabled    = $false
    DisplayName       = "Graph LabUser"
    GivenName         = "Graph"
    Surname           = "LabUser"
    MailNickname      = "graph.labuser"
    UserPrincipalName = $UPN
    EmployeeId        = "RB9001"
    Department        = "Engineering"
    JobTitle          = "Test Engineer"
    UsageLocation     = "DE"

    PasswordProfile = @{
        Password = $Password
        ForceChangePasswordNextSignIn = $true
    }
}

try {

    $LabUser = New-MgUser @UserParams -ErrorAction Stop

    $LabUserId = $LabUser.Id

    Write-Host "Created disabled lab account: $LabUserId"

}
finally {

    $UserParams.Remove("PasswordProfile")
    Remove-Variable Password -ErrorAction SilentlyContinue
}