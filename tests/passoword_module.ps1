Import-Module `
    "D:\AFTER BCA STUDY\Github-enabled\Identity LifeCycle Automation\DemoCompany-Automation\modules\RoboIdentity\RoboIdentity.psm1" -Force

$Password = New-SecurePassword -Length 24

[pscustomobject]@{
    Length       = $Password.Length
    HasUppercase = $Password -cmatch '[A-Z]'
    HasLowercase = $Password -cmatch '[a-z]'
    HasNumber    = $Password -match '\d'
    HasSymbol    = $Password -match '[^a-zA-Z0-9]'
}

Remove-Variable Password