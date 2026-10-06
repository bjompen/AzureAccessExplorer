#requires -Version 7.0
#requires -Modules Az.Accounts, Az.Resources

. (Join-Path $PSScriptRoot 'ExportCompressedJson.ps1')

function Export-AzureEstate {
    [CmdletBinding()]
    param (
        [Parameter()]
        [string]$Path = '.\AzureEstate.json.gz'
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

    function NewEstateItem {
        param ($Name, $Type, $Id, $ParentId)
        $items[$Id.TrimEnd('/')] = [PSCustomObject]@{
            Id       = $Id
            Name     = $Name
            Type     = $Type
            ParentId = [string]$ParentId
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
            NewEstateItem -Name $mgDetail.DisplayName -Type 'ManagementGroup' -Id $mgDetail.Id -ParentId $mgDetail.ParentId
            GetScopeData -Scope $mgDetail.Id -AtScope
        }

        foreach ($sub in Get-AzSubscription -TenantId $originalContext.Tenant.Id) {
            $subId = "/subscriptions/$($sub.Id)"
            $parentMg = $subscriptionParent[$sub.Id]
            NewEstateItem -Name $sub.Name -Type 'Subscription' -Id $subId -ParentId $parentMg.Id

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
                NewEstateItem -Name $rg.ResourceGroupName -Type 'ResourceGroup' -Id $rg.ResourceId -ParentId $subId

                foreach ($resource in $resourcesByGroup[$rg.ResourceGroupName]) {
                    NewEstateItem -Name $resource.Name -Type $resource.ResourceType -Id $resource.ResourceId -ParentId $rg.ResourceId
                }
            }
            Write-Information "[$(Get-Date -Format HH:mm:ss)] Completed subscription $($sub.Name); $($items.Count) estate items collected" -InformationAction Continue
        }
    }
    finally {
        $null = Set-AzContext -Context $originalContext
    }

    # Assignments are stored once at their own scope; the viewer computes inheritance.
    $assignments = @(
        foreach ($assignment in $rolesByScope.Values.ForEach({ $_.Values })) {
            $schedule = $scheduleByAssignment[$assignment.RoleAssignmentName]
            [PSCustomObject]@{
                ObjectId   = $assignment.ObjectId
                ObjectType = $assignment.ObjectType
                Role       = $assignment.RoleDefinitionName
                Scope      = $assignment.Scope
                State      = if ($pim.Available) { 'Active' } else { $null }
                EndTime    = if ($pim.Available -and $schedule.EndDateTime) { ([datetime]$schedule.EndDateTime).ToUniversalTime().ToString('o') } else { $null }
                Condition  = $assignment.Condition
            }
        }
        foreach ($assignment in $eligibleByScope.Values.ForEach({ $_.Values })) {
            [PSCustomObject]@{
                ObjectId   = $assignment.PrincipalId
                ObjectType = $assignment.PrincipalType
                Role       = $assignment.RoleDefinitionDisplayName
                Scope      = $assignment.Scope
                State      = 'Eligible'
                EndTime    = if ($assignment.EndDateTime) { ([datetime]$assignment.EndDateTime).ToUniversalTime().ToString('o') } else { $null }
                Condition  = $assignment.Condition
            }
        }
    )

    ExportCompressedJson -Path $Path -Data ([ordered]@{
            Kind        = 'estate'
            ExportedAt  = (Get-Date).ToUniversalTime().ToString('o')
            Resources   = @($items.Values)
            Assignments = $assignments
        })
    Write-Information "[$(Get-Date -Format HH:mm:ss)] Exported $($items.Count) estate items and $($assignments.Count) role assignments to $Path" -InformationAction Continue
}