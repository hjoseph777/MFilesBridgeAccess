function Connect-BridgeVault {
    $expectedName = 'testVault'
    $expectedGuid = [guid]'{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'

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
    $targetGuid = [guid]::Empty
    if ($null -eq $target -or $target.Name -cne $expectedName -or
        -not [guid]::TryParse([string]$target.GUID, [ref]$targetGuid) -or $targetGuid -ne $expectedGuid) {
        $exception = [System.InvalidOperationException]::new('Required vault name or GUID does not match.')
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
        -not [guid]::TryParse([string]$vault.GetGUID(), [ref]$vaultGuid) -or $vaultGuid -ne $expectedGuid) {
        $exception = [System.InvalidOperationException]::new('Logged-in vault name or GUID does not match.')
        $exception.Data['Code'] = 'E_VAULT_NOT_ALLOWED'
        throw $exception
    }
    return [pscustomobject]@{ Server = $server; Vault = $vault }
}
