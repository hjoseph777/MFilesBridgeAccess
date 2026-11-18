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

function New-TestInventory {
    $sections = [ordered]@{}
    foreach ($name in 'valueLists', 'objectTypes', 'propertyDefs', 'classes', 'workflows', 'userGroups', 'namedACLs') {
        $sections[$name] = @{ status = 'available'; items = @(); error = $null }
    }
    return [ordered]@{ schemaVersion = '1.0'; vault = 'testVault'; sections = $sections }
}

function Invoke-TestExport([string]$Root) {
    Export-BridgeDiscovery (New-TestInventory) ([ordered]@{ nodes = @(); links = @() }) $Root
}

function Assert-Refused([string]$Label, [scriptblock]$Action) {
    $failure = $null
    try { & $Action | Out-Null } catch { $failure = $_.Exception }
    Assert-Test "$Label refuses the export" ($null -ne $failure)
    $detail = Get-DiscoveryFatalError $failure
    Assert-Test "$Label names the folder stage" ($detail.stage -ceq 'export.folder-create')
    $line = Format-DiscoveryFatalError $failure
    Assert-Test "$Label withholds injected detail and paths" (
        $line -notmatch 'ZZ_SPIKE_PRIVATE|<bin>|[A-Za-z]:\\|local\\')
}

$script:tempRoot = Join-Path ([IO.Path]::GetTempPath()) ('bridge-discovery10c-' + [guid]::NewGuid())
$script:fixedRun = [guid]::NewGuid().ToString()
$script:forceRunPath = $true
$script:links = [Collections.Generic.List[string]]::new()
$originalState = ${function:Get-DiscoveryOutputPathState}
[void][IO.Directory]::CreateDirectory($script:tempRoot)

function Join-Path {
    param([string]$Path, [string]$ChildPath)
    if ($script:forceRunPath -and $ChildPath -cmatch '^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$') {
        $ChildPath = $script:fixedRun
    }
    Microsoft.PowerShell.Management\Join-Path -Path $Path -ChildPath $ChildPath
}

try {
    $property = [IO.DirectoryInfo].GetProperty('LinkTarget')
    Assert-Test 'runtime has a public string LinkTarget getter' (
        $null -ne $property -and $property.CanRead -and $property.GetMethod.IsPublic -and
        $property.PropertyType -eq [string] -and $property.GetIndexParameters().Count -eq 0)
    $method = [IO.DirectoryInfo].GetMethod('ResolveLinkTarget', [type[]]@([bool]))
    Assert-Test 'runtime has the public strict immediate link resolver' (
        $null -ne $method -and $method.IsPublic -and $method.ReturnType -eq [IO.FileSystemInfo])
    $state = Get-DiscoveryOutputPathState $script:tempRoot
    Assert-Test 'real non-link directory reports no link target' (
        $state.exists -and $null -eq $state.linkTarget -and
        ($state.attributes -band [IO.FileAttributes]::Directory) -ne 0)
    Assert-Test 'missing directory has an explicit absent state' (
        -not (Get-DiscoveryOutputPathState (Join-Path $script:tempRoot 'missing')).exists)
    $strictFailure = $null
    try { [void][IO.DirectoryInfo]::new((Join-Path $script:tempRoot 'missing')).ResolveLinkTarget($false) }
    catch { $strictFailure = $_.Exception.GetBaseException() }
    Assert-Test 'real strict resolver throws on an unavailable directory' ($strictFailure -is [IO.IOException])

    $script:skipSymlinks = $false
    $probe = Join-Path $script:tempRoot 'symlink-probe'
    try {
        [void](New-Item -ItemType SymbolicLink -Path $probe -Target $script:tempRoot)
        $script:links.Add($probe)
        Assert-Test 'real symlink has a non-null LinkTarget' (
            $null -ne [IO.DirectoryInfo]::new($probe).LinkTarget)
    } catch {
        if ($_.CategoryInfo.Category -notin @('PermissionDenied', 'SecurityError') -and
            $_.Exception.Message -notmatch 'privilege|elevation|administrator' -and
            $_.Exception.GetBaseException() -isnot [NotSupportedException]) { throw }
        $script:skipSymlinks = $true
        Write-Output 'SKIP: symlink creation is not permitted; junction cases cover all four levels.'
    }

    foreach ($kind in 'Junction', 'SymbolicLink') {
        if ($kind -eq 'SymbolicLink' -and $script:skipSymlinks) { continue }
        foreach ($level in 'root', 'local', 'discovery', 'run') {
            $case = Join-Path $script:tempRoot "$kind-$level"
            $target = Join-Path $case 'target'
            [void][IO.Directory]::CreateDirectory($target)
            $root = Join-Path $case 'repo'
            $link = switch ($level) {
                'root' { $root }
                'local' { Join-Path $root 'local' }
                'discovery' { Join-Path $root 'local\discovery' }
                'run' { Join-Path $root "local\discovery\$script:fixedRun" }
            }
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($link))
            [void](New-Item -ItemType $kind -Path $link -Target $target)
            $script:links.Add($link)
            $state = Get-DiscoveryOutputPathState $link
            Assert-Test "$kind at $level is detected by the real resolver" (
                $state.exists -and $null -ne $state.linkTarget -and
                ($state.attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)
            Assert-Refused "$kind at $level" { Invoke-TestExport $root }
            Assert-Test "$kind at $level creates nothing through the link" (
                [IO.Directory]::GetFileSystemEntries($target).Count -eq 0)
        }
    }

    $cloudRoot = Join-Path $script:tempRoot 'non-link-reparse'
    [void][IO.Directory]::CreateDirectory($cloudRoot)
    $script:cloudChecks = [Collections.Generic.HashSet[string]]::new()
    try {
        $script:forceRunPath = $false
        function Get-DiscoveryOutputPathState([string]$Path) {
            $state = & $originalState $Path
            if ($state.exists) {
                $state.attributes = $state.attributes -bor [IO.FileAttributes]::ReparsePoint
                $state.linkTarget = $null
                [void]$script:cloudChecks.Add($Path)
            }
            return $state
        }
        $result = Invoke-TestExport $cloudRoot
        Assert-Test 'non-link reparse state is accepted at all four levels' ($script:cloudChecks.Count -eq 4)
        Assert-Test 'non-link reparse export keeps the fixed relative folder' (
            $result.folder -cmatch '^local\\discovery\\[0-9a-f-]{36}$')
        $actualRun = Join-Path $cloudRoot $result.folder
        Assert-Test 'non-link reparse export writes exactly the three output files' (
            (([IO.Directory]::GetFiles($actualRun) | ForEach-Object { [IO.Path]::GetFileName($_) } |
                Sort-Object) -join ',') -ceq 'dependencies.json,inventory.json,summary.md')
        $document = [IO.File]::ReadAllText((Join-Path $actualRun 'inventory.json')) | ConvertFrom-Json
        Assert-Test 'non-link reparse export preserves inventory schema and status' (
            $document.schemaVersion -ceq '1.0' -and $document.status -ceq 'complete' -and
            @($document.sections.PSObject.Properties).Count -eq 7)
    } finally {
        $script:forceRunPath = $true
        Set-Item Function:\Get-DiscoveryOutputPathState $originalState
    }

    foreach ($level in 'root', 'local', 'discovery', 'run') {
        $root = Join-Path $script:tempRoot "throws-$level"
        [void][IO.Directory]::CreateDirectory((Join-Path $root 'local\discovery'))
        $script:throwPath = switch ($level) {
            'root' { $root }
            'local' { Join-Path $root 'local' }
            'discovery' { Join-Path $root 'local\discovery' }
            'run' { Join-Path $root "local\discovery\$script:fixedRun" }
        }
        try {
            function Get-DiscoveryOutputPathState([string]$Path) {
                if ($Path -ceq $script:throwPath) {
                    throw [IO.IOException]::new('ZZ_SPIKE_PRIVATE <bin>withheld</bin>')
                }
                & $originalState $Path
            }
            Assert-Refused "throwing check at $level" { Invoke-TestExport $root }
            Assert-Test "throwing check at $level leaves no run folder" (
                -not [IO.Directory]::Exists((Join-Path $root "local\discovery\$script:fixedRun")))
        } finally { Set-Item Function:\Get-DiscoveryOutputPathState $originalState }
    }

    $unknownRoot = Join-Path $script:tempRoot 'unknown'
    [void][IO.Directory]::CreateDirectory($unknownRoot)
    foreach ($badState in @(
        $null,
        @{ exists = 'unknown' },
        @{ exists = $true; attributes = [IO.FileAttributes]::Directory },
        @{ exists = $true; attributes = [Enum]::ToObject([IO.FileAttributes], -1); linkTarget = $null }
    )) {
        try {
            function Get-DiscoveryOutputPathState { return $badState }
            Assert-Refused 'inconclusive directory check' { Invoke-TestExport $unknownRoot }
            Assert-Test 'inconclusive check creates no local folder' (
                -not [IO.Directory]::Exists((Join-Path $unknownRoot 'local')))
        } finally { Set-Item Function:\Get-DiscoveryOutputPathState $originalState }
    }

    $existingRoot = Join-Path $script:tempRoot 'existing'
    $existingRun = Join-Path $existingRoot "local\discovery\$script:fixedRun"
    [void][IO.Directory]::CreateDirectory($existingRun)
    $marker = Join-Path $existingRun 'inventory.json'
    [IO.File]::WriteAllText($marker, 'ZZ_SPIKE_KEEP')
    Assert-Refused 'existing run folder' { Invoke-TestExport $existingRoot }
    Assert-Test 'existing run file is not overwritten' ([IO.File]::ReadAllText($marker) -ceq 'ZZ_SPIKE_KEEP')

    $escapeRoot = Join-Path $script:tempRoot 'escape'
    $script:outside = $escapeRoot + '-sibling'
    [void][IO.Directory]::CreateDirectory($escapeRoot)
    $originalJoin = ${function:Join-Path}
    try {
        function Join-Path {
            param([string]$Path, [string]$ChildPath)
            if ($ChildPath -ceq 'local') { return "$script:outside\..\$([IO.Path]::GetFileName($script:outside))" }
            Microsoft.PowerShell.Management\Join-Path -Path $Path -ChildPath $ChildPath
        }
        Assert-Refused 'normalized parent escape and sibling prefix' { Invoke-TestExport $escapeRoot }
        Assert-Test 'path escape creates no outside folder' (-not [IO.Directory]::Exists($script:outside))
    } finally { Set-Item Function:\Join-Path $originalJoin }

    Write-Output ("PASS: D58 step 10c offline checks complete ({0} checks)." -f $script:checks)
} finally {
    Set-Item Function:\Get-DiscoveryOutputPathState $originalState
    Remove-Item Function:\Join-Path
    foreach ($link in $script:links) { [IO.Directory]::Delete($link) }
    Remove-Item -LiteralPath $script:tempRoot -Recurse -Force
}
