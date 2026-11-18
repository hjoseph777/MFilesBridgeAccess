$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
. (Join-Path $PSScriptRoot 'diag-property-views.ps1')
$script:checks = 0
function Assert-Test([string]$Label, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Label" }
    $script:checks++
    Write-Output "PASS: $Label"
}

Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
namespace PropertyViewsFake {
    public static class Audit {
        public static List<string> Calls = new List<string>();
        public static string Fail;
        public static T Read<T>(string name, T value) {
            Calls.Add(name);
            if (Fail == name) throw new COMException("password=ZZ_SPIKE_PRIVATE <bin>ZZ_SPIKE_BLOB</bin>", unchecked((int)0x80070005));
            return value;
        }
        public static string Forbidden() { throw new Exception("Forbidden native getter."); }
    }
    public class Property {
        public int RawID;
        public string RawName;
        public Property(int id, string name) { RawID=id; RawName=name; }
        public int ID { get { return Audit.Read("Property.ID",RawID); } }
        public string Name { get {
            if (RawID == 1) return Audit.Forbidden();
            return Audit.Read("Property.Name",RawName);
        } }
        private bool Flag(string name) {
            if (RawID == 1) throw new Exception("Common property flag was read.");
            return Audit.Read("Property."+name,RawID == 3);
        }
        public bool BasedOnValueList { get { return Flag("BasedOnValueList"); } }
        public bool Predefined { get { return Flag("Predefined"); } }
        public bool ThisIsOwnerPD { get { return Flag("ThisIsOwnerPD"); } }
        public bool ThisIsDefaultPD { get { return Flag("ThisIsDefaultPD"); } }
        public bool AllObjectTypes { get { return Flag("AllObjectTypes"); } }
        public bool SortAscending { get { return Flag("SortAscending"); } }
        public bool ThisIsConflictPD { get { return Flag("ThisIsConflictPD"); } }
        public bool AllowedAsGroupingLevel { get { return Flag("AllowedAsGroupingLevel"); } }
        public bool ObjectsSearchableByThisProperty { get { return Flag("ObjectsSearchableByThisProperty"); } }
        public bool HistoryVersionsSearchableByThisProperty { get { return Flag("HistoryVersionsSearchableByThisProperty"); } }
        public int UpdateType { get { return Audit.Read("Property.UpdateType",0); } }
        public int AutomaticValueType { get { return Audit.Read("Property.AutomaticValueType",0); } }
        public string AutomaticValue { get { return Audit.Forbidden(); } }
        public string AutomaticValueDefinition { get { return Audit.Forbidden(); } }
        public string AccessControlList { get { return Audit.Forbidden(); } }
        public string StaticFilter { get { return Audit.Forbidden(); } }
        public string SetProperty() { return Audit.Forbidden(); }
    }
    public class Admin {
        public Property Raw;
        public Admin(Property value) { Raw=value; }
        public Property PropertyDef { get { return Audit.Read("Admin.PropertyDef",Raw); } }
        public bool AllowAutomaticPermissions { get { return Audit.Read("Admin.AllowAutomaticPermissions",false); } }
        public string AutomaticValue { get { return Audit.Forbidden(); } }
        public string Validation { get { return Audit.Forbidden(); } }
        public string SemanticAliases { get { return Audit.Forbidden(); } }
        public string NamedValueNamespaces { get { return Audit.Forbidden(); } }
    }
    public class Operations {
        public Property[] Basic;
        public Admin[] Administrative;
        public Property[] GetPropertyDefs() { return Audit.Read("GetPropertyDefs",Basic); }
        public Admin[] GetPropertyDefsAdmin() { return Audit.Read("GetPropertyDefsAdmin",Administrative); }
        public string UpdatePropertyDef() { return Audit.Forbidden(); }
    }
    public class Vault {
        public string RawName = "testVault";
        public Operations Ops = new Operations();
        public string Name { get { return Audit.Read("Vault.Name",RawName); } }
        public Operations PropertyDefOperations { get { return Audit.Read("Vault.PropertyDefOperations",Ops); } }
        public string NamedValueStorageOperations { get { return Audit.Forbidden(); } }
    }
}
'@

function New-Fixture {
    [PropertyViewsFake.Audit]::Calls.Clear()
    [PropertyViewsFake.Audit]::Fail = $null
    $vault = [PropertyViewsFake.Vault]::new()
    $common = [PropertyViewsFake.Property]::new(1, 'ZZ_SPIKE_COMMON')
    $vault.Ops.Basic = @($common, [PropertyViewsFake.Property]::new(2, 'ZZ_SPIKE_Name of title'))
    $vault.Ops.Administrative = @(
        [PropertyViewsFake.Admin]::new($common),
        [PropertyViewsFake.Admin]::new([PropertyViewsFake.Property]::new(3, 'password=ZZ_SPIKE_PRIVATE')))
    return $vault
}

function Assert-Failure([string]$Label, [scriptblock]$Action, [string]$Stage) {
    $failure = $null
    try { & $Action | Out-Null } catch { $failure = $_.Exception }
    Assert-Test "$Label refuses the operation" ($null -ne $failure)
    Assert-Test "$Label names its stage" ((Get-DiscoveryFatalError $failure).stage -ceq $Stage)
    Assert-Test "$Label withholds names, paths and blobs" (
        (Format-DiscoveryFatalError $failure) -notmatch 'ZZ_SPIKE_PRIVATE|ZZ_SPIKE_BLOB|<bin>|password=|[A-Za-z]:\\')
}

$script:tempRoot = Join-Path ([IO.Path]::GetTempPath()) ('bridge-propertyviews10e-' + [guid]::NewGuid())
[void][IO.Directory]::CreateDirectory($script:tempRoot)
$junction = Join-Path $script:tempRoot 'junction-root'
try {
    $catalog = Get-PropertyViewFlagCatalog
    $assembly = [Reflection.Assembly]::LoadFrom((Join-Path $repoRoot 'IngestionPropertiesMfiles\Interop.MFilesAPI.dll'))
    foreach ($pair in @(@('propertyDef','IPropertyDef'), @('propertyDefAdmin','IPropertyDefAdmin'))) {
        foreach ($flag in $catalog[$pair[0]]) {
            $member = $assembly.GetType("MFilesAPI.$($pair[1])", $true).GetProperty($flag.name)
            Assert-Test "selected $($pair[0]).$($flag.name) is a reflected safe scalar getter" (
                $member.CanRead -and ($member.PropertyType -eq [bool] -or $member.PropertyType.IsEnum))
        }
    }
    $vault = New-Fixture
    $result = Invoke-PropertyViewDiagnostic 'testVault' $script:tempRoot { @{ Vault = $vault } }
    Assert-Test 'each native list method runs once' (
        @([PropertyViewsFake.Audit]::Calls | Where-Object { $_ -eq 'GetPropertyDefs' }).Count -eq 1 -and
        @([PropertyViewsFake.Audit]::Calls | Where-Object { $_ -eq 'GetPropertyDefsAdmin' }).Count -eq 1)
    $allowed = @('Vault.Name','Vault.PropertyDefOperations','GetPropertyDefs','GetPropertyDefsAdmin',
        'Property.ID','Property.Name','Admin.PropertyDef') +
        @($catalog.propertyDef | ForEach-Object { 'Property.' + $_.name }) +
        @($catalog.propertyDefAdmin | ForEach-Object { 'Admin.' + $_.name })
    Assert-Test 'native call log contains only both list methods and reflected getters' (
        @([PropertyViewsFake.Audit]::Calls | Where-Object { $_ -cnotin $allowed }).Count -eq 0)
    Assert-Test 'difference counts cover both directions and common properties' (
        $result.counts.basic -eq 2 -and $result.counts.admin -eq 2 -and
        $result.counts.onlyBasic -eq 1 -and $result.counts.onlyAdmin -eq 1)
    Assert-Test 'relative folder has fixed diagnostic area and generated GUID' (
        $result.folder -cmatch '^local\\discovery-diag\\[0-9a-f-]{36}$')
    $folder = Join-Path $script:tempRoot $result.folder
    $files = [IO.Directory]::GetFiles($folder)
    Assert-Test 'exactly one fixed JSON file is written' (
        $files.Count -eq 1 -and [IO.Path]::GetFileName($files[0]) -ceq 'property-views.json')
    $bytes = [IO.File]::ReadAllBytes($files[0])
    Assert-Test 'JSON has no UTF-8 BOM' (-not ($bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191))
    $text = [Text.Encoding]::UTF8.GetString($bytes)
    $saved = $text | ConvertFrom-Json
    Assert-Test 'saved schema carries the compared view counts and run identity' (
        $saved.schemaVersion -ceq '1.0' -and $saved.vault -ceq 'testVault' -and $saved.status -ceq 'complete' -and
        $saved.runId -eq [IO.Path]::GetFileName($folder) -and $saved.counts.unavailableFlags -eq 0)
    Assert-Test 'saved differences retain IDs, long labels and whole-label redaction' (
        $saved.onlyBasic[0].id -eq 2 -and $saved.onlyBasic[0].name -ceq 'ZZ_SPIKE_Name of title' -and
        $saved.onlyAdmin[0].id -eq 3 -and $saved.onlyAdmin[0].name -ceq '[redacted]')
    Assert-Test 'native false and true flags do not become missing values' (
        $saved.onlyBasic[0].propertyDefFlags.values.Predefined.value -ceq $false -and
        $saved.onlyAdmin[0].propertyDefFlags.values.Predefined.value -ceq $true)
    Assert-Test 'enum flag includes the number and reflected name' (
        $saved.onlyAdmin[0].propertyDefFlags.values.AutomaticValueType.value.number -eq 0 -and
        $saved.onlyAdmin[0].propertyDefFlags.values.AutomaticValueType.value.name -ceq 'MFAutomaticValueTypeNone')
    Assert-Test 'missing admin envelope is explicit and never fetched by ID' (
        $saved.onlyBasic[0].propertyDefAdminFlags.status -ceq 'notPresent' -and
        $saved.onlyAdmin[0].propertyDefAdminFlags.values.AllowAutomaticPermissions.value -ceq $false)
    Assert-Test 'no secret payload or configuration value enters JSON' ($text -notmatch 'ZZ_SPIKE_PRIVATE|ZZ_SPIKE_BLOB|<bin>|password=')

    $vault = New-Fixture
    $demoValue = ((('ZZ_SPIKE_Qiana Vale' -replace '^ZZ_SPIKE_', '') -split ' ' |
        ForEach-Object { $_.Substring(0, 1) }) -join '').ToLowerInvariant()
    $vault.Ops.Basic[1].RawName = $demoValue
    $redacted = Invoke-PropertyViewDiagnostic 'testVault' $script:tempRoot { @{ Vault = $vault } }
    $redactedFile = Join-Path (Join-Path $script:tempRoot $redacted.folder) 'property-views.json'
    $redactedText = [IO.File]::ReadAllText($redactedFile)
    Assert-Test 'new command redacts a whole-label demo pair in its saved differences' (
        ($redactedText | ConvertFrom-Json).onlyBasic[0].name -ceq '[redacted]' -and
        $redactedText -notmatch ('"name"\s*:\s*"' + [regex]::Escape($demoValue) + '"'))

    $vault = New-Fixture
    [PropertyViewsFake.Audit]::Fail = 'Property.Predefined'
    $partial = Invoke-PropertyViewDiagnostic 'testVault' $script:tempRoot { @{ Vault = $vault } }
    $partialFile = Join-Path (Join-Path $script:tempRoot $partial.folder) 'property-views.json'
    $partialText = [IO.File]::ReadAllText($partialFile)
    $partialData = $partialText | ConvertFrom-Json
    Assert-Test 'failed flag preserves differences and counts with explicit partial status' (
        $partialData.status -ceq 'partial' -and $partialData.counts.unavailableFlags -eq 2 -and
        $partialData.onlyAdmin[0].propertyDefFlags.values.Predefined.error.stage -ceq 'section-read:propertyFlags' -and
        $partialData.onlyAdmin[0].propertyDefFlags.values.ThisIsOwnerPD.status -ceq 'available')
    Assert-Test 'failed flag HRESULT is classified without leaking native message' (
        $partialData.onlyAdmin[0].propertyDefFlags.values.Predefined.error.code -ceq 'E_ACCESS_DENIED' -and
        $partialText -notmatch 'ZZ_SPIKE_PRIVATE|ZZ_SPIKE_BLOB|password=|<bin>')

    $script:connectCalls = 0
    Assert-Failure 'wrong requested vault' {
        Invoke-PropertyViewDiagnostic 'ZZ_SPIKE_Other' $script:tempRoot { $script:connectCalls++; throw 'Unexpected connect.' }
    } 'vault-check'
    Assert-Test 'wrong requested vault does not connect' ($script:connectCalls -eq 0)
    Assert-Failure 'connection failure' {
        Invoke-PropertyViewDiagnostic 'testVault' $script:tempRoot { throw [IO.IOException]::new('ZZ_SPIKE_PRIVATE') }
    } 'connect'
    $vault = New-Fixture
    $vault.RawName = 'ZZ_SPIKE_Other'
    Assert-Failure 'wrong connected vault' {
        Invoke-PropertyViewDiagnostic 'testVault' $script:tempRoot { @{ Vault = $vault } }
    } 'vault-check'
    foreach ($method in 'GetPropertyDefs', 'GetPropertyDefsAdmin') {
        $vault = New-Fixture
        [PropertyViewsFake.Audit]::Fail = $method
        $root = Join-Path $script:tempRoot $method
        [void][IO.Directory]::CreateDirectory($root)
        $stage = if ($method -eq 'GetPropertyDefs') { 'section-read:propertyDefs' } else { 'section-read:propertyDefsAdmin' }
        Assert-Failure "$method native failure" {
            Invoke-PropertyViewDiagnostic 'testVault' $root { @{ Vault = $vault } }
        } $stage
        Assert-Test 'failed view produces no misleading diagnostic folder' (-not [IO.Directory]::Exists((Join-Path $root 'local')))
    }
    $vault = New-Fixture
    $vault.Ops.Basic = @($vault.Ops.Basic[0], $vault.Ops.Basic[0])
    Assert-Failure 'duplicate identity' {
        Invoke-PropertyViewDiagnostic 'testVault' $script:tempRoot { @{ Vault = $vault } }
    } 'section-read:propertyDefs'
    $vault = New-Fixture
    $vault.Ops.Basic = $null
    Assert-Failure 'missing native view is not an empty success' {
        Invoke-PropertyViewDiagnostic 'testVault' $script:tempRoot { @{ Vault = $vault } }
    } 'section-read:propertyDefs'
    $vault = New-Fixture
    [PropertyViewsFake.Audit]::Fail = 'Property.Name'
    Assert-Failure 'difference name read failure' {
        Invoke-PropertyViewDiagnostic 'testVault' $script:tempRoot { @{ Vault = $vault } }
    } 'compare'

    $vault = New-Fixture
    $vault.Ops.Basic = @()
    $vault.Ops.Administrative = @()
    $empty = Invoke-PropertyViewDiagnostic 'testVault' $script:tempRoot { @{ Vault = $vault } }
    Assert-Test 'successful empty views remain zero, not unavailable' (
        $empty.counts.basic -eq 0 -and $empty.counts.admin -eq 0 -and $empty.counts.onlyAdmin -eq 0)

    $target = Join-Path $script:tempRoot 'junction-target'
    [void][IO.Directory]::CreateDirectory($target)
    [void](New-Item -ItemType Junction -Path $junction -Target $target)
    $vault = New-Fixture
    Assert-Failure 'shared folder guard rejects a diagnostic root junction' {
        Invoke-PropertyViewDiagnostic 'testVault' $junction { @{ Vault = $vault } }
    } 'export.folder-create'
    Assert-Test 'diagnostic root junction creates nothing in its target' ([IO.Directory]::GetFileSystemEntries($target).Count -eq 0)

    $vault = New-Fixture
    try {
        function Join-Path {
            param([string]$Path, [string]$ChildPath)
            if ($ChildPath -ceq 'property-views.json') { return $Path }
            Microsoft.PowerShell.Management\Join-Path -Path $Path -ChildPath $ChildPath
        }
        Assert-Failure 'real file creation failure' {
            Invoke-PropertyViewDiagnostic 'testVault' $script:tempRoot { @{ Vault = $vault } }
        } 'export.write.diagnostic'
    } finally { Remove-Item Function:\Join-Path }

    $tokens = $null; $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile(
        (Join-Path $PSScriptRoot 'diag-property-views.ps1'), [ref]$tokens, [ref]$errors)
    Assert-Test 'console exposes no path or run-ID override' (
        $errors.Count -eq 0 -and ($ast.ParamBlock.Parameters.Name.VariablePath.UserPath -join ',') -ceq 'VaultName')
    $guard = @($ast.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.IfStatementAst] })[0]
    $entry = $guard.Clauses[0].Item2.Statements[0].Extent.Text.
        Replace('-RepositoryRoot (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))', '-RepositoryRoot $script:tempRoot').
        Replace('exit 0', '$script:diagnosticExit = 0').Replace('exit 1', '$script:diagnosticExit = 1')
    $script:fixtureVault = New-Fixture
    $originalConnect = ${function:Connect-BridgeVault}
    try {
        function Connect-BridgeVault { $script:connectCalls++; return @{ Vault = $script:fixtureVault } }
        $VaultName = 'testVault'
        $lines = @(. ([scriptblock]::Create($entry)))
        Assert-Test 'real console entry prints counts and relative folder only' (
            $script:diagnosticExit -eq 0 -and
            @($lines | Where-Object { $_ -notmatch '^(?:(?:basic|admin|onlyBasic|onlyAdmin|unavailableFlags): \d+|folder: local\\discovery-diag\\[0-9a-f-]{36})$' }).Count -eq 0)
        $VaultName = 'ZZ_SPIKE_Other'
        $lines = @(. ([scriptblock]::Create($entry)))
        Assert-Test 'real console entry reports safe fatal stage without connecting' (
            $script:diagnosticExit -eq 1 -and $script:connectCalls -eq 1 -and
            ($lines -join '') -match 'stage=vault-check; type=.+; hresults=\[')
    } finally { Set-Item Function:\Connect-BridgeVault $originalConnect }
    Write-Output ("PASS: D58 step 10e offline checks complete ({0} checks)." -f $script:checks)
} finally {
    if ([IO.Directory]::Exists($junction)) { [IO.Directory]::Delete($junction) }
    Remove-Item -LiteralPath $script:tempRoot -Recurse -Force
}
