$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
. (Join-Path $repoRoot 'scripts\lib\discovery.ps1')
$script:checks = 0

function Assert-Test([string]$Label, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Label" }
    $script:checks++
    Write-Output "PASS: $Label"
}

Add-Type -TypeDefinition @'
using System;
using System.Collections;
using System.Collections.Generic;
using System.Runtime.InteropServices;
namespace DiscoveryFake {
    public static class Audit {
        public static List<string> Calls = new List<string>();
        public static string Fail;
        public static Exception Failure;
        public static T Read<T>(string member, T value) {
            Calls.Add(member);
            if (Fail == member) throw Failure ?? new COMException("Denied", unchecked((int)0x80070005));
            return value;
        }
        public static string Forbidden(string name) {
            Calls.Add("FORBIDDEN." + name);
            throw new Exception("Forbidden field accessed.");
        }
    }
    public class Rows<T> : IEnumerable<T> {
        public T[] Data;
        public Rows(params T[] data) { Data = data; }
        public IEnumerator<T> GetEnumerator() {
            Audit.Read("Rows.GetEnumerator", true);
            return ((IEnumerable<T>)Data).GetEnumerator();
        }
        IEnumerator IEnumerable.GetEnumerator() { return GetEnumerator(); }
    }
    public class CountOnly : IEnumerable {
        public int Value;
        public CountOnly(int value) { Value = value; }
        public int Count { get { return Audit.Read("CountOnly.Count", Value); } }
        public IEnumerator GetEnumerator() { throw new Exception(Audit.Forbidden("ValueOrMemberEnumeration")); }
        public string Name { get { return Audit.Forbidden("ValueName"); } }
    }
    public class Named {
        public int RawID;
        public string RawName;
        public Named(int id, string name) { RawID=id; RawName=name; }
        public int ID { get { return Audit.Read("Named.ID", RawID); } }
        public string Name { get { return Audit.Read("Named.Name", RawName); } }
        public string AccessControlList { get { return Audit.Forbidden("ACL"); } }
        public string AutomaticValue { get { return Audit.Forbidden("AutomaticValue"); } }
        public string Description { get { return Audit.Forbidden("Description"); } }
    }
    public class ObjType : Named {
        public bool Real;
        public ObjType(int id, string name, bool real) : base(id,name) { Real=real; }
        public string NameSingular { get { return Audit.Read("ObjType.NameSingular", RawName); } }
        public bool RealObjectType { get { return Audit.Read("ObjType.RealObjectType", Real); } }
        public bool HasOwnerType { get { return Audit.Read("ObjType.HasOwnerType", false); } }
        public int OwnerType { get { return Audit.Read("ObjType.OwnerType", 0); } }
    }
    public class Property : Named {
        public Property() : base(53,"ZZ_SPIKE_Category") {}
        public string DataType { get { return Audit.Read("Property.DataType", "MFDatatypeLookup"); } }
        public bool BasedOnValueList { get { return Audit.Read("Property.BasedOnValueList", true); } }
        public bool ThisIsOwnerPD { get { return Audit.Read("Property.ThisIsOwnerPD", false); } }
        public int ValueList { get { return Audit.Read("Property.ValueList", 51); } }
    }
    public class PropertyAdmin {
        private Property value;
        public PropertyAdmin(Property property) { value = property; }
        public Property PropertyDef { get { return Audit.Read("PropertyAdmin.PropertyDef", value); } }
    }
    public class Association {
        public int PropertyDef { get { return Audit.Read("Association.PropertyDef", 53); } }
        public bool Required { get { return Audit.Read("Association.Required", true); } }
    }
    public class Class : Named {
        public Class() : base(54,"ZZ_SPIKE_Record") {}
        public int ObjectType { get { return Audit.Read("Class.ObjectType", 52); } }
        public int Workflow { get { return Audit.Read("Class.Workflow", 55); } }
        public Rows<Association> AssociatedPropertyDefs {
            get { return Audit.Read("Class.AssociatedPropertyDefs", new Rows<Association>(new Association())); }
        }
    }
    public class Transition : Named {
        public Transition() : base(58,"ZZ_SPIKE_Submit") {}
        public int FromState { get { return Audit.Read("Transition.FromState", 56); } }
        public int ToState { get { return Audit.Read("Transition.ToState", 57); } }
        public string TriggerAllowedByVBScript { get { return Audit.Forbidden("TransitionScript"); } }
    }
    public class WorkflowAdmin {
        public Named WorkflowRecord = new Named(55,"ZZ_SPIKE_Review");
        public Named WorkflowValue { get { return WorkflowRecord; } }
        public Named Workflow { get { return Audit.Read("Workflow.Workflow", WorkflowRecord); } }
        public Rows<Named> States {
            get { return Audit.Read("Workflow.States", new Rows<Named>(
                new Named(56,"ZZ_SPIKE_Draft"), new Named(57,"ZZ_SPIKE_Ready"))); }
        }
        public Rows<Transition> StateTransitions {
            get { return Audit.Read("Workflow.StateTransitions", new Rows<Transition>(new Transition())); }
        }
        public string LayoutData { get { return Audit.Forbidden("LayoutData"); } }
    }
    public class Group : Named {
        public Group() : base(59,"ZZ_SPIKE_Reviewers") {}
        public CountOnly Members { get { return Audit.Read("Group.Members", new CountOnly(2)); } }
    }
    public class Operations {
        public ObjType List = new ObjType(51,"ZZ_SPIKE_Categories",false);
        public ObjType Type = new ObjType(52,"ZZ_SPIKE_Records",true);
        public Property Property = new Property();
        public bool EmptyGroups;
        public bool NullGroups;
        public Rows<ObjType> GetValueLists() {
            return Audit.Read("GetValueLists",new Rows<ObjType>(List,Type));
        }
        public Rows<ObjType> GetObjectTypes() {
            return Audit.Read("GetObjectTypes",new Rows<ObjType>(Type,List));
        }
        public CountOnly GetValueListItems(int id, bool update, int refresh) {
            if (id != 51 || !update || refresh != 0) throw new Exception(Audit.Forbidden("RefreshOrWrongList"));
            return Audit.Read("GetValueListItems",new CountOnly(3));
        }
        public Rows<PropertyAdmin> GetPropertyDefsAdmin() {
            return Audit.Read("GetPropertyDefsAdmin",new Rows<PropertyAdmin>(new PropertyAdmin(Property)));
        }
        public Rows<Class> GetAllObjectClasses() {
            return Audit.Read("GetAllObjectClasses",new Rows<Class>(new Class()));
        }
        public Rows<WorkflowAdmin> GetWorkflowsAdmin() {
            return Audit.Read("GetWorkflowsAdmin",new Rows<WorkflowAdmin>(new WorkflowAdmin()));
        }
        public Rows<Group> GetUserGroups() {
            return Audit.Read("GetUserGroups",NullGroups ? null :
                (EmptyGroups ? new Rows<Group>() : new Rows<Group>(new Group())));
        }
        public Rows<Named> GetNamedACLs() {
            return Audit.Read("GetNamedACLs",new Rows<Named>(new Named(60,"ZZ_SPIKE_Visible")));
        }
    }
    public class Vault {
        public string RawName = "testVault";
        public Operations Ops = new Operations();
        public string Name { get { return Audit.Read("Vault.Name",RawName); } }
        public Operations ValueListOperations { get { return Audit.Read("Vault.ValueListOperations",Ops); } }
        public Operations ValueListItemOperations { get { return Audit.Read("Vault.ValueListItemOperations",Ops); } }
        public Operations ObjectTypeOperations { get { return Audit.Read("Vault.ObjectTypeOperations",Ops); } }
        public Operations PropertyDefOperations { get { return Audit.Read("Vault.PropertyDefOperations",Ops); } }
        public Operations ClassOperations { get { return Audit.Read("Vault.ClassOperations",Ops); } }
        public Operations WorkflowOperations { get { return Audit.Read("Vault.WorkflowOperations",Ops); } }
        public Operations UserGroupOperations { get { return Audit.Read("Vault.UserGroupOperations",Ops); } }
        public Operations NamedACLOperations { get { return Audit.Read("Vault.NamedACLOperations",Ops); } }
        public string UserOperations { get { return Audit.Forbidden("Users"); } }
        public string NamedValueStorageOperations { get { return Audit.Forbidden("Configuration"); } }
    }
}
'@

function New-Fixture {
    [DiscoveryFake.Audit]::Calls.Clear()
    [DiscoveryFake.Audit]::Fail = $null
    [DiscoveryFake.Audit]::Failure = $null
    return [DiscoveryFake.Vault]::new()
}

$vault = New-Fixture
$inventory = Get-BridgeDiscoveryInventory (New-BridgeDiscoveryAdapter $vault)
$map = New-BridgeDiscoveryMap $inventory
$calls = @([DiscoveryFake.Audit]::Calls)
foreach ($section in $inventory.sections.Keys) {
    Assert-Test "$section schema is available" (
        $inventory.sections[$section].status -eq 'available' -and
        $inventory.sections[$section].items -is [array] -and
        $null -eq $inventory.sections[$section].error)
}
Assert-Test 'inventory schema version and fixed target' ($inventory.schemaVersion -eq '1.0' -and $inventory.vault -ceq 'testVault')
Assert-Test 'value-list count is read without item enumeration' ($inventory.sections.valueLists.items[0].itemCount -eq 3)
Assert-Test 'object types exclude value lists' ($inventory.sections.objectTypes.items.Count -eq 1)
Assert-Test 'group member count does not resolve people' ($inventory.sections.userGroups.items[0].memberCount -eq 2)
Assert-Test 'named ACL output contains names and metadata IDs only' (($inventory.sections.namedACLs.items[0].Keys -join ',') -eq 'id,name')
foreach ($relation in 'classUsesProperty','propertyUsesValueList','classUsesWorkflow','classUsesObjectType',
    'workflowContainsState','workflowContainsTransition','transitionFromState','transitionToState') {
    Assert-Test "$relation links resolve" (@($map.links | Where-Object { $_.relation -eq $relation -and $_.status -eq 'resolved' }).Count -gt 0)
}
Assert-Test 'class property required flag is preserved' (@($map.links | Where-Object { $_.relation -eq 'classUsesProperty' })[0].required)
Assert-Test 'question 1 finds classes for a workflow' (
    @($map.links | Where-Object { $_.relation -eq 'classUsesWorkflow' -and $_.to -eq 'workflow:55' })[0].from -eq 'class:54')
Assert-Test 'question 2 finds properties for a value list' (
    @($map.links | Where-Object { $_.relation -eq 'propertyUsesValueList' -and $_.to -eq 'valueList:51' })[0].from -eq 'propertyDef:53')
$affected = @($map.links | Where-Object { $_.relation -eq 'propertyUsesValueList' -and $_.to -eq 'valueList:51' }).from
Assert-Test 'question 2 follows affected properties to classes' (
    @($map.links | Where-Object { $_.relation -eq 'classUsesProperty' -and $_.to -in $affected })[0].from -eq 'class:54')
Assert-Test 'question 3 finds workflow states and transition endpoints' (
    @($map.links | Where-Object { $_.relation -eq 'workflowContainsState' -and $_.from -eq 'workflow:55' }).Count -eq 2 -and
    @($map.links | Where-Object { $_.relation -eq 'transitionToState' })[0].to -eq 'workflow:55:state:57')

$allowed = @(
    'Vault.Name','Vault.ValueListOperations','Vault.ValueListItemOperations','Vault.ObjectTypeOperations',
    'Vault.PropertyDefOperations','Vault.ClassOperations','Vault.WorkflowOperations','Vault.UserGroupOperations',
    'Vault.NamedACLOperations','GetValueLists','GetValueListItems','GetObjectTypes','GetPropertyDefsAdmin',
    'GetAllObjectClasses','GetWorkflowsAdmin','GetUserGroups','GetNamedACLs','Rows.GetEnumerator',
    'Named.ID','Named.Name','ObjType.NameSingular','ObjType.RealObjectType','ObjType.HasOwnerType','ObjType.OwnerType','CountOnly.Count',
    'PropertyAdmin.PropertyDef','Property.ThisIsOwnerPD','Property.DataType','Property.BasedOnValueList','Property.ValueList','Class.ObjectType','Class.Workflow',
    'Class.AssociatedPropertyDefs','Association.PropertyDef','Association.Required','Workflow.Workflow',
    'Workflow.States','Workflow.StateTransitions','Transition.FromState','Transition.ToState','Group.Members'
)
Assert-Test 'real adapter wrapper calls only allowlisted native surfaces' (@($calls | Where-Object { $_ -notin $allowed }).Count -eq 0)
foreach ($method in 'GetValueLists','GetValueListItems','GetObjectTypes','GetPropertyDefsAdmin','GetAllObjectClasses',
    'GetWorkflowsAdmin','GetUserGroups','GetNamedACLs') {
    Assert-Test "$method is exercised on the real wrapper" ($method -in $calls)
}

$shapes = @(
    [Runtime.InteropServices.COMException]::new('ZZ_SPIKE missing', [int]0x8004000B),
    [Runtime.InteropServices.COMException]::new('ZZ_SPIKE wrapper',
        [Runtime.InteropServices.COMException]::new('ZZ_SPIKE missing', [int]0x8004000B)),
    [Runtime.InteropServices.COMException]::new(
        'ZZ_SPIKE private password=ZZ_SPIKE_PRIVATE_VALUE <bin>ZZ_SPIKE_ENCODED_PAYLOAD</bin> (0x8004000B)',
        [int]0x80040001)
)
foreach ($failure in $shapes) {
    $vault = New-Fixture
    [DiscoveryFake.Audit]::Fail = 'GetPropertyDefsAdmin'
    [DiscoveryFake.Audit]::Failure = $failure
    $partial = Get-BridgeDiscoveryInventory (New-BridgeDiscoveryAdapter $vault)
    Assert-Test 'Not found shape marks only the failed section unavailable' (
        $partial.sections.propertyDefs.status -eq 'unavailable' -and
        $partial.sections.propertyDefs.error.code -eq 'E_NOT_FOUND' -and
        @($partial.sections.Values | Where-Object status -eq 'available').Count -eq 6)
    $partialMap = New-BridgeDiscoveryMap $partial
    Assert-Test 'failed target read leaves an explicit unresolved reference' (
        @($partialMap.links | Where-Object { $_.to -eq 'propertyDef:53' -and $_.status -eq 'unresolved' }).Count -eq 1)
    $public = $partial | ConvertTo-Json -Depth 40
    Assert-Test 'native messages and encoded blocks never reach inventory' (
        $public -notmatch 'ZZ_SPIKE_PRIVATE|ZZ_SPIKE_ENCODED|<bin>' -and $public -match '0x8004000B')
}
$vault = New-Fixture
[DiscoveryFake.Audit]::Fail = 'GetNamedACLs'
$partial = Get-BridgeDiscoveryInventory (New-BridgeDiscoveryAdapter $vault)
Assert-Test 'access denial is unavailable and is not Not found' (
    $partial.sections.namedACLs.error.code -eq 'E_ACCESS_DENIED')
$unknown = Get-DiscoveryError ([Runtime.InteropServices.COMException]::new('other', [int]0x80004005))
Assert-Test 'unknown native error remains explicit' ($unknown.code -eq 'E_READ')
$late = Get-DiscoveryError ([Exception]::new(('x' * 589) + '(0x8004000B)'))
Assert-Test 'token crossing character 600 is not classified as missing' ($late.code -eq 'E_READ')
$insideBlob = Get-DiscoveryError ([Exception]::new('<bin>(0x8004000B)</bin>'))
Assert-Test 'encoded payload cannot supply a classification token' ($insideBlob.code -eq 'E_READ')

$vault = New-Fixture
[DiscoveryFake.Audit]::Fail = 'Workflow.States'
$partial = Get-BridgeDiscoveryInventory (New-BridgeDiscoveryAdapter $vault)
Assert-Test 'failed workflow states preserve transitions and other sections' (
    $partial.sections.workflows.items[0].states.status -eq 'unavailable' -and
    $partial.sections.workflows.items[0].transitions.status -eq 'available' -and
    $partial.sections.classes.status -eq 'available')
$vault = New-Fixture
[DiscoveryFake.Audit]::Fail = 'GetValueListItems'
$partial = Get-BridgeDiscoveryInventory (New-BridgeDiscoveryAdapter $vault)
Assert-Test 'failed item count preserves the list name and other sections' (
    $partial.sections.valueLists.items[0].itemCountStatus -eq 'unavailable' -and
    $null -eq $partial.sections.valueLists.items[0].itemCount -and
    $partial.sections.classes.status -eq 'available')
$vault = New-Fixture
$vault.Ops.EmptyGroups = $true
$empty = Get-BridgeDiscoveryInventory (New-BridgeDiscoveryAdapter $vault)
Assert-Test 'known empty collection is available, not unavailable' (
    $empty.sections.userGroups.status -eq 'available' -and $empty.sections.userGroups.items.Count -eq 0)
$vault.Ops.NullGroups = $true
$missing = Get-BridgeDiscoveryInventory (New-BridgeDiscoveryAdapter $vault)
Assert-Test 'null collection is not reported as an empty success' ($missing.sections.userGroups.status -eq 'unavailable')
$invalidCollection = Invoke-DiscoverySection { Get-DiscoveryCollection 'ZZ_SPIKE_NotACollection' }
Assert-Test 'noncollection metadata is not accepted as a successful read' ($invalidCollection.status -eq 'unavailable')
$duplicate = Invoke-DiscoverySection {
    @{ id = 1; name = 'ZZ_SPIKE_First' }; @{ id = 1; name = 'ZZ_SPIKE_Second' }
}
Assert-Test 'duplicate native keys make only their section unavailable' ($duplicate.status -eq 'unavailable')

$script:connectCalls = 0
function Connect-BridgeVault {
    $script:connectCalls++
    return @{ Vault = $script:testVault }
}
$script:discoveryTemp = Join-Path ([IO.Path]::GetTempPath()) ('bridge-discovery-' + [guid]::NewGuid())
[void][IO.Directory]::CreateDirectory($script:discoveryTemp)
try {
    $script:testVault = New-Fixture
    $script:testVault.RawName = 'ZZ_SPIKE_OtherVault'
    $rejected = $false
    try { New-BridgeDiscoveryAdapter $script:testVault } catch { $rejected = $true }
    Assert-Test 'wrapper refuses another connected vault' $rejected

    $tokens = $null; $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile(
        (Join-Path $repoRoot 'scripts\bridge-discover.ps1'), [ref]$tokens, [ref]$errors)
    Assert-Test 'console script parses' ($errors.Count -eq 0)
    Assert-Test 'console exposes no output-path or run-ID override' (
        ($ast.ParamBlock.Parameters.Name.VariablePath.UserPath -join ',') -ceq 'VaultName')
    $entry = @($ast.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.TryStatementAst] })[0].Extent.Text
    $entry = $entry.Replace('-RepositoryRoot (Split-Path -Parent $PSScriptRoot)', '-RepositoryRoot $script:discoveryTemp').
        Replace('exit 0', '$script:discoveryExit = 0').Replace('exit 1', '$script:discoveryExit = 1')
    $VaultName = 'ZZ_SPIKE_OtherVault'
    $lines = @(. ([scriptblock]::Create($entry)))
    Assert-Test 'real command entry refuses another requested vault before connection' (
        $script:discoveryExit -eq 1 -and $script:connectCalls -eq 0 -and
        ($lines -join ' ') -match 'E_VAULT_NOT_ALLOWED')

    $script:testVault = New-Fixture
    $demoValue = ((('ZZ_SPIKE_Qiana Vale' -replace '^ZZ_SPIKE_', '') -split ' ' |
        ForEach-Object { $_.Substring(0,1) }) -join '').ToLowerInvariant()
    Assert-Test 'standalone demo initials are redacted' ((Get-DiscoveryLabel $demoValue) -eq '[redacted]')
    $script:testVault.Ops.List.RawName = "ZZ_SPIKE_$demoValue"
    $script:testVault.Ops.Property.RawName = 'password=ZZ_SPIKE_PRIVATE_VALUE'
    $VaultName = 'testVault'
    $lines = @(. ([scriptblock]::Create($entry)))
    Assert-Test 'real command entry succeeds with fake connection and real file export' (
        $script:discoveryExit -eq 0 -and $script:connectCalls -eq 1)
    Assert-Test 'console contains counts and relative folder only' (
        @($lines | Where-Object { $_ -notmatch '^(?:[a-zA-Z]+: (?:\d+|unavailable)|folder: local\\discovery\\[0-9a-f-]{36})$' }).Count -eq 0)
    $folderLine = @($lines | Where-Object { $_ -like 'folder: *' })[0]
    $relative = $folderLine.Substring(8)
    Assert-Test 'output path has fixed discovery root and generated run ID' ($relative -match '^local\\discovery\\[0-9a-f-]{36}$')
    $folder = Join-Path $script:discoveryTemp $relative
    $files = @(Get-ChildItem -LiteralPath $folder -File)
    Assert-Test 'exactly three output files are written in the temporary discovery folder' (
        $files.Count -eq 3 -and @($files | Where-Object Name -notin @('inventory.json','dependencies.json','summary.md')).Count -eq 0)
    foreach ($file in $files) {
        $text = [IO.File]::ReadAllText($file.FullName)
        Assert-Test "$($file.Name) excludes secrets and whole-label demo initials" (
            $text -notmatch 'ZZ_SPIKE_PRIVATE|ZZ_SPIKE_ENCODED|<bin>|password=' -and
            $text -notmatch ('"name"\s*:\s*"' + [regex]::Escape($demoValue) + '"'))
    }
    $saved = [IO.File]::ReadAllText((Join-Path $folder 'inventory.json')) | ConvertFrom-Json -AsHashtable
    $savedMap = [IO.File]::ReadAllText((Join-Path $folder 'dependencies.json')) | ConvertFrom-Json -AsHashtable
    Assert-Test 'persisted schemas share the run ID and contain no native object' (
        $saved.schemaVersion -eq '1.0' -and $saved.status -eq 'complete' -and
        $saved.runId -eq $savedMap.runId -and $savedMap.nodes.Count -eq 10 -and
        $saved.sections.propertyDefs.items[0].name -eq '[redacted]')

    [DiscoveryFake.Audit]::Fail = 'GetPropertyDefsAdmin'
    [DiscoveryFake.Audit]::Failure = $shapes[2]
    $lines = @(. ([scriptblock]::Create($entry)))
    $relative = @($lines | Where-Object { $_ -like 'folder: *' })[0].Substring(8)
    $failedFolder = Join-Path $script:discoveryTemp $relative
    foreach ($file in (Get-ChildItem -LiteralPath $failedFolder -File)) {
        $text = [IO.File]::ReadAllText($file.FullName)
        Assert-Test "$($file.Name) redacts failed native reads" ($text -notmatch 'ZZ_SPIKE_PRIVATE|ZZ_SPIKE_ENCODED|<bin>')
    }
    $saved = [IO.File]::ReadAllText((Join-Path $failedFolder 'inventory.json')) | ConvertFrom-Json -AsHashtable
    Assert-Test 'partial command still writes usable files and prints unavailable count' (
        $script:discoveryExit -eq 0 -and $saved.status -eq 'partial' -and
        $saved.sections.propertyDefs.status -eq 'unavailable' -and 'unavailableReads: 1' -in $lines)
    $prefix = (Join-Path $script:discoveryTemp 'local\discovery') + [IO.Path]::DirectorySeparatorChar
    Assert-Test 'every generated file is confined to the temporary local discovery root' (
        @(Get-ChildItem -LiteralPath $script:discoveryTemp -Recurse -File |
            Where-Object { -not $_.FullName.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) }).Count -eq 0)

    function Connect-BridgeVault { throw $shapes[2] }
    $lines = @(. ([scriptblock]::Create($entry)))
    Assert-Test 'fatal connection errors print only a redacted failure and no output folder' (
        $script:discoveryExit -eq 1 -and $lines.Count -eq 1 -and
        $lines[0] -cmatch '^Discovery failed: E_NOT_FOUND; stage=connect; type=COMException; hresults=\[0x[0-9A-F]{8}(?:,0x[0-9A-F]{8})*\]\. Native message withheld\.$')
} finally {
    Remove-Item -LiteralPath $script:discoveryTemp -Recurse -Force
}
Write-Output "D58 step 10a: $script:checks checks passed. Offline only; fake connection and native objects."
