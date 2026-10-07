#requires -Version 7.0
#requires -Modules Az.Resources

. (Join-Path $PSScriptRoot 'ExportCompressedJson.ps1')

function Export-AzureRoleDefinition {
    [CmdletBinding()]
    param (
        [Parameter()]
        [string]$Path = '.\AzureRoleDefinitions.json.gz',

        # Management group ID (not display name) to start from. Defaults to all management groups visible to the user.
        [Parameter()]
        [string]$ManagementGroupId
    )

    Write-Information 'Status messages are partial progress information, not a continuous heartbeat. The export is still working; messages may pause during long API requests. Output is complete only when the export finishes.' -InformationAction Continue

    $definitions = @{}
    foreach ($role in Get-AzRoleDefinition -ErrorAction Stop | Where-Object { -not $_.IsCustom }) {
        $definitions[$role.Id.ToString().ToLowerInvariant()] = $role
    }

    $context = Get-AzContext
    $scopes = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    if ($ManagementGroupId) {
        $pending = [System.Collections.Generic.Queue[string]]::new()
        $pending.Enqueue($ManagementGroupId)
        while ($pending.Count) {
            $managementGroup = Get-AzManagementGroup -GroupName $pending.Dequeue() -Expand -ErrorAction Stop
            $null = $scopes.Add($managementGroup.Id)
            foreach ($child in $managementGroup.Children) {
                if ($child.Type -match 'subscriptions$') { $null = $scopes.Add("/subscriptions/$($child.Name)") }
                elseif ($child.Type -match 'managementGroups$') { $pending.Enqueue($child.Name) }
            }
        }
    }
    else {
        foreach ($managementGroup in Get-AzManagementGroup -ErrorAction Stop) {
            $null = $scopes.Add($managementGroup.Id)
        }
        foreach ($subscription in Get-AzSubscription -TenantId $context.Tenant.Id -ErrorAction Stop) {
            $null = $scopes.Add("/subscriptions/$($subscription.Id)")
        }
    }

    $scopeCount = 0
    foreach ($scope in $scopes) {
        $scopeCount++
        Write-Information "[$(Get-Date -Format HH:mm:ss)] Fetching custom role definitions at $scope ($scopeCount / $($scopes.Count))" -InformationAction Continue
        foreach ($role in Get-AzRoleDefinition -Scope $scope -Custom -ErrorAction Stop) {
            $definitions[$role.Id.ToString().ToLowerInvariant()] = $role
        }
    }

    $roles = @(
        foreach ($role in $definitions.Values) {
            [PSCustomObject]@{
                Id               = $role.Id
                Name             = $role.Name
                IsCustom         = [bool]$role.IsCustom
                Description      = $role.Description
                Actions          = @($role.Permissions.Actions | Sort-Object -Unique)
                NotActions       = @($role.Permissions.NotActions | Sort-Object -Unique)
                DataActions      = @($role.Permissions.DataActions | Sort-Object -Unique)
                NotDataActions   = @($role.Permissions.NotDataActions | Sort-Object -Unique)
                AssignableScopes = @($role.AssignableScopes)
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