#requires -Version 7.0
#requires -Modules Microsoft.Graph.Users

. (Join-Path $PSScriptRoot 'ExportCompressedJson.ps1')

function Export-EntraUser {
    [CmdletBinding()]
    param (
        [Parameter()]
        [string]$Path = '.\EntraUsers.json.gz'
    )

    Write-Information 'Status messages are partial progress information, not a continuous heartbeat. The export is still working; messages may pause during long API requests. Output is complete only when the export finishes.' -InformationAction Continue
    Write-Information "[$(Get-Date -Format HH:mm:ss)] Fetching users and group memberships" -InformationAction Continue
    $count = 0
    $users = @(
        Get-MgUser -All -Property Id, DisplayName, UserPrincipalName, UserType | ForEach-Object {
            $count++
            if ($count -eq 1 -or $count % 25 -eq 0) {
                Write-Information "[$(Get-Date -Format HH:mm:ss)] User $count : $($_.UserPrincipalName)" -InformationAction Continue
            }
            $groupIds = @(
                Get-MgUserMemberOf -UserId $_.Id -All |
                    Where-Object { $_.AdditionalProperties['@odata.type'] -eq '#microsoft.graph.group' } |
                    ForEach-Object Id
            )

            [PSCustomObject]@{
                Id                = $_.Id
                DisplayName       = $_.DisplayName
                UserPrincipalName = $_.UserPrincipalName
                UserType          = $_.UserType
                MemberOf          = $groupIds
            }
        }
    )

    ExportCompressedJson -Path $Path -Data ([ordered]@{
            Kind       = 'users'
            ExportedAt = (Get-Date).ToUniversalTime().ToString('o')
            Items      = $users
        })
    Write-Information "[$(Get-Date -Format HH:mm:ss)] Exported $count users to $Path" -InformationAction Continue
}