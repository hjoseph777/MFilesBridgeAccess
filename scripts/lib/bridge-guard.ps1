# The bridge finds its vault by the exact name testVault (case-sensitive), not by a fixed GUID,
# so each computer may have its own testVault. The GUID of the vault actually used is recorded
# in each plan and journal, and bridge-apply.ps1 requires that every GUID in one run is the same.
function Test-BridgeVaultGuidText([string]$Text) {
    $parsed = [guid]::Empty
    return ([guid]::TryParse($Text, [ref]$parsed) -and $parsed -ne [guid]::Empty)
}

function Connect-BridgeVault {
    $expectedName = 'testVault'

    try {
        $server = New-Object -ComObject MFilesAPI.MFilesServerApplication
        [void]$server.ConnectAdministrative($null, 1, '', '', '', 'ncacn_ip_tcp', 'localhost', '2266', $env:COMPUTERNAME)
        $vaults = $server.GetVaults()
    } catch {
        $exception = [System.InvalidOperationException]::new('Could not connect to the M-Files server.', $_.Exception)
        $exception.Data['Code'] = 'E_CONNECT'
        throw $exception
    }

    try {
        $target = $vaults.GetVaultByName($expectedName)
    } catch {
        $exception = [System.InvalidOperationException]::new('Could not resolve the required vault by name.', $_.Exception)
        $exception.Data['Code'] = 'E_VAULT_NOT_ALLOWED'
        throw $exception
    }
    if ($null -eq $target -or $target.Name -cne $expectedName -or
        -not (Test-BridgeVaultGuidText ([string]$target.GUID))) {
        $exception = [System.InvalidOperationException]::new('Required vault name does not match or its GUID is not valid.')
        $exception.Data['Code'] = 'E_VAULT_NOT_ALLOWED'
        throw $exception
    }

    try {
        $vault = $server.LogInToVaultAdministrative($target.GUID)
    } catch {
        $exception = [System.InvalidOperationException]::new('Could not log in to the required vault.', $_.Exception)
        $exception.Data['Code'] = 'E_CONNECT'
        throw $exception
    }
    $vaultGuid = [guid]::Empty
    if ($null -eq $vault -or $vault.Name -cne $expectedName -or
        -not [guid]::TryParse([string]$vault.GetGUID(), [ref]$vaultGuid) -or $vaultGuid -ne [guid]([string]$target.GUID)) {
        $exception = [System.InvalidOperationException]::new('Logged-in vault name or GUID does not match.')
        $exception.Data['Code'] = 'E_VAULT_NOT_ALLOWED'
        throw $exception
    }
    return [pscustomobject]@{ Server = $server; Vault = $vault }
}
