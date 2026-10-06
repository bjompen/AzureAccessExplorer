#requires -Modules Microsoft.Graph.Groups

function Export-EntraGroup {
    [CmdletBinding()]
    param (
        [Parameter()]
        [string]$Path = '.\EntraGroups.csv'
    )

    Write-Information 'Status messages are partial progress information, not a continuous heartbeat. The export is still working; messages may pause during long API requests. Output is complete only when the export finishes.' -InformationAction Continue
    Write-Information "[$(Get-Date -Format HH:mm:ss)] Fetching groups, members and owners" -InformationAction Continue
    $count = 0
    Get-MgGroup -All -Property Id, DisplayName | ForEach-Object {
        $count++
        if ($count -eq 1 -or $count % 25 -eq 0) {
            Write-Information "[$(Get-Date -Format HH:mm:ss)] Group $count : $($_.DisplayName)" -InformationAction Continue
        }
        $members = Get-MgGroupMember -GroupId $_.Id -All |
            ForEach-Object { '{0} ({1})' -f $_.AdditionalProperties['displayName'], $_.Id }
        $owners = Get-MgGroupOwner -GroupId $_.Id -All |
            ForEach-Object { '{0} ({1})' -f $_.AdditionalProperties['displayName'], $_.Id }

        [PSCustomObject]@{
            GroupName = $_.DisplayName
            ObjectId  = $_.Id
            Members   = $members -join ';'
            Owners    = $owners -join ';'
        }
    } | Export-Csv -Path $Path -NoTypeInformation -Encoding utf8
    Write-Information "[$(Get-Date -Format HH:mm:ss)] Exported $count groups to $Path" -InformationAction Continue
}
