$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\_mfiles-common.ps1"
$planner = Join-Path $PSScriptRoot '..\bridge-plan.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($planner, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -gt 0) { throw 'Planner has syntax errors.' }
foreach ($name in @('Add-Error', 'Find-Records', 'Get-Mode', 'Get-ValueRecords', 'Get-RecordDefinition', 'Add-Decision')) {
    $functions = @($ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
    }, $true))
    if ($functions.Count -ne 1) { throw "Expected one function named '$name'." }
    . ([scriptblock]::Create($functions[0].Extent.Text))
}

$result = @{
    items = [System.Collections.Generic.List[object]]::new()
    errors = [System.Collections.Generic.List[object]]::new()
}
$record = [pscustomobject]@{
    kind = 'valueList'; id = 1; name = 'Class'; aliases = @(); builtIn = $true
    admin = [pscustomobject]@{ ObjectType = [pscustomobject]@{ External = $false } }
}
foreach ($entry in @(
    @{ name = ' class '; mode = 'reuse' },
    @{ name = 'CLASS'; mode = 'create'; alias = 'Example.Class' }
)) {
    $decision = Add-Decision 'valueList' $entry @($record) $null @{}
    if ($decision.item.action -cne 'refuse' -or $decision.item.reason -cne 'built-in list, never reused') {
        throw 'Built-in list was not refused with the expected reason.'
    }
}
$definition = Get-RecordDefinition $null $record
if (-not $definition.builtIn) { throw 'Built-in fingerprint definition was not marked.' }
$refusedRead = $false
try { Get-ValueRecords $null $record }
catch {
    if ($_.Exception.Message -cne 'Refusing to read built-in value-list items.') { throw }
    $refusedRead = $true
}
if (-not $refusedRead) { throw 'Built-in item read was not refused.' }
Write-Output 'OK: built-in list refusal and item-read guard'
