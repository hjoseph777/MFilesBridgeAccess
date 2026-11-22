# Step 17e-fix (PRD D52): read-only diagnostic of the workflow ACLs the server returns.
# Resolves testVault by name, then by its recorded GUID (Connect-BridgeVault), and workflow
# ZZ_SPIKE_WF_Permissions by name. Reads each state's StateACL and each transition's
# AccessControlList member by member. Writes nothing to the vault or server. Output goes only to
# local\discovery-diag\. No user names or configuration values are written.
param([switch]$Json)

$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$commandRoot = Join-Path $root 'scripts'
. (Join-Path $commandRoot '_mfiles-common.ps1')
. (Join-Path $commandRoot 'lib\bridge-guard.ps1')

$WorkflowName = 'ZZ_SPIKE_WF_Permissions'
$GroupIds = @(106, 107)

# The production snapshot function, loaded unchanged from bridge-apply.ps1, so that its failing line is reported.
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $commandRoot 'bridge-apply.ps1'), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw 'Cannot parse bridge-apply.ps1.' }
foreach ($name in @('New-BridgeError', 'Get-WorkflowPermissionSnapshot')) {
    $node = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name }, $true))
    if ($node.Count -ne 1) { throw "Function $name not found exactly once." }
    . ([scriptblock]::Create($node[0].Extent.Text))
}
$snapshotStart = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Get-WorkflowPermissionSnapshot' }, $true))[0].Extent.StartLineNumber

function Get-ShortMessage($ErrorRecord) {
    $message = [string]$ErrorRecord.Exception.Message
    $message = [regex]::Replace($message, '(?is)<bin\b[^>]*>.*?(?:</bin\s*>|$)', '<binary removed>')
    $message = [regex]::Replace($message, '\s+', ' ').Trim()
    return $message.Substring(0, [Math]::Min(200, $message.Length))
}
function Get-TypeLabel($Value) {
    if ($null -eq $Value) { return 'null' }
    $names = @($Value.PSObject.TypeNames)
    if ($names.Count -gt 0 -and $names[0] -like 'System.__ComObject#*') { return $names[0] }
    return $Value.GetType().FullName
}
function Invoke-Step($Steps, [string]$Name, [scriptblock]$Block) {
    try {
        $value = & $Block
        $Steps.Add([ordered]@{ step = $Name; ok = $true; type = (Get-TypeLabel $value); value = $(if ($value -is [ValueType] -or $value -is [string]) { $value } else { $null }) })
        return , $value
    } catch {
        $Steps.Add([ordered]@{ step = $Name; ok = $false; type = ''; error = (Get-ShortMessage $_) })
        return $null
    }
}
function Read-Data($Steps, [string]$Prefix, $Data) {
    foreach ($field in @('ReadPermission', 'EditPermission', 'DeletePermission', 'ChangePermissionsPermission', 'AttachObjectsPermission')) {
        $f = $field
        [void](Invoke-Step $Steps "$Prefix.$f" { [int]$Data.$f })
    }
}

function Get-AclDiagnosis($Owner, [string]$Kind) {
    $steps = [System.Collections.Generic.List[object]]::new()
    $property = if ($Kind -ceq 'state') { 'StateACL' } else { 'AccessControlList' }
    # Direct assignment: no pipeline output, so the COM object is never enumerated.
    $acl = $null
    try {
        $acl = $Owner.$property
        $steps.Add([ordered]@{ step = "owner.$property (direct assignment)"; ok = $true; type = (Get-TypeLabel $acl) })
    } catch { $steps.Add([ordered]@{ step = "owner.$property (direct assignment)"; ok = $false; error = (Get-ShortMessage $_) }) }
    # The production pattern at the readback call site: the ACL leaves an if-expression as pipeline output.
    try {
        $viaIf = if ($Kind -ceq 'state') { $Owner.StateACL } else { $Owner.AccessControlList }
        $steps.Add([ordered]@{ step = "owner.$property (if-expression, production pattern)"; ok = $true; type = (Get-TypeLabel $viaIf)
            isArray = ($viaIf -is [array]); count = @($viaIf).Count })
    } catch { $steps.Add([ordered]@{ step = "owner.$property (if-expression, production pattern)"; ok = $false; error = (Get-ShortMessage $_) }) }
    if ($null -eq $acl) { return $steps }

    [void](Invoke-Step $steps 'acl.Count' { [int]$acl.Count })
    [void](Invoke-Step $steps 'acl.IsFullyAuthoritative' { [bool]$acl.IsFullyAuthoritative })
    [void](Invoke-Step $steps 'acl.AutomaticComponents.Count' { [int]$acl.AutomaticComponents.Count })
    $component = Invoke-Step $steps 'acl.CustomComponent' { $acl.CustomComponent }
    if ($null -ne $component) {
        foreach ($p in @('IsActive', 'HasNamedACLLink', 'HasPseudoUsers', 'HasCurrentUserBinding')) {
            $propName = $p
            [void](Invoke-Step $steps "component.$propName" { [bool]$component.$propName })
        }
        $entries = Invoke-Step $steps 'component.AccessControlEntries' { $component.AccessControlEntries }
        if ($null -ne $entries) {
            [void](Invoke-Step $steps 'entries.IsEmpty' { [bool]$entries.IsEmpty })
            # Unary comma: keep the keys collection whole instead of unrolling it as block output.
            $keys = Invoke-Step $steps 'entries.GetKeys()' { , $entries.GetKeys() }
            if ($null -ne $keys) {
                $count = Invoke-Step $steps 'keys.Count' { [int]$keys.Count }
                $byForeach = [System.Collections.Generic.List[object]]::new()
                try {
                    foreach ($k in $keys) { $byForeach.Add($k) }
                    $steps.Add([ordered]@{ step = 'keys (foreach enumeration)'; ok = $true; count = $byForeach.Count })
                } catch { $steps.Add([ordered]@{ step = 'keys (foreach enumeration)'; ok = $false; error = (Get-ShortMessage $_) }) }
                $byIndex = [System.Collections.Generic.List[object]]::new()
                if ($count -is [int]) {
                    for ($i = 1; $i -le $count; $i++) {
                        $index = $i
                        $k = Invoke-Step $steps "keys.Item($index)" { $keys.Item($index) }
                        if ($null -ne $k) { $byIndex.Add($k) }
                    }
                }
                $useKeys = if ($byIndex.Count -gt 0) { $byIndex } else { $byForeach }
                $n = 0
                foreach ($key in $useKeys) {
                    $n++
                    $k = $key
                    [void](Invoke-Step $steps "key[$n].UserOrGroupID" { [int]$k.UserOrGroupID })
                    [void](Invoke-Step $steps "key[$n].IsGroup" { [bool]$k.IsGroup })
                    [void](Invoke-Step $steps "key[$n].IsPseudoUser" { [bool]$k.IsPseudoUser })
                    $data = Invoke-Step $steps "entries.At(key[$n])" { $entries.At($k) }
                    if ($null -ne $data) { Read-Data $steps "key[$n].data" $data }
                }
            }
        }
        foreach ($groupId in $GroupIds) {
            $g = $groupId
            $data = Invoke-Step $steps "component.GetACEByUserOrGroupID($g, group)" { $component.GetACEByUserOrGroupID($g, $true) }
            if ($null -ne $data) { Read-Data $steps "group$g.data" $data }
        }
    }
    # The production function on the directly assigned ACL, and on the if-expression value.
    foreach ($variant in @('direct', 'if-expression')) {
        $aclArgument = if ($variant -ceq 'direct') { , $acl } elseif ($Kind -ceq 'state') { $Owner.StateACL } else { $Owner.AccessControlList }
        try {
            $snapshot = Get-WorkflowPermissionSnapshot $aclArgument
            $steps.Add([ordered]@{ step = "production Get-WorkflowPermissionSnapshot ($variant)"; ok = $true
                entries = @($snapshot | ForEach-Object { [ordered]@{ vaultId = $_.vaultId; read = $_.read; edit = $_.edit; delete = $_.delete; changePermissions = $_.changePermissions } }) })
        } catch {
            $line = [int]$_.InvocationInfo.ScriptLineNumber
            $steps.Add([ordered]@{ step = "production Get-WorkflowPermissionSnapshot ($variant)"; ok = $false; error = (Get-ShortMessage $_)
                functionLine = $line; bridgeApplyLine = $(if ($line -gt 0) { $snapshotStart + $line - 1 } else { 0 })
                statement = ([string]$_.InvocationInfo.Line).Trim() })
        }
    }
    return $steps
}

$connection = Connect-BridgeVault
$vault = $connection.Vault
$workflows = @($vault.WorkflowOperations.GetWorkflowsAdmin() | Where-Object { [string]$_.Workflow.Name -ceq $WorkflowName })
if ($workflows.Count -ne 1) { throw "Workflow '$WorkflowName' was not found exactly once by name." }
$workflowId = [int]$workflows[0].Workflow.ID
$admin = $vault.WorkflowOperations.GetWorkflowAdmin($workflowId)

$report = [ordered]@{
    command = 'diag-workflow-acl'; startedAt = [DateTime]::UtcNow.ToString('o'); vault = [string]$vault.Name
    workflow = $WorkflowName; workflowId = $workflowId; owners = [System.Collections.Generic.List[object]]::new()
}
foreach ($state in @($admin.States)) {
    $report.owners.Add([ordered]@{ kind = 'state'; id = [int]$state.ID; name = [string]$state.Name; steps = @(Get-AclDiagnosis $state 'state') })
}
foreach ($transition in @($admin.StateTransitions)) {
    $report.owners.Add([ordered]@{ kind = 'transition'; id = [int]$transition.ID; name = [string]$transition.Name; steps = @(Get-AclDiagnosis $transition 'transition') })
}

$outDirectory = Join-Path $root 'local\discovery-diag'
[void](New-Item -ItemType Directory -Path $outDirectory -Force)
$outPath = Join-Path $outDirectory ("workflow-acl-{0}.json" -f [DateTime]::Now.ToString('yyyyMMdd-HHmmss'))
[IO.File]::WriteAllText($outPath, (ConvertTo-Json -InputObject $report -Depth 20), [Text.UTF8Encoding]::new($false))

if ($Json) { ConvertTo-Json -InputObject $report -Depth 20 -Compress; return }
Write-Output "output: $outPath"
Write-Output "workflow: $WorkflowName id $workflowId"
foreach ($owner in $report.owners) {
    Write-Output "== $($owner.kind) $($owner.name) id $($owner.id)"
    foreach ($s in $owner.steps) {
        $detail = if ($s.ok) {
            $parts = @("type=$($s.type)")
            if ($s.Contains('value') -and $null -ne $s.value) { $parts += "value=$($s.value)" }
            if ($s.Contains('count')) { $parts += "count=$($s.count)" }
            if ($s.Contains('isArray')) { $parts += "isArray=$($s.isArray)" }
            if ($s.Contains('entries')) { $parts += 'entries=' + ((@($s.entries) | ForEach-Object { "$($_.vaultId)[r=$($_.read),e=$($_.edit),d=$($_.delete),c=$($_.changePermissions)]" }) -join ';') }
            $parts -join ' '
        } else {
            $extra = if ($s.Contains('bridgeApplyLine')) { " bridgeApplyLine=$($s.bridgeApplyLine) statement=$($s.statement)" } else { '' }
            "error=$($s.error)$extra"
        }
        Write-Output ("  {0} {1}: {2}" -f $(if ($s.ok) { 'OK  ' } else { 'FAIL' }), $s.step, $detail)
    }
}
