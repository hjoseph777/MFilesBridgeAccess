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

$tokens = $null; $errors = $null
$fixtureAst = [Management.Automation.Language.Parser]::ParseFile(
    (Join-Path $PSScriptRoot 'test-d58-step10a.ps1'), [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw 'Fixture source has parser errors.' }
$typeDefinition = $fixtureAst.Find({
    param($node)
    $node -is [Management.Automation.Language.CommandAst] -and $node.GetCommandName() -ceq 'Add-Type'
}, $true)
# Reuse only the inert fake type definitions, not the predecessor's test execution.
. ([scriptblock]::Create($typeDefinition.Extent.Text))
Add-Type -TypeDefinition @'
public class DiscoveryThrowingDictionary : System.Collections.Hashtable {
    public override object this[object key] {
        get {
            if ((string)key == "propertyDefs") throw new System.InvalidOperationException("ZZ_SPIKE lookup failed");
            return base[key];
        }
        set { base[key] = value; }
    }
}
'@

function New-Fixture {
    [DiscoveryFake.Audit]::Calls.Clear()
    [DiscoveryFake.Audit]::Fail = $null
    [DiscoveryFake.Audit]::Failure = $null
    return [DiscoveryFake.Vault]::new()
}

$script:demoValue = ((('ZZ_SPIKE_Qiana Vale' -replace '^ZZ_SPIKE_', '') -split ' ' |
    ForEach-Object { $_.Substring(0,1) }) -join '').ToLowerInvariant()
$script:fakeFailure = [Runtime.InteropServices.COMException]::new(
    "password=ZZ_SPIKE_PRIVATE_VALUE $script:demoValue C:\ZZ_SPIKE\local\private <bin>ZZ_SPIKE_PAYLOAD</bin>",
    [int]0x80040001)

function Get-TestFailure([scriptblock]$Action) {
    $failure = $null
    try { & $Action | Out-Null } catch { $failure = $_.Exception }
    if ($null -eq $failure) { throw 'Expected a fake failure.' }
    return $failure
}

function Assert-Failure([string]$Label, [Exception]$Exception, [string]$Stage, [string]$Code = 'E_READ') {
    $detail = Get-DiscoveryFatalError $Exception
    $line = Format-DiscoveryFatalError $Exception
    Assert-Test "$Label identifies the stage and code" ($detail.stage -ceq $Stage -and $detail.code -ceq $Code)
    Assert-Test "$Label prints a type and HRESULT list" (
        $line -cmatch '^Discovery failed: E_[A-Z_]+; stage=[a-zA-Z:.()-]+; type=[A-Za-z]+; hresults=\[0x[0-9A-F]{8}(?:,0x[0-9A-F]{8})*\]\. Native message withheld\.$')
    Assert-Test "$Label withholds all native text and paths" (
        $line -notmatch 'ZZ_SPIKE_PRIVATE|ZZ_SPIKE_PAYLOAD|<bin>|password=|C:\\|local\\' -and
        $line -notmatch "(?i)(?<![a-z])$script:demoValue(?![a-z])")
}

$script:tempRoot = Join-Path ([IO.Path]::GetTempPath()) ('bridge-discovery10b-' + [guid]::NewGuid())
[void][IO.Directory]::CreateDirectory($script:tempRoot)
$junction = Join-Path $script:tempRoot 'junction'
try {
    $vault = New-Fixture
    $failure = Get-TestFailure {
        Invoke-BridgeDiscovery -VaultName 'testVault' -RepositoryRoot $script:tempRoot -Connect { throw $script:fakeFailure }
    }
    Assert-Failure 'connect failure' $failure 'connect'
    Assert-Test 'connect failure stops before any native metadata getter' ([DiscoveryFake.Audit]::Calls.Count -eq 0)

    $coded = [InvalidOperationException]::new('ZZ_SPIKE private helper error', $script:fakeFailure)
    $coded.Data['Code'] = 'E_CONNECT'
    $failure = Get-TestFailure {
        Invoke-BridgeDiscovery 'testVault' $script:tempRoot { throw $coded }
    }
    Assert-Failure 'connection helper code' $failure 'connect' 'E_CONNECT'
    $coded.Data['Code'] = 'E_VAULT_NOT_ALLOWED'
    $failure = Get-TestFailure {
        Invoke-BridgeDiscovery 'testVault' $script:tempRoot { throw $coded }
    }
    Assert-Failure 'helper identity rejection' $failure 'vault-check' 'E_VAULT_NOT_ALLOWED'

    $script:connectCalls = 0
    $failure = Get-TestFailure {
        Invoke-BridgeDiscovery 'ZZ_SPIKE_OtherVault' $script:tempRoot { $script:connectCalls++; throw $script:fakeFailure }
    }
    Assert-Failure 'requested vault rejection' $failure 'vault-check' 'E_VAULT_NOT_ALLOWED'
    Assert-Test 'requested vault rejection never calls the connection' ($script:connectCalls -eq 0)
    $vault = New-Fixture
    $vault.RawName = 'ZZ_SPIKE_OtherVault'
    $failure = Get-TestFailure {
        Invoke-BridgeDiscovery 'testVault' $script:tempRoot { @{ Vault = $vault } }
    }
    Assert-Failure 'connected vault rejection' $failure 'vault-check' 'E_VAULT_NOT_ALLOWED'

    $script:nameReads = 0
    $badVault = [pscustomobject]@{}
    $badVault | Add-Member ScriptProperty Name {
        $script:nameReads++
        if ($script:nameReads -eq 1) { return 'testVault' }
        throw $script:fakeFailure
    }
    $failure = Get-TestFailure {
        Invoke-BridgeDiscovery 'testVault' $script:tempRoot { @{ Vault = $badVault } }
    }
    Assert-Failure 'adapter construction failure' $failure 'adapter'
    Assert-Test 'adapter failure stops before metadata reads' ($script:nameReads -eq 2)

    $readSections = [ordered]@{
        GetValueLists = 'valueLists'; GetObjectTypes = 'objectTypes'; GetPropertyDefsAdmin = 'propertyDefs'
        GetAllObjectClasses = 'classes'; GetWorkflowsAdmin = 'workflows'
        GetUserGroups = 'userGroups'; GetNamedACLs = 'namedACLs'
    }
    foreach ($method in $readSections.Keys) {
        $vault = New-Fixture
        [DiscoveryFake.Audit]::Fail = $method
        [DiscoveryFake.Audit]::Failure = $script:fakeFailure
        $inventory = Get-BridgeDiscoveryInventory (New-BridgeDiscoveryAdapter $vault)
        $section = $readSections[$method]
        Assert-Test "$section native failure remains isolated with its named stage" (
            $inventory.sections[$section].status -eq 'unavailable' -and
            $inventory.sections[$section].error.stage -ceq "section-read:$section" -and
            @($inventory.sections.Values | Where-Object status -eq 'available').Count -eq 6)
    }
    foreach ($member in 'Workflow.States', 'Workflow.StateTransitions', 'GetValueListItems') {
        $vault = New-Fixture
        [DiscoveryFake.Audit]::Fail = $member
        [DiscoveryFake.Audit]::Failure = $script:fakeFailure
        $inventory = Get-BridgeDiscoveryInventory (New-BridgeDiscoveryAdapter $vault)
        $detail = switch ($member) {
            'Workflow.States' { $inventory.sections.workflows.items[0].states.error }
            'Workflow.StateTransitions' { $inventory.sections.workflows.items[0].transitions.error }
            'GetValueListItems' { $inventory.sections.valueLists.items[0].itemCountError }
        }
        Assert-Test "$member unavailable result includes its section stage" ($detail.stage -like 'section-read:*' -and $detail.code -eq 'E_READ')
    }
    $readers = [DiscoveryThrowingDictionary]::new()
    foreach ($section in $readSections.Values) { $readers[$section] = {} }
    $inventory = Get-BridgeDiscoveryInventory $readers
    Assert-Test 'reader lookup itself is inside section isolation' (
        $inventory.sections.propertyDefs.status -eq 'unavailable' -and
        $inventory.sections.propertyDefs.error.stage -eq 'section-read:propertyDefs' -and
        @($inventory.sections.Values | Where-Object status -eq 'available').Count -eq 6)

    $originalSection = ${function:Invoke-DiscoverySection}
    try {
        function Invoke-DiscoverySection { throw $script:fakeFailure }
        $vault = New-Fixture
        $failure = Get-TestFailure {
            Invoke-BridgeDiscovery 'testVault' $script:tempRoot { @{ Vault = $vault } }
        }
        Assert-Failure 'unexpected isolation-helper failure' $failure 'section-read:valueLists'
        Assert-Test 'escaped helper failure stops before the next section' (
            @([DiscoveryFake.Audit]::Calls | Where-Object { $_ -eq 'GetObjectTypes' }).Count -eq 0)
    } finally { Set-Item Function:\Invoke-DiscoverySection $originalSection }

    $originalMap = ${function:New-BridgeDiscoveryMap}
    try {
        function New-BridgeDiscoveryMap { throw $script:fakeFailure }
        $vault = New-Fixture
        $failure = Get-TestFailure {
            Invoke-BridgeDiscovery 'testVault' $script:tempRoot { @{ Vault = $vault } }
        }
        Assert-Failure 'dependency builder failure' $failure 'dependency-map'
        Assert-Test 'dependency failure creates no discovery folder' (-not [IO.Directory]::Exists((Join-Path $script:tempRoot 'local')))
    } finally { Set-Item Function:\New-BridgeDiscoveryMap $originalMap }

    $blockedRoot = Join-Path $script:tempRoot 'blocked'
    [void][IO.Directory]::CreateDirectory($blockedRoot)
    [IO.File]::WriteAllText((Join-Path $blockedRoot 'local'), 'ZZ_SPIKE_FILE')
    $vault = New-Fixture
    $failure = Get-TestFailure {
        Invoke-BridgeDiscovery 'testVault' $blockedRoot { @{ Vault = $vault } }
    }
    Assert-Failure 'folder creation failure' $failure 'export.folder-create'

    $target = Join-Path $script:tempRoot 'target'
    [void][IO.Directory]::CreateDirectory($target)
    [void](New-Item -ItemType Junction -Path $junction -Target $target)
    $failure = Get-TestFailure {
        Invoke-BridgeDiscovery 'testVault' $junction { @{ Vault = $vault } }
    }
    Assert-Failure 'reparse-point root refusal' $failure 'export.folder-create'
    Assert-Test 'path guard is still closed and creates nothing through the junction' (
        -not [IO.Directory]::Exists((Join-Path $target 'local')))

    $vault = New-Fixture
    $inventory = Get-BridgeDiscoveryInventory (New-BridgeDiscoveryAdapter $vault)
    $mapFields = [Collections.Generic.Dictionary[string, object]]::new()
    $mapFields.Add('nodes', @())
    $mapFields.Add('links', @())
    $readOnlyMap = [Collections.ObjectModel.ReadOnlyDictionary[string, object]]::new($mapFields)
    $prepareRoot = Join-Path $script:tempRoot 'prepare'
    [void][IO.Directory]::CreateDirectory($prepareRoot)
    $failure = Get-TestFailure { Export-BridgeDiscovery $inventory $readOnlyMap $prepareRoot }
    Assert-Failure 'export preparation failure' $failure 'export.prepare'

    $script:failFile = ''
    function Join-Path {
        param([string]$Path, [string]$ChildPath)
        if ($ChildPath -ceq $script:failFile) { return $Path }
        Microsoft.PowerShell.Management\Join-Path -Path $Path -ChildPath $ChildPath
    }
    try {
        foreach ($document in 'inventory', 'dependencies', 'summary') {
            $script:failFile = if ($document -eq 'summary') { 'summary.md' } else { "$document.json" }
            $writeRoot = Join-Path $script:tempRoot "write-$document"
            [void][IO.Directory]::CreateDirectory($writeRoot)
            $vault = New-Fixture
            $failure = Get-TestFailure {
                Invoke-BridgeDiscovery 'testVault' $writeRoot { @{ Vault = $vault } }
            }
            Assert-Failure "$document write failure" $failure "export.write.$document" 'E_ACCESS_DENIED'
            $files = @(Get-ChildItem -LiteralPath $writeRoot -Recurse -File)
            $expected = switch ($document) { 'inventory' { 0 }; 'dependencies' { 1 }; 'summary' { 2 } }
            Assert-Test "$document failure stops later file writes" ($files.Count -eq $expected)
        }
    } finally { Remove-Item Function:\Join-Path }

    $cliAst = [Management.Automation.Language.Parser]::ParseFile(
        (Join-Path $repoRoot 'scripts\bridge-discover.ps1'), [ref]$tokens, [ref]$errors)
    $entry = @($cliAst.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.TryStatementAst] })[0].Extent.Text
    $entry = $entry.Replace('-RepositoryRoot (Split-Path -Parent $PSScriptRoot)', '-RepositoryRoot $script:tempRoot').
        Replace('exit 0', '$script:exitCode = 0').Replace('exit 1', '$script:exitCode = 1')
    function Connect-BridgeVault { throw $script:fakeFailure }
    $VaultName = 'testVault'
    $lines = @(. ([scriptblock]::Create($entry)))
    Assert-Test 'real fatal console entry prints one diagnostic line and exits nonzero' (
        $script:exitCode -eq 1 -and $lines.Count -eq 1 -and
        $lines[0] -eq (Format-DiscoveryFatalError (New-DiscoveryStageException 'connect' $script:fakeFailure)))
    $startupEntry = $entry.Replace('if ($PSVersionTable.PSVersion.Major -lt 7)', 'if ($true)')
    $lines = @(. ([scriptblock]::Create($startupEntry)))
    Assert-Test 'simulated version refusal uses the startup stage without connecting' (
        $script:exitCode -eq 1 -and $lines.Count -eq 1 -and $lines[0] -match '; stage=startup; type=RuntimeException;')
    $script:outputVault = New-Fixture
    function Connect-BridgeVault { @{ Vault = $script:outputVault } }
    function Write-Output {
        param($InputObject)
        if ([string]$InputObject -like 'valueLists:*') { throw $script:fakeFailure }
        Microsoft.PowerShell.Utility\Write-Output $InputObject
    }
    try {
        $lines = @(. ([scriptblock]::Create($entry)))
        Assert-Test 'console rendering failure names the output stage' (
            $script:exitCode -eq 1 -and $lines.Count -eq 1 -and $lines[0] -match '; stage=output; type=COMException;')
    } finally { Remove-Item Function:\Write-Output }
} finally {
    if ([IO.Directory]::Exists($junction)) { Remove-Item -LiteralPath $junction -Force }
    Remove-Item -LiteralPath $script:tempRoot -Recurse -Force
}
Write-Output "D58 step 10b: $script:checks checks passed. Offline only; fake connection and native objects."
