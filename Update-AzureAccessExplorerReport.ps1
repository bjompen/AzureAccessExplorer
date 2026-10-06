#requires -Version 7.0

function Update-AzureAccessExplorerReport {
    [CmdletBinding(SupportsShouldProcess)]
    param (
        [Parameter()]
        [string]$OutputPath = '.\AccessExplorerReport',

        [Parameter()]
        [string]$TenantName,

        [Parameter()]
        [string]$TenantId,

        [Parameter()]
        [switch]$NoOpen
    )

    $ErrorActionPreference = 'Stop'
    $OutputPath = (Resolve-Path $OutputPath).Path

    # Preserve tenant metadata when rebuilding without connection details.
    if (-not $TenantName -or -not $TenantId) {
        $latest = Get-ChildItem -Path $OutputPath -Filter 'AccessExplorer_*_????-??-??.html' |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
        $previous = if ($latest) { Get-Content -LiteralPath $latest.FullName -Raw } else { '' }
        if (-not $TenantName) {
            $TenantName = if ($previous -match 'data-tenant-name="([^"]*)"') {
                [System.Net.WebUtility]::HtmlDecode($Matches[1])
            }
            elseif ($latest.BaseName -match '^AccessExplorer_(.+)_\d{4}-\d{2}-\d{2}$') { $Matches[1] }
            else { 'Tenant' }
        }
        if (-not $TenantId -and $previous -match 'data-tenant-id="([^"]*)"') {
            $TenantId = [System.Net.WebUtility]::HtmlDecode($Matches[1])
        }
    }
    $safeTenantName = $TenantName -replace "[$([regex]::Escape(-join [System.IO.Path]::GetInvalidFileNameChars()))\s]", '_'
    $htmlPath = Join-Path $OutputPath "AccessExplorer_$($safeTenantName)_$(Get-Date -Format 'yyyy-MM-dd').html"

    if (-not $PSCmdlet.ShouldProcess($htmlPath, 'Build Access Explorer report')) { return }

    # Embed the compressed data as base64 in the HTML so it works when opened directly from disk
    $data = [ordered]@{}
    foreach ($file in 'EntraUsers.json.gz', 'EntraGroups.json.gz', 'AzureEstate.json.gz', 'AzureRoleDefinitions.json.gz') {
        $filePath = Join-Path $OutputPath $file
        if (Test-Path $filePath) { $data[$file] = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($filePath)) }
        else { Write-Warning "$file not found in $OutputPath" }
    }
    $json = $data | ConvertTo-Json -Compress
    $created = (Get-Date).ToUniversalTime().ToString('o')
    $encodedTenantName = [System.Net.WebUtility]::HtmlEncode($TenantName)
    $encodedTenantId = [System.Net.WebUtility]::HtmlEncode($TenantId)
    $html = (Get-Content -Path (Join-Path $PSScriptRoot 'templates\AccessExplorer.html') -Raw).Replace(
        '<script>', "<script id=`"embedded-data`" type=`"application/json`" data-created=`"$created`" data-tenant-name=`"$encodedTenantName`" data-tenant-id=`"$encodedTenantId`">$json</script>`n<script>")

    Set-Content -Path $htmlPath -Value $html -Encoding utf8
    if (-not $NoOpen) { Invoke-Item -Path $htmlPath }
    $htmlPath
}

# Run when the script is executed, but not when it is dot-sourced
if ($MyInvocation.InvocationName -ne '.') { Update-AzureAccessExplorerReport }
