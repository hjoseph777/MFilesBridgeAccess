<#
encoding: ASCII only (no BOM). Keep this file ASCII so it parses under
Windows PowerShell 5.1 and PowerShell 7+.

Fails (exit 1) if any .ps1 file in the repo contains a byte above 0x7F.
Windows PowerShell 5.1 reads a BOM-less script as Windows-1252, so one em dash
is enough to break parsing. Reads raw bytes, so it never depends on the host's
own encoding defaults. Anything under rollback/, .git/ or node_modules/ is
skipped (node_modules holds third-party shims that npm regenerates).

  powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\check-ascii.ps1
  pwsh -NoProfile -File scripts/check-ascii.ps1
#>
$ErrorActionPreference = 'Stop'

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$skip = '[\\/](rollback|local|\.git|node_modules|IngestionPropertiesMfiles|IngestionPropertyDeploy)([\\/]|$)'
$failed = $false

# Prune the skipped top-level folders before recursing - walking node_modules is slow.
$dirs = Get-ChildItem -Path $root -Directory -Force | Where-Object { $_.FullName -notmatch $skip }
$files = @(Get-ChildItem -Path $root -Filter '*.ps1' -File -Force) +
    @($dirs | ForEach-Object { Get-ChildItem -Path $_.FullName -Filter '*.ps1' -Recurse -File -Force }) |
    Where-Object { $_.FullName -notmatch $skip } |
    Sort-Object FullName

foreach ($file in $files) {
    $bytes = [System.IO.File]::ReadAllBytes($file.FullName)
    $line = 1
    for ($i = 0; $i -lt $bytes.Length; $i++) {
        $b = $bytes[$i]
        if ($b -eq 0x0A) { $line++; continue }
        if ($b -gt 0x7F) {
            '{0}:{1}: byte 0x{2:X2}' -f $file.FullName, $line, $b
            $failed = $true
        }
    }
}

if ($failed) { exit 1 }
'OK'
exit 0
