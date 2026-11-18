$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    throw 'PowerShell 7 is required.'
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
. (Join-Path $repoRoot 'scripts\_mfiles-common.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-apply.ps1')
. (Join-Path $repoRoot 'scripts\lib\provisioning-live.ps1')

$failures = [System.Collections.Generic.List[string]]::new()

function Assert-Condition([string]$Label, [bool]$Condition) {
    if ($Condition) {
        Write-Output "PASS: $Label"
    } else {
        $failures.Add($Label)
    }
}

function Get-TestIdentifier([string]$PersonName) {
    $parts = @($PersonName -split '\s+' | Where-Object { $_ -ne '' })
    if ($parts.Count -lt 2) { return '' }
    return ("{0}{1}" -f $parts[0].Substring(0, 1), $parts[-1].Substring(0, 1)).ToLowerInvariant()
}

function New-TestPlan([string]$PersonName, [string]$Identifier) {
    return [ordered]@{
        planId = 'ZZ_SPIKE_STEP8_PLAN'
        target = [ordered]@{
            vaultName = 'testVault'
            vaultGuid = 'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2'
        }
        securityChanges = [ordered]@{
            items = @(
                [ordered]@{
                    kind = 'personProvisioning'
                    key = $PersonName
                    name = $PersonName
                    loginName = $Identifier
                    loginAction = 'create'
                    vaultUserName = $PersonName
                    vaultUserAction = 'create'
                    association = $Identifier
                }
            )
        }
    }
}

try {
    $personName = 'ZZ_SPIKE_Morgan Wexler'
    $identifier = Get-TestIdentifier $personName
    $temporaryValue = Get-ProvisioningD60Value $personName $identifier
    $plan = New-TestPlan $personName $identifier
    $items = @(Get-ProvisioningPlanItems $plan)
    $snapshot = [ordered]@{ loginAccounts = @(); users = @(); userGroups = @() }
    $fields = Get-ProvisioningFirstPassApiFields
    $vaultGuid = 'A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2'

    Assert-Condition 'approved values pass first-pass validation' (
        Test-ProvisioningFirstPassApiFields $fields $items
    )
    Assert-Condition 'not applicable passes for fields that declare it' (
        $fields.LoginAccount.AccountName -ceq 'not applicable' -and
        $fields.LoginAccount.DomainName -ceq 'not applicable' -and
        $fields.LoginAccount.EmailAddress -ceq 'not applicable' -and
        (Test-ProvisioningFirstPassApiFields $fields $items)
    )
    Assert-Condition 'approved values pass preflight' (
        $null -eq (Get-ProvisioningFirstPassError $plan $snapshot $fields 'testVault' $vaultGuid)
    )

    $placeholderFields = Get-UnverifiedProvisioningApiFields
    Assert-Condition 'placeholder values fail first-pass validation' (
        -not (Test-ProvisioningFirstPassApiFields $placeholderFields $items)
    )
    $unknownFields = Get-ProvisioningFirstPassApiFields
    $unknownFields.LoginAccount.LicenseType = 'unknown'
    Assert-Condition 'unknown values fail first-pass validation' (
        -not (Test-ProvisioningFirstPassApiFields $unknownFields $items)
    )

    $emptyFields = Get-ProvisioningFirstPassApiFields
    $emptyFields.LoginAccount.DomainName = ''
    Assert-Condition 'empty values fail when the block does not say not applicable' (
        -not (Test-ProvisioningFirstPassApiFields $emptyFields $items)
    )
    $wrongNotApplicableFields = Get-ProvisioningFirstPassApiFields
    $wrongNotApplicableFields.LoginAccount.LicenseType = 'not applicable'
    Assert-Condition 'not applicable fails for a field that needs a value' (
        -not (Test-ProvisioningFirstPassApiFields $wrongNotApplicableFields $items)
    )

    $adapterPath = Join-Path $repoRoot 'scripts\lib\provisioning-real-adapter.ps1'
    $adapterTokens = $null
    $adapterErrors = $null
    $adapterAst = [System.Management.Automation.Language.Parser]::ParseFile(
        $adapterPath, [ref]$adapterTokens, [ref]$adapterErrors
    )
    if ($adapterErrors.Count -gt 0) { throw 'Real adapter source has syntax errors.' }
    $loginBuilder = @($adapterAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -ceq 'New-ProvisioningLoginAccountObject'
    }, $true))[0].Extent.Text
    $userBuilder = @($adapterAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -ceq 'New-ProvisioningUserAccountObject'
    }, $true))[0].Extent.Text
    Assert-Condition 'login builder sets UserName from the runtime identifier and does not set AccountName' (
        $loginBuilder -match '\$account\.UserName\s*=\s*\$Identifier' -and
        $loginBuilder -notmatch '\$account\.AccountName\s*='
    )
    Assert-Condition 'vault-user builder does not set VaultLanguage' (
        $userBuilder -notmatch 'VaultLanguage' -and
        -not $fields.UserAccount.Contains('VaultLanguage')
    )

    $blueprintPath = Join-Path $repoRoot 'blueprints\spikes\provision-one-person.json'
    $checkerPath = Join-Path $repoRoot 'scripts\bridge-check.ps1'
    $pwsh = (Get-Command pwsh -ErrorAction Stop).Source
    $checkOutput = & $pwsh -NoProfile -File $checkerPath -BlueprintPath $blueprintPath 2>&1
    $checkExitCode = $LASTEXITCODE
    $checkResult = (($checkOutput -join "`n") | ConvertFrom-Json -AsHashtable)
    Assert-Condition 'one-person blueprint passes bridge-check offline' (
        $checkExitCode -eq 0 -and $checkResult.ok -and $checkResult.vault -ceq 'testVault'
    )

    $tempDirectory = Join-Path ([IO.Path]::GetTempPath()) "ZZ_SPIKE_D58_STEP8_$([guid]::NewGuid().ToString('N'))"
    [void][IO.Directory]::CreateDirectory($tempDirectory)
    try {
        $runRecordPath = Join-Path $tempDirectory 'run.json'
        $evidencePath = Join-Path $tempDirectory 'evidence.json'
        $humanAnswers = [ordered]@{
            d55h = [ordered]@{ answer = 'yes'; at = 'mock-time' }
            adminOnline = [ordered]@{ answer = 'yes'; at = 'mock-time' }
        }
        [void](Write-ProvisioningRunRecord $plan $humanAnswers $runRecordPath)
        $evidence = [ordered]@{
            vaultName = 'testVault'
            vaultGuid = $vaultGuid
            counts = [ordered]@{ users = 0; logins = 0; groups = 0 }
            metadataVersion = 10
            users = @()
            loginAccounts = @()
            userGroups = @()
        }
        [void](Write-ProvisioningEvidenceFile $evidencePath $evidence)
        $writtenText = @(
            Get-ChildItem -LiteralPath $tempDirectory -File | ForEach-Object {
                Get-Content -LiteralPath $_.FullName -Raw
            }
        ) -join "`n"
        $blueprintText = Get-Content -LiteralPath $blueprintPath -Raw
        Assert-Condition 'blueprint, run record, and evidence omit the runtime identifier and temporary value' (
            -not $writtenText.Contains($identifier) -and
            -not $writtenText.Contains($temporaryValue) -and
            -not $blueprintText.Contains($identifier) -and
            -not $blueprintText.Contains($temporaryValue)
        )
    } finally {
        Remove-Item -LiteralPath $tempDirectory -Recurse -Force
    }

    if ($failures.Count -gt 0) {
        $failures | ForEach-Object { Write-Output "FAIL: $_" }
        throw ("{0} D58 step 8 assertion(s) failed." -f $failures.Count)
    }
    Write-Output 'PASS: D58 step 8a offline preparation tests completed.'
} catch {
    Write-Output ("FAIL: {0}" -f $_.Exception.Message)
    throw
}
