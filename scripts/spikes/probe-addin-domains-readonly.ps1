<#
.SYNOPSIS
    READ-ONLY probe: reads the Domains entries of the two add-ins Harry installed (Property Calculator v2 and
    SQL Query Vault Application). Part of programmatic_Config_controlScoping.md (Other Applications scope rule).

.DESCRIPTION
    - Reads the entries under M-Files.Configuration.Domains (type MFConfigurationValue). No writes.
    - Calls an entry only if its read method starts with an allowed prefix (default: the two add-ins above).
      Every other entry is listed by method name only, so its owner can be identified. It is not called.
    - Step 1 (always): GetDomain with the entry's own parameters. Saves the raw response locally.
    - Step 2 (only with -ReadConfiguration): calls one read operation named by GetDomain. The operation name must
      start with "Get". Anything else is refused.
    - Saves raw responses under local\discovery\addin-domains-<timestamp>\. Console shows names, sizes,
      hashes and flags only. Values are never printed.
    - Refuses to run unless the vault GUID is the bridge test vault.

.EXAMPLE
    pwsh -NoProfile -File .\scripts\spikes\probe-addin-domains-readonly.ps1 -InteropDll .\IngestionPropertiesMfiles\Interop.MFilesAPI.dll
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$InteropDll,
    [string]$VaultGuid = '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}',
    [string]$ServerHost = 'localhost',
    [string]$Port = '2266',
    [string[]]$AllowedMethodPrefixes = @('ConsultingPropertyCalculator.', 'Docned.SQL.VaultApplication.'),
    [switch]$ReadConfiguration
)

$ErrorActionPreference = 'Stop'
$ExpectedVaultGuid = [guid]'{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'
$parsed = [guid]::Empty
if (-not [guid]::TryParse($VaultGuid, [ref]$parsed) -or $parsed -ne $ExpectedVaultGuid) {
    Write-Output 'refused: E_TARGET; this probe runs only against testVault.'
    exit 1
}

$RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$OutDir = Join-Path $RepoRoot "local\discovery\addin-domains-$Stamp"
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
$Utf8NoBom = [Text.UTF8Encoding]::new($false)

function Get-Sha256([string]$Text) {
    $bytes = $Utf8NoBom.GetBytes($Text)
    return ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes))).Replace('-', '')
}

# Read operation names declared by GetDomain: source.read.params[2] of each top-level section
# (configuration, schema, statusDashboard, commands, statusSummary). Only "Get*" names are kept.
# Commands (actions such as ClearActiveTasks) are listed by name only and never called.
$ReadSections = @('configuration', 'schema', 'statusDashboard', 'commands', 'statusSummary')
function Get-DeclaredReadOperations($Domain) {
    $names = [System.Collections.Generic.List[string]]::new()
    foreach ($s in $ReadSections) {
        if ($Domain.Contains($s) -and $Domain[$s].Contains('source') -and $Domain[$s]['source'].Contains('read')) {
            $p = @($Domain[$s]['source']['read']['params'])
            if ($p.Count -ge 3 -and ([string]$p[2]) -like 'Get*') { $names.Add([string]$p[2]) }
        }
    }
    return @($names | Sort-Object -Unique)
}

Add-Type -Path (Resolve-Path $InteropDll).Path

$server = New-Object -ComObject MFilesAPI.MFilesServerApplication
[void]$server.ConnectAdministrative($null, 1, '', '', '', 'ncacn_ip_tcp', $ServerHost, $Port, $env:COMPUTERNAME)
$vault = $server.LogInToVaultAdministrative($VaultGuid)

$domains = $vault.NamedValueStorageOperations.GetNamedValues(3, 'M-Files.Configuration.Domains')
$entryKeys = @($domains.Names)

$report = [ordered]@{
    probe      = 'addin-domains-readonly'
    startedUtc = (Get-Date).ToUniversalTime().ToString('o')
    vaultGuid  = $VaultGuid
    readConfiguration = [bool]$ReadConfiguration
    entries    = @()
}

foreach ($k in $entryKeys) {
    $key = [string]$k
    $row = [ordered]@{ key = $key.Substring(0, [Math]::Min(8, $key.Length)); called = $false }
    try {
        $entry = ([string]$domains.Value($k)) | ConvertFrom-Json -AsHashtable
        $method = [string]$entry['source']['read']['method']
        $params = @($entry['source']['read']['params'])
    } catch {
        $row.note = 'entry not parseable; not called'
        $report.entries += $row
        continue
    }
    $row.method = $method

    $allowed = $false
    foreach ($p in $AllowedMethodPrefixes) { if ($method.StartsWith($p, [StringComparison]::Ordinal)) { $allowed = $true } }
    if (-not $allowed) {
        $row.note = 'not an allowed add-in; not called (owner to be identified)'
        $report.entries += $row
        continue
    }

    # Step 1: GetDomain with the entry's own parameters.
    $domainRaw = [string]$vault.ExtensionMethodOperations.ExecuteVaultExtensionMethod($method, (ConvertTo-Json -InputObject $params -Compress -Depth 5))
    [IO.File]::WriteAllText((Join-Path $OutDir "getdomain-$($row.key).json"), $domainRaw, $Utf8NoBom)
    $row.getDomainBytes = $Utf8NoBom.GetByteCount($domainRaw)
    $row.getDomainSha256 = Get-Sha256 $domainRaw
    $row.called = $true

    try {
        $domainObj = $domainRaw | ConvertFrom-Json -AsHashtable
        $row.getOperationsNamed = Get-DeclaredReadOperations $domainObj
    } catch {
        $row.getOperationsNamed = @()
        $row.note = 'GetDomain response not parseable as JSON; no operation read'
    }

    # Step 2: GetConfiguration only, and only with -ReadConfiguration.
    if ($ReadConfiguration -and ($row.getOperationsNamed -contains 'GetConfiguration')) {
        $op = 'GetConfiguration'
        $cfgParams = @($params[0], $params[1], $op)
        $cfgRaw = [string]$vault.ExtensionMethodOperations.ExecuteVaultExtensionMethod($method, (ConvertTo-Json -InputObject $cfgParams -Compress -Depth 5))
        [IO.File]::WriteAllText((Join-Path $OutDir "configuration-$($row.key).json"), $cfgRaw, $Utf8NoBom)
        $row.readOperationCalled = $op
        $row.configBytes = $Utf8NoBom.GetByteCount($cfgRaw)
        $row.configSha256 = Get-Sha256 $cfgRaw
        try {
            $cfgObj = $cfgRaw | ConvertFrom-Json -AsHashtable
            $row.parses = $true
            $row.topLevel = if ($cfgObj -is [System.Collections.IDictionary]) { @($cfgObj.Keys | ForEach-Object { [string]$_ }) } else { @('(not an object)') }
        } catch {
            $row.parses = $false
        }
    }
    $report.entries += $row
}

$report.finishedUtc = (Get-Date).ToUniversalTime().ToString('o')
$reportPath = Join-Path $OutDir 'addin-domains-readonly.json'
$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $reportPath -Encoding utf8

Write-Output "domain entries: $($report.entries.Count)"
foreach ($e in $report.entries) {
    Write-Output ("entry {0}: method={1} called={2} getOps={3} configBytes={4} note={5}" -f $e.key, $e.method, $e.called, (@($e.getOperationsNamed) -join ','), $e.configBytes, $e.note)
}
Write-Output "report: $reportPath"
Write-Output "raw responses saved locally only, in: $OutDir"
exit 0
