$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    throw 'PowerShell 7 is required.'
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$livePath = Join-Path $repoRoot 'scripts\lib\provisioning-live.ps1'
$applyPath = Join-Path $repoRoot 'scripts\lib\provisioning-apply.ps1'
$bridgePath = Join-Path $repoRoot 'scripts\bridge-apply.ps1'
$failures = [System.Collections.Generic.List[string]]::new()
. (Join-Path $repoRoot 'scripts\_mfiles-common.ps1')
. $applyPath
. $livePath

function Assert-Condition([string]$Label, [bool]$Condition) {
    if ($Condition) {
        Write-Output "PASS: $Label"
    } else {
        $failures.Add($Label)
    }
}

function New-TestApiFields {
    return [ordered]@{
        LoginAccount = [ordered]@{
            RequiredFields = 'mock-confirmed'
            AccountName = 'mock-confirmed'
            UserName = 'mock-confirmed'
            DomainName = 'mock-confirmed'
            AccountType = 'mock-confirmed'
            LicenseType = 'mock-confirmed'
            ServerRoles = 'mock-confirmed'
        }
        UserAccount = [ordered]@{
            RequiredFields = 'mock-confirmed'
            VaultRoles = 'mock-confirmed'
            VaultLanguage = '0'
        }
    }
}

function Get-TestIdentifier([string]$PersonName) {
    $parts = @($PersonName -split '\s+' | Where-Object { $_ -ne '' })
    if ($parts.Count -lt 2) { return '' }
    return ("{0}{1}" -f $parts[0].Substring(0, 1), $parts[-1].Substring(0, 1)).ToLowerInvariant()
}

function New-TestPlan {
    param(
        [string]$VaultName = 'testVault',
        [string]$VaultGuid = 'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2',
        [string]$PersonName = 'ZZ_SPIKE_Avery Quinn',
        [string]$LoginAction = 'create',
        [string]$VaultUserAction = 'create',
        [object[]]$ExtraItems = @()
    )
    $loginName = Get-TestIdentifier $PersonName
    return [ordered]@{
        planId = 'ZZ_SPIKE_STEP7_PLAN'
        target = [ordered]@{ vaultName = $VaultName; vaultGuid = $VaultGuid }
        securityChanges = [ordered]@{
            items = @(
                [ordered]@{
                    kind = 'personProvisioning'
                    key = $PersonName
                    name = $PersonName
                    loginName = $loginName
                    loginAction = $LoginAction
                    vaultUserName = $PersonName
                    vaultUserAction = $VaultUserAction
                    association = $loginName
                }
            ) + @($ExtraItems)
        }
    }
}

function New-TestSnapshot {
    param(
        [object[]]$Logins = @(),
        [object[]]$Users = @(),
        [object[]]$Groups = @()
    )
    return [ordered]@{
        loginAccounts = @($Logins)
        users = @($Users)
        userGroups = @($Groups)
    }
}

function Get-TestPreflightCode($Plan, $Snapshot, $Fields = (New-TestApiFields)) {
    $errorItem = Get-ProvisioningFirstPassError $Plan $Snapshot $Fields 'testVault' 'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2'
    if ($null -eq $errorItem) { return '' }
    return [string]$errorItem.code
}

try {
    $personName = 'ZZ_SPIKE_Avery Quinn'
    $plan = New-TestPlan
    $person = @(Get-ProvisioningPlanItems $plan)[0]
    $snapshot = New-TestSnapshot
    $apiFields = New-TestApiFields

    Assert-Condition 'guard starts closed' (-not (Test-ProvisioningGuardOpen))
    try {
        Assert-ProvisioningGuardOpen
        $failures.Add('closed guard allowed provisioning')
    } catch {
        Assert-Condition 'closed guard refuses before adapter use' (
            $_.Exception.Data['Code'] -ceq 'E_PROVISIONING_GUARD_CLOSED'
        )
    }

    $scopeCall = [pscustomobject]@{ count = 0 }
    try {
        Invoke-ProvisioningGuardScope $true $true 'testVault' {
            $scopeCall.count++
            throw 'mock failure'
        }
        $failures.Add('guard scope did not return the mock error')
    } catch {
        Assert-Condition 'guard closes after an error' (
            $scopeCall.count -eq 1 -and -not (Test-ProvisioningGuardOpen)
        )
    }

    $nonInteractiveCalls = [pscustomobject]@{ count = 0 }
    try {
        Invoke-ProvisioningGuardScope $true $false 'testVault' {
            $nonInteractiveCalls.count++
        }
        $failures.Add('non-interactive guard scope ran')
    } catch {
        Assert-Condition 'non-interactive run refuses before command execution' (
            $_.Exception.Data['Code'] -ceq 'E_PROVISIONING_GUARD_INTERACTIVE' -and
            $nonInteractiveCalls.count -eq 0 -and -not (Test-ProvisioningGuardOpen)
        )
    }

    Assert-Condition 'D55(h) no answer refuses the write' (
        (Get-ProvisioningHumanAnswerError @{
            d55h = @{ answer = 'no' }; adminOnline = @{ answer = 'yes' }
        }).code -ceq 'E_NOT_APPROVED'
    )
    Assert-Condition 'Admin offline answer refuses the write' (
        (Get-ProvisioningHumanAnswerError @{
            d55h = @{ answer = 'yes' }; adminOnline = @{ answer = 'no' }
        }).code -ceq 'E_MFILES_ADMIN_OFFLINE'
    )

    Assert-Condition 'valid first-pass plan passes preflight' (
        (Get-TestPreflightCode $plan $snapshot $apiFields) -ceq ''
    )
    Assert-Condition 'wrong vault name fails preflight' (
        (Get-TestPreflightCode (New-TestPlan -VaultName 'otherVault') $snapshot $apiFields) -ceq 'E_VAULT_NOT_ALLOWED'
    )
    Assert-Condition 'wrong vault GUID fails preflight' (
        (Get-TestPreflightCode (New-TestPlan -VaultGuid '11111111-1111-1111-1111-111111111111') $snapshot $apiFields) -ceq 'E_VAULT_NOT_ALLOWED'
    )
    Assert-Condition 'non-spike name fails preflight' (
        (Get-TestPreflightCode (New-TestPlan -PersonName 'Avery Quinn') $snapshot $apiFields) -ceq 'E_PROVISIONING_FIRST_PASS_SCOPE'
    )
    Assert-Condition 'multiple people fail preflight' (
        (Get-TestPreflightCode (New-TestPlan -ExtraItems @(
            [ordered]@{ kind = 'personProvisioning'; name = 'ZZ_SPIKE_Bailey Rivera' }
        )) $snapshot $apiFields) -ceq 'E_PROVISIONING_FIRST_PASS_SCOPE'
    )
    Assert-Condition 'group request fails preflight' (
        (Get-TestPreflightCode (New-TestPlan -ExtraItems @(
            [ordered]@{ kind = 'userGroup'; name = 'ZZ_SPIKE_Team'; action = 'create' }
        )) $snapshot $apiFields) -ceq 'E_PROVISIONING_FIRST_PASS_SCOPE'
    )
    Assert-Condition 'membership request fails preflight' (
        (Get-TestPreflightCode (New-TestPlan -ExtraItems @(
            [ordered]@{ kind = 'userGroupMember'; name = 'ZZ_SPIKE_Avery Quinn'; action = 'add' }
        )) $snapshot $apiFields) -ceq 'E_PROVISIONING_FIRST_PASS_SCOPE'
    )
    Assert-Condition 'login Skip fails first-pass preflight' (
        (Get-TestPreflightCode (New-TestPlan -LoginAction 'skip') $snapshot $apiFields) -ceq 'E_PROVISIONING_FIRST_PASS_SCOPE'
    )
    Assert-Condition 'vault-user Skip fails first-pass preflight' (
        (Get-TestPreflightCode (New-TestPlan -VaultUserAction 'skip') $snapshot $apiFields) -ceq 'E_PROVISIONING_FIRST_PASS_SCOPE'
    )
    Assert-Condition 'existing login fails preflight' (
        (Get-TestPreflightCode $plan (New-TestSnapshot -Logins @(
            [ordered]@{ name = [string]$person.loginName; fullName = $personName }
        )) $apiFields) -ceq 'E_PLAN_STALE'
    )
    Assert-Condition 'existing vault user fails preflight' (
        (Get-TestPreflightCode $plan (New-TestSnapshot -Users @(
            [ordered]@{ id = 1; name = $personName }
        )) $apiFields) -ceq 'E_PLAN_STALE'
    )
    Assert-Condition 'UNVERIFIED placeholders fail preflight' (
        (Get-TestPreflightCode $plan $snapshot (Get-UnverifiedProvisioningApiFields)) -ceq 'E_UNVERIFIED_PROVISIONING_FIELDS'
    )

    $before = [ordered]@{
        vaultName = 'testVault'
        vaultGuid = 'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2'
        counts = [ordered]@{ users = 0; logins = 0; groups = 0 }
        metadataVersion = 10
        users = @()
        loginAccounts = @()
        userGroups = @()
    }
    $after = [ordered]@{
        vaultName = 'testVault'
        vaultGuid = 'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2'
        counts = [ordered]@{ users = 1; logins = 0; groups = 0 }
        metadataVersion = 11
        users = @([ordered]@{ name = $personName })
        loginAccounts = @()
        userGroups = @()
    }
    $comparison = Compare-ProvisioningEvidence $before $after
    Assert-Condition 'evidence comparison reports differences' (
        $comparison.different -gt 0 -and
        @($comparison.items | Where-Object { $_.status -ceq 'different' -and $_.field -ceq 'users' }).Count -eq 1
    )

    $tempDirectory = Join-Path ([IO.Path]::GetTempPath()) "ZZ_SPIKE_D58_STEP7_$([guid]::NewGuid().ToString('N'))"
    [void][IO.Directory]::CreateDirectory($tempDirectory)
    $runRecordPath = Join-Path $tempDirectory 'run.json'
    $evidencePath = Join-Path $tempDirectory 'evidence.json'
    try {
        $humanAnswers = [ordered]@{
            d55h = [ordered]@{ answer = 'yes'; at = 'mock-time' }
            adminOnline = [ordered]@{ answer = 'yes'; at = 'mock-time' }
        }
        $runRecord = Write-ProvisioningRunRecord $plan $humanAnswers $runRecordPath
        [void](Write-ProvisioningEvidenceFile $evidencePath $before)
        [void](Write-ProvisioningEvidenceFile $evidencePath $null $after)
        $fileText = (Get-Content -LiteralPath $runRecordPath -Raw) + (Get-Content -LiteralPath $evidencePath -Raw)
        $demoValue = Get-ProvisioningD60Value $personName ([string]$person.loginName)
        $evidenceDocument = Get-Content -LiteralPath $evidencePath -Raw | ConvertFrom-Json
        Assert-Condition 'run record stores names and plan ID without a login identifier' (
            $runRecord.planId -ceq [string]$plan.planId -and
            $runRecord.vaultUserName -ceq $personName -and
            $runRecord.loginFullName -ceq $personName -and
            -not $runRecord.Contains('loginName')
        )
        Assert-Condition 'run record stores only D55(h) and Admin-online answers with times' (
            $runRecord.humanAnswers.Contains('d55h') -and
            $runRecord.humanAnswers.Contains('adminOnline') -and
            -not $runRecord.humanAnswers.Contains('d55g') -and
            -not [string]::IsNullOrWhiteSpace([string]$runRecord.humanAnswers.d55h.at) -and
            -not [string]::IsNullOrWhiteSpace([string]$runRecord.humanAnswers.adminOnline.at)
        )
        Assert-Condition 'evidence stores counts, users, logins, groups, and metadata version' (
            $null -ne $evidenceDocument.before.counts -and
            $null -ne $evidenceDocument.before.users -and
            $null -ne $evidenceDocument.before.loginAccounts -and
            $null -ne $evidenceDocument.before.userGroups -and
            $null -ne $evidenceDocument.before.metadataVersion
        )
        Assert-Condition 'run record and evidence omit the login identifier and D60 value' (
            -not $fileText.Contains([string]$person.loginName) -and
            -not $fileText.Contains([string]$demoValue)
        )
    } finally {
        Remove-Item -LiteralPath $tempDirectory -Recurse -Force
    }

    $secretBox = [pscustomobject]@{ value = '' }
    $mockSnapshot = New-TestSnapshot
    $mockAdapter = @{
        GetSnapshot = { return $mockSnapshot }.GetNewClosure()
        GetLoginAccountOfUser = { param($UserId) return $null }
        AddUserAccount = { param($Payload) throw 'Unexpected mock call.' }
        AddLoginAccount = {
            param($Payload, $Password)
            $secretBox.value = [string]$Password
            throw "M-Files rejected $Password"
        }.GetNewClosure()
    }
    $applyResult = Invoke-ProvisioningApplyWithAdapter $plan $mockAdapter $apiFields
    $applyText = ($applyResult.errors | ConvertTo-Json -Depth 20 -Compress)
    Assert-Condition 'API error text is reported without the submitted password' (
        -not $applyResult.ok -and
        -not [string]::IsNullOrWhiteSpace($secretBox.value) -and
        $applyText.Contains('[REDACTED]') -and
        -not $applyText.Contains($secretBox.value)
    )

    $bridgeTokens = $null
    $bridgeErrors = $null
    $bridgeAst = [System.Management.Automation.Language.Parser]::ParseFile($bridgePath, [ref]$bridgeTokens, [ref]$bridgeErrors)
    if ($bridgeErrors.Count -gt 0) { throw 'Apply command has syntax errors.' }
    $mainFunction = @($bridgeAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Invoke-Main'
    }, $true))[0]
    $applyFunction = @($bridgeAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Invoke-ProvisioningLiveApply'
    }, $true))[0]
    $answerCheckText = (Get-Command Get-ProvisioningHumanAnswerError).ScriptBlock.ToString()
    Assert-Condition 'production command keeps console guard and approval checks' (
        (Get-Content -LiteralPath $bridgePath -Raw).Contains('[switch]$OpenProvisioningGuard') -and
        $mainFunction.Extent.Text.Contains('Test-ProvisioningInteractiveConsole') -and
        $applyFunction.Extent.Text.Contains("Use-ApprovalFile 'apply'")
    )
    Assert-Condition 'D55(g) is not asked or checked' (
        -not $applyFunction.Extent.Text.Contains('d55g') -and
        -not $answerCheckText.Contains('d55g')
    )

    if ($failures.Count -gt 0) {
        $failures | ForEach-Object { Write-Output "FAIL: $_" }
        throw ("{0} D58 step 7 assertion(s) failed." -f $failures.Count)
    }
    Write-Output 'PASS: D58 step 7 offline mocked harness tests completed.'
} catch {
    Write-Output ("FAIL: {0}" -f $_.Exception.Message)
    throw
}
