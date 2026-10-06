#requires -Version 7.0
#requires -Modules Az.Resources

. (Join-Path $PSScriptRoot 'ExportCompressedJson.ps1')

function Export-AzureRoleDefinition {
    [CmdletBinding()]
    param (
        [Parameter()]
        [string]$Path = '.\AzureRoleDefinitions.json.gz'
    )

    Write-Information 'Status messages are partial progress information, not a continuous heartbeat. The export is still working; messages may pause during long API requests. Output is complete only when the export finishes.' -InformationAction Continue

    $roles = @(
        Get-AzRoleDefinition | ForEach-Object {
            [PSCustomObject]@{
                Id               = $_.Id
                Name             = $_.Name
                IsCustom         = [bool]$_.IsCustom
                Description      = $_.Description
                Actions          = @($_.Permissions.Actions | Sort-Object -Unique)
                NotActions       = @($_.Permissions.NotActions | Sort-Object -Unique)
                DataActions      = @($_.Permissions.DataActions | Sort-Object -Unique)
                NotDataActions   = @($_.Permissions.NotDataActions | Sort-Object -Unique)
                AssignableScopes = @($_.AssignableScopes)
            }
        }
    )

    ExportCompressedJson -Path $Path -Data ([ordered]@{
            Kind       = 'roles'
            ExportedAt = (Get-Date).ToUniversalTime().ToString('o')
            Items      = $roles
        })
    Write-Information "[$(Get-Date -Format HH:mm:ss)] Exported $($roles.Count) role definitions to $Path" -InformationAction Continue
}