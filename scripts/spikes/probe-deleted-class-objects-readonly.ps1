<#
.SYNOPSIS
    READ-ONLY. Lists DELETED (not destroyed) objects whose class is one of -ClassIds on testVault.
    Used to explain an empty class "Virtual Folder" left in M-Files Desktop after a class rollback.
    Prints object type, ID, version and class only. No titles or property values are printed.

.NOTES
    Members and enum values checked by reflection on Interop.MFilesAPI.dll (2026-11-21):
    MFStatusTypeDeleted = 5, MFDatatypeBoolean = 8, MFDatatypeLookup = 9, MFConditionTypeEqual = 1,
    MFBuiltInPropertyDefClass = 100, Expression.DataStatusValueType, SearchForObjectsByConditions.
    Confirm M-Files Admin is online before running (CLAUDE.md hard rule 13).

.EXAMPLE
    pwsh -NoProfile -File .\scripts\spikes\probe-deleted-class-objects-readonly.ps1 -InteropDll .\IngestionPropertiesMfiles\Interop.MFilesAPI.dll
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$InteropDll,
    [int[]]$ClassIds = @(52, 53),
    [string]$ServerHost = 'localhost',
    [string]$Port = '2266'
)

$ErrorActionPreference = 'Stop'
$VaultGuid = '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'

Add-Type -Path (Resolve-Path $InteropDll).Path

$PropClass = 100
$DataTypeLookup = 9
$DataTypeBoolean = 8
$CondEqual = 1
$StatusDeleted = 5
$SearchFlagNone = 0

$server = New-Object -ComObject MFilesAPI.MFilesServerApplication
[void]$server.ConnectAdministrative($null, 1, '', '', '', 'ncacn_ip_tcp', $ServerHost, $Port, $env:COMPUTERNAME)
$vault = $server.LogInToVaultAdministrative($VaultGuid)

function Find-Objects([int]$ClassId, [bool]$Deleted) {
    $conds = New-Object -ComObject MFilesAPI.SearchConditions

    $c1 = New-Object -ComObject MFilesAPI.SearchCondition
    $c1.Expression.DataPropertyValuePropertyDef = $PropClass
    $c1.ConditionType = $CondEqual
    $c1.TypedValue.SetValue($DataTypeLookup, $ClassId)
    $conds.Add(-1, $c1)

    # Deleted = true/false. With an explicit Deleted condition the default "not deleted" filter is replaced.
    $c2 = New-Object -ComObject MFilesAPI.SearchCondition
    $c2.Expression.DataStatusValueType = $StatusDeleted
    $c2.ConditionType = $CondEqual
    $c2.TypedValue.SetValue($DataTypeBoolean, $Deleted)
    $conds.Add(-1, $c2)

    $found = $vault.ObjectSearchOperations.SearchForObjectsByConditions($conds, $SearchFlagNone, $false)
    $rows = @()
    for ($i = 1; $i -le $found.Count; $i++) {
        $ov = $found.Item($i)
        $rows += [pscustomobject]@{ classId = $ClassId; deleted = [bool]$ov.Deleted; type = [int]$ov.ObjVer.Type; id = [int]$ov.ObjVer.ID; version = [int]$ov.ObjVer.Version }
    }
    return ,$rows
}

$total = 0
foreach ($cid in $ClassIds) {
    $live = Find-Objects $cid $false
    $del = Find-Objects $cid $true
    Write-Output ("class {0}: live={1} deleted={2}" -f $cid, $live.Count, $del.Count)
    foreach ($r in $del) { Write-Output ("  deleted: type={0} id={1} version={2}" -f $r.type, $r.id, $r.version) }
    $total += $live.Count + $del.Count
}

if ($total -eq 0) {
    Write-Output 'RESULT: no live or deleted objects in these classes. The Desktop virtual folder is client cache.'
} else {
    Write-Output 'RESULT: objects still reference these classes. Destroy needs a separate approval.'
}
exit 0
