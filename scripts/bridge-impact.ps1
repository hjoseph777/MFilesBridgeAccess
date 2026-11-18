param(
    [string]$RunFolder = '',
    [Parameter(Mandatory = $true)]
    [ValidateSet('valueList', 'objectType', 'property', 'class', 'workflow')]
    [string]$Kind,
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$Name,
    [ValidateSet('uses', 'usedBy', 'both')]
    [string]$Direction = 'both',
    [ValidateRange(-1, [int]::MaxValue)]
    [int]$Depth = -1
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\lib\discovery.ps1"
. "$PSScriptRoot\lib\impact.ps1"

try {
    if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'E_RUNTIME' }
    $Kind = switch ($Kind.ToLowerInvariant()) {
        'valuelist' { 'valueList' }
        'objecttype' { 'objectType' }
        default { $Kind.ToLowerInvariant() }
    }
    $Direction = switch ($Direction.ToLowerInvariant()) {
        'usedby' { 'usedBy' }
        default { $Direction.ToLowerInvariant() }
    }
    $result = Invoke-BridgeImpact (Split-Path -Parent $PSScriptRoot) $RunFolder $Kind $Name $Direction $Depth
    if ($result.ContainsKey('error')) {
        Write-Output $result.error
        foreach ($candidate in $result.candidates) {
            Write-Output ("candidate: {0} - {1} [{2}]" -f $candidate.kind, $candidate.name, $candidate.key)
        }
        exit 1
    }
    Write-Output ("query: {0} - {1}; direction: {2}; depth: {3}" -f $result.result.source.kind,
        $result.result.source.name, $Direction, $(if ($Depth -lt 0) { 'unlimited' } else { $Depth }))
    Write-Output $result.result.summary
    foreach ($kindName in $result.result.counts.Keys) {
        Write-Output ("{0}: {1}" -f $kindName, $result.result.counts[$kindName])
    }
    $coverage = $result.result.coverage
    Write-Output ("input: local\discovery\{0}; captured: {1}; status: {2}" -f $coverage.runId, $coverage.capturedAt, $coverage.status)
    Write-Output ("coverage excludes: {0}" -f ($coverage.excluded -join ', '))
    Write-Output ("unavailable sections: {0}; unresolved links: {1}; unresolved owner links: {2}" -f
        ($coverage.unavailableSections -join ', '), $coverage.unresolvedLinks, $coverage.unresolvedOwnerLinks)
    Write-Output $coverage.note
    Write-Output ("folder: {0}" -f $result.folder)
    exit 0
} catch {
    $message = $_.Exception.Message
    if ($message -cnotmatch '^E_[A-Z_]+$') { $message = 'E_IMPACT' }
    Write-Output $message
    exit 1
}
