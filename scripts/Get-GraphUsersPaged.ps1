$Uri = 'https://graph.microsoft.com/v1.0/users?$top=25&$select=id,displayName,employeeId,department,accountEnabled,userPrincipalName'

$Users = [System.Collections.Generic.List[object]]::new()

$Page = 0

do {

    $Response = Invoke-MgGraphRequest `
        -Method GET `
        -Uri $Uri `
        -ErrorAction Stop

    $Page++

    foreach ($User in $Response.value) {

        $Users.Add($User)
    }

    Write-Host "Retrieved page $Page"

    $Uri = $Response.'@odata.nextLink'

} while ($Uri)

Write-Host "Total users: $($Users.Count)"

$Users