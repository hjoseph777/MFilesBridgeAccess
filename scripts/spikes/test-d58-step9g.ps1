$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
. (Join-Path $repoRoot 'scripts\lib\user-association.ps1')
$script:checks = 0

function Assert-Test([string]$Label, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Label" }
    $script:checks++
    Write-Output "PASS: $Label"
}

function New-TestWrappedException([Exception]$Inner, [string]$Message = 'ZZ_SPIKE wrapper') {
    $value = [Runtime.InteropServices.COMException]::new($Message, $Inner)
    $value.HResult = [int]0x80040001
    return $value
}

$notFound = [Runtime.InteropServices.COMException]::new('ZZ_SPIKE missing', [int]0x8004000B)
$other = [Runtime.InteropServices.COMException]::new('ZZ_SPIKE denied', [int]0x80070005)
$nested = New-TestWrappedException $notFound
Assert-Test 'nested Not found survives an outer COM failure' (Test-BridgeAssociationNotFound $nested -AssociationRead)
Assert-Test 'direct Not found remains recognized' (Test-BridgeAssociationNotFound $notFound -AssociationRead)
Assert-Test 'a different HRESULT fails closed' (-not (Test-BridgeAssociationNotFound $other -AssociationRead))
Assert-Test 'classification requires association context' (-not (Test-BridgeAssociationNotFound $nested))
$token = [Runtime.InteropServices.COMException]::new(
    "ZZ_SPIKE text`r`n(0x8004000B)", [int]0x80040001)
Assert-Test 'exact message token is accepted inside association context' (Test-BridgeAssociationNotFound $token -AssociationRead)
$innerToken = New-TestWrappedException $token
Assert-Test 'message fallback inspects inner exceptions' (Test-BridgeAssociationNotFound $innerToken -AssociationRead)
$atBoundary = New-TestWrappedException $other (('x' * 588) + '(0x8004000B)')
Assert-Test 'token ending at character 600 is accepted' (Test-BridgeAssociationNotFound $atBoundary -AssociationRead)
$beyondBoundary = New-TestWrappedException $other (('x' * 589) + '(0x8004000B)')
Assert-Test 'token crossing character 600 is rejected' (-not (Test-BridgeAssociationNotFound $beyondBoundary -AssociationRead))
$bare = New-TestWrappedException $other 'Not found 0x8004000B'
Assert-Test 'bare code without parentheses is rejected' (-not (Test-BridgeAssociationNotFound $bare -AssociationRead))
$plain = New-TestWrappedException $other 'Not found'
Assert-Test 'Not found words alone are rejected' (-not (Test-BridgeAssociationNotFound $plain -AssociationRead))
$value = Invoke-BridgeUserLoginRead { throw $nested } -UserId 701
Assert-Test 'scoped injected association read becomes detached' (Test-BridgeDetachedUser $value)
$failed = $false
try { Invoke-BridgeUserLoginRead { throw $nested } } catch { $failed = $true }
Assert-Test 'an unscoped injected failure is not detached' $failed
$failed = $false
try { Invoke-BridgeUserLoginRead { throw $other } -UserId 701 } catch { $failed = $true }
Assert-Test 'scoped injected different failure is propagated' $failed

$script:diagnosticCalls = [Collections.Generic.List[int]]::new()
$script:connectCalls = 0
$script:diagnosticFailure = New-TestWrappedException $notFound (
    'Not found (0x8004000B) <bin>ZZ_SPIKE_ENCODED_PAYLOAD</bin> ZZ_SPIKE_PRIVATE_LOGIN ZZ_SPIKE_PRIVATE_PASSWORD')
$operations = [pscustomobject]@{}
$operations | Add-Member ScriptMethod GetUserList {
    @(
        @{ Key = 701; Name = 'ZZ_SPIKE_Detached Person' },
        @{ Key = 702; Name = 'ZZ_SPIKE_Linked Person' },
        @{ Key = 703; Name = 'ZZ_SPIKE_Other Failure' }
    )
}
$operations | Add-Member ScriptMethod GetUserAccounts {
    @(@{ ID = 701 }, @{ ID = 702 }, @{ ID = 703 })
}
$operations | Add-Member ScriptMethod GetLoginAccountOfUser {
    param($Id)
    $script:diagnosticCalls.Add($Id)
    if ($Id -eq 701) { throw $script:diagnosticFailure }
    if ($Id -eq 703) { throw [Runtime.InteropServices.COMException]::new('ZZ_SPIKE denied', [int]0x80070005) }
    return @{ AccountName = 'ZZ_SPIKE_PRIVATE_LOGIN' }
}
$script:diagnosticVault = [pscustomobject]@{ Name = 'testVault'; UserOperations = $operations }
function Connect-BridgeVault {
    $script:connectCalls++
    return @{ Vault = $script:diagnosticVault }
}
$tokens = $null
$errors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile(
    (Join-Path $PSScriptRoot 'diag-detached-user.ps1'), [ref]$tokens, [ref]$errors)
if ($errors.Count -gt 0) { throw 'Diagnostic source has syntax errors.' }
foreach ($node in $ast.EndBlock.Statements | Where-Object {
    $_ -is [Management.Automation.Language.FunctionDefinitionAst]
}) { . ([scriptblock]::Create($node.Extent.Text)) }
$entry = @($ast.EndBlock.Statements | Where-Object {
    $_ -is [Management.Automation.Language.TryStatementAst]
})[0]
$VaultName = 'testVault'
$lines = @(. ([scriptblock]::Create($entry.Extent.Text)))
$records = @($lines | ForEach-Object { $_ | ConvertFrom-Json -AsHashtable })
Assert-Test 'actual diagnostic entry emits one JSON line per user' ($records.Count -eq 3)
Assert-Test 'diagnostic calls association once for every enumerated user' (
    ($diagnosticCalls -join ',') -ceq '701,702,703' -and $connectCalls -eq 1
)
Assert-Test 'diagnostic includes the user ID and generic detached label' (
    $records[0].userId -eq 701 -and $records[0].displayName -ceq 'a detached vault user'
)
Assert-Test 'diagnostic distinguishes return from throw' (
    $records[0].outcome -ceq 'threw' -and $records[1].outcome -ceq 'returned' -and
    $records[1].exceptions.Count -eq 0 -and $records[2].outcome -ceq 'threw'
)
Assert-Test 'diagnostic retains every actual wrapper and inner HRESULT' (
    $records[0].exceptions.Count -ge 3 -and
    @($records[0].exceptions.hResult) -contains '0x80040001' -and
    @($records[0].exceptions.hResult) -contains '0x8004000B'
)
Assert-Test 'diagnostic records exception types and short previews' (
    @($records[0].exceptions | Where-Object { -not $_.type -or $_.message.Length -gt 160 }).Count -eq 0
)
$json = $lines -join "`n"
Assert-Test 'diagnostic output omits login credentials and encoded blocks' (
    $json -notmatch 'ZZ_SPIKE_PRIVATE|ZZ_SPIKE_ENCODED|<bin>|AccountName'
)
Assert-Test 'diagnostic strips an unclosed encoded block' (
    (Get-DetachedDiagnosticMessage 'Not found <bin>ZZ_SPIKE_ENCODED_PAYLOAD') -ceq 'Not found '
)
Assert-Test 'diagnostic strips mixed-case multiline encoded blocks before truncation' (
    (Get-DetachedDiagnosticMessage ("Not found <BiN>`n" + ('x' * 200) + '</bIN> (0x8004000B)')) -ceq
    'Not found  (0x8004000B)'
)
Assert-Test 'diagnostic preview uses at most the first 160 sanitized characters' (
    (Get-DetachedDiagnosticMessage ('x' * 170)) -ceq ('*' * 160)
)
$failed = $false
try { Invoke-DetachedUserDiagnostic -VaultName 'ZZ_SPIKE_OTHER_VAULT' } catch { $failed = $true }
Assert-Test 'requested wrong vault is refused before connection' ($failed -and $connectCalls -eq 1)
$script:diagnosticVault.Name = 'ZZ_SPIKE_OTHER_VAULT'
$failed = $false
try { Invoke-DetachedUserDiagnostic -VaultName 'testVault' } catch { $failed = $true }
Assert-Test 'returned wrong vault is refused before user reads' ($failed -and $diagnosticCalls.Count -eq 3)
$script:diagnosticVault.Name = 'testVault'
$missing = Get-BridgeUserLogin $operations 701
Assert-Test 'real association wrapper classifies nested error and resolves display name' (
    (Test-BridgeDetachedUser $missing) -and $null -eq $missing.association -and
    $missing.FullName -ceq 'ZZ_SPIKE_Detached Person'
)
$script:diagnosticFailure = $token
$missing = Get-BridgeUserLogin $operations 701
Assert-Test 'real association wrapper applies the message-token compromise' (Test-BridgeDetachedUser $missing)
$script:diagnosticFailure = $other
$failed = $false
try { Get-BridgeUserLogin $operations 701 } catch { $failed = $true }
Assert-Test 'real association wrapper propagates an unrelated error' $failed
. (Join-Path $repoRoot 'scripts\_mfiles-common.ps1')
$script:scriptsRoot = Join-Path $repoRoot 'scripts'
$planner = [Management.Automation.Language.Parser]::ParseFile(
    (Join-Path $repoRoot 'scripts\bridge-plan.ps1'), [ref]$tokens, [ref]$errors)
if ($errors.Count -gt 0) { throw 'Planner source has syntax errors.' }
foreach ($name in @('Add-Error', 'Add-Warning', 'Get-Aliases', 'New-Record', 'Get-Inventory',
    'Add-DetachedUserWarnings', 'Add-PeopleToProvision', 'Add-SecurityChanges')) {
    $node = @($planner.EndBlock.Statements | Where-Object {
        $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name
    })
    if ($node.Count -ne 1) { throw 'Expected one production planner function.' }
    . ([scriptblock]::Create($node[0].Extent.Text.Replace('$PSScriptRoot', '$script:scriptsRoot')))
}
$securityNode = @($planner.FindAll({
    param($item)
    $item -is [Management.Automation.Language.IfStatementAst] -and
    $item.Clauses[0].Item1.Extent.Text -ceq '$hasSecurityChanges'
}, $true))
if ($securityNode.Count -ne 1) { throw 'Expected one production security block.' }
$securityBlock = [scriptblock]::Create($securityNode[0].Extent.Text)
$finish = @($planner.EndBlock.Statements | Where-Object {
    $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'Finish-Result'
})[0]
$setOk = [scriptblock]::Create($finish.Body.EndBlock.Statements[0].Extent.Text)
$main = @($planner.EndBlock.Statements | Where-Object {
    $_ -is [Management.Automation.Language.TryStatementAst]
})[0]
$plannerCatch = [scriptblock]::Create(($main.CatchClauses[0].Body.Statements.Extent.Text -join "`n"))
function Finish-Result { throw 'ZZ_SPIKE unexpected planner stop.' }
function Reset-PlannerResult {
    $script:result = [ordered]@{
        ok = $false
        items = [Collections.Generic.List[object]]::new()
        errors = [Collections.Generic.List[object]]::new()
        warnings = [Collections.Generic.List[object]]::new()
    }
}
$blueprint = Get-Content -LiteralPath (Join-Path $repoRoot 'blueprints\spikes\provision-one-person-2.json') -Raw |
    ConvertFrom-Json -AsHashtable
Reset-PlannerResult
$initial = Add-PeopleToProvision $blueprint.peopleToProvision @{ loginAccount = @(); user = @(); userGroup = @() }
$script:identifier = [string]$initial.items[0].loginName
$empty = [pscustomobject]@{}
foreach ($method in @('GetUserGroupList', 'GetValueListsAdmin', 'GetObjectTypesAdmin',
    'GetPropertyDefsAdmin', 'GetWorkflowsAdmin', 'GetLoginAccounts')) {
    $empty | Add-Member ScriptMethod $method { return @() }
}
$plannerOperations = [pscustomobject]@{}
$plannerOperations | Add-Member ScriptMethod GetUserList {
    return @{ Key = 701; Name = 'ZZ_SPIKE_Detached Person' }
}
$plannerOperations | Add-Member ScriptMethod GetUserAccounts { return @{ ID = 701; Enabled = $false } }
$plannerOperations | Add-Member ScriptMethod GetLoginAccountOfUser {
    param($Id)
    throw $script:plannerFailure
}
$vault = [pscustomobject]@{
    Name = 'testVault'; UserOperations = $plannerOperations; UserGroupOperations = $empty
    ValueListOperations = $empty; ObjectTypeOperations = $empty
    PropertyDefOperations = $empty; WorkflowOperations = $empty
}
$server = [pscustomobject]@{ LoginAccountOperations = $empty }
$hasSecurityChanges = $true
$hasPeopleToProvision = $true
$fourth = [Runtime.InteropServices.COMException]::new(
    "ZZ_SPIKE denied (0x80070005)`r`n<bin>ZZ_SPIKE_ENCODED_PAYLOAD</bin>`t" + ('x' * 450),
    [int]0x80070005)
$shape = 0
foreach ($failure in @($notFound, $nested, $token, $fourth)) {
    $shape++
    $script:plannerFailure = $failure
    Reset-PlannerResult
    try {
        $inventory = Get-Inventory $vault $true $server $true
        . $securityBlock
    } catch { . $plannerCatch }
    . $setOk
    if ($shape -le 3) {
        Assert-Test "shape $shape real security plan returns ok with detached warning" (
            $result.ok -eq $true -and $result.warnings.Count -eq 1 -and
            $result.warnings[0].code -ceq 'W_DETACHED_USER_PRESENT'
        )
        Assert-Test "shape $shape real blueprint plans person Create" (
            $result.securityChanges.items[0].name -ceq $blueprint.peopleToProvision[0].name -and
            $result.securityChanges.items[0].loginAction -ceq 'create' -and
            $result.securityChanges.items[0].vaultUserAction -ceq 'create'
        )
        $publicText = $result.warnings | ConvertTo-Json -Depth 10 -Compress
    } else {
        Assert-Test 'fourth shape fails the real planner read and error path' (
            -not $result.ok -and $result.errors.Count -eq 1 -and $result.errors[0].code -ceq 'E_API'
        )
        $message = $result.errors[0].message
        Assert-Test 'plan errors remove blobs and retain HRESULT tokens' (
            $message -notmatch '<bin>|ZZ_SPIKE_ENCODED_PAYLOAD' -and $message.Contains('(0x80070005)')
        )
        Assert-Test 'long plan error is exactly 400 characters and one line' (
            $message.Length -eq 400 -and $message -notmatch '[\r\n\t]'
        )
        $publicText = $result | ConvertTo-Json -Depth 20 -Compress
    }
    Assert-Test "shape $shape public diagnostics omit identifier and temporary value" (
        $publicText -notmatch ('(?<![A-Za-z0-9])' + [regex]::Escape($identifier) + '(?![A-Za-z0-9])')
    )
}
Reset-PlannerResult
Add-Error 'E_API' "Not found (0x8004000B)<BiN>`nZZ_SPIKE_ENCODED_PAYLOAD`r`n</bIN>`r`nwrapper (0x80040001)" 'plan'
Assert-Test 'plan redaction handles mixed-case multiline blobs and both codes' (
    $result.errors[0].message -ceq 'Not found (0x8004000B) wrapper (0x80040001)'
)
Add-Error 'E_API' 'ZZ_SPIKE failed (0x80070005) <bin>ZZ_SPIKE_ENCODED_PAYLOAD' 'plan'
Assert-Test 'plan redaction strips an unclosed blob' (
    $result.errors[1].message -ceq 'ZZ_SPIKE failed (0x80070005)'
)
Write-Output "PASS: D58 step 9g completed offline ($checks checks; fake connections only; no storage or approval files)."
