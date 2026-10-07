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

    $connectedAzureContext = $null
    $connectedGraph = $false
    try {
        if ($context) {
            $null = Set-AzContext -Context $context
        }
        else {
            $tenantId = Read-Host 'Enter tenant ID'
            $null = Connect-AzAccount -TenantId $tenantId
            $connectedAzureContext = Get-AzContext
        }
        $tenantId = (Get-AzContext).Tenant.Id

        if ((Get-MgContext).TenantId -ne $tenantId) {
            Connect-MgGraph -TenantId $tenantId -Scopes 'User.Read.All', 'Group.Read.All', 'GroupMember.Read.All' -NoWelcome
            $connectedGraph = $true
        }

        if (-not $PSCmdlet.ShouldProcess($OutputPath, 'Export Azure access data and open report')) { return }

        # Run exports
        $null = New-Item -Path $OutputPath -ItemType Directory -Force
        $OutputPath = (Resolve-Path $OutputPath).Path
        $paths = @{}
        foreach ($file in 'EntraUsers.json.gz', 'EntraGroups.json.gz', 'AzureEstate.json.gz', 'AzureRoleDefinitions.json.gz') {
            $paths[$file] = Join-Path $OutputPath $file
            Remove-Item -Path $paths[$file] -Force -ErrorAction SilentlyContinue
        }
        foreach ($function in 'Export-EntraDirectory', 'Export-AzureEstate', 'Export-AzureRoleDefinition') {
            . (Join-Path $PSScriptRoot "functions\$function.ps1")
        }

        Write-Verbose 'Exporting EntraUsers.json.gz and EntraGroups.json.gz' -Verbose
        Export-EntraDirectory -UserPath $paths['EntraUsers.json.gz'] -GroupPath $paths['EntraGroups.json.gz']
        Write-Verbose 'Exporting AzureEstate.json.gz' -Verbose
        Export-AzureEstate -Path $paths['AzureEstate.json.gz']
        Write-Verbose 'Exporting AzureRoleDefinitions.json.gz' -Verbose
        Export-AzureRoleDefinition -Path $paths['AzureRoleDefinitions.json.gz']

        $tenantName = (Get-AzTenant -TenantId $tenantId).Name
        if (-not $tenantName) { $tenantName = $tenantId }
        . (Join-Path $PSScriptRoot 'Update-AzureAccessExplorerReport.ps1')
        $null = Update-AzureAccessExplorerReport -OutputPath $OutputPath -TenantName $tenantName -TenantId $tenantId
    }
    finally {
        try {
            if ($connectedGraph) {
                $null = Disconnect-MgGraph
            }
        }
        finally {
            if ($connectedAzureContext) {
                $null = Disconnect-AzAccount -AzureContext $connectedAzureContext
            }
        }
    }
}

# Run when the script is executed, but not when it is dot-sourced
if ($MyInvocation.InvocationName -ne '.') { Start-AzureAccessExplorer }
