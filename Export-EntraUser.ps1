#requires -Modules Microsoft.Graph.Users

function Export-EntraUser {
    [CmdletBinding()]
    param (
        [Parameter()]
        [string]$Path = '.\EntraUsers.csv'
    )

    Write-Information 'Status messages are partial progress information, not a continuous heartbeat. The export is still working; messages may pause during long API requests. Output is complete only when the export finishes.' -InformationAction Continue
    Write-Information "[$(Get-Date -Format HH:mm:ss)] Fetching users and group memberships" -InformationAction Continue
    $count = 0
    Get-MgUser -All -Property Id, DisplayName, UserPrincipalName, UserType | ForEach-Object {
        $count++
        if ($count -eq 1 -or $count % 25 -eq 0) {
            Write-Information "[$(Get-Date -Format HH:mm:ss)] User $count : $($_.UserPrincipalName)" -InformationAction Continue
        }
        $groups = Get-MgUserMemberOf -UserId $_.Id -All |
            Where-Object { $_.AdditionalProperties['@odata.type'] -eq '#microsoft.graph.group' } |
            ForEach-Object { $_.AdditionalProperties['displayName'] }

        [PSCustomObject]@{
            DisplayName       = $_.DisplayName
            UserPrincipalName = $_.UserPrincipalName
            UserType          = $_.UserType
            ObjectId          = $_.Id
            GroupMemberships  = $groups -join ';'
        }
    } | Export-Csv -Path $Path -NoTypeInformation -Encoding utf8
    Write-Information "[$(Get-Date -Format HH:mm:ss)] Exported $count users to $Path" -InformationAction Continue
}
