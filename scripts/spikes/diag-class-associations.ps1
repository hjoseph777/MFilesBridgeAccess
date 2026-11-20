param(
    [string]$VaultName = 'testVault',
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$ClassName
)

. (Join-Path $PSScriptRoot '..\_mfiles-common.ps1')
. (Join-Path $PSScriptRoot '..\lib\bridge-guard.ps1')
. (Join-Path $PSScriptRoot '..\lib\discovery.ps1')
$ErrorActionPreference = 'Stop'

function Get-ClassAssociationSnapshot($Collection) {
    $byId = @{}
    foreach ($association in (Get-DiscoveryCollection $Collection)) {
        $propertyId = Get-DiscoveryInteger (Get-DiscoveryField $association 'PropertyDef')
        if ($byId.ContainsKey($propertyId)) { throw 'Duplicate class association.' }
        $byId[$propertyId] = [ordered]@{
            propertyId = $propertyId
            required = Get-DiscoveryBoolean (Get-DiscoveryField $association 'Required')
        }
    }
    return ,$byId
}

function Invoke-ClassAssociationDiagnostic(
    [string]$VaultName,
    [string]$ClassName,
    [string]$RepositoryRoot,
    [scriptblock]$Connect = { Connect-BridgeVault }
) {
    Invoke-DiscoveryStage 'vault-check' {
        if ($VaultName -cne 'testVault') {
            $errorInfo = [InvalidOperationException]::new('Required vault not allowed.')
            $errorInfo.Data['Code'] = 'E_VAULT_NOT_ALLOWED'
            throw $errorInfo
        }
    }
    $connection = Invoke-DiscoveryStage 'connect' $Connect
    $vault = $connection.Vault
    Invoke-DiscoveryStage 'vault-check' {
        if ((Get-DiscoveryField $vault 'Name') -cne 'testVault') {
            $errorInfo = [InvalidOperationException]::new('Required vault not allowed.')
            $errorInfo.Data['Code'] = 'E_VAULT_NOT_ALLOWED'
            throw $errorInfo
        }
    }
    $classes = Invoke-DiscoveryStage 'section-read:classes' {
        Get-DiscoveryCollection ($vault.ClassOperations.GetAllObjectClasses())
    }
    $matches = @($classes | Where-Object { [string](Get-DiscoveryField $_ 'Name') -ceq $ClassName })
    if ($matches.Count -ne 1) { throw 'Class name must match exactly one class.' }
    $classId = Get-DiscoveryInteger (Get-DiscoveryField $matches[0] 'ID')
    $classAdmin = Invoke-DiscoveryStage 'section-read:classes' {
        $vault.ClassOperations.GetObjectClassAdmin($classId)
    }
    $classEffective = Invoke-DiscoveryStage 'section-read:classes' {
        $vault.ClassOperations.GetObjectClass($classId)
    }
    if ((Get-DiscoveryField $classAdmin 'Name') -cne $ClassName -or
        (Get-DiscoveryField $classEffective 'Name') -cne $ClassName) {
        throw 'Class name changed during the diagnostic.'
    }
    $adminAssociations = Invoke-DiscoveryStage 'section-read:classes' {
        Get-ClassAssociationSnapshot (Get-DiscoveryField $classAdmin 'AssociatedPropertyDefs')
    }
    $effectiveAssociations = Invoke-DiscoveryStage 'section-read:classes' {
        Get-ClassAssociationSnapshot (Get-DiscoveryField $classEffective 'AssociatedPropertyDefs')
    }
    $rows = @(
        foreach ($propertyId in (@($adminAssociations.Keys) + @($effectiveAssociations.Keys) | Sort-Object -Unique)) {
            $adminPresent = $adminAssociations.ContainsKey([int]$propertyId)
            $effectivePresent = $effectiveAssociations.ContainsKey([int]$propertyId)
            $propertyName = Invoke-DiscoveryStage 'section-read:propertyDefs' {
                $propertyAdmin = $vault.PropertyDefOperations.GetPropertyDefAdmin([int]$propertyId)
                $property = Get-DiscoveryField $propertyAdmin 'PropertyDef'
                Get-DiscoveryLabel (Get-DiscoveryField $property 'Name')
            }
            [ordered]@{
                propertyId = [int]$propertyId
                propertyName = $propertyName
                adminRequired = if ($adminPresent) { [bool]$adminAssociations[[int]$propertyId].required } else { $null }
                effectiveRequired = if ($effectivePresent) { [bool]$effectiveAssociations[[int]$propertyId].required } else { $null }
                inAdminList = [bool]$adminPresent
                inEffectiveList = [bool]$effectivePresent
            }
        }
    )
    $document = [ordered]@{
        schemaVersion = '1.0'
        vault = 'testVault'
        status = 'complete'
        className = Get-DiscoveryLabel $ClassName
        associations = $rows
    }
    $destination = New-DiscoveryOutputFolder $RepositoryRoot -Area 'discovery-diag'
    $json = Invoke-DiscoveryStage 'export.prepare' {
        $document['runId'] = $destination.runId
        $document['capturedAt'] = [DateTime]::UtcNow.ToString('o')
        $document | ConvertTo-Json -Depth 20
    }
    Invoke-DiscoveryStage 'export.write.diagnostic' {
        $path = Join-Path $destination.path 'class-associations.json'
        $stream = [IO.File]::Open($path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try {
            $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json)
            $stream.Write($bytes, 0, $bytes.Length)
        } finally { $stream.Dispose() }
    }
    return @{ document = $document; folder = $destination.relative }
}

if ($MyInvocation.InvocationName -ne '.') {
    try {
        $diagnosticStage = 'startup'
        if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
        $repositoryRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
        $result = Invoke-ClassAssociationDiagnostic -VaultName $VaultName -ClassName $ClassName -RepositoryRoot $repositoryRoot
        $diagnosticStage = 'output'
        Write-Output ("Class: {0}" -f $result.document.className)
        if ($result.document.associations.Count -eq 0) {
            Write-Output '(no associations)'
        } else {
            $result.document.associations |
                Format-Table propertyId, propertyName, adminRequired, effectiveRequired, inAdminList, inEffectiveList -AutoSize |
                Out-String -Width 220 | Write-Output
        }
        Write-Output ("folder: {0}" -f $result.folder)
        exit 0
    } catch {
        Write-Output (Format-DiscoveryFatalError $_.Exception $diagnosticStage)
        exit 1
    }
}
