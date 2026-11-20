$script:ProvisioningGuardOpen = $false
. (Join-Path $PSScriptRoot 'provisioning-person-group.ps1')

function New-ProvisioningLiveError([string]$Code, [string]$Message) {
    $exception = [System.InvalidOperationException]::new($Message)
    $exception.Data['Code'] = $Code
    return $exception
}

function Test-ProvisioningGuardOpen {
    return [bool]$script:ProvisioningGuardOpen
}

function Assert-ProvisioningGuardOpen {
    if (-not (Test-ProvisioningGuardOpen)) {
        throw (New-ProvisioningLiveError 'E_PROVISIONING_GUARD_CLOSED' 'The provisioning guard is closed.')
    }
}

function Invoke-ProvisioningGuardScope([bool]$Open, [bool]$Interactive, [string]$TypedVault, [scriptblock]$Command) {
    if ($Open -and -not $Interactive) {
        throw (New-ProvisioningLiveError 'E_PROVISIONING_GUARD_INTERACTIVE' 'The provisioning guard requires an interactive PowerShell 7 console.')
    }
    if ($Open -and $TypedVault -cne 'testVault') {
        throw (New-ProvisioningLiveError 'E_VAULT_NOT_ALLOWED' 'Type testVault exactly to open the provisioning guard.')
    }
    if ($Open) { $script:ProvisioningGuardOpen = $true }
    try {
        return & $Command
    } finally {
        if ($Open) { $script:ProvisioningGuardOpen = $false }
    }
}

function Get-ProvisioningHumanAnswerError($Answers) {
    foreach ($key in @('d55h', 'adminOnline')) {
        $answer = [string](Get-ProvisioningField (Get-ProvisioningField $Answers $key) 'answer' '')
        if ($answer -cne 'yes') {
            $code = switch ($key) {
                'd55h' { 'E_NOT_APPROVED' }
                'adminOnline' { 'E_MFILES_ADMIN_OFFLINE' }
            }
            $message = switch ($key) {
                'd55h' { 'Harry did not approve the Stop B design.' }
                'adminOnline' { 'Harry did not confirm that M-Files Admin is online.' }
            }
            return [ordered]@{ code = $code; message = $message }
        }
    }
    return $null
}

function New-ProvisioningAttemptPaths([string]$Directory, [string]$PlanId) {
    $attempt = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ', [Globalization.CultureInfo]::InvariantCulture) +
        '-' + [guid]::NewGuid().ToString('N').Substring(0, 12)
    return [ordered]@{
        runRecord = Join-Path $Directory "d58-step7-run-$PlanId-$attempt.json"
        evidence = Join-Path $Directory "d58-step7-evidence-$PlanId-$attempt.json"
    }
}

function Get-ProvisioningLatestEvidencePath([string]$Directory, [string]$PlanId) {
    $prefix = "d58-step7-evidence-$PlanId"
    $pattern = '\A' + [regex]::Escape($prefix) + '(?:-\d{8}T\d{6}Z-[0-9a-f]{12})?\.json\z'
    $files = @(Get-ChildItem -LiteralPath $Directory -Filter "$prefix*.json" -File -ErrorAction Stop |
        Where-Object { $_.Name -cmatch $pattern } |
        Sort-Object -Property @{ Expression = 'LastWriteTimeUtc'; Descending = $true },
            @{ Expression = 'Name'; Descending = $true })
    if ($files.Count -eq 0) {
        throw (New-ProvisioningLiveError 'E_EVIDENCE_MISSING' 'No before-apply evidence file was found for this plan.')
    }
    return $files[0].FullName
}

function Test-ProvisioningFirstPassPlanShape($Plan, [string]$Profile = 'FirstPass') {
    if ($Profile -ceq 'PersonGroup') { return (Test-PersonGroupPlanShape $Plan) }
    $topLevelItems = @(Get-ProvisioningField $Plan 'items' @())
    if (@($topLevelItems | Where-Object { $_.kind -cne 'personProvisioning' }).Count -gt 0) {
        return [ordered]@{ code = 'E_PROVISIONING_FIRST_PASS_SCOPE'; message = 'The first pass must not include metadata changes.' }
    }
    $items = @(Get-ProvisioningPlanItems $Plan)
    if ($topLevelItems.Count -gt 1 -or $items.Count -ne 1 -or $items[0].kind -cne 'personProvisioning') {
        return [ordered]@{ code = 'E_PROVISIONING_FIRST_PASS_SCOPE'; message = 'The first pass requires one person and no group or membership.' }
    }
    $person = $items[0]
    if ($topLevelItems.Count -eq 1) {
        foreach ($field in @('name', 'vaultUserName', 'loginName', 'loginAction', 'vaultUserAction')) {
            if ([string]$topLevelItems[0].$field -cne [string]$person.$field) {
                return [ordered]@{ code = 'E_PROVISIONING_FIRST_PASS_SCOPE'; message = 'The top-level person must match the SECURITY CHANGES person.' }
            }
        }
    }
    if (-not ([string]$person.name).StartsWith('ZZ_SPIKE_', [StringComparison]::Ordinal) -or
        $person.loginAction -cne 'create' -or $person.vaultUserAction -cne 'create') {
        return [ordered]@{ code = 'E_PROVISIONING_FIRST_PASS_SCOPE'; message = 'The first pass requires one ZZ_SPIKE_ person with Create for the login and vault user.' }
    }
    return $null
}

function Get-ProvisioningFirstPassError($Plan, $Snapshot, $ApiFields, [string]$ExpectedVaultName, [string]$ExpectedVaultGuid,
    [string]$Profile = 'FirstPass') {
    $target = Get-ProvisioningField $Plan 'target'
    if ([string](Get-ProvisioningField $target 'vaultName' '') -cne $ExpectedVaultName) {
        return [ordered]@{ code = 'E_VAULT_NOT_ALLOWED'; message = 'The plan does not target testVault.'; where = 'target.vaultName' }
    }
    $actualGuid = [guid]::Empty
    if (-not [guid]::TryParse([string](Get-ProvisioningField $target 'vaultGuid' ''), [ref]$actualGuid) -or
        $actualGuid -ne [guid]$ExpectedVaultGuid) {
        return [ordered]@{ code = 'E_VAULT_NOT_ALLOWED'; message = 'The plan vault GUID does not match the recorded testVault GUID.'; where = 'target.vaultGuid' }
    }

    $scopeError = Test-ProvisioningFirstPassPlanShape $Plan $Profile
    if ($null -ne $scopeError) {
        $scopeError.where = 'securityChanges'
        return $scopeError
    }
    $person = @(Get-ProvisioningPlanItems $Plan)[0]
    if ($null -eq $Snapshot) {
        return [ordered]@{ code = 'E_API_READ'; message = 'The before-state snapshot is missing.'; where = 'securityChanges' }
    }
    if (@(Get-ProvisioningNameMatches $Snapshot.loginAccounts 'name' ([string]$person.loginName)).Count -gt 0 -or
        @($Snapshot.loginAccounts | Where-Object {
            [string]::Equals([string]$_.fullName, [string]$person.name, [StringComparison]::OrdinalIgnoreCase)
        }).Count -gt 0) {
        return [ordered]@{ code = 'E_PLAN_STALE'; message = 'A login with the planned name already exists.'; where = 'securityChanges' }
    }
    if (@(Get-ProvisioningNameMatches $Snapshot.users 'name' ([string]$person.vaultUserName)).Count -gt 0) {
        return [ordered]@{ code = 'E_PLAN_STALE'; message = 'A vault user with the planned name already exists.'; where = 'securityChanges' }
    }
    $items = @(Get-ProvisioningPlanItems $Plan)
    if (-not (Test-ProvisioningApiFields $ApiFields $items)) {
        return [ordered]@{ code = 'E_UNVERIFIED_PROVISIONING_FIELDS'; message = 'UNVERIFIED provisioning fields still contain placeholders or empty values.'; where = 'unverifiedApiFields' }
    }
    return $null
}

function New-ProvisioningRunRecord($Plan, $HumanAnswers) {
    $person = @(Get-ProvisioningPlanItems $Plan | Where-Object { $_.kind -ceq 'personProvisioning' })[0]
    if ($null -eq $person) {
        throw (New-ProvisioningLiveError 'E_PLAN_INVALID' 'The run record needs one planned person.')
    }
    return [ordered]@{
        planId = [string](Get-ProvisioningField $Plan 'planId' '')
        vaultUserName = [string]$person.vaultUserName
        loginFullName = [string]$person.name
        humanAnswers = $HumanAnswers
        recordedAt = [DateTime]::UtcNow.ToString('o')
    }
}

function Write-ProvisioningRunRecord($Plan, $HumanAnswers, [string]$Path) {
    $record = New-ProvisioningRunRecord $Plan $HumanAnswers
    $fullPath = [IO.Path]::GetFullPath($Path)
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes(($record | ConvertTo-Json -Depth 20))
    $stream = [IO.File]::Open($fullPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try {
        $stream.Write($bytes, 0, $bytes.Length)
    } finally {
        $stream.Dispose()
    }
    return $record
}

function New-ProvisioningEvidence($Source) {
    $users = @(
        Get-ProvisioningField $Source 'users' @() |
            ForEach-Object {
                $value = [ordered]@{ name = [string](Get-ProvisioningField $_ 'name' '') }
                $disabled = Get-ProvisioningField $_ 'disabled'
                if ($disabled -is [bool]) { $value.disabled = $disabled }
                if (Test-BridgeDetachedUser $_) {
                    $id = 0
                    if (-not [int]::TryParse([string](Get-ProvisioningField $_ 'id'), [ref]$id) -or $id -le 0) {
                        # Step 16b2: evidence saved before 2026-11-17 19:34 (commit e2e4c62) holds detached records
                        # with no id key and a null association. Accept only that saved form (the name is redacted
                        # here); a live snapshot record always carries an id key and still needs a valid ID.
                        $hasIdKey = if ($_ -is [System.Collections.IDictionary]) { $_.Contains('id') } else {
                            $null -ne $_.PSObject.Properties['id'] }
                        $hasAssociation = if ($_ -is [System.Collections.IDictionary]) { $_.Contains('association') } else {
                            $null -ne $_.PSObject.Properties['association'] }
                        $legacy = -not $hasIdKey -and $hasAssociation -and $null -eq (Get-ProvisioningField $_ 'association')
                        if (-not $legacy) { throw 'Detached evidence identity is missing or invalid.' }
                        $value.name = 'a detached vault user'
                        $value['association'] = $null
                        $value['detached'] = $true
                        return $value
                    }
                    $value.name = 'a detached vault user'
                    $value['id'] = $id
                    $value['association'] = $null
                    $value['detached'] = $true
                }
                $value
            } |
            Sort-Object -Property name, id
    )
    $logins = @(
        Get-ProvisioningField $Source 'loginAccounts' @() |
            ForEach-Object {
                $value = [ordered]@{
                    fullName = [string](Get-ProvisioningField $_ 'fullName' (Get-ProvisioningField $_ 'FullName' ''))
                    emailAddress = [string](Get-ProvisioningField $_ 'emailAddress' (Get-ProvisioningField $_ 'EmailAddress' ''))
                    licenseType = [string](Get-ProvisioningField $_ 'licenseType' (Get-ProvisioningField $_ 'LicenseType' ''))
                }
                $disabled = Get-ProvisioningField $_ 'disabled'
                if ($disabled -is [bool]) { $value.disabled = $disabled }
                $value
            } |
            Sort-Object -Property fullName
    )
    $groups = @(
        Get-ProvisioningField $Source 'userGroups' @() |
            ForEach-Object {
                $record = [pscustomobject]$_
                $property = $record.PSObject.Properties['memberNames']
                if ($null -eq $property) { $property = $record.PSObject.Properties['members'] }
                $members = if ($null -ne $property) { ,$property.Value }
                if ($null -eq $property) {
                    $ids = $record.PSObject.Properties['memberIds']
                    if ($null -ne $ids -and $ids.Value -is [Collections.IEnumerable] -and
                        $ids.Value -isnot [string] -and @($ids.Value).Count -eq 0) { $members = @() }
                }
                $known = Get-ProvisioningField $_ 'membersKnown' $true
                $value = [ordered]@{
                    name = [string](Get-ProvisioningField $_ 'name' '')
                    members = @(if ($null -ne $members) { $members | ForEach-Object { [string]$_ } | Sort-Object })
                }
                if ($null -eq $members -or $members -is [string] -or
                    $members -isnot [Collections.IEnumerable] -or $known -isnot [bool] -or -not $known) {
                    $value.membersKnown = $false
                }
                $value
            } |
            Sort-Object -Property name
    )
    return [ordered]@{
        vaultName = [string](Get-ProvisioningField $Source 'vaultName' '')
        vaultGuid = [string](Get-ProvisioningField $Source 'vaultGuid' '')
        counts = Get-ProvisioningField $Source 'counts' ([ordered]@{})
        metadataVersion = Get-ProvisioningField $Source 'metadataVersion'
        users = $users
        loginAccounts = $logins
        userGroups = $groups
    }
}

function Compare-ProvisioningEvidence($Before, $After) {
    $beforeEvidence = New-ProvisioningEvidence $Before
    $afterEvidence = New-ProvisioningEvidence $After
    # Step 16b2: when one side holds a legacy detached record without an ID, detached records on both
    # sides are compared without their IDs (count, redacted name, disabled state and null association).
    if (@(@($beforeEvidence.users) + @($afterEvidence.users) | Where-Object {
        $_['detached'] -eq $true -and -not $_.Contains('id') }).Count -gt 0) {
        foreach ($side in @($beforeEvidence, $afterEvidence)) {
            $side.users = @($side.users | ForEach-Object {
                if ($_['detached'] -eq $true) { $_.Remove('id') }
                $_
            })
        }
    }
    $items = [System.Collections.Generic.List[object]]::new()
    foreach ($field in @('vaultName', 'vaultGuid', 'counts', 'metadataVersion', 'users', 'loginAccounts', 'userGroups')) {
        $beforeJson = ConvertTo-Json -InputObject $beforeEvidence[$field] -Depth 50 -Compress
        $afterJson = ConvertTo-Json -InputObject $afterEvidence[$field] -Depth 50 -Compress
        $matched = $beforeJson -ceq $afterJson
        if ($field -ceq 'userGroups' -and @(
            @($beforeEvidence.userGroups) + @($afterEvidence.userGroups) |
                Where-Object { (Get-ProvisioningField $_ 'membersKnown' $true) -cne $true }
        ).Count -gt 0) { $matched = $false }
        $items.Add([ordered]@{
            field = $field
            status = if ($matched) { 'matched' } else { 'different' }
            before = $beforeEvidence[$field]
            after = $afterEvidence[$field]
        })
    }
    $different = @($items | Where-Object { $_.status -ceq 'different' }).Count
    return [ordered]@{
        matched = $items.Count - $different
        different = $different
        items = @($items)
    }
}

function Write-ProvisioningEvidenceFile($Path, $Before, $After = $null, $DisableJournal = $null) {
    $fullPath = [IO.Path]::GetFullPath([string]$Path)
    if ($null -eq $After) {
        if ([IO.File]::Exists($fullPath)) {
            throw (New-ProvisioningLiveError 'E_EVIDENCE_EXISTS' 'The evidence file already exists.')
        }
        $document = [ordered]@{
            before = New-ProvisioningEvidence $Before
            after = $null
            comparison = $null
            recordedAt = [DateTime]::UtcNow.ToString('o')
        }
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes(($document | ConvertTo-Json -Depth 50))
        $stream = [IO.File]::Open($fullPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try {
            $stream.Write($bytes, 0, $bytes.Length)
        } finally {
            $stream.Dispose()
        }
        return $document
    }

    if (-not [IO.File]::Exists($fullPath)) {
        throw (New-ProvisioningLiveError 'E_EVIDENCE_MISSING' 'The before-apply evidence file was not found.')
    }
    $document = [IO.File]::ReadAllText($fullPath) | ConvertFrom-Json -AsHashtable
    # Step 16b2: a completed evidence file (after already recorded) is history and is never rewritten.
    # A later run, such as a D62 delete after a D61 disable, writes a new linked file with the same before.
    $previousFile = $null
    if ($null -ne (Get-ProvisioningField $document 'after')) {
        $name = [IO.Path]::GetFileName($fullPath)
        $match = [regex]::Match($name, '\Ad58-step7-evidence-(?<plan>[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12})(?:-\d{8}T\d{6}Z-[0-9a-f]{12})?\.json\z')
        if (-not $match.Success) {
            throw (New-ProvisioningLiveError 'E_EVIDENCE_WRITE' 'A completed evidence file has an unexpected name.')
        }
        $previousFile = $name
        $fullPath = (New-ProvisioningAttemptPaths ([IO.Path]::GetDirectoryName($fullPath)) $match.Groups['plan'].Value).evidence
        $document = [ordered]@{
            before = $document.before
            after = $null
            comparison = $null
            recordedAt = $document.recordedAt
            previousEvidenceFile = $previousFile
        }
    }
    $document.after = New-ProvisioningEvidence $After
    $document.comparison = if ($null -ne $DisableJournal) {
        Compare-ProvisioningDisabledEvidence $document.before $document.after $DisableJournal
    } else { Compare-ProvisioningEvidence $document.before $document.after }
    $document.finishedAt = [DateTime]::UtcNow.ToString('o')
    $json = $document | ConvertTo-Json -Depth 50
    if ($null -ne $previousFile) {
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json)
        $stream = [IO.File]::Open($fullPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
    } else {
        $temporaryPath = "$fullPath.$([guid]::NewGuid().ToString('N')).tmp"
        [IO.File]::WriteAllText($temporaryPath, $json, [Text.UTF8Encoding]::new($false))
        [IO.File]::Move($temporaryPath, $fullPath, $true)
    }
    $document['evidenceFile'] = [IO.Path]::GetFileName($fullPath)
    return $document
}

