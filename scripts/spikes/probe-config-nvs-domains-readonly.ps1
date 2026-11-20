<#
.SYNOPSIS
    READ-ONLY probe, follow-up to probe-config-nvs-readonly.ps1.
    Parses the M-Files.Configuration.Domains entries (type ConfigurationValue) and probes the namespaces they name.
    Part of programmatic_Config_controlScoping.md, Phase 1 (P1-1).

.DESCRIPTION
    - Reads every key under M-Files.Configuration.Domains for type MFConfigurationValue.
    - Parses each value as JSON in memory. Records the STRUCTURE only: key paths and value types.
    - A string value is recorded only if its key name is not secret-like and the string looks like an
      identifier (namespace, id, name, type). Anything else is recorded as "<type, length>".
    - Each namespace-like string found becomes a candidate. Candidates (plus -ExtraNamespaces) are probed
      with GetNamedValues for every MFNamedValueType. Only key NAMES and value LENGTHS are recorded.
    - Only GetNamedValues is called. No Set or Remove method is called.
    - Writes only under local\discovery\<timestamp>\ in the repo root.
    - Refuses to run unless the vault GUID is the bridge test vault.

.EXAMPLE
    pwsh -File .\scripts\spikes\probe-config-nvs-domains-readonly.ps1 -InteropDll .\IngestionPropertiesMfiles\Interop.MFilesAPI.dll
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

$DomainsNamespace = 'M-Files.Configuration.Domains'
$SecretKeyPattern = '(?i)(pass|pwd|secret|token|key|credential|connection|conn|auth|cert|sas)'
$IdentifierPattern = '^[A-Za-z0-9_{}\-]+([.:/][A-Za-z0-9_{}\-]+)*$'
$NamespacePattern = '^[A-Za-z][A-Za-z0-9_\-]*(\.[A-Za-z0-9_\-]+)+$'

$RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$OutDir = Join-Path $RepoRoot "local\discovery\config-nvs-domains-$Stamp"
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

$report = [ordered]@{
    probe          = 'config-nvs-domains-readonly'
    startedUtc     = (Get-Date).ToUniversalTime().ToString('o')
    vaultGuid      = $VaultGuid
    domainEntries  = @()
    namespacesFound = @()
    candidates     = @()
    hits           = @()
    errors         = @()
}

# Walk a parsed JSON node. Record path, type and (only when safe) a short identifier value.
function Get-JsonShape {
    param($Node, [string]$Path, [System.Collections.Generic.List[object]]$Rows, [System.Collections.Generic.HashSet[string]]$Namespaces)
    if ($null -eq $Node) {
        $Rows.Add([ordered]@{ path = $Path; type = 'null' }); return
    }
    if ($Node -is [System.Management.Automation.PSCustomObject]) {
        foreach ($p in $Node.PSObject.Properties) {
            Get-JsonShape -Node $p.Value -Path "$Path.$($p.Name)" -Rows $Rows -Namespaces $Namespaces
        }
        return
    }
    if ($Node -is [System.Array]) {
        $Rows.Add([ordered]@{ path = $Path; type = 'array'; count = $Node.Count })
        for ($i = 0; $i -lt $Node.Count; $i++) {
            Get-JsonShape -Node $Node[$i] -Path "$Path[$i]" -Rows $Rows -Namespaces $Namespaces
        }
        return
    }
    if ($Node -is [string]) {
        $leaf = ($Path -split '\.')[-1]
        $row = [ordered]@{ path = $Path; type = 'string'; length = $Node.Length }
        if ($leaf -notmatch $SecretKeyPattern -and $Node.Length -le 200 -and $Node -match $IdentifierPattern) {
            $row.value = $Node
            if ($Node -match $NamespacePattern) { [void]$Namespaces.Add($Node) }
        }
        $Rows.Add($row); return
    }
    $Rows.Add([ordered]@{ path = $Path; type = $Node.GetType().Name; value = "$Node" })
}

# 1. Load the interop assembly and read the enum from it.
Add-Type -Path (Resolve-Path $InteropDll).Path
$enumType = [MFilesAPI.MFNamedValueType]
$enumValues = @(foreach ($n in [enum]::GetNames($enumType)) { [ordered]@{ name = $n; value = [int]$enumType::$n } })
$configType = [int][MFilesAPI.MFNamedValueType]::MFConfigurationValue

# 2. Connect (read-only admin session, same pattern as probe-config-nvs-readonly.ps1).
$server = New-Object -ComObject MFilesAPI.MFilesServerApplication
[void]$server.ConnectAdministrative($null, 1, '', '', '', 'ncacn_ip_tcp', $ServerHost, $Port, $env:COMPUTERNAME)
$vault = $server.LogInToVaultAdministrative($VaultGuid)
$nvsOps = $vault.NamedValueStorageOperations

# 3. Parse the Domains entries. Values stay in memory; only the shape is recorded.
$nsSet = New-Object 'System.Collections.Generic.HashSet[string]'
$domains = $nvsOps.GetNamedValues($configType, $DomainsNamespace)
foreach ($k in @($domains.Names)) {
    $entry = [ordered]@{ key = [string]$k }
    try {
        $raw = [string]$domains.Value($k)
        $entry.valueLength = $raw.Length
        $rows = New-Object 'System.Collections.Generic.List[object]'
        $obj = $raw | ConvertFrom-Json
        Get-JsonShape -Node $obj -Path '$' -Rows $rows -Namespaces $nsSet
        $entry.shape = $rows.ToArray()
    } catch {
        $entry.parseError = "$($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber): $($_.InvocationInfo.Line.Trim()))"
        if ($rows) { $entry.partialShape = $rows.ToArray() }
    }
    $report.domainEntries += $entry
}
$report.namespacesFound = @($nsSet | Sort-Object)

# 4. Probe each discovered namespace, plus extras, under every type. Names and lengths only.
$namespaces = @(@($nsSet) + $ExtraNamespaces | Where-Object { $_ } | Sort-Object -Unique)
foreach ($ns in $namespaces) {
    foreach ($ev in $enumValues) {
        $row = [ordered]@{ type = $ev.value; typeName = $ev.name; namespace = $ns }
        try {
            $nv = $nvsOps.GetNamedValues($ev.value, $ns)
            $names = @($nv.Names)
            $row.keyCount = $names.Count
            $row.keys = @(foreach ($n in $names) {
                $len = try { ([string]$nv.Value($n)).Length } catch { -1 }
                [ordered]@{ key = [string]$n; valueLength = $len }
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
$reportPath = Join-Path $OutDir 'config-nvs-domains-readonly.json'
$report | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $reportPath -Encoding utf8

Write-Output "domain entries read: $($report.domainEntries.Count)"
Write-Output "namespaces found in domain entries: $($report.namespacesFound.Count)"
foreach ($n in $report.namespacesFound) { Write-Output "  ns: $n" }
Write-Output "candidate pairs tried: $($report.candidates.Count)"
Write-Output "pairs with keys: $($report.hits.Count)"
foreach ($h in $report.hits) { Write-Output "  hit: type $($h.type) $($h.namespace) keys=$($h.keyCount)" }
Write-Output "report: $reportPath"
exit 0
