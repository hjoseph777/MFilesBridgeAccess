function Test-BridgeAssociationNotFound([Exception]$Exception, [switch]$AssociationRead) {
    if (-not $AssociationRead) { return $false }
    while ($null -ne $Exception) {
        if ($Exception.HResult -eq [int]0x8004000B) { return $true }
        $prefix = $Exception.Message.Substring(0, [Math]::Min(600, $Exception.Message.Length))
        # Temporary fallback until the read-only diagnostic confirms the native exception chain.
        if ($prefix -match '\(0x8004000B\)') { return $true }
        $Exception = $Exception.InnerException
    }
    return $false
}

function Test-BridgeDetachedUser($Value) {
    $flag = if ($Value -is [System.Collections.IDictionary]) {
        $Value['detached']
    } elseif ($null -ne $Value -and $null -ne $Value.PSObject.Properties['detached']) {
        $Value.PSObject.Properties['detached'].Value
    }
    return $flag -is [bool] -and $flag
}

function Invoke-BridgeUserLoginRead([scriptblock]$Read, [object[]]$Arguments = @(), [Nullable[int]]$UserId) {
    try { return & $Read @Arguments } catch {
        if ($null -eq $UserId -or -not (Test-BridgeAssociationNotFound $_.Exception -AssociationRead)) { throw }
        return [ordered]@{ AccountName = $null; association = $null; detached = $true }
    }
}

function Get-BridgeUserLogin($UserOperations, [int]$UserId) {
    try {
        $login = $UserOperations.GetLoginAccountOfUser($UserId)
        if ($null -eq $login) { throw 'User association read returned no result and no Not found HRESULT.' }
        return $login
    } catch {
        if (-not (Test-BridgeAssociationNotFound $_.Exception -AssociationRead)) { throw }
    }
    $names = @($UserOperations.GetUserList() | Where-Object { [int]$_.Key -eq $UserId })
    if ($names.Count -ne 1 -or [string]::IsNullOrWhiteSpace([string]$names[0].Name)) {
        throw 'Detached vault-user display name could not be resolved uniquely.'
    }
    return [ordered]@{
        AccountName = $null; FullName = [string]$names[0].Name
        association = $null; detached = $true
    }
}

function Get-BridgeUserInventory($UserOperations) {
    foreach ($account in $UserOperations.GetUserAccounts()) {
        $login = Get-BridgeUserLogin $UserOperations ([int]$account.ID)
        if ($account.Enabled -isnot [bool]) { throw 'User enabled state is unknown.' }
        $record = [ordered]@{
            id = [int]$account.ID; name = [string]$login.FullName
            loginName = $login.AccountName; Enabled = $account.Enabled
            disabled = -not $account.Enabled
        }
        if (Test-BridgeDetachedUser $login) {
            $record['association'] = $null
            $record['detached'] = $true
        } else { $record['account'] = $account }
        [pscustomobject]$record
    }
}
