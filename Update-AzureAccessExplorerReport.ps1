#requires -Version 7.0

function Update-AzureAccessExplorerReport {
    [CmdletBinding(SupportsShouldProcess)]
    param (
        [Parameter()]
        [string]$OutputPath = '.\AccessExplorerReport',

        [Parameter()]
        [string]$TenantName,

        [Parameter()]
        [switch]$NoOpen
    )

    $ErrorActionPreference = 'Stop'
    $OutputPath = (Resolve-Path $OutputPath).Path

    # Reuse tenant name from the latest existing report when not specified
    if (-not $TenantName) {
        $latest = Get-ChildItem -Path $OutputPath -Filter 'AccessExplorer_*_????-??-??.html' |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
        $TenantName = if ($latest.BaseName -match '^AccessExplorer_(.+)_\d{4}-\d{2}-\d{2}$') { $Matches[1] } else { 'Tenant' }
    }
    $TenantName = $TenantName -replace "[$([regex]::Escape(-join [System.IO.Path]::GetInvalidFileNameChars()))\s]", '_'
    $htmlPath = Join-Path $OutputPath "AccessExplorer_$($TenantName)_$(Get-Date -Format 'yyyy-MM-dd').html"

    if (-not $PSCmdlet.ShouldProcess($htmlPath, 'Build Access Explorer report')) { return }

    # Embed the CSV data in the HTML so it works when opened directly from disk
    $data = [ordered]@{}
    foreach ($file in 'EntraUsers.csv', 'EntraGroups.csv', 'AzureEstate.csv', 'AzureRoleDefinitions.csv') {
        $csvPath = Join-Path $OutputPath $file
        if (Test-Path $csvPath) { $data[$file] = Get-Content -Path $csvPath -Raw }
        else { Write-Warning "$file not found in $OutputPath" }
    }
    $json = $data | ConvertTo-Json -Compress -EscapeHandling EscapeHtml
    $html = (Get-Content -Path (Join-Path $PSScriptRoot 'AccessExplorer.html') -Raw).Replace(
        '<script>', "<script id=`"embedded-data`" type=`"application/json`">$json</script>`n<script>")

    Set-Content -Path $htmlPath -Value $html -Encoding utf8
    if (-not $NoOpen) { Invoke-Item -Path $htmlPath }
    $htmlPath
}
