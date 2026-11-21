<#
.SYNOPSIS
    Test-object cleanup for the ZZ_SPIKE classes on testVault.
    -Mode Search  : READ-ONLY. Lists object IDs and counts per test class. No values printed.
    -Mode Destroy : PERMANENT. Destroys only the object IDs given in -ObjectIds, and only after Search confirms
                    each one belongs to an allowed test class. Requires typed confirmation.

.NOTES
    Members and enum values checked by reflection on Interop.MFilesAPI.dll (2026-11-21).
    Search mode runs first; Destroy needs a separate approval.

.EXAMPLE
    pwsh -NoProfile -File .\scripts\spikes\spike-objects-search-destroy.ps1 -Mode Search -InteropDll .\IngestionPropertiesMfiles\Interop.MFilesAPI.dll
    pwsh -NoProfile -File .\scripts\spikes\spike-objects-search-destroy.ps1 -Mode Destroy -ObjectIds 1,2 -InteropDll .\IngestionPropertiesMfiles\Interop.MFilesAPI.dll
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][ValidateSet('Search', 'Destroy')][string]$Mode,
    [Parameter(Mandatory = $true)][string]$InteropDll,
    [string]$VaultGuid = '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}',
    [string]$ServerHost = 'localhost',
    [string]$Port = '2266',
    [int[]]$AllowedClassIds = @(52, 53),
    [string[]]$ObjectIds = @()
)

$ErrorActionPreference = 'Stop'
$ExpectedVaultGuid = [guid]'{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'
$parsed = [guid]::Empty
if (-not [guid]::TryParse($VaultGuid, [ref]$parsed) -or $parsed -ne $ExpectedVaultGuid) {
    Write-Output 'refused: E_TARGET; this script runs only against testVault.'
    exit 1
}

$RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$OutDir = Join-Path $RepoRoot "local\objects-$Mode-$Stamp"
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

Add-Type -Path (Resolve-Path $InteropDll).Path

# Values confirmed by reflection on Interop.MFilesAPI.dll (2026-11-21).
# MFBuiltInPropertyDefClass
$PropClass = 100
# MFDatatypeLookup
$DataTypeLookup = 9
# MFConditionTypeEqual
$CondEqual = 1
# MFSearchFlagNone
$SearchFlagNone = 0

# TODO verify before first run: object operations need a client-mode connection. The probe used admin mode,
# which may not expose ObjectSearchOperations. Adjust this block to the connection mode that works.
$server = New-Object -ComObject MFilesAPI.MFilesServerApplication
[void]$server.ConnectAdministrative($null, 1, '', '', '', 'ncacn_ip_tcp', $ServerHost, $Port, $env:COMPUTERNAME)
$vault = $server.LogInToVaultAdministrative($VaultGuid)

function Get-ObjectIdsOfClass([int]$ClassId) {
    # COM classes: create through the ProgID (the plain .NET constructor is not available for this type).
    $conds = New-Object -ComObject MFilesAPI.SearchConditions
    $cond = New-Object -ComObject MFilesAPI.SearchCondition
    $cond.Expression.DataPropertyValuePropertyDef = $PropClass
    $cond.ConditionType = $CondEqual
    $cond.TypedValue.SetValue($DataTypeLookup, $ClassId)
    $conds.Add(-1, $cond)
    # SearchForObjectsByCondition takes one SearchCondition; the collection form is SearchForObjectsByConditions.
    $found = $vault.ObjectSearchOperations.SearchForObjectsByConditions($conds, $SearchFlagNone, $false)
    $items = @()
    for ($i = 1; $i -le $found.Count; $i++) {
        $ov = $found.Item($i).ObjVer
        $items += [pscustomobject]@{ id = [int]$ov.ID; type = [int]$ov.Type }
    }
    return ,$items
}

if ($Mode -eq 'Search') {
    $report = [ordered]@{ mode = 'Search'; vaultGuid = $VaultGuid; startedUtc = (Get-Date).ToUniversalTime().ToString('o'); classes = @() }
    foreach ($cid in $AllowedClassIds) {
        $items = Get-ObjectIdsOfClass $cid
        $ids = @($items | ForEach-Object { $_.id })
        $types = @($items | ForEach-Object { $_.type } | Sort-Object -Unique)
        $report.classes += [ordered]@{ classId = $cid; count = $ids.Count; objectTypes = $types; objectIds = $ids }
        Write-Output ("class {0}: objects={1} objectTypes={2} ids={3}" -f $cid, $ids.Count, ($types -join ','), ($ids -join ','))
    }
    $path = Join-Path $OutDir 'search.json'
    $report | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $path -Encoding utf8
    Write-Output "report: $path"
    exit 0
}

# Destroy mode
# pwsh -File passes '1,2,3' as one string; split on commas and parse each ID strictly.
$parsedIds = @()
foreach ($part in ($ObjectIds -join ',').Split(',')) {
    $t = $part.Trim()
    if ($t -eq '') { continue }
    $n = 0
    if (-not [int]::TryParse($t, [ref]$n) -or $n -le 0) { Write-Output ("refused: E_INPUT; not a valid object ID: {0}" -f $t); exit 1 }
    $parsedIds += $n
}
[int[]]$IdList = @($parsedIds | Sort-Object -Unique)
if ($IdList.Count -eq 0) { Write-Output 'refused: E_INPUT; -ObjectIds is empty.'; exit 1 }
if ($IdList.Count -gt 500) { Write-Output 'refused: E_INPUT; a batch holds at most 500 objects.'; exit 1 }

# Every requested ID must appear in a search of an allowed class.
$allowed = @{}
foreach ($cid in $AllowedClassIds) { foreach ($it in (Get-ObjectIdsOfClass $cid)) { $allowed[$it.id] = $it.type } }
$notAllowed = @($IdList | Where-Object { -not $allowed.ContainsKey($_) })
if ($notAllowed.Count -gt 0) {
    Write-Output ("refused: E_SCOPE; these IDs are not objects of an allowed test class: {0}" -f ($notAllowed -join ','))
    exit 1
}

Write-Output ("Destroy PERMANENTLY {0} object(s) on testVault. Not reversible. IDs: {1}" -f $IdList.Count, ($IdList -join ','))
Write-Output 'Type testVault to destroy these objects:'
$typed = Read-Host
if ($typed -cne 'testVault') { Write-Output 'refused: confirmation not typed; nothing destroyed.'; exit 1 }

$objIds = New-Object -ComObject MFilesAPI.ObjIDs
foreach ($id in $IdList) {
    $oid = New-Object -ComObject MFilesAPI.ObjID
    $oid.SetIDs([int]$allowed[$id], [int]$id)
    $objIds.Add(-1, $oid)
}
$vault.ObjectOperations.DestroyObjects($objIds)

$result = [ordered]@{ mode = 'Destroy'; vaultGuid = $VaultGuid; destroyedUtc = (Get-Date).ToUniversalTime().ToString('o'); objectIds = $IdList }
$path = Join-Path $OutDir 'destroy.json'
$result | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $path -Encoding utf8
Write-Output "destroyed: $($IdList.Count) object(s)"
Write-Output "report: $path"
exit 0
