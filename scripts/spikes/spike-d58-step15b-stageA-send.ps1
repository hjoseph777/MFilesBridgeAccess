<#
.SYNOPSIS
    D58 Step 15b Stage A: send one ZZ_SPIKE_ custom notification to one existing vault user on testVault,
    outside any workflow, to prove that the server can deliver an M-Files notification.

.DESCRIPTION
    Scope (PRD D52, Step 15b Stage A extension, Harry, 2026-11-19):
      - One call of IVaultNotificationOperations.SendCustomNotification.
      - One recipient: an existing vault user, named at run time (-RecipientUserName), resolved by name
        with GetUserList. Never by ID from the command line.
      - IncludeSubstituteUsers = false, ExternalRecipients empty, fixed ZZ_SPIKE_ subject and body.
      - Dry run is the default. -Send needs a real console and the typed vault name testVault.
      - No vault structure, content, user, login or server setting is created, changed or deleted.
        No journal and no rollback are needed.
    Output: never prints the recipient name or any e-mail address. Prints only the resolved vault user ID,
    the flags and the UTC send time. A run record (same fields) is written under local\spike-logs\.

.EXAMPLE
    pwsh -NoProfile -File .\scripts\spikes\spike-d58-step15b-stageA-send.ps1 -RecipientUserName '<your vault user name>'
    pwsh -NoProfile -File .\scripts\spikes\spike-d58-step15b-stageA-send.ps1 -RecipientUserName '<your vault user name>' -Send
#>
[CmdletBinding()]
param(
    [string]$RecipientUserName,
    [switch]$Send,
    [string]$InteropDll,
    [string]$ServerHost = 'localhost',
    [string]$Port = '2266'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$ExpectedVaultName = 'testVault'
$ExpectedVaultGuid = [guid]'{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'   # testVault, per docs/PROGRESS.md
$Subject = 'ZZ_SPIKE_ delivery test (Step 15b Stage A)'
$Body = 'ZZ_SPIKE_ test message from the MFilesBridgeAccess Step 15b Stage A spike. No action is needed.'
$IncludeSubstituteUsers = $false
$SendWithServerEmailIdentity = $true

# ---------- Pure helpers (also used by the offline test) ----------

function Resolve-StageARecipient($UserList, [string]$Name) {
    $wanted = ([string]$Name).Trim()
    if (-not $wanted) { return [ordered]@{ ok = $false; code = 'E_INPUT'; message = 'RecipientUserName is empty.' } }
    $hits = @(foreach ($pair in $UserList) {
        if ([string]::Equals(([string]$pair.Name).Trim(), $wanted, [StringComparison]::OrdinalIgnoreCase)) { [int]$pair.Key }
    })
    if ($hits.Count -eq 0) { return [ordered]@{ ok = $false; code = 'E_MEMBER_NOT_FOUND'; message = 'No vault user has that name.' } }
    if ($hits.Count -gt 1) { return [ordered]@{ ok = $false; code = 'E_USER_AMBIGUOUS'; message = "$($hits.Count) vault users have that name." } }
    if ($hits[0] -le 0) { return [ordered]@{ ok = $false; code = 'E_MEMBER_NOT_FOUND'; message = 'Resolved user has no valid ID.' } }
    return [ordered]@{ ok = $true; userId = $hits[0] }
}

function Test-StageAVault([string]$Name, [string]$Guid) {
    $parsed = [guid]::Empty
    if (-not [guid]::TryParse($Guid, [ref]$parsed) -or $parsed -ne $ExpectedVaultGuid) { return $false }
    return [string]::Equals($Name, $ExpectedVaultName, [StringComparison]::Ordinal)
}

function Test-StageAConfirmation([string]$Typed) {
    return [string]::Equals($Typed, $ExpectedVaultName, [StringComparison]::Ordinal)
}

function Test-StageAConsole {
    if ([Console]::IsInputRedirected -or -not [Environment]::UserInteractive) { return $false }
    if ($Host.Name -cne 'ConsoleHost') { return $false }
    return (@([Environment]::GetCommandLineArgs() | Where-Object { $_ -ieq '-NonInteractive' -or $_ -ieq '-noni' }).Count -eq 0)
}

# Only the fields below go into the console and the run record. No name, no address, no message body.
function New-StageARecord([string]$Mode, [int]$UserId) {
    return [ordered]@{
        step = 'D58 Step 15b Stage A'
        mode = $Mode
        vaultName = $ExpectedVaultName
        vaultGuid = $ExpectedVaultGuid.ToString('B').ToUpperInvariant()
        recipientType = 'MFUserOrUserGroupTypeUserAccount'
        recipientVaultUserId = $UserId
        recipientCount = 1
        includeSubstituteUsers = $IncludeSubstituteUsers
        externalRecipients = 0
        sendWithServerEmailIdentity = $SendWithServerEmailIdentity
        subject = $Subject
        sentAtUtc = $null
        result = $null
    }
}

# Dot-sourcing (offline test) loads the helpers only.
if ($MyInvocation.InvocationName -eq '.') { return }

# ---------- Main ----------

function Stop-StageA([string]$Code, [string]$Message) {
    Write-Output ("refused: {0}; {1} Nothing was sent." -f $Code, $Message)
    exit 1
}

if (-not $RecipientUserName) { Stop-StageA 'E_INPUT' '-RecipientUserName is required.' }
if ($Send -and -not (Test-StageAConsole)) {
    Stop-StageA 'E_NOT_APPROVED' '-Send needs an interactive console for the typed testVault confirmation.'
}

$RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
if (-not $InteropDll) { $InteropDll = Join-Path $RepoRoot 'IngestionPropertiesMfiles\Interop.MFilesAPI.dll' }
$InteropPath = (Resolve-Path -LiteralPath $InteropDll).Path
Add-Type -Path $InteropPath
$InteropAssembly = [Reflection.Assembly]::LoadFrom($InteropPath)

# Same pattern as New-WorkflowNotificationComObject in scripts\bridge-apply.ps1 (proven in Step 15a3).
# Unary comma: an empty COM collection would otherwise unroll to $null.
function New-StageAComObject([string]$TypeName) {
    return , ([Activator]::CreateInstance($InteropAssembly.GetType("MFilesAPI.$TypeName", $true)))
}

$server = $null
$vault = $null
try {
    $server = New-Object -ComObject MFilesAPI.MFilesServerApplication
    [void]$server.ConnectAdministrative($null, 1, '', '', '', 'ncacn_ip_tcp', $ServerHost, $Port, $env:COMPUTERNAME)
    $vault = $server.LogInToVaultAdministrative($ExpectedVaultGuid.ToString('B').ToUpperInvariant())
    if (-not (Test-StageAVault ([string]$vault.Name) ([string]$vault.GetGUID()))) {
        Stop-StageA 'E_TARGET' 'Connected vault is not testVault by name and GUID.'
    }
    Write-Output 'vault: testVault, name and GUID checked'

    $resolved = Resolve-StageARecipient @($vault.UserOperations.GetUserList()) $RecipientUserName
    if (-not $resolved.ok) { Stop-StageA $resolved.code $resolved.message }
    $record = New-StageARecord ($(if ($Send) { 'send' } else { 'dryRun' })) $resolved.userId

    Write-Output ("recipient: 1 vault user, ID {0} (name not printed)" -f $resolved.userId)
    Write-Output ("subject: {0}" -f $Subject)
    Write-Output ("flags: IncludeSubstituteUsers={0}, ExternalRecipients=0, SendWithServerEmailIdentity={1}" -f $IncludeSubstituteUsers, $SendWithServerEmailIdentity)

    if (-not $Send) {
        $record.result = 'dry run: nothing sent'
        Write-Output 'dry run: nothing was sent. Add -Send and type testVault to send.'
    } else {
        $typed = Read-Host "Type $ExpectedVaultName to send one ZZ_SPIKE_ notification"
        if (-not (Test-StageAConfirmation $typed)) { Stop-StageA 'E_VAULT_NOT_ALLOWED' 'Typed confirmation did not match testVault exactly.' }

        $recipients = New-StageAComObject 'UserOrUserGroupIDsClass'
        $recipient = New-StageAComObject 'UserOrUserGroupIDClass'
        $recipient.UserOrGroupType = [MFilesAPI.MFUserOrUserGroupType]::MFUserOrUserGroupTypeUserAccount
        $recipient.UserOrGroupID = [int]$resolved.userId
        $recipients.Add(-1, $recipient)
        if ($recipients.Count -ne 1) { Stop-StageA 'E_INTERNAL' 'Recipient list is not exactly one entry.' }
        $external = New-StageAComObject 'StringsClass'
        if ($null -eq $external -or $external.Count -ne 0) { Stop-StageA 'E_INTERNAL' 'External recipient list is not empty.' }

        $vault.NotificationOperations.SendCustomNotification($recipients, $IncludeSubstituteUsers, $external,
            $SendWithServerEmailIdentity, $Subject, $Body)
        $record.sentAtUtc = [DateTime]::UtcNow.ToString('o')
        $record.result = 'SendCustomNotification returned without error'
        Write-Output ("sent: SendCustomNotification returned without error at {0} UTC" -f $record.sentAtUtc)
        Write-Output 'Now check the mailbox. Report only yes or no and the time received.'
    }

    $logDir = Join-Path $RepoRoot 'local\spike-logs'
    New-Item -ItemType Directory -Force -Path $logDir | Out-Null
    $logPath = Join-Path $logDir ("step15b-stageA-{0}.json" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    [IO.File]::WriteAllText($logPath, ($record | ConvertTo-Json -Depth 5), [Text.UTF8Encoding]::new($false))
    Write-Output "run record: $logPath"
} finally {
    if ($null -ne $vault) { try { $vault.LogOutSilent() } catch { } }
    if ($null -ne $server) { try { $server.Disconnect() } catch { } }
}
exit 0
