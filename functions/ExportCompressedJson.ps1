#requires -Version 7.0

# Writes data as gzip-compressed JSON, the format read by AccessExplorer.html.
function ExportCompressedJson {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Data,

        [Parameter(Mandatory)]
        [string]$Path
    )

    $fullPath = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
    $json = ConvertTo-Json -InputObject $Data -Depth 5 -Compress
    $file = [System.IO.File]::Create($fullPath)
    try {
        $gzip = [System.IO.Compression.GZipStream]::new($file, [System.IO.Compression.CompressionLevel]::Optimal)
        $writer = [System.IO.StreamWriter]::new($gzip, [System.Text.UTF8Encoding]::new($false))
        $writer.Write($json)
        $writer.Dispose()
    }
    finally {
        $file.Dispose()
    }
}
