#requires -Modules Az.Resources

function Export-AzureRoleDefinition {
    [CmdletBinding()]
    param (
        [Parameter()]
        [string]$Path = '.\AzureRoleDefinitions.csv'
    )

    Write-Information 'Status messages are partial progress information, not a continuous heartbeat. The export is still working; messages may pause during long API requests. Output is complete only when the export finishes.' -InformationAction Continue

    Get-AzRoleDefinition | ForEach-Object {
        [PSCustomObject]@{
            Name             = $_.Name
            Id               = $_.Id
            IsCustom         = $_.IsCustom
            Description      = $_.Description
            Actions          = ($_.Permissions.Actions | Sort-Object -Unique) -join ';'
            NotActions       = ($_.Permissions.NotActions | Sort-Object -Unique) -join ';'
            DataActions      = ($_.Permissions.DataActions | Sort-Object -Unique) -join ';'
            NotDataActions   = ($_.Permissions.NotDataActions | Sort-Object -Unique) -join ';'
            AssignableScopes = $_.AssignableScopes -join ';'
        }
    } | Export-Csv -Path $Path -NoTypeInformation -Encoding utf8
}
