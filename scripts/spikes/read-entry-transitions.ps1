$ErrorActionPreference = 'Stop'

$expectedName = 'testVault'
$expectedGuid = [guid]'{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}'

$server = New-Object -ComObject MFilesAPI.MFilesServerApplication
[void]$server.ConnectAdministrative($null, 1, '', '', '', 'ncacn_ip_tcp', 'localhost', '2266', $env:COMPUTERNAME)

$vaultReference = $server.GetVaults().GetVaultByName($expectedName)
if ($null -eq $vaultReference -or
    $vaultReference.Name -cne $expectedName -or
    [guid]$vaultReference.GUID -ne $expectedGuid) {
    throw 'Refusing: testVault name or GUID mismatch.'
}

$vault = $server.LogInToVaultAdministrative($vaultReference.GUID)
if ($vault.Name -cne $expectedName -or [guid]$vault.GetGUID() -ne $expectedGuid) {
    throw 'Refusing: logged-in vault name or GUID mismatch.'
}

$workflowReferences = @(
    $vault.WorkflowOperations.GetWorkflowsAdmin() |
        ForEach-Object { $_.Workflow }
)
Write-Output ("WORKFLOWS count={0}" -f $workflowReferences.Count)
if ($workflowReferences.Count -eq 0) {
    Write-Output 'ENTRY_SOURCE_STATUS=NOT_OBSERVABLE_NO_WORKFLOWS'
    return
}

foreach ($workflowReference in $workflowReferences) {
    $workflowName = [string]$workflowReference.Name
    $workflowId = [int]$workflowReference.ID
    $workflow = $vault.WorkflowOperations.GetWorkflowAdmin($workflowId)
    if ($workflow.Workflow.Name -cne $workflowName -or
        [int]$workflow.Workflow.ID -ne $workflowId) {
        throw "Workflow identity changed while reading '$workflowName'."
    }

    Write-Output ("WORKFLOW name={0} id={1}" -f $workflowName, $workflowId)

    $states = if ($null -eq $workflow.States) { @() } else { @($workflow.States) }
    $stateIds = @($states | ForEach-Object { [int]$_.ID })
    Write-Output ("  STATES count={0}" -f $states.Count)
    foreach ($state in $states) {
        $stateId = [int]$state.ID
        Write-Output ("  STATE name={0} id={1}" -f [string]$state.Name, $stateId)
    }

    $transitions = if ($null -eq $workflow.StateTransitions) {
        @()
    } else {
        @($workflow.StateTransitions)
    }
    Write-Output ("  TRANSITIONS count={0}" -f $transitions.Count)
    if ($transitions.Count -eq 0) {
        Write-Output '  ENTRY_SOURCE_STATUS=NO_TRANSITIONS_TO_INSPECT'
    }
    foreach ($transition in $transitions) {
        $fromStateId = [int]$transition.FromState
        $toStateId = [int]$transition.ToState
        $triggerMode = [int]$transition.TriggerMode
        $fromStateStatus = if ($stateIds -contains $fromStateId) {
            'FROM_STATE_OK'
        } else {
            'SOURCE_NOT_IN_WORKFLOW_UNCLASSIFIED'
        }

        Write-Output ("  TRANSITION name={0} fromStateId={1} toStateId={2} triggerMode={3} status={4}" -f
            [string]$transition.Name, $fromStateId, $toStateId, $triggerMode, $fromStateStatus)
    }
}
