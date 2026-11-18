param([string]$VaultName = 'testVault')

. "$PSScriptRoot\_mfiles-common.ps1"
. "$PSScriptRoot\lib\bridge-guard.ps1"
. "$PSScriptRoot\lib\discovery.ps1"

$ErrorActionPreference = 'Stop'
try {
    $discoveryStage = 'startup'
    if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
    $result = Invoke-BridgeDiscovery -VaultName $VaultName -RepositoryRoot (Split-Path -Parent $PSScriptRoot)
    $discoveryStage = 'output'
    foreach ($section in $result.counts.Keys) {
        $count = if ($null -eq $result.counts[$section]) { 'unavailable' } else { $result.counts[$section] }
        Write-Output ("{0}: {1}" -f $section, $count)
    }
    Write-Output ("folder: {0}" -f $result.folder)
    exit 0
} catch {
    Write-Output (Format-DiscoveryFatalError $_.Exception $discoveryStage)
    exit 1
}
