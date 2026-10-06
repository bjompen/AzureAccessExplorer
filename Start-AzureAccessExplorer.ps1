#requires -Version 7.0
#requires -Modules Az.Accounts, Az.Resources, Microsoft.Graph.Authentication, Microsoft.Graph.Users, Microsoft.Graph.Groups

function Start-AzureAccessExplorer {
    [CmdletBinding(SupportsShouldProcess)]
    param (
        [Parameter()]
        [string]$OutputPath = '.\AccessExplorerReport'
    )

    $ErrorActionPreference = 'Stop'

    Write-Information @'
Required access:
Azure: Reader at the tenant root management group.
Microsoft Graph (delegated, admin consent): User.Read.All, Group.Read.All, GroupMember.Read.All.
Enterprise applications: Microsoft Azure PowerShell; Microsoft Graph Command Line Tools (also called Microsoft Graph PowerShell).
If using PIM, remember to activate the required roles before exporting.
'@ -InformationAction Continue

    # Pick an existing Azure connection or create a new one
    $contexts = @(Get-AzContext -ListAvailable | Sort-Object { $_.Account.Id }, { $_.Tenant.Id } -Unique)
    $context = $null

    if ($contexts.Count -eq 1) {
        $answer = Read-Host "Connected as '$($contexts[0].Account.Id)' in tenant '$($contexts[0].Tenant.Id)'. Is this the correct account? (Y/N)"
        if ($answer -match '^y') { $context = $contexts[0] }
    }
    elseif ($contexts.Count -gt 1) {
        $(for ($i = 0; $i -lt $contexts.Count; $i++) {
                [PSCustomObject]@{ Number = $i + 1; Account = $contexts[$i].Account.Id; Tenant = $contexts[$i].Tenant.Id }
            }) | Format-Table | Out-Host
        $choice = 0
        while ($choice -lt 1 -or $choice -gt $contexts.Count) {
            $choice = (Read-Host "Select account (1-$($contexts.Count))") -as [int]
        }
        $context = $contexts[$choice - 1]
    }

    if ($context) {
        $null = Set-AzContext -Context $context
    }
    else {
        $tenantId = Read-Host 'Enter tenant ID'
        $null = Connect-AzAccount -TenantId $tenantId
    }
    $tenantId = (Get-AzContext).Tenant.Id

    if ((Get-MgContext).TenantId -ne $tenantId) {
        Connect-MgGraph -TenantId $tenantId -Scopes 'User.Read.All', 'Group.Read.All', 'GroupMember.Read.All' -NoWelcome
    }

    if (-not $PSCmdlet.ShouldProcess($OutputPath, 'Export Azure access data and open report')) { return }

    # Run exports
    $exports = [ordered]@{
        'EntraUsers.json.gz'           = 'Export-EntraUser'
        'EntraGroups.json.gz'          = 'Export-EntraGroup'
        'AzureEstate.json.gz'          = 'Export-AzureEstate'
        'AzureRoleDefinitions.json.gz' = 'Export-AzureRoleDefinition'
    }
    $null = New-Item -Path $OutputPath -ItemType Directory -Force
    $OutputPath = (Resolve-Path $OutputPath).Path

    foreach ($file in $exports.Keys) {
        Write-Verbose "Exporting $file" -Verbose
        . (Join-Path $PSScriptRoot "functions\$($exports[$file]).ps1")
        $filePath = Join-Path $OutputPath $file
        Remove-Item -Path $filePath -Force -ErrorAction SilentlyContinue
        & $exports[$file] -Path $filePath
    }

    $tenantName = (Get-AzTenant -TenantId $tenantId).Name
    if (-not $tenantName) { $tenantName = $tenantId }
    . (Join-Path $PSScriptRoot 'Update-AzureAccessExplorerReport.ps1')
    $null = Update-AzureAccessExplorerReport -OutputPath $OutputPath -TenantName $tenantName -TenantId $tenantId
}

# Run when the script is executed, but not when it is dot-sourced
if ($MyInvocation.InvocationName -ne '.') { Start-AzureAccessExplorer }
