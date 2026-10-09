#requires -Version 7.0

[CmdletBinding()]
param (
    [switch]$Open
)

$ErrorActionPreference = 'Stop'
foreach ($file in 'EntraUsers.json.gz', 'EntraGroups.json.gz', 'AzureEstate.json.gz', 'AzureRoleDefinitions.json.gz') {
    if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $file))) {
        throw "Missing demo export $file. Run Demo\New-DemoData.ps1 first."
    }
}
. (Join-Path $PSScriptRoot '..\Update-AzureAccessExplorerReport.ps1')
$generated = Update-AzureAccessExplorerReport -OutputPath $PSScriptRoot -TenantName 'Synthetic Landing Zone Demo' -TenantId '00000000-0000-4000-8000-000000000001' -NoOpen
$destination = Join-Path $PSScriptRoot 'AzureAccessExplorer.html'
Move-Item -LiteralPath $generated -Destination $destination -Force
if ($Open) { Invoke-Item -LiteralPath $destination }
$destination
