#requires -Version 7.0

[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\functions\ExportCompressedJson.ps1')

function GetDemoId {
    param ([int]$Number)
    '00000000-0000-4000-8000-{0:d12}' -f $Number
}

function NewDemoResource {
    param ([string]$Id, [string]$Name, [string]$Type, [string]$ParentId)
    $resources.Add([pscustomobject]@{ Id = $Id; Name = $Name; Type = $Type; ParentId = $ParentId })
}

function NewDemoAssignment {
    param (
        [string]$Scope, [string]$PrincipalId, [string]$PrincipalType,
        [int]$RoleIndex, [string]$Classification = 'ActivePermanent', [string]$Condition
    )
    $number = 9000 + $assignments.Count
    $timeBound = $Classification -in 'ActiveTimeBound', 'Eligible'
    $assignments.Add([pscustomobject]@{
        AssignmentId = "$Scope/providers/Microsoft.Authorization/roleAssignments/$(GetDemoId $number)"
        RoleDefinitionId = "/providers/Microsoft.Authorization/roleDefinitions/$($roles[$RoleIndex].Id)"
        Classification = $Classification
        AssignmentType = if ($Classification -eq 'ActiveTimeBound') { 'Activated' } elseif ($Classification -eq 'ActivePermanent') { 'Assigned' } else { $null }
        StartTime = if ($timeBound) { '2026-01-01T08:00:00Z' } else { $null }
        ObjectId = $PrincipalId
        ObjectType = $PrincipalType
        Role = $roles[$RoleIndex].Name
        Scope = $Scope
        State = if ($Classification -eq 'Eligible') { 'Eligible' } else { 'Active' }
        EndTime = if ($timeBound) { '2099-12-31T23:59:59Z' } else { $null }
        Condition = if ($Condition) { $Condition } else { $null }
    })
}

$exportedAt = '2026-10-09T08:00:00Z'
$tenantId = GetDemoId 1
$names = @(
    'Bobson Dugnutt', 'Nisse Tuta', 'Alex Rivera', 'Morgan Chen', 'Sam Patel', 'Jamie Andersson',
    'Taylor Brooks', 'Casey Nguyen', 'Jordan Smith', 'Robin Garcia', 'Drew Wilson', 'Avery Kim',
    'Riley Singh', 'Quinn Martin', 'Skyler Jones', 'Harper Lee', 'Emery Davis', 'Finley Moore',
    'Parker Evans', 'Sage Lewis', 'Cameron Hall', 'Reese Clark', 'Devon King', 'Guest Auditor'
)
$users = @(
    for ($i = 0; $i -lt $names.Count; $i++) {
        [pscustomobject]@{
            Id = GetDemoId (100 + $i)
            DisplayName = $names[$i]
            UserPrincipalName = (($names[$i] -replace ' ', '.').ToLowerInvariant() + '@landingzone.example')
            UserType = if ($i -eq 23) { 'Guest' } else { 'Member' }
            MemberOf = [System.Collections.Generic.List[string]]::new()
        }
    }
)
$groupNames = @(
    'ALZ Platform Administrators', 'ALZ Platform Readers', 'ALZ Connectivity Operators',
    'ALZ Security Operations', 'ALZ Corp Developers', 'ALZ Online Developers',
    'ALZ Finance Application Team', 'ALZ Commerce Application Team', 'ALZ Nested Engineering',
    'ALZ Engineering', 'ALZ Auditors', 'ALZ Sandbox Users'
)
$groups = @(
    for ($i = 0; $i -lt $groupNames.Count; $i++) {
        [pscustomobject]@{
            Id = GetDemoId (200 + $i)
            DisplayName = $groupNames[$i]
            Members = @($users[$i].Id, $users[($i + 6) % $users.Count].Id)
            Owners = @($users[0].Id, $users[3].Id)
        }
    }
)
$groups[8].Members = @($groups[4].Id, $groups[5].Id, $users[1].Id)
$groups[9].Members = @($groups[8].Id, $groups[6].Id)
$groups[7].Members += GetDemoId 500
$groups[10].Members += $users[23].Id
foreach ($group in $groups) {
    foreach ($user in $users) {
        if ($user.Id -in $group.Members) { $user.MemberOf.Add($group.Id) }
    }
}

$roleSpecs = @(
    @('acdd72a7-3385-48ef-bd42-f606fba81ae7', 'Reader', @('*/read'), @()),
    @('b24988ac-6180-42a0-ab88-20f7382dd24c', 'Contributor', @('*'), @()),
    @('8e3af657-a8ff-443c-a75c-2fe8c4bcb635', 'Owner', @('*'), @()),
    @('4d97b98b-1d4f-4787-a291-c67834d212e7', 'Network Contributor', @('Microsoft.Network/*', 'Microsoft.Resources/subscriptions/resourceGroups/read'), @()),
    @('ba92f5b4-2d11-453d-a403-e96b0029c9fe', 'Storage Blob Data Contributor', @('Microsoft.Storage/storageAccounts/blobServices/containers/read'), @('Microsoft.Storage/storageAccounts/blobServices/containers/blobs/*')),
    @('4633458b-17de-408a-b874-0445c86b69e6', 'Key Vault Secrets User', @('Microsoft.KeyVault/vaults/read'), @('Microsoft.KeyVault/vaults/secrets/getSecret/action', 'Microsoft.KeyVault/vaults/secrets/readMetadata/action')),
    @((GetDemoId 700), 'Demo Application Operator', @('Microsoft.Web/sites/read', 'Microsoft.Web/sites/restart/action', 'Microsoft.Insights/*/read'), @())
)
$roles = @(
    for ($i = 0; $i -lt $roleSpecs.Count; $i++) {
        $spec = $roleSpecs[$i]
        [pscustomobject]@{
            Id = $spec[0]; Name = $spec[1]; IsCustom = $i -eq 6
            Description = "Synthetic demo definition for $($spec[1]); not an authoritative Azure role definition."
            Actions = @($spec[2])
            NotActions = @(if ($i -eq 1) { 'Microsoft.Authorization/*/write'; 'Microsoft.Authorization/*/delete'; 'Microsoft.Authorization/elevateAccess/action' })
            DataActions = @($spec[3]); NotDataActions = @()
            AssignableScopes = @(if ($i -eq 6) { '/providers/Microsoft.Management/managementGroups/alz-landingzones' } else { '/' })
        }
    }
)
$resources = [System.Collections.Generic.List[object]]::new()
$assignments = [System.Collections.Generic.List[object]]::new()
$managementGroups = @(
    @($tenantId, 'Tenant Root Group', ''),
    @('alz', 'Contoso Landing Zone', $tenantId),
    @('alz-platform', 'Platform', 'alz'),
    @('alz-management', 'Management', 'alz-platform'),
    @('alz-connectivity', 'Connectivity', 'alz-platform'),
    @('alz-identity', 'Identity', 'alz-platform'),
    @('alz-landingzones', 'Landing Zones', 'alz'),
    @('alz-corp', 'Corp', 'alz-landingzones'),
    @('alz-online', 'Online', 'alz-landingzones'),
    @('alz-sandbox', 'Sandbox', 'alz'),
    @('alz-decommissioned', 'Decommissioned', 'alz')
)
foreach ($mg in $managementGroups) {
    $scope = "/providers/Microsoft.Management/managementGroups/$($mg[0])"
    $parent = if ($mg[2]) { "/providers/Microsoft.Management/managementGroups/$($mg[2])" } else { '' }
    NewDemoResource $scope $mg[1] 'ManagementGroup' $parent
    NewDemoAssignment $scope $groups[1].Id 'Group' 0
    NewDemoAssignment $scope $groups[0].Id 'Group' 2 'Eligible'
}
NewDemoAssignment "/providers/Microsoft.Management/managementGroups/alz" $users[0].Id 'User' 0
NewDemoAssignment "/providers/Microsoft.Management/managementGroups/alz-corp" $groups[9].Id 'Group' 1
$sharedUnknownUserId = GetDemoId 800
$sharedUnknownUserScopes = @(
    '/providers/Microsoft.Management/managementGroups/alz-online',
    '/providers/Microsoft.Management/managementGroups/alz-corp'
)
foreach ($sharedScope in $sharedUnknownUserScopes) {
    NewDemoAssignment -Scope $sharedScope -PrincipalId $sharedUnknownUserId -PrincipalType 'User' -RoleIndex 0
}
NewDemoAssignment "/providers/Microsoft.Management/managementGroups/alz-platform" (GetDemoId 500) 'ServicePrincipal' 0

$subscriptions = @(
    @('Management', 'alz-management'), @('Connectivity', 'alz-connectivity'), @('Identity', 'alz-identity'),
    @('Corp-Finance-Prod', 'alz-corp'), @('Corp-Finance-Dev', 'alz-corp'), @('Corp-HR-Prod', 'alz-corp'),
    @('Corp-ERP-Prod', 'alz-corp'), @('Online-Commerce-Prod', 'alz-online'), @('Online-Commerce-Dev', 'alz-online'),
    @('Online-Customer-Portal', 'alz-online'), @('Online-Marketing', 'alz-online'),
    @('Sandbox-Innovation', 'alz-sandbox'), @('Retired-Legacy', 'alz-decommissioned')
)
$random = [System.Random]::new(42)
for ($s = 0; $s -lt $subscriptions.Count; $s++) {
    $sub = $subscriptions[$s]
    $scope = "/subscriptions/$(GetDemoId (1000 + $s))"
    NewDemoResource $scope $sub[0] 'Subscription' "/providers/Microsoft.Management/managementGroups/$($sub[1])"
    NewDemoAssignment $scope $groups[(4 + $s) % $groups.Count].Id 'Group' 1
    NewDemoAssignment $scope $users[($s + 2) % $users.Count].Id 'User' 0 'ActiveTimeBound'
    NewDemoAssignment $scope (GetDemoId (510 + $s)) 'ServicePrincipal' 6
    if ($s % 3 -eq 0) { NewDemoAssignment $scope (GetDemoId (810 + $s)) 'Unknown' 0 }
    for ($r = 0; $r -lt 4; $r++) {
        $prefix = ('{0}-{1}' -f ($sub[0].ToLowerInvariant()), ($r + 1))
        $rg = "$scope/resourceGroups/rg-$prefix"
        NewDemoResource $rg "rg-$prefix" 'ResourceGroup' $scope
        NewDemoAssignment $rg $groups[($s + $r) % $groups.Count].Id 'Group' 1
        NewDemoAssignment $rg $users[($s + $r + 8) % $users.Count].Id 'User' 0 'Eligible'
        $specs = @(
            @('Microsoft.Network', 'virtualNetworks', "vnet-$prefix"),
            @('Microsoft.Network', 'networkSecurityGroups', "nsg-$prefix"),
            @('Microsoft.Network', 'routeTables', "rt-$prefix"),
            @('Microsoft.Compute', 'virtualMachines', "vm-$prefix"),
            @('Microsoft.Storage', 'storageAccounts', ('st{0:d2}{1:d2}demo' -f $s, $r)),
            @('Microsoft.KeyVault', 'vaults', "kv-$prefix"),
            @('Microsoft.Web', 'serverfarms', "plan-$prefix"),
            @('Microsoft.Web', 'sites', "app-$prefix"),
            @('Microsoft.OperationalInsights', 'workspaces', "law-$prefix"),
            @('Microsoft.Insights', 'components', "appi-$prefix"),
            @('Microsoft.Sql', 'servers', "sql-$prefix"),
            @('Microsoft.ContainerRegistry', 'registries', ('acr{0:d2}{1:d2}demo' -f $s, $r))
        )
        for ($i = 0; $i -lt $specs.Count; $i++) {
            $spec = $specs[$i]
            $id = "$rg/providers/$($spec[0])/$($spec[1])/$($spec[2])"
            NewDemoResource $id $spec[2] "$($spec[0])/$($spec[1])" $rg
            $roleIndex = switch ($i) { 0 { 3 } 4 { 4 } 5 { 5 } 7 { 6 } default { 0 } }
            NewDemoAssignment $id $users[$random.Next($users.Count)].Id 'User' $roleIndex
            if ($i % 3 -eq 0) { NewDemoAssignment $id $groups[$random.Next($groups.Count)].Id 'Group' 0 }
            if ($i -eq 4) {
                $condition = "((ActionMatches{'Microsoft.Storage/storageAccounts/blobServices/containers/blobs/read'}) AND (@Resource[Microsoft.Storage/storageAccounts/blobServices/containers:name] StringEquals 'reports'))"
                NewDemoAssignment $id $users[0].Id 'User' 4 'ActivePermanent' $condition
                $childId = "$id/blobServices/default/containers/reports"
                NewDemoResource $childId 'reports' 'Microsoft.Storage/storageAccounts/blobServices/containers' $id
                NewDemoAssignment $childId $groups[10].Id 'Group' 4
            }
            if ($i -eq 0) {
                NewDemoResource "$id/subnets/workload" 'workload' 'Microsoft.Network/virtualNetworks/subnets' $id
            }
            if ($i -eq 10) {
                NewDemoResource "$id/databases/application" 'application' 'Microsoft.Sql/servers/databases' $id
            }
            if ($i -eq 5 -and $r -eq 0) { NewDemoAssignment $id (GetDemoId (850 + $s)) 'Unknown' 5 }
            if ($i -eq 7) {
                NewDemoAssignment $id (GetDemoId (550 + $s)) 'ServicePrincipal' 6 'Unknown'
                NewDemoAssignment $id $users[1].Id 'User' $random.Next($roles.Count) 'ActiveTimeBound'
            }
        }
    }
}

$assignedScopes = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($assignment in $assignments) { $null = $assignedScopes.Add($assignment.Scope) }
$unassignedScopes = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($category in @(
        @{ Types = @('ManagementGroup'); Count = 2 },
        @{ Types = @('Subscription'); Count = 2 },
        @{ Types = @('ResourceGroup'); Fraction = 1 / 3 },
        @{ Types = @(); Fraction = 1 / 2 }
    )) {
    $candidates = @($resources | Where-Object {
            if ($category.Types.Count) { $_.Type -in $category.Types }
            else { $_.Type -notin 'ManagementGroup', 'Subscription', 'ResourceGroup' }
        })
    $target = if ($category.ContainsKey('Count')) { $category.Count } else { [int][math]::Floor($candidates.Count * $category.Fraction) }
    $alreadyEmpty = @($candidates | Where-Object { -not $assignedScopes.Contains($_.Id) }).Count
    $ranked = @(
        foreach ($resource in $candidates) {
            if ($assignedScopes.Contains($resource.Id)) {
                [pscustomobject]@{ Resource = $resource; Rank = $random.Next() }
            }
        }
    )
    foreach ($entry in $ranked | Where-Object { $_.Resource.Id -notin $sharedUnknownUserScopes } |
        Sort-Object Rank | Select-Object -First ([math]::Max(0, $target - $alreadyEmpty))) {
        $null = $unassignedScopes.Add($entry.Resource.Id)
    }
}
$assignments = [System.Collections.Generic.List[object]]@($assignments | Where-Object { -not $unassignedScopes.Contains($_.Scope) })

ExportCompressedJson -Path (Join-Path $PSScriptRoot 'EntraUsers.json.gz') -Data ([ordered]@{ Kind = 'users'; ExportedAt = $exportedAt; Items = $users })
ExportCompressedJson -Path (Join-Path $PSScriptRoot 'EntraGroups.json.gz') -Data ([ordered]@{ Kind = 'groups'; ExportedAt = $exportedAt; Items = $groups })
ExportCompressedJson -Path (Join-Path $PSScriptRoot 'AzureEstate.json.gz') -Data ([ordered]@{ Kind = 'estate'; ExportedAt = $exportedAt; Resources = @($resources.ToArray()); Assignments = @($assignments.ToArray()) })
ExportCompressedJson -Path (Join-Path $PSScriptRoot 'AzureRoleDefinitions.json.gz') -Data ([ordered]@{ Kind = 'roles'; ExportedAt = $exportedAt; Items = $roles })
Write-Information "Generated synthetic demo: $($users.Count) users, $($groups.Count) groups, $($resources.Count) estate items, $($assignments.Count) assignments." -InformationAction Continue
& (Join-Path $PSScriptRoot 'Update-DemoReport.ps1')
