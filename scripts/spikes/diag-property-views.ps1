param([string]$VaultName = 'testVault')

. (Join-Path $PSScriptRoot '..\_mfiles-common.ps1')
. (Join-Path $PSScriptRoot '..\lib\bridge-guard.ps1')
. (Join-Path $PSScriptRoot '..\lib\discovery.ps1')
$ErrorActionPreference = 'Stop'

function Get-PropertyViewField($Object, [string]$Name) {
    if ($null -eq $Object) { throw 'Metadata record is unavailable.' }
    $property = $Object.PSObject.Properties[$Name]
    if ($null -eq $property -or -not $property.IsGettable) { throw 'Metadata field is unavailable.' }
    # Explicit invocation preserves a failing getter's native exception chain.
    $value = $property.get_Value()
    if ($null -eq $value) { throw 'Metadata field is unavailable.' }
    return ,$value
}

function Get-PropertyViewFlagCatalog {
    $assembly = [Reflection.Assembly]::LoadFrom(
        (Join-Path $PSScriptRoot '..\..\IngestionPropertiesMfiles\Interop.MFilesAPI.dll'))
    $catalog = [ordered]@{}
    foreach ($entry in @(
        @{ key = 'propertyDef'; type = 'MFilesAPI.IPropertyDef' },
        @{ key = 'propertyDefAdmin'; type = 'MFilesAPI.IPropertyDefAdmin' }
    )) {
        $catalog[$entry.key] = @(
            foreach ($property in $assembly.GetType($entry.type, $true).GetProperties()) {
                if (-not $property.CanRead -or $property.GetIndexParameters().Count -ne 0) { continue }
                if ($property.PropertyType -eq [bool] -or
                    ($property.Name -cin @('UpdateType', 'AutomaticValueType') -and $property.PropertyType.IsEnum)) {
                    @{ name = $property.Name; type = $property.PropertyType }
                }
            }
        )
    }
    return $catalog
}

function Get-PropertyViewFlags($Object, $Definitions) {
    if ($null -eq $Object) { return @{ status = 'notPresent'; values = [ordered]@{} } }
    $values = [ordered]@{}
    $status = 'available'
    foreach ($definition in $Definitions) {
        try {
            $raw = Get-PropertyViewField $Object $definition.name
            $value = if ($definition.type -eq [bool]) {
                Get-DiscoveryBoolean $raw
            } else {
                if ($raw -is [Enum]) { $raw = [int]$raw }
                $number = Get-DiscoveryInteger $raw
                $name = [Enum]::GetName($definition.type, $number)
                @{ number = $number; name = if ($null -eq $name) { "Unknown($number)" } else { $name } }
            }
            $values[$definition.name] = @{ status = 'available'; value = $value; error = $null }
        } catch {
            $errorInfo = Get-DiscoveryError $_.Exception
            $errorInfo['stage'] = 'section-read:propertyFlags'
            $values[$definition.name] = @{ status = 'unavailable'; value = $null; error = $errorInfo }
            $status = 'partial'
        }
    }
    return @{ status = $status; values = $values }
}

function Get-PropertyViewIndex($Rows, [switch]$Admin) {
    $index = [Collections.Generic.Dictionary[int, object]]::new()
    foreach ($row in (Get-DiscoveryCollection $Rows)) {
        $property = if ($Admin) { Get-PropertyViewField $row 'PropertyDef' } else { $row }
        $id = Get-DiscoveryInteger (Get-PropertyViewField $property 'ID')
        if ($index.ContainsKey($id)) { throw 'Duplicate property identity.' }
        $index.Add($id, @{ property = $property; admin = if ($Admin) { $row } else { $null } })
    }
    return ,$index
}

function Invoke-PropertyViewDiagnostic(
    [string]$VaultName,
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
    Invoke-DiscoveryStage 'vault-check' {
        if ((Get-PropertyViewField $connection.Vault 'Name') -cne 'testVault') {
            $errorInfo = [InvalidOperationException]::new('Required vault not allowed.')
            $errorInfo.Data['Code'] = 'E_VAULT_NOT_ALLOWED'
            throw $errorInfo
        }
    }
    $catalog = Invoke-DiscoveryStage 'adapter' { Get-PropertyViewFlagCatalog }
    $operations = Invoke-DiscoveryStage 'adapter' { Get-PropertyViewField $connection.Vault 'PropertyDefOperations' }
    $basic = Invoke-DiscoveryStage 'section-read:propertyDefs' {
        Get-PropertyViewIndex ($operations.GetPropertyDefs())
    }
    $admin = Invoke-DiscoveryStage 'section-read:propertyDefsAdmin' {
        Get-PropertyViewIndex ($operations.GetPropertyDefsAdmin()) -Admin
    }
    $document = Invoke-DiscoveryStage 'compare' {
        $onlyBasic = @(
            foreach ($id in ($basic.Keys | Sort-Object)) {
                if (-not $admin.ContainsKey($id)) { $basic[$id] }
            }
        )
        $onlyAdmin = @(
            foreach ($id in ($admin.Keys | Sort-Object)) {
                if (-not $basic.ContainsKey($id)) { $admin[$id] }
            }
        )
        $differences = [ordered]@{}
        $unavailable = 0
        foreach ($view in 'onlyBasic', 'onlyAdmin') {
            $rows = if ($view -eq 'onlyBasic') { $onlyBasic } else { $onlyAdmin }
            $differences[$view] = @(
                foreach ($row in $rows) {
                    $basicFlags = Get-PropertyViewFlags $row.property $catalog.propertyDef
                    $adminFlags = Get-PropertyViewFlags $row.admin $catalog.propertyDefAdmin
                    foreach ($flags in $basicFlags, $adminFlags) {
                        $unavailable += @($flags.values.Values | Where-Object status -eq 'unavailable').Count
                    }
                    [ordered]@{
                        id = Get-DiscoveryInteger (Get-PropertyViewField $row.property 'ID')
                        name = Get-DiscoveryLabel (Get-PropertyViewField $row.property 'Name')
                        propertyDefFlags = $basicFlags
                        propertyDefAdminFlags = $adminFlags
                    }
                }
            )
        }
        [ordered]@{
            schemaVersion = '1.0'; vault = 'testVault'
            status = if ($unavailable -gt 0) { 'partial' } else { 'complete' }
            counts = [ordered]@{
                basic = $basic.Count; admin = $admin.Count
                onlyBasic = $onlyBasic.Count; onlyAdmin = $onlyAdmin.Count; unavailableFlags = $unavailable
            }
            onlyBasic = $differences.onlyBasic; onlyAdmin = $differences.onlyAdmin
        }
    }
    $destination = New-DiscoveryOutputFolder $RepositoryRoot -Area 'discovery-diag'
    $json = Invoke-DiscoveryStage 'export.prepare' {
        $document['runId'] = $destination.runId
        $document['capturedAt'] = [DateTime]::UtcNow.ToString('o')
        $document | ConvertTo-Json -Depth 20
    }
    Invoke-DiscoveryStage 'export.write.diagnostic' {
        $path = Join-Path $destination.path 'property-views.json'
        $stream = [IO.File]::Open($path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try {
            $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json)
            $stream.Write($bytes, 0, $bytes.Length)
        } finally { $stream.Dispose() }
    }
    return @{ counts = $document.counts; folder = $destination.relative }
}

if ($MyInvocation.InvocationName -ne '.') {
    try {
        $diagnosticStage = 'startup'
        if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
        $result = Invoke-PropertyViewDiagnostic -VaultName $VaultName -RepositoryRoot (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
        $diagnosticStage = 'output'
        foreach ($name in $result.counts.Keys) { Write-Output ("{0}: {1}" -f $name, $result.counts[$name]) }
        Write-Output ("folder: {0}" -f $result.folder)
        exit 0
    } catch {
        Write-Output (Format-DiscoveryFatalError $_.Exception $diagnosticStage)
        exit 1
    }
}
