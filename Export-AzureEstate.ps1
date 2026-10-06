#requires -Version 7.0
#requires -Modules Az.Accounts, Az.Resources

function Export-AzureEstate {
    [CmdletBinding()]
    param (
        [Parameter()]
        [string]$Path = '.\AzureEstate.csv'
    )

    Write-Information 'Status messages are partial progress information, not a continuous heartbeat. The export is still working; messages may pause during long API requests. Output is complete only when the export finishes.' -InformationAction Continue

    # PIM requires Entra ID P2 or Governance licenses; without them PIM details are left empty.
    $pim = @{ Available = $true }
    $rolesByScope = @{}
    $eligibleByScope = @{}
    $scheduleByAssignment = @{}
    $items = @{}

    function GetPimData {
        param ([string]$Command, [string]$Scope, [switch]$AtScope)
        if (-not $pim.Available) { return }
        try {
            $parameters = @{ Scope = $Scope; ErrorAction = 'Stop' }
            if ($AtScope) { $parameters.Filter = 'atScope()' }
            & $Command @parameters
        }
        catch {
            if ($_.Exception.Message -notmatch 'AadPremiumLicenseRequired|P2|Governance') { throw }
            Write-Warning 'PIM is not available in this tenant (requires Entra ID P2 or Governance license). PIM details will be empty.'
            $pim.Available = $false
        }
    }

    function IndexAssignments {
        param ($Assignments, [hashtable]$Index)
        foreach ($assignment in $Assignments) {
            $key = $assignment.Scope.TrimEnd('/')
            if (-not $Index.ContainsKey($key)) { $Index[$key] = @{} }
            $Index[$key][$assignment.RoleAssignmentId ?? $assignment.Id] = $assignment
        }
    }

    function GetScopeData {
        param ([string]$Scope, [switch]$AtScope)
        Write-Information "[$(Get-Date -Format HH:mm:ss)] Fetching RBAC assignments: $Scope" -InformationAction Continue
        IndexAssignments -Assignments @(Get-AzRoleAssignment -Scope $Scope -ErrorAction Stop) -Index $rolesByScope
        if (-not $pim.Available) { return }
        Write-Information "[$(Get-Date -Format HH:mm:ss)] Fetching PIM active schedules: $Scope" -InformationAction Continue
        $activeSchedules = GetPimData -Command 'Get-AzRoleAssignmentScheduleInstance' -Scope $Scope -AtScope:$AtScope
        foreach ($schedule in $activeSchedules) {
            if ($schedule.OriginRoleAssignmentId) {
                $assignmentId = ($schedule.OriginRoleAssignmentId.TrimEnd('/') -split '/')[-1]
                $scheduleByAssignment[$assignmentId] = $schedule
            }
        }
        if ($pim.Available) {
            Write-Information "[$(Get-Date -Format HH:mm:ss)] Fetching PIM eligible schedules: $Scope" -InformationAction Continue
            IndexAssignments -Assignments @(GetPimData -Command 'Get-AzRoleEligibilityScheduleInstance' -Scope $Scope -AtScope:$AtScope) -Index $eligibleByScope
        }
    }

    # Resolve inheritance using actual ParentId links, including management-group ancestors.
    function GetRoleAssignmentList {
        param ([string]$Scope)
        $ancestors = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $null = $ancestors.Add('')
        $current = $Scope.TrimEnd('/')
        while ($current -and $ancestors.Add($current)) {
            $current = if ($items.ContainsKey($current)) { $items[$current].ParentId.TrimEnd('/') } else { '' }
        }
        # Child resources can inherit from a resource scope as well as from their resource group.
        $current = $Scope.TrimEnd('/')
        while ($current.Contains('/')) {
            $current = $current.Substring(0, $current.LastIndexOf('/'))
            $null = $ancestors.Add($current)
        }
        $assignments = @(
            foreach ($ancestor in $ancestors) {
                if (-not $rolesByScope.ContainsKey($ancestor)) { continue }
                $rolesByScope[$ancestor].Values |
                ForEach-Object {
                    $schedule = $scheduleByAssignment[$_.RoleAssignmentName]
                    [PSCustomObject]@{
                        ObjectId   = $_.ObjectId
                        ObjectType = $_.ObjectType
                        Role       = $_.RoleDefinitionName
                        Scope      = $_.Scope
                        State      = if ($pim.Available) { 'Active' } else { $null }
                        EndTime    = if ($pim.Available -and $schedule.EndDateTime) { ([datetime]$schedule.EndDateTime).ToUniversalTime().ToString('o') } else { $null }
                        Condition  = $_.Condition
                    }
                }
            }

            if ($pim.Available) {
                foreach ($ancestor in $ancestors) {
                    if (-not $eligibleByScope.ContainsKey($ancestor)) { continue }
                    $eligibleByScope[$ancestor].Values |
                        ForEach-Object {
                            [PSCustomObject]@{
                                ObjectId   = $_.PrincipalId
                                ObjectType = $_.PrincipalType
                                Role       = $_.RoleDefinitionDisplayName
                                Scope      = $_.Scope
                                State      = 'Eligible'
                                EndTime    = if ($_.EndDateTime) { ([datetime]$_.EndDateTime).ToUniversalTime().ToString('o') } else { $null }
                                Condition  = $_.Condition
                            }
                        }
                    }
            }
        )

        ConvertTo-Json -InputObject $assignments -Depth 3 -Compress
    }

    function NewEstateItem {
        param ($Name, $Type, $Id, $Parent, $ParentId)
        $items[$Id.TrimEnd('/')] = [PSCustomObject]@{
            Name            = $Name
            Type            = $Type
            Id              = $Id
            Parent          = $Parent
            ParentId        = [string]$ParentId
            RoleAssignments = $null
        }
    }

    $originalContext = Get-AzContext
    $subscriptionParent = @{}

    try {
        Write-Information "[$(Get-Date -Format HH:mm:ss)] Discovering management groups" -InformationAction Continue
        foreach ($mg in Get-AzManagementGroup) {
            $mgDetail = Get-AzManagementGroup -GroupName $mg.Name -Expand
            $mgDetail.Children | Where-Object Type -match 'subscriptions$' | ForEach-Object {
                $subscriptionParent[$_.Name] = $mgDetail
            }
            NewEstateItem -Name $mgDetail.DisplayName -Type 'ManagementGroup' -Id $mgDetail.Id -Parent $mgDetail.ParentDisplayName -ParentId $mgDetail.ParentId
            GetScopeData -Scope $mgDetail.Id -AtScope
        }

        foreach ($sub in Get-AzSubscription -TenantId $originalContext.Tenant.Id) {
            $subId = "/subscriptions/$($sub.Id)"
            $parentMg = $subscriptionParent[$sub.Id]
            NewEstateItem -Name $sub.Name -Type 'Subscription' -Id $subId -Parent $parentMg.DisplayName -ParentId $parentMg.Id

            $null = Set-AzContext -SubscriptionObject $sub
            GetScopeData -Scope $subId
            Write-Information "[$(Get-Date -Format HH:mm:ss)] Discovering resource groups and resources: $($sub.Name)" -InformationAction Continue
            $resourcesByGroup = @{}
            foreach ($resource in Get-AzResource -ErrorAction Stop) {
                if (-not $resourcesByGroup.ContainsKey($resource.ResourceGroupName)) {
                    $resourcesByGroup[$resource.ResourceGroupName] = [System.Collections.Generic.List[object]]::new()
                }
                $resourcesByGroup[$resource.ResourceGroupName].Add($resource)
            }
            foreach ($rg in Get-AzResourceGroup) {
                NewEstateItem -Name $rg.ResourceGroupName -Type 'ResourceGroup' -Id $rg.ResourceId -Parent $sub.Name -ParentId $subId

                foreach ($resource in $resourcesByGroup[$rg.ResourceGroupName]) {
                    NewEstateItem -Name $resource.Name -Type $resource.ResourceType -Id $resource.ResourceId -Parent $rg.ResourceGroupName                     -ParentId $rg.ResourceId                }
                Write-Information "[$(Get-Date -Format HH:mm:ss)] Completed subscription $($sub.Name); $($items.Count) estate items collected" -InformationAction Continue
            }
        }
    }
    finally {
        $null = Set-AzContext -Context $originalContext
    }

    $count = 0
    $items.Values | ForEach-Object {
        $_.RoleAssignments = GetRoleAssignmentList -Scope $_.Id
        $count++
        if ($count -eq 1 -or $count % 100 -eq 0) {
            Write-Information "[$(Get-Date -Format HH:mm:ss)] Building access rows: $count / $($items.Count)" -InformationAction Continue
        }
        $_
    } | Export-Csv -Path $Path -NoTypeInformation -Encoding utf8
    Write-Information "[$(Get-Date -Format HH:mm:ss)] Exported $count estate items to $Path" -InformationAction Continue
}
