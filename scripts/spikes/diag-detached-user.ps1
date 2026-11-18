param([string]$VaultName = 'testVault')

$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 is required.' }
. (Join-Path $PSScriptRoot '..\lib\bridge-guard.ps1')
. (Join-Path $PSScriptRoot '..\lib\user-association.ps1')

function Get-DetachedDiagnosticMessage([string]$Message) {
    $clean = [regex]::Replace($Message, '(?is)<bin\b[^>]*>.*?(?:</bin\s*>|$)', '')
    $prefix = $clean.Substring(0, [Math]::Min(160, $clean.Length))
    # Unknown message text can contain account names or credentials.
    return [regex]::Replace($prefix, '(?i)\bNot found\b|\(0x[0-9a-f]{8}\)|\s+|.', {
        param($Match)
        if ($Match.Value -match '^(?i:Not found|\(0x[0-9a-f]{8}\)|\s+)$') { return $Match.Value }
        return '*'
    })
}

function Get-DetachedDiagnosticChain([Exception]$Exception) {
    while ($null -ne $Exception) {
        [ordered]@{
            type = $Exception.GetType().FullName
            hResult = '0x{0:X8}' -f $Exception.HResult
            message = Get-DetachedDiagnosticMessage $Exception.Message
        }
        $Exception = $Exception.InnerException
    }
}

function Invoke-DetachedUserDiagnostic([string]$VaultName) {
    if ($VaultName -cne 'testVault') { throw 'E_VAULT_NOT_ALLOWED: Only testVault is permitted.' }
    $connection = Connect-BridgeVault
    $vault = $connection.Vault
    if ($vault.Name -cne 'testVault') { throw 'E_VAULT_NOT_ALLOWED: Only testVault is permitted.' }
    $operations = $vault.UserOperations
    foreach ($user in $operations.GetUserAccounts()) {
        $id = 0
        if (-not [int]::TryParse([string]$user.ID, [ref]$id) -or $id -le 0) {
            throw 'E_API: Vault-user identity is missing or invalid.'
        }
        $record = [ordered]@{
            userId = $id
            displayName = 'a vault user'
            outcome = 'returned'
            exceptions = @()
        }
        try { [void]$operations.GetLoginAccountOfUser($id) } catch {
            $record.outcome = 'threw'
            if (Test-BridgeAssociationNotFound $_.Exception -AssociationRead) {
                $record.displayName = 'a detached vault user'
            }
            $record.exceptions = @(Get-DetachedDiagnosticChain $_.Exception)
        }
        $record | ConvertTo-Json -Depth 20 -Compress
    }
}

try { Invoke-DetachedUserDiagnostic -VaultName $VaultName } catch {
    Write-Error 'Detached-user diagnostic failed. Check the target vault and read permissions. No raw error is printed.' -ErrorAction Continue
    exit 1
}
