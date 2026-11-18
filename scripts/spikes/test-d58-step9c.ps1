$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$checks = 0

function Assert-Condition([string]$Label, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL: $Label" }
    $script:checks++
    Write-Output "PASS: $Label"
}

function Read-TestAst([string]$Path) {
    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
    if ($errors.Count -gt 0) { throw "Syntax errors in $Path." }
    return $ast
}

function Get-TestFunction($Ast, [string]$Name) {
    $nodes = @($Ast.EndBlock.Statements | Where-Object {
        $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $Name
    })
    if ($nodes.Count -ne 1) { throw "Expected one production function named $Name." }
    return $nodes[0].Extent.Text
}

function Stop-Approval([string]$Code, [string]$Message) {
    throw "$Code; $Message"
}

$approveAst = Read-TestAst (Join-Path $repoRoot 'scripts\bridge-approve.ps1')
$applyAst = Read-TestAst (Join-Path $repoRoot 'scripts\bridge-apply.ps1')
$planAst = Read-TestAst (Join-Path $repoRoot 'scripts\bridge-plan.ps1')
$transportCode = Get-TestFunction $approveAst 'Invoke-BridgeJson'
$guardedCall = '& (Join-Path $PSScriptRoot $Script) @guardedParameters'
if (-not $transportCode.Contains($guardedCall)) { throw 'Expected the production hashtable invocation.' }
$Pwsh = Join-Path $PSHOME 'pwsh.exe'
$testPlanId = [guid]::NewGuid().ToString()
$script:stubRoot = Join-Path ([IO.Path]::GetTempPath()) "ZZ_SPIKE_D58_STEP9C_$([guid]::NewGuid().ToString('N'))"

function Invoke-ApprovalProbe([string]$Script, [string[]]$CommandArguments, [switch]$OldArrayForm) {
    $code = $transportCode
    if ($OldArrayForm) {
        $code = $code.Replace($guardedCall, '& (Join-Path $PSScriptRoot $Script) @Arguments -Json')
    }
    . ([scriptblock]::Create($code.Replace('$PSScriptRoot', '$script:stubRoot')))
    Invoke-BridgeJson $Script $CommandArguments
}

[void][IO.Directory]::CreateDirectory($stubRoot)
try {
    # Copy the real parameter declarations, not the command body or its dependencies.
    $stubBody = @'
$bound = @{}
foreach ($key in $PSBoundParameters.Keys) {
    $value = $PSBoundParameters[$key]
    if ($value -is [System.Management.Automation.SwitchParameter]) { $value = $value.IsPresent }
    $bound[$key] = $value
}
[ordered]@{ ok = $true; bound = $bound; leftovers = @($args); processId = $PID } |
    ConvertTo-Json -Depth 10 -Compress
exit 0
'@
    foreach ($fixture in @(
        @{ Name = 'bridge-apply.ps1'; Ast = $applyAst },
        @{ Name = 'bridge-plan.ps1'; Ast = $planAst }
    )) {
        [IO.File]::WriteAllText((Join-Path $stubRoot $fixture.Name),
            ($fixture.Ast.ParamBlock.Extent.Text + "`n" + $stubBody), [Text.UTF8Encoding]::new($false))
    }

    $arguments = @('-Rollback', $testPlanId, '-OpenProvisioningGuard')
    $bound = Invoke-ApprovalProbe 'bridge-apply.ps1' $arguments
    Assert-Condition 'real guarded transport binds Rollback to the plan ID' (
        $bound.bound.Rollback -ceq $testPlanId
    )
    Assert-Condition 'real guarded transport binds OpenProvisioningGuard as a switch' (
        $bound.bound.OpenProvisioningGuard -is [bool] -and $bound.bound.OpenProvisioningGuard
    )
    Assert-Condition 'real guarded transport binds Json as a switch' (
        $bound.bound.Json -is [bool] -and $bound.bound.Json
    )
    Assert-Condition 'real guarded transport has only the three named parameters and no leftovers' (
        $bound.bound.Count -eq 3 -and $bound.leftovers.Count -eq 0
    )
    Assert-Condition 'guarded transport runs in this process' ($bound.processId -eq $PID)

    $old = Invoke-ApprovalProbe 'bridge-apply.ps1' $arguments -OldArrayForm
    Assert-Condition 'old array binds option names to positional mode parameters' (
        $old.bound.PlanId -ceq '-Rollback' -and $old.bound.Rollback -ceq $testPlanId -and
        $old.bound.Readback -ceq '-OpenProvisioningGuard'
    )
    $oldModes = @('PlanId', 'Rollback', 'Readback', 'Status' | Where-Object { $old.bound[$_] })
    Assert-Condition 'old array invocation fails the exactly-one-mode rule' ($oldModes.Count -ne 1)
    Assert-Condition 'old array invocation fails to bind the guard switch' (
        -not $old.bound.ContainsKey('OpenProvisioningGuard')
    )

    $failure = ''
    try { $null = Invoke-ApprovalProbe 'bridge-apply.ps1' @('-Status', '-OpenProvisioningGuard') }
    catch { $failure = $_.Exception.Message }
    Assert-Condition 'guarded transport refuses an unexpected argument shape with E_SCHEMA' (
        $failure -like 'E_SCHEMA;*'
    )

    $status = Invoke-ApprovalProbe 'bridge-apply.ps1' @('-Status')
    Assert-Condition 'unchanged native transport binds Status and Json without leftovers' (
        $status.bound.Count -eq 2 -and $status.bound.Status -and $status.bound.Json -and
        $status.leftovers.Count -eq 0 -and $status.processId -ne $PID
    )
    $verify = Invoke-ApprovalProbe 'bridge-plan.ps1' @('-Verify', $testPlanId)
    Assert-Condition 'unchanged approval verification transport binds Verify and Json' (
        $verify.bound.Count -eq 2 -and $verify.bound.Verify -ceq $testPlanId -and
        $verify.bound.Json -and $verify.leftovers.Count -eq 0 -and $verify.processId -ne $PID
    )
    $verifyCode = Get-TestFunction $applyAst 'Invoke-PlanVerify'
    . ([scriptblock]::Create($verifyCode.Replace('$PSScriptRoot', '$script:stubRoot')))
    $verify = Invoke-PlanVerify $testPlanId
    Assert-Condition 'real apply verification wrapper binds Verify and Json through child pwsh' (
        $verify.bound.Count -eq 2 -and $verify.bound.Verify -ceq $testPlanId -and
        $verify.bound.Json -and $verify.leftovers.Count -eq 0 -and $verify.processId -ne $PID
    )

    . (Join-Path $repoRoot 'scripts\lib\provisioning-apply.ps1')
    . (Join-Path $repoRoot 'scripts\lib\provisioning-recovery.ps1')
    . (Join-Path $repoRoot 'scripts\lib\provisioning-real-adapter.ps1')
    $calls = [System.Collections.Generic.List[string]]::new()
    $raw = @{
        ReadServerLogins = { return @{ AccountName = 'ZZ_SPIKE_BINDING_ACCOUNT'; FullName = 'ZZ_SPIKE Binding'; Enabled = $true } }
        ReadVaultUsers = { return @{ ID = 701; LoginName = 'ZZ_SPIKE_BINDING_ACCOUNT'; Enabled = $true } }
        ReadUserGroups = { return @{ Key = 77 } }
        ReadUserGroup = {
            param($Id)
            if ($Id -isnot [int] -or $Id -ne 77) { throw 'Incorrect group binding.' }
            return @{ UserGroup = @{ Name = 'ZZ_SPIKE_BINDING_GROUP'; Members = @(701) } }
        }
        ReadGroupMembers = { param($Group) return $Group.Members }
        ReadUserLogin = {
            param($Id)
            if ($Id -isnot [int] -or $Id -ne 701) { throw 'Incorrect user binding.' }
            return @{ AccountName = 'ZZ_SPIKE_BINDING_ACCOUNT'; FullName = 'ZZ_SPIKE Binding' }
        }
        AddMembership = {
            param($GroupId, $MemberId)
            if ($GroupId -isnot [int] -or $MemberId -isnot [int]) { throw 'Incorrect membership types.' }
            $calls.Add("add:$GroupId/$MemberId")
        }.GetNewClosure()
        RemoveMembership = {
            param($GroupId, $MemberId)
            if ($GroupId -isnot [int] -or $MemberId -isnot [int]) { throw 'Incorrect membership types.' }
            $calls.Add("remove:$GroupId/$MemberId")
        }.GetNewClosure()
        RemoveVaultUser = { param($Id) $calls.Add("vaultUser:$Id") }.GetNewClosure()
        RemoveGroup = { param($Id) $calls.Add("group:$Id") }.GetNewClosure()
        RemoveLogin = { param($Name) $calls.Add("login:$Name") }.GetNewClosure()
    }
    $recovery = New-ProvisioningRecoveryAdapter $raw
    Assert-Condition 'real recovery adapter forwards login inventory' (
        (Invoke-RecoveryAdapter $recovery 'GetLoginAccounts').AccountName -ceq 'ZZ_SPIKE_BINDING_ACCOUNT'
    )
    Assert-Condition 'real recovery adapter forwards vault user inventory' (
        (Invoke-RecoveryAdapter $recovery 'GetUserAccounts').ID -eq 701
    )
    Assert-Condition 'real recovery adapter forwards group inventory' (
        (Invoke-RecoveryAdapter $recovery 'GetUserGroupList').Key -eq 77
    )
    Assert-Condition 'real recovery adapter binds positional group lookup' (
        (Invoke-RecoveryAdapter $recovery 'GetUserGroupAdmin' @('77')).UserGroup.Name -ceq 'ZZ_SPIKE_BINDING_GROUP'
    )
    Assert-Condition 'real recovery adapter binds positional user lookup' (
        (Invoke-RecoveryAdapter $recovery 'GetLoginAccountOfUser' @('701')).AccountName -ceq 'ZZ_SPIKE_BINDING_ACCOUNT'
    )
    foreach ($method in @('GetUserDependencies', 'GetGroupDependencies', 'GetLoginDependencies')) {
        Assert-Condition "real recovery adapter keeps $method unknown" (
            (Invoke-RecoveryAdapter $recovery $method @('701')).known -eq $false
        )
    }
    Invoke-RecoveryAdapter $recovery 'AddMemberToUserGroup' @('77', '701')
    Invoke-RecoveryAdapter $recovery 'RemoveMemberFromUserGroup' @('77', '701')
    Invoke-RecoveryAdapter $recovery 'RemoveUserAccount' @('701')
    Invoke-RecoveryAdapter $recovery 'RemoveUserGroupAdmin' @('77')
    Invoke-RecoveryAdapter $recovery 'RemoveLoginAccount' @('ZZ_SPIKE_BINDING_ACCOUNT')
    Assert-Condition 'real recovery dispatch preserves positional action arguments' (
        ($calls -join ',') -ceq 'add:77/701,remove:77/701,vaultUser:701,group:77,login:ZZ_SPIKE_BINDING_ACCOUNT'
    )
    $adapter = New-ProvisioningApplyAdapter $raw @{} ''
    $snapshot = Invoke-ProvisioningAdapter $adapter 'GetSnapshot'
    Assert-Condition 'real snapshot adapter binds reads and produces the expected inventory shape' (
        $snapshot.loginAccounts.Count -eq 1 -and $snapshot.users.Count -eq 1 -and
        $snapshot.users[0].id -eq 701 -and $snapshot.users[0].name -ceq 'ZZ_SPIKE Binding' -and
        $snapshot.userGroups.Count -eq 1 -and $snapshot.userGroups[0].id -eq 77 -and
        $snapshot.userGroups[0].memberIds.Count -eq 1 -and $snapshot.userGroups[0].memberIds[0] -eq 701
    )

    Write-Output "PASS: D58 step 9c completed offline ($checks checks; real script binding; stub scripts and raw adapter operations only)."
} finally {
    Remove-Item -LiteralPath $stubRoot -Recurse -Force
}
