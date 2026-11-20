<#
.SYNOPSIS
    READ-ONLY probe: raw read of Metadata Card Configuration from Named Value Storage on the bridge test vault.
    Part of programmatic_Config_controlScoping.md, Phase 1 (P1-2, P1-4, P1-5). Follows the P1-1 report (2026-11-19 21:45).

.DESCRIPTION
    - Starts from the three Metadata Card namespaces located in P1-1 (type MFConfigurationValue).
    - Reads every key under each namespace IN FULL and saves each value to its own file under
      local\discovery\config-mdcard-<timestamp>\values\ with byte count and SHA-256.
    - Follows names: a string in a value (or a key name) can name a further namespace. Candidates are
      "<ns>.<name>" and "<ns>.<Name>", plus any dotted identifier string found in a value, plus a few
      fixed suffixes (.Resolved, .Resolved.Legacy, .Legacy). Bounded by -MaxNamespaces.
    - Each candidate namespace is tried for every MFNamedValueType.
    - Console output shows namespaces, key names, lengths and hashes only. Values are never printed.
    - Only GetNamedValues is called. No Set or Remove method is called.
    - Writes only under local\discovery\ in the repo root (git-ignored).
    - Refuses to run unless the vault GUID is the bridge test vault.

.EXAMPLE
    pwsh -NoProfile -File .\scripts\spikes\probe-config-mdcard-read-readonly.ps1 -InteropDll .\IngestionPropertiesMfiles\Interop.MFilesAPI.dll
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$InteropDll,
    [string]$VaultGuid = '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}',
    [string]$ServerHost = 'localhost',
    [string]$Port = '2266',
    [int]$MaxNamespaces = 60,
    # Read in full but never expanded (no derived candidates). Default: the Configuration Domains store (P2-1).
    [string[]]$FixedNamespaces = @('M-Files.Configuration.Domains')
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
$OutDir = Join-Path $RepoRoot "local\discovery\config-mdcard-$Stamp"
$ValDir = Join-Path $OutDir 'values'
New-Item -ItemType Directory -Path $ValDir -Force | Out-Null

$Seeds = @(
    'M-Files.Core.MetadataCard.Configuration',
    'M-Files.Core.MetadataCard.Configuration.RuleSets',
    'M-Files.Core.MetadataCard.Configuration.RuleSets.Primary.Resolved.Legacy'
)
$FixedSuffixes = @('Resolved', 'Resolved.Legacy', 'Legacy')
$IdentPattern = '^[A-Za-z0-9_{}\-]+$'
$DottedPattern = '^[A-Za-z0-9_{}\-]+(\.[A-Za-z0-9_{}\-]+)+$'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$Sha = [System.Security.Cryptography.SHA256]::Create()

function Get-Sha256Hex([byte[]]$Bytes) {
    return (($Sha.ComputeHash($Bytes) | ForEach-Object { $_.ToString('X2') }) -join '')
}

function Get-StringLeaves($Node) {
    if ($null -eq $Node) { return }
    if ($Node -is [string]) { $Node; return }
    if ($Node -is [System.Collections.IDictionary]) {
        foreach ($k in $Node.Keys) { [string]$k; Get-StringLeaves $Node[$k] }
        return
    }
    if ($Node -is [System.Collections.IEnumerable]) {
        foreach ($i in $Node) { Get-StringLeaves $i }
    }
}

function Get-TitleCase([string]$s) {
    if ($s.Length -eq 0) { return $s }
    return $s.Substring(0, 1).ToUpperInvariant() + $s.Substring(1)
}

$report = [ordered]@{
    probe       = 'config-mdcard-read-readonly'
    startedUtc  = (Get-Date).ToUniversalTime().ToString('o')
    vaultGuid   = $VaultGuid
    outDir      = $OutDir
    tried       = @()
    values      = @()
    capped      = $false
}

# 1. Load the interop assembly and read the enum from it.
Add-Type -Path (Resolve-Path $InteropDll).Path
$enumType = [MFilesAPI.MFNamedValueType]
$types = @(foreach ($n in [enum]::GetNames($enumType)) { [pscustomobject]@{ name = $n; value = [int]$enumType::$n } })

# 2. Connect (read-only admin session, same pattern as probe-config-nvs-readonly.ps1).
$server = New-Object -ComObject MFilesAPI.MFilesServerApplication
[void]$server.ConnectAdministrative($null, 1, '', '', '', 'ncacn_ip_tcp', $ServerHost, $Port, $env:COMPUTERNAME)
$vault = $server.LogInToVaultAdministrative($VaultGuid)
$nvsOps = $vault.NamedValueStorageOperations

# 3. Breadth-first walk over candidate namespaces.
$queue = New-Object System.Collections.Generic.Queue[string]
$seen = New-Object System.Collections.Generic.HashSet[string]
foreach ($s in $Seeds) { if ($seen.Add($s)) { $queue.Enqueue($s) } }
$fileIndex = 0

$fixedQueue = New-Object System.Collections.Generic.Queue[string]
foreach ($f in $FixedNamespaces) { if ($f -and $seen.Add($f)) { $fixedQueue.Enqueue($f) } }

while ($queue.Count -gt 0 -or $fixedQueue.Count -gt 0) {
    $isFixed = $fixedQueue.Count -gt 0
    if ($isFixed) {
        $ns = $fixedQueue.Dequeue()
    } else {
        if (($report.tried | Where-Object { -not $_.fixed }).Count -ge $MaxNamespaces) { $report.capped = $true; break }
        $ns = $queue.Dequeue()
    }
    $nsRow = [ordered]@{ namespace = $ns; fixed = $isFixed; hitTypes = @(); errors = @() }
    $derived = New-Object System.Collections.Generic.List[string]

    foreach ($t in $types) {
        try {
            $nv = $nvsOps.GetNamedValues($t.value, $ns)
            $names = @($nv.Names)
        } catch {
            $nsRow.errors += "$($t.name): $($_.Exception.Message)"
            continue
        }
        if ($names.Count -eq 0) { continue }
        $nsRow.hitTypes += $t.name

        foreach ($k in $names) {
            $key = [string]$k
            $val = [string]$nv.Value($key)
            $bytes = $Utf8NoBom.GetBytes($val)
            $fileIndex++
            $fileName = ('{0:D3}.txt' -f $fileIndex)
            [IO.File]::WriteAllBytes((Join-Path $ValDir $fileName), $bytes)

            $row = [ordered]@{
                file = "values\$fileName"; namespace = $ns; type = $t.name; typeValue = $t.value; key = $key
                chars = $val.Length; bytes = $bytes.Length; sha256 = (Get-Sha256Hex $bytes)
                json = $false; topLevel = @()
            }
            $obj = $null
            try { $obj = $val | ConvertFrom-Json -AsHashtable -Depth 200 } catch { $obj = $null }
            if ($null -ne $obj -and ($obj -is [System.Collections.IDictionary] -or $obj -is [System.Collections.IList])) {
                $row.json = $true
                if ($obj -is [System.Collections.IDictionary]) { $row.topLevel = @($obj.Keys | ForEach-Object { [string]$_ }) }
            }
            $report.values += $row

            # Names to follow: the key itself, and every string leaf of the value.
            $leaves = @($key)
            if ($row.json) { $leaves += @(Get-StringLeaves $obj) } else { $leaves += $val }
            foreach ($leaf in $leaves) {
                if ([string]::IsNullOrEmpty($leaf) -or $leaf.Length -gt 200) { continue }
                if ($leaf -match $DottedPattern -and $leaf -match '\.') { $derived.Add($leaf) }
                if ($leaf -match $IdentPattern -and $leaf.Length -le 64 -and -not $leaf.StartsWith('__')) {
                    $derived.Add("$ns.$leaf")
                    $derived.Add("$ns.$(Get-TitleCase $leaf)")
                }
            }
        }
    }
    if (-not $isFixed) {
        foreach ($sfx in $FixedSuffixes) { $derived.Add("$ns.$sfx") }
        foreach ($d in $derived) { if ($seen.Add($d)) { $queue.Enqueue($d) } }
    }
    $report.tried += $nsRow
}

# 4. Save and summarise (names, lengths and hashes only).
$report.finishedUtc = (Get-Date).ToUniversalTime().ToString('o')
$report.notTried = @($queue.ToArray())
$reportPath = Join-Path $OutDir 'config-mdcard-read.json'
$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $reportPath -Encoding utf8

Write-Output "namespaces tried: $($report.tried.Count) (capped: $($report.capped); queued not tried: $($report.notTried.Count))"
Write-Output "values saved: $($report.values.Count)"
foreach ($v in $report.values) {
    Write-Output ("  {0} | {1} | {2} | key={3} | bytes={4} | json={5} | sha256={6}" -f $v.file, $v.namespace, $v.type, $v.key, $v.bytes, $v.json, $v.sha256)
}
Write-Output "report: $reportPath"
exit 0
