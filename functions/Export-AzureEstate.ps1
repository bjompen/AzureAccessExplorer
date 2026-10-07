#requires -Version 7.0
#requires -Modules Az.Accounts, Az.Resources

. (Join-Path $PSScriptRoot 'ExportCompressedJson.ps1')

function Export-AzureEstate {
    [CmdletBinding()]
    param (
        [Parameter()]
        [string]$Path = '.\AzureEstate.json.gz',

        # Management group ID (not display name) to start from. Defaults to all management groups visible to the user.
        [Parameter()]
        [string]$ManagementGroupId
    )

    Write-Information 'Status messages are partial progress information, not a continuous heartbeat. The export is still working; messages may pause during long API requests. Output is complete only when the export finishes.' -InformationAction Continue

    # PIM requires Entra ID P2 or Governance licenses; without them PIM details are left empty.
    $pim = @{ Available = $true }
    $rolesByScope = @{}
    $eligibleByScope = @{}
    $scheduleByAssignment = @{}
    $scheduleCopies = @{}
    $conflictingScheduleIds = @{}
    $schedulesByIdentity = @{}
    $assignmentCounts = @{}
    $snapshotTime = [datetimeoffset]::UtcNow
    $items = @{}

    function GetAssignmentKey {
        param ([string]$Id)
        ($Id.TrimEnd('/') -split '/')[-1].ToLowerInvariant()
    }

    function GetIdentityKey {
        param ([string]$PrincipalId, [string]$RoleDefinitionId, [string]$Scope)
        "$($PrincipalId.ToLowerInvariant())|$(GetAssignmentKey $RoleDefinitionId)|$($Scope.TrimEnd('/').ToLowerInvariant())"
    }

    function IndexActiveSchedule {
        param ($Schedule, [string]$QueryScope)
        $id = $Schedule.Id.TrimEnd('/').ToLowerInvariant()
        $direct = $QueryScope.TrimEnd('/') -ieq $Schedule.Scope.TrimEnd('/')
        $signature = @(
            $Schedule.AssignmentType, $Schedule.StartDateTime, $Schedule.EndDateTime,
            $Schedule.Status, $Schedule.OriginRoleAssignmentId,
            $Schedule.PrincipalId, $Schedule.RoleDefinitionId, $Schedule.Scope
        ) | ConvertTo-Json -Compress
        $existing = $scheduleCopies[$id]
        if (-not $existing -or ($direct -and -not $existing.Direct)) {
            $scheduleCopies[$id] = @{ Schedule = $Schedule; Direct = $direct; Signature = $signature; Conflict = $false }
        }
        elseif ($direct -eq $existing.Direct -and $signature -ne $existing.Signature) {
            $existing.Conflict = $true
        }
    }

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
            IndexActiveSchedule -Schedule $schedule -QueryScope $Scope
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
        try {
            $pending = [System.Collections.Generic.Queue[string]]::new()
            if ($ManagementGroupId) { $pending.Enqueue($ManagementGroupId) }
            else { foreach ($mg in Get-AzManagementGroup -ErrorAction Stop) { $pending.Enqueue($mg.Name) } }

            while ($pending.Count) {
                $mgDetail = Get-AzManagementGroup -GroupName $pending.Dequeue() -Expand -ErrorAction Stop
                foreach ($child in $mgDetail.Children) {
                    if ($child.Type -match 'subscriptions$') { $subscriptionParent[$child.Name] = $mgDetail }
                    elseif ($ManagementGroupId -and $child.Type -match 'managementGroups$') { $pending.Enqueue($child.Name) }
                }
                NewEstateItem -Name $mgDetail.DisplayName -Type 'ManagementGroup' -Id $mgDetail.Id -ParentId $mgDetail.ParentId
                GetScopeData -Scope $mgDetail.Id -AtScope
            }
        }
        catch {
            if ($_.Exception.Message -notmatch 'Microsoft\.Management/register/action') { throw }
            $message = @"
Management groups could not be listed: the signed-in user is not authorized to perform 'Microsoft.Management/register/action' or the scope is invalid.
The Azure exports must be run manually, starting from a management group you can read:
1. Find the management group ID (not the display name) in the Azure portal under 'Management groups'.
2. In PowerShell 7, from the repository root, run:
   . .\functions\Export-EntraDirectory.ps1; Export-EntraDirectory   # only if the Entra exports are missing
   . .\functions\Export-AzureEstate.ps1; Export-AzureEstate -ManagementGroupId '<management group ID>' -Path '.\AccessExplorerReport\AzureEstate.json.gz'
   . .\functions\Export-AzureRoleDefinition.ps1; Export-AzureRoleDefinition -ManagementGroupId '<management group ID>' -Path '.\AccessExplorerReport\AzureRoleDefinitions.json.gz'
   . .\Update-AzureAccessExplorerReport.ps1; Update-AzureAccessExplorerReport -OutputPath '.\AccessExplorerReport'
Original error: $($_.Exception.Message)
"@
            $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new(
                    [System.InvalidOperationException]::new($message), 'ManagementGroupListingNotAuthorized',
                    [System.Management.Automation.ErrorCategory]::PermissionDenied, $null))
        }

        foreach ($sub in Get-AzSubscription -TenantId $originalContext.Tenant.Id) {
            if ($ManagementGroupId -and -not $subscriptionParent.ContainsKey($sub.Id)) { continue }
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

    # Select direct-scope copies before filtering or indexing inherited responses.
    foreach ($copy in $scheduleCopies.Values) {
        $schedule = $copy.Schedule
        if ($copy.Conflict) {
            $conflictingScheduleIds[$schedule.Id] = $true
            Write-Warning "Conflicting PIM schedule responses for $($schedule.Id); affected assignment duration is Unknown."
        }
        elseif (($schedule.StartDateTime -and [datetimeoffset]$schedule.StartDateTime -gt $snapshotTime) -or
            ($schedule.EndDateTime -and [datetimeoffset]$schedule.EndDateTime -le $snapshotTime) -or
            $schedule.Status -in 'Revoked', 'Canceled', 'Denied', 'Failed') { continue }
        $identityKey = GetIdentityKey -PrincipalId $schedule.PrincipalId -RoleDefinitionId $schedule.RoleDefinitionId -Scope $schedule.Scope
        if (-not $schedulesByIdentity.ContainsKey($identityKey)) { $schedulesByIdentity[$identityKey] = @{} }
        $schedulesByIdentity[$identityKey][$schedule.Id] = $schedule
        if ($schedule.OriginRoleAssignmentId) {
            $assignmentId = GetAssignmentKey $schedule.OriginRoleAssignmentId
            if (-not $scheduleByAssignment.ContainsKey($assignmentId)) { $scheduleByAssignment[$assignmentId] = @{} }
            $scheduleByAssignment[$assignmentId][$schedule.Id] = $schedule
        }
    }

    foreach ($assignment in $rolesByScope.Values.ForEach({ $_.Values })) {
        $key = GetIdentityKey -PrincipalId $assignment.ObjectId -RoleDefinitionId $assignment.RoleDefinitionId -Scope $assignment.Scope
        $assignmentCounts[$key]++
    }

    $unknownCount = 0
    # Assignments are stored once at their own scope; the viewer computes inheritance.
    $assignments = @(
        foreach ($assignment in $rolesByScope.Values.ForEach({ $_.Values })) {
            $assignmentId = GetAssignmentKey ($assignment.RoleAssignmentId ?? $assignment.RoleAssignmentName)
            $identityKey = GetIdentityKey -PrincipalId $assignment.ObjectId -RoleDefinitionId $assignment.RoleDefinitionId -Scope $assignment.Scope
            $scheduleMatches = @($scheduleByAssignment[$assignmentId].Values)
            $candidates = @($schedulesByIdentity[$identityKey].Values)
            $scheduleMatches = @($scheduleMatches | Where-Object { $null -ne $_ })
            $candidates = @($candidates | Where-Object { $null -ne $_ })
            if (-not $scheduleMatches.Count -and $assignmentCounts[$identityKey] -eq 1 -and $candidates.Count -eq 1 -and
                -not $candidates[0].OriginRoleAssignmentId) {
                $scheduleMatches = $candidates
            }
            $schedule = if ($scheduleMatches.Count -eq 1) { $scheduleMatches[0] } else { $null }
            $classification = if (-not $pim.Available -or $scheduleMatches.Count -gt 1 -or
                ($schedule -and $conflictingScheduleIds.ContainsKey($schedule.Id)) -or
                (-not $schedule -and @($candidates | Where-Object { -not $_.OriginRoleAssignmentId }).Count)) {
                'Unknown'
            }
            elseif ($schedule.EndDateTime -or $schedule.AssignmentType -eq 'Activated') { 'ActiveTimeBound' }
            else { 'ActivePermanent' }
            if ($classification -eq 'Unknown') { $unknownCount++ }
            [PSCustomObject]@{
                AssignmentId = $assignment.RoleAssignmentId ?? $assignment.RoleAssignmentName
                RoleDefinitionId = $assignment.RoleDefinitionId
                Classification = $classification
                AssignmentType = $schedule.AssignmentType
                StartTime  = if ($schedule.StartDateTime) { ([datetimeoffset]$schedule.StartDateTime).ToUniversalTime().ToString('o') } else { $null }
                ObjectId   = $assignment.ObjectId
                ObjectType = $assignment.ObjectType
                Role       = $assignment.RoleDefinitionName
                Scope      = $assignment.Scope
                State      = if ($pim.Available) { 'Active' } else { $null }
                EndTime    = if ($schedule.EndDateTime) { ([datetimeoffset]$schedule.EndDateTime).ToUniversalTime().ToString('o') } else { $null }
                Condition  = $assignment.Condition
            }
        }
        foreach ($assignment in $eligibleByScope.Values.ForEach({ $_.Values })) {
            [PSCustomObject]@{
                AssignmentId = $assignment.Id
                RoleDefinitionId = $assignment.RoleDefinitionId
                Classification = 'Eligible'
                AssignmentType = $null
                StartTime  = if ($assignment.StartDateTime) { ([datetimeoffset]$assignment.StartDateTime).ToUniversalTime().ToString('o') } else { $null }
                ObjectId   = $assignment.PrincipalId
                ObjectType = $assignment.PrincipalType
                Role       = $assignment.RoleDefinitionDisplayName
                Scope      = $assignment.Scope
                State      = 'Eligible'
                EndTime    = if ($assignment.EndDateTime) { ([datetimeoffset]$assignment.EndDateTime).ToUniversalTime().ToString('o') } else { $null }
                Condition  = $assignment.Condition
            }
        }
    )
    if ($unknownCount) {
        Write-Warning "$unknownCount active assignments could not be classified reliably from PIM schedules; their classification is Unknown, not permanent."
    }

    ExportCompressedJson -Path $Path -Data ([ordered]@{
            Kind        = 'estate'
            ExportedAt  = (Get-Date).ToUniversalTime().ToString('o')
            Resources   = @($items.Values)
            Assignments = $assignments
        })
    Write-Information "[$(Get-Date -Format HH:mm:ss)] Exported $($items.Count) estate items and $($assignments.Count) role assignments to $Path" -InformationAction Continue
}