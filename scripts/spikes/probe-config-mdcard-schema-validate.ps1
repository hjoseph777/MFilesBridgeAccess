<#
.SYNOPSIS
    Level 2.5 probe (no save): read the Metadata Card configuration schema, and validate a candidate
    configuration on the server without saving it. Part of programmatic_Config_controlPhase2Scoping.md.

.DESCRIPTION
    Uses the Admin domain calls returned by GetDomain (see probe-config-mdcard-domain-readonly.ps1):
      -Mode Schema   : GetConfiguration (before), GetSchema, GetConfiguration (after).
      -Mode Validate : GetConfiguration (before), Validate(candidate text), GetConfiguration (after).
    Every run compares the before and after configuration hashes, to show that nothing was saved.

    Guards:
      - Refuses any vault GUID except testVault.
      - Calls only definitions whose method is MFiles.VaultSettings.BuiltInVaultExtensionMethod and whose
        operation param is in the allow list: GetDomain, GetConfiguration, GetSchema, Validate.
        configuration.write (SaveConfiguration) is never called. Any other operation stops the run.
      - Writes only under local\discovery\config-mdcard-l25-<timestamp>\.
    Console output: names, sizes, hashes and the validation findings summary. Configuration values are not printed.

.EXAMPLE
    pwsh -NoProfile -File .\scripts\spikes\probe-config-mdcard-schema-validate.ps1 -InteropDll .\IngestionPropertiesMfiles\Interop.MFilesAPI.dll -Mode Schema
    pwsh -NoProfile -File .\scripts\spikes\probe-config-mdcard-schema-validate.ps1 -InteropDll .\IngestionPropertiesMfiles\Interop.MFilesAPI.dll -Mode Validate -CandidateFile .\local\discovery\candidate.json
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$InteropDll,
    [Parameter(Mandatory = $true)][ValidateSet('Schema', 'Validate')][string]$Mode,
    [string]$CandidateFile,
    [string]$VaultGuid = '{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}',
    [string]$ServerHost = 'localhost',
    [string]$Port = '2266'
)

$ErrorActionPreference = 'Stop'
$ExpectedVaultGuid = [guid]'{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'   # testVault, per bridge-approve.ps1
$parsed = [guid]::Empty
if (-not [guid]::TryParse($VaultGuid, [ref]$parsed) -or $parsed -ne $ExpectedVaultGuid) {
    Write-Output 'refused: E_TARGET; this probe runs only against testVault.'
    exit 1
}
if ($Mode -eq 'Validate' -and (-not $CandidateFile -or -not (Test-Path -LiteralPath $CandidateFile))) {
    Write-Output 'refused: -Mode Validate needs an existing -CandidateFile.'
    exit 1
}

$BuiltInMethod = 'MFiles.VaultSettings.BuiltInVaultExtensionMethod'
$AllowedOps = @('GetDomain', 'GetConfiguration', 'GetSchema', 'Validate')

$RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$OutDir = Join-Path $RepoRoot "local\discovery\config-mdcard-l25-$Stamp"
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$Sha = [System.Security.Cryptography.SHA256]::Create()

function Get-Hash([string]$Text) {
    return (($Sha.ComputeHash($Utf8NoBom.GetBytes($Text)) | ForEach-Object { $_.ToString('X2') }) -join '')
}
function Save-Text([string]$Name, [string]$Text) {
    [IO.File]::WriteAllBytes((Join-Path $OutDir $Name), $Utf8NoBom.GetBytes($Text))
    Write-Output ("saved {0}: {1} bytes, sha256 {2}" -f $Name, $Utf8NoBom.GetByteCount($Text), (Get-Hash $Text))
}
function Get-Src($Def) { if ($Def -is [System.Collections.IDictionary] -and $Def['source']) { return $Def['source'] } return $Def }

# Call a server-defined read definition, after the guard checks. $Text goes into the index named by map.text.
function Invoke-Definition($Def, [string]$Text) {
    if ($null -eq $Def) { throw 'guard: missing definition' }
    if ($Def['method'] -ne $BuiltInMethod) { throw "guard: method '$($Def['method'])' not allowed" }
    $params = [System.Collections.ArrayList]@($Def['params'])
    $op = [string]$params[1]
    if ($params[0] -ne 'MetadataCard' -or $AllowedOps -notcontains $op) { throw "guard: operation '$op' not allowed" }
    $map = $Def['map']
    if ($map) {
        foreach ($k in @($map.Keys)) {
            if ($k -ne 'text') { throw "guard: map key '$k' not supported" }
            $idx = [int]$map['text']
            while ($params.Count -le $idx) { [void]$params.Add($null) }
            $params[$idx] = $Text
        }
    }
    $paramJson = ConvertTo-Json @($params) -Compress -Depth 5
    return $script:ops.ExecuteVaultExtensionMethod($Def['method'], $paramJson)
}

# 1. Connect (read-only admin session, same pattern as the other probes).
Add-Type -Path (Resolve-Path $InteropDll).Path
$server = New-Object -ComObject MFilesAPI.MFilesServerApplication
[void]$server.ConnectAdministrative($null, 1, '', '', '', 'ncacn_ip_tcp', $ServerHost, $Port, $env:COMPUTERNAME)
$vault = $server.LogInToVaultAdministrative($VaultGuid)
$script:ops = $vault.ExtensionMethodOperations

# 2. GetDomain and the definitions.
$domainJson = Invoke-Definition @{ method = $BuiltInMethod; params = @('MetadataCard', 'GetDomain') } $null
$domain = $domainJson | ConvertFrom-Json -AsHashtable -Depth 200
$confRead = (Get-Src $domain['configuration'])['read']
$schemaRead = (Get-Src $domain['schema'])['read']
$validateRead = (Get-Src $domain['validation'])['read']

# 3. Before-image.
$before = Invoke-Definition $confRead $null
Save-Text 'configuration-before.json' $before

# 4. Mode action.
if ($Mode -eq 'Schema') {
    $schema = Invoke-Definition $schemaRead $null
    Save-Text 'schema.json' $schema
} else {
    $candidate = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $CandidateFile).Path, $Utf8NoBom)
    try { $null = $candidate | ConvertFrom-Json -AsHashtable -Depth 200 } catch { Write-Output 'refused: candidate is not valid JSON.'; exit 1 }
    Save-Text 'candidate.json' $candidate
    $result = Invoke-Definition $validateRead $candidate
    Save-Text 'validate-result.json' ([string]$result)
    try {
        $r = ([string]$result) | ConvertFrom-Json -AsHashtable -Depth 200
        $items = @($r)
        if ($r -is [System.Collections.IDictionary]) { Write-Output ("validate result keys: {0}" -f (@($r.Keys) -join ', ')) }
        else { Write-Output ("validate findings: {0}" -f $items.Count) }
        foreach ($f in $items) {
            if ($f -is [System.Collections.IDictionary]) {
                Write-Output ("  type={0} | path={1} | {2}" -f $f['type'], $f['path'], ([string]$f['description']).Split("`n")[0])
            }
        }
    } catch {
        Write-Output 'validate result is not JSON; see validate-result.json.'
    }
}

# 5. After-image: proves nothing was saved.
$after = Invoke-Definition $confRead $null
Save-Text 'configuration-after.json' $after
$same = (Get-Hash $before) -eq (Get-Hash $after)
Write-Output ("configuration unchanged by this run: {0}" -f $same)
Write-Output "output: $OutDir"
if (-not $same) { exit 4 }
exit 0
