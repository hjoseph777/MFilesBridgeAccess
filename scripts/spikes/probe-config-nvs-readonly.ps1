<#
.SYNOPSIS
    READ-ONLY probe: surface of Named Value Storage (NVS) on the bridge test vault, looking for Metadata Card Configuration.
    Part of programmatic_Config_controlScoping.md, Phase 1 (P1-1 and P1-2).

.DESCRIPTION
    - Reads the MFNamedValueType enum from Interop.MFilesAPI.dll (no hard-coded numbers).
    - Lists the member NAMES of the NVS operations object (no method is called for this step).
    - Calls GetNamedValues only for the candidate type and namespace pairs below.
    - Writes KEY NAMES and value LENGTHS only. Values are never printed or saved.
    - Writes only under local\discovery\<timestamp>\ in the repo root.
    - Refuses to run unless the vault GUID is the bridge test vault.

    Run in an interactive pwsh 7 terminal. No console approval is needed: nothing is written to the vault.

.EXAMPLE
    pwsh -File .\scripts\spikes\probe-config-nvs-readonly.ps1 -InteropDll .\IngestionPropertiesMfiles\Interop.MFilesAPI.dll
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$InteropDll,
    [string]$VaultGuid = '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}',
    [string]$ServerHost = 'localhost',
    [string]$Port = '2266',
    [string[]]$ExtraNamespaces = @()
)

$ErrorActionPreference = 'Stop'
$ExpectedVaultGuid = [guid]'{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'   # testVault, per bridge-approve.ps1
$parsed = [guid]::Empty
if (-not [guid]::TryParse($VaultGuid, [ref]$parsed) -or $parsed -ne $ExpectedVaultGuid) {
    Write-Output 'refused: E_TARGET; this probe runs only against testVault.'
    exit 1
}

$RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$OutDir = Join-Path $RepoRoot "local\discovery\config-nvs-$Stamp"
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

$report = [ordered]@{
    probe        = 'config-nvs-readonly'
    startedUtc   = (Get-Date).ToUniversalTime().ToString('o')
    vaultGuid    = $VaultGuid
    enumValues   = @()
    operations   = @()
    candidates   = @()
    hits         = @()
    errors       = @()
}

# 1. Load the interop assembly and read the enum from it.
Add-Type -Path (Resolve-Path $InteropDll).Path
$enumType = [MFilesAPI.MFNamedValueType]
$report.enumValues = @(foreach ($n in [enum]::GetNames($enumType)) {
    [ordered]@{ name = $n; value = [int]$enumType::$n }
})

# 2. Connect (read-only admin session, same pattern as the existing nvs.ps1 probe).
$server = New-Object -ComObject MFilesAPI.MFilesServerApplication
[void]$server.ConnectAdministrative($null, 1, '', '', '', 'ncacn_ip_tcp', $ServerHost, $Port, $env:COMPUTERNAME)
$vault = $server.LogInToVaultAdministrative($VaultGuid)

# 3. Member NAMES of the NVS operations object. No method is invoked.
$nvsOps = $vault.NamedValueStorageOperations
$report.operations = @(Get-Member -InputObject $nvsOps | ForEach-Object { "$($_.MemberType): $($_.Name)" })

# 4. Candidate pairs. Namespaces come from the repo's earlier probes plus any -ExtraNamespaces.
$namespaces = @(
    'M-Files.Configuration.Domains',
    'M-Files.Configuration.SavedConfigurations',
    'M-Files.Configuration.ConnectorDomains',
    'M-Files.Configuration.ProviderDomains'
) + $ExtraNamespaces

$typeValues = @($report.enumValues | ForEach-Object { [int]$_.value } | Sort-Object -Unique)
foreach ($ns in $namespaces) {
    foreach ($t in $typeValues) {
        $row = [ordered]@{ type = $t; typeName = ($report.enumValues | Where-Object value -eq $t).name; namespace = $ns }
        try {
            $nv = $nvsOps.GetNamedValues($t, $ns)
            $names = @($nv.Names)
            $row.keyCount = $names.Count
            $row.keys = @(foreach ($k in $names) {
                $len = try { ([string]$nv.Value($k)).Length } catch { -1 }
                [ordered]@{ key = [string]$k; valueLength = $len }   # names and lengths only, never values
            })
            if ($names.Count -gt 0) { $report.hits += $row }
        } catch {
            $row.error = $_.Exception.Message
        }
        $report.candidates += $row
    }
}

# 5. Save and summarise.
$report.finishedUtc = (Get-Date).ToUniversalTime().ToString('o')
$reportPath = Join-Path $OutDir 'config-nvs-readonly.json'
$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $reportPath -Encoding utf8

Write-Output "enum values read: $($report.enumValues.Count)"
Write-Output "operation members listed: $($report.operations.Count)"
Write-Output "candidate pairs tried: $($report.candidates.Count)"
Write-Output "pairs with keys: $($report.hits.Count)"
Write-Output "report: $reportPath"
exit 0
