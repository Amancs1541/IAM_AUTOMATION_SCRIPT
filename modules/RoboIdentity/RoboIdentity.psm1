
function Test-EmployeeRecord {

    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Employee,

        [Parameter(Mandatory)]
        [hashtable]$DepartmentMapping,

        [Parameter(Mandatory)]
        [hashtable]$Settings
    )

    $Errors = [System.Collections.Generic.List[string]]::new()

    $RequiredFields = @(
        "EmployeeId",
        "FirstName",
        "LastName",
        "Department",
        "JobTitle",
        "UsageLocation",
        "Status"
    )

    foreach ($Field in $RequiredFields) {

        if ([string]::IsNullOrWhiteSpace(
            [string]$Employee.$Field
        )) {
            $Errors.Add("Missing required field: $Field")
        }
    }

    if ($Employee.EmployeeId -notmatch '^RB\d{4}$') {
        $Errors.Add("Invalid Employee ID format")
    }

    if ($Employee.Department -and
        -not $DepartmentMapping.ContainsKey(
            $Employee.Department
        )) {

        $Errors.Add(
            "Unknown department: $($Employee.Department)"
        )
    }

    if ($Employee.Status -notin $Settings.AllowedStatuses) {
        $Errors.Add("Invalid employment status")
    }

    if ($Employee.UsageLocation -notin
        $Settings.AllowedUsageLocations) {

        $Errors.Add("Invalid usage location")
    }

    return [pscustomobject]@{
        EmployeeId = $Employee.EmployeeId
        IsValid    = ($Errors.Count -eq 0)
        Errors     = $Errors.ToArray()
    }
}

function Get-EmployeeUPN {

    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$FirstName,

        [Parameter(Mandatory)]
        [string]$LastName,

        [Parameter(Mandatory)]
        [string]$EmployeeId,

        [Parameter(Mandatory)]
        [string]$Domain,

        [string[]]$ExistingUPNs = @()
    )

    $Username = "$FirstName.$LastName".Trim().ToLowerInvariant()

    # Normalize accented characters
    $Username = $Username.Normalize(
        [System.Text.NormalizationForm]::FormD
    )

    $Username = $Username -replace '\p{Mn}', ''

    # Remove unsupported characters
    $Username = $Username -replace '[^a-z0-9.]', ''

    $Username = $Username -replace '\.{2,}', '.'

    $Username = $Username.Trim('.')

    if ([string]::IsNullOrWhiteSpace($Username)) {
        throw "Unable to generate a valid username"
    }

    if ($Username.Length -gt 64) {
        $Username = $Username.Substring(0, 64).TrimEnd('.')
    }

    $UPN = "$Username@$Domain"

    if ($UPN -in $ExistingUPNs) {

        $Suffix = ".$($EmployeeId.ToLowerInvariant())"
        $MaxBaseLength = 64 - $Suffix.Length

        if ($Username.Length -gt $MaxBaseLength) {
            $Username = $Username.Substring(
                0, $MaxBaseLength
            ).TrimEnd('.')
        }

        $UPN = "$Username$Suffix@$Domain"
    }

    if ($UPN -in $ExistingUPNs) {
        throw "Username collision requires manual review"
    }

    return $UPN
}

function New-SecurePassword {

    [CmdletBinding()]
    param(
        [ValidateRange(16, 64)]
        [int]$Length = 24
    )

    $CharacterSets = @(
        "ABCDEFGHIJKLMNOPQRSTUVWXYZ",
        "abcdefghijklmnopqrstuvwxyz",
        "0123456789",
        '!@#$%&*-_+=?'
    )

    $AllCharacters = $CharacterSets -join ''

    $Characters = [System.Collections.Generic.List[char]]::new()

    # Guarantee at least one character from each set
    foreach ($Set in $CharacterSets) {

        $Index = [System.Security.Cryptography.RandomNumberGenerator]::GetInt32(
            $Set.Length
        )

        $Characters.Add($Set[$Index])
    }

    while ($Characters.Count -lt $Length) {

        $Index = [System.Security.Cryptography.RandomNumberGenerator]::GetInt32(
            $AllCharacters.Length
        )

        $Characters.Add($AllCharacters[$Index])
    }

    # Cryptographically secure Fisher-Yates shuffle
    for ($i = $Characters.Count - 1; $i -gt 0; $i--) {

        $j = [System.Security.Cryptography.RandomNumberGenerator]::GetInt32(
            $i + 1
        )

        $Temp = $Characters[$i]
        $Characters[$i] = $Characters[$j]
        $Characters[$j] = $Temp
    }

    return (-join $Characters)
}

function Write-AuditLog {

    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$LogPath,

        [Parameter(Mandatory)]
        [string]$RunId,

        [Parameter(Mandatory)]
        [string]$Message,

        [ValidateSet("INFO", "WARNING", "ERROR")]
        [string]$Level = "INFO",

        [string]$EmployeeId = ""
    )

    $LogEntry = [ordered]@{
        Timestamp  = (Get-Date).ToUniversalTime().ToString("o")
        RunId      = $RunId
        Level      = $Level
        EmployeeId = $EmployeeId
        Message    = $Message
    }

    $Json = $LogEntry | ConvertTo-Json -Compress

    Add-Content `
        -LiteralPath $LogPath `
        -Value $Json `
        -Encoding utf8 `
        -ErrorAction Stop
}

function Get-LifecyclePlan {

    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Employee,

        [AllowNull()]
        [pscustomobject]$CurrentUser = $null
    )

    if ($Employee.Status -eq "Terminated") {

        if ($null -eq $CurrentUser) {
            return "Review"
        }

        return "Leaver"
    }

    if ($Employee.Status -ne "Active") {
        throw "Unsupported employment status"
    }

    if ($null -eq $CurrentUser) {
        return "Joiner"
    }

    if ([string]$CurrentUser.AccountEnabled -ne "True") {
        return "Review"
    }

    if ($Employee.Department -ne $CurrentUser.Department) {
        return "Mover"
    }

    return "NoChange"
}

function Get-DesiredGroups {

    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Employee,

        [Parameter(Mandatory)]
        [hashtable]$DepartmentMapping,

        [Parameter(Mandatory)]
        [hashtable]$Settings
    )

    if ($Employee.Status -ne "Active") {
        return
    }

    $DepartmentGroup = $DepartmentMapping[
        $Employee.Department
    ].SecurityGroup

    @(
        $Settings.DefaultGroup
        $DepartmentGroup
        $Settings.LicenseGroup
    )
}

function Get-DesiredGroups {

    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Employee,

        [Parameter(Mandatory)]
        [hashtable]$DepartmentMapping,

        [Parameter(Mandatory)]
        [hashtable]$Settings
    )

    if ($Employee.Status -ne "Active") {
        return
    }

    $DepartmentGroup = $DepartmentMapping[
        $Employee.Department
    ].SecurityGroup

    @(
        $Settings.DefaultGroup
        $DepartmentGroup
        $Settings.LicenseGroup
    )
}

Export-ModuleMember -Function @(
    "Test-EmployeeRecord",
    "Get-EmployeeUPN",
    "New-SecurePassword",
    "Write-AuditLog",
    "Get-LifecyclePlan",
    "Get-DesiredGroups"
)
