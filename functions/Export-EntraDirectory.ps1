#requires -Version 7.0
#requires -Modules Microsoft.Graph.Users, Microsoft.Graph.Groups

. (Join-Path $PSScriptRoot 'ExportCompressedJson.ps1')

function Export-EntraDirectory {
    [CmdletBinding()]
    param (
        [Parameter()]
        [string]$UserPath = '.\EntraUsers.json.gz',

        [Parameter()]
        [string]$GroupPath = '.\EntraGroups.json.gz'
    )

    Write-Information 'Status messages are partial progress information, not a continuous heartbeat. The export is still working; messages may pause during long API requests. Output is complete only when the export finishes.' -InformationAction Continue
    Write-Information "[$(Get-Date -Format HH:mm:ss)] Fetching users" -InformationAction Continue
    $memberOf = [System.Collections.Generic.Dictionary[string, System.Collections.Generic.List[string]]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $users = @(
        Get-MgUser -All -Property Id, DisplayName, UserPrincipalName, UserType | ForEach-Object {
            $groupIds = [System.Collections.Generic.List[string]]::new()
            $memberOf[$_.Id] = $groupIds
            [PSCustomObject]@{
                Id                = $_.Id
                DisplayName       = $_.DisplayName
                UserPrincipalName = $_.UserPrincipalName
                UserType          = $_.UserType
                MemberOf          = $groupIds
            }
        }
    )
    Write-Information "[$(Get-Date -Format HH:mm:ss)] Fetched $($users.Count) users" -InformationAction Continue

    Write-Information "[$(Get-Date -Format HH:mm:ss)] Fetching groups, members and owners" -InformationAction Continue
    $count = 0
    $groups = @(
        Get-MgGroup -All -Property Id, DisplayName | ForEach-Object {
            $count++
            if ($count -eq 1 -or $count % 25 -eq 0) {
                Write-Information "[$(Get-Date -Format HH:mm:ss)] Group $count : $($_.DisplayName)" -InformationAction Continue
            }

            $members = @(Get-MgGroupMember -GroupId $_.Id -All | ForEach-Object Id)
            foreach ($memberId in $members) {
                if ($memberOf.ContainsKey($memberId)) { $memberOf[$memberId].Add($_.Id) }
            }

            [PSCustomObject]@{
                Id          = $_.Id
                DisplayName = $_.DisplayName
                Members     = $members
                Owners      = @(Get-MgGroupOwner -GroupId $_.Id -All | ForEach-Object Id)
            }
        }
    )

    $exportedAt = (Get-Date).ToUniversalTime().ToString('o')
    ExportCompressedJson -Path $UserPath -Data ([ordered]@{
            Kind       = 'users'
            ExportedAt = $exportedAt
            Items      = $users
        })
    ExportCompressedJson -Path $GroupPath -Data ([ordered]@{
            Kind       = 'groups'
            ExportedAt = $exportedAt
            Items      = $groups
        })
    Write-Information "[$(Get-Date -Format HH:mm:ss)] Exported $($users.Count) users to $UserPath and $count groups to $GroupPath" -InformationAction Continue
}
