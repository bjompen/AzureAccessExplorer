#requires -Version 7.0
#requires -Modules Microsoft.Graph.Groups

. (Join-Path $PSScriptRoot 'ExportCompressedJson.ps1')

function Export-EntraGroup {
    [CmdletBinding()]
    param (
        [Parameter()]
        [string]$Path = '.\EntraGroups.json.gz'
    )

    Write-Information 'Status messages are partial progress information, not a continuous heartbeat. The export is still working; messages may pause during long API requests. Output is complete only when the export finishes.' -InformationAction Continue
    Write-Information "[$(Get-Date -Format HH:mm:ss)] Fetching groups, members and owners" -InformationAction Continue
    $count = 0
    $groups = @(
        Get-MgGroup -All -Property Id, DisplayName | ForEach-Object {
            $count++
            if ($count -eq 1 -or $count % 25 -eq 0) {
                Write-Information "[$(Get-Date -Format HH:mm:ss)] Group $count : $($_.DisplayName)" -InformationAction Continue
            }

            [PSCustomObject]@{
                Id          = $_.Id
                DisplayName = $_.DisplayName
                Members     = @(Get-MgGroupMember -GroupId $_.Id -All | ForEach-Object Id)
                Owners      = @(Get-MgGroupOwner -GroupId $_.Id -All | ForEach-Object Id)
            }
        }
    )

    ExportCompressedJson -Path $Path -Data ([ordered]@{
            Kind       = 'groups'
            ExportedAt = (Get-Date).ToUniversalTime().ToString('o')
            Items      = $groups
        })
    Write-Information "[$(Get-Date -Format HH:mm:ss)] Exported $count groups to $Path" -InformationAction Continue
}