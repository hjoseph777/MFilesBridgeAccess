# Skills and learnings: M-Files Workflow Bridge

| | |
|---|---|
| Project | M-Files Workflow Bridge (`MFilesBridgeAccess`) |
| Started | 2026-11-10 (extracted from ProvisioningAI) |
| Last updated | 2026-11-11 |
| Readers | Harry, and the VS Code AI working on the bridge |

This file collects patterns that worked, pitfalls that cost time, and how to check things safely. It complements, and does not repeat:
- **PRD Appendix C:** M-Files rules already learned. Read that first.
- **`docs/PROGRESS.md`:** what has been done and what is open.
- **`docs/reference/skills.md`:** the archive's longer learnings file from ProvisioningAI.

Everything here was observed in this project on M-Files 26.10.16562.7 with `Interop.MFilesAPI` 7.0.0.0, unless marked otherwise.

---

## 1. Working safely

### 1.1 The run order for any write
1. Encoding check: `pwsh -NoProfile -File scripts/check-ascii.ps1` (exit 0).
2. Dry run (no `-Apply`). Read the whole plan.
3. Fingerprint snapshot of every workflow on the vault (section 3.2).
4. Apply. Record the IDs and the audit folder.
5. Read back the values, not just their presence (section 3.1).
6. Roll back in this order: workflow first, then property (D18). Use the printed hint.
7. Fingerprint again and compare. Every untouched workflow must be identical.
8. Scan the new audit folders for secrets, and report match counts only (section 3.4).

### 1.2 Stop rules that proved useful
- **A gate that doesn't match exactly means stop.** One mismatch, even wording only, blocks the write step. Report it and wait.
- **The documented command can be wrong.** Run it as written first, and record the result. If it fails (as rollback did without the mandatory `-SpecPath`), report that before running a corrected form.
- **Never explain a fingerprint difference away.** Find the field that changed, and report it as observed (workflow 110: `xposition` 0 to 15).

### 1.3 Read-only means Get calls only
For any scan of a vault, list the API calls before running them. No `Add*`, `Update*`, `Set*`, `Remove*`, check-in or check-out. Print counts and lengths, not script bodies, notification text, ACL identities, or configuration values.

---

## 2. M-Files COM patterns

### 2.1 Connect and log in (Windows SSO, local server)
```powershell
$srv = New-Object -ComObject MFilesAPI.MFilesServerApplication
$srv.Connect(1,$null,$null,$null,'ncacn_ip_tcp','localhost','2266','',$true) | Out-Null
$v = $srv.LogInAsUserToVault('<vault GUID>',$null,1,$null,$null,$null)
# ... Get calls only ...
$v.LogOutSilent(); $srv.Disconnect()
```
List vault GUIDs with `$srv.GetOnlineVaults()` (GUID, Name). Known: `test` `{A81EA5C5-46E7-43B7-825C-89C658900A74}`, CONFORMITY_3.05 `{BFCA1587-9C29-4979-AE48-CA5D52866F38}`.

### 2.2 Where things live
| Need | Call or member |
|---|---|
| All workflows, with states and transitions | `$v.WorkflowOperations.GetWorkflowsAdmin()`. There is no `GetWorkflows()` on this object |
| One workflow | `GetWorkflowAdmin(<id>)`: `.States`, `.StateTransitions`, `.LayoutData`, `.Permissions`, `.SemanticAliases` |
| State GUID (the `LayoutData` key) | `ValueListItemOperations.GetValueListItemByID(8, <stateId>).ItemGUID` |
| State name from a layout GUID | `GetValueListItemByGUID(8, <guid>).Name` |
| Value lists and object types | `ValueListOperations.GetValueLists()`. IDs from 100 up are custom; `RealObjectType` separates the two |
| Classes | `ClassOperations.GetAllObjectClasses()` (`.Workflow`, `.ForceWorkflow`). Assignment classes: `GetObjectClasses(10)` |
| Named ACLs | `NamedACLOperations.GetNamedACLs()` |
| User groups | `UserGroupOperations.GetUserGroups()`. IDs from 4 up are custom |
| Vault applications | `CustomApplicationManagementOperations.GetCustomApplications()`. See pitfall 4.6 |
| Event handlers (VAF registrations, VBScript) | `ManagementOperations.GetEventHandlers()`. `EventHandlerOperations` does not exist |
| Add-in stored configuration | `NamedValueStorageOperations.GetNamedValues(<type>, '<namespace>')`. Types 1 and 2 returned "Access denied" for this login |

### 2.3 State and transition members (all checked live)
- **State:**
  - `Description`, `UserDescription`, `StateFlag`, `SemanticAliases.Value`
  - `Preconditions` / `Postconditions` with `.PropertyConditions` (bool), `.PropertyConditionsDefinition` (`ISearchConditions`), `.VBScript`, `.VBScriptDefinition`
  - `Action*` flags with matching `Action*Definition` objects
  - `StateACL` (`IAccessControlList`)
- **Transition:**
  - `TriggerMode`, `TriggerCriteria` (`.Count`), `TriggerInDays`, `TriggerAllowedByVBScript` (string), `EvaluationOrderNumber` (default 100)
  - `SignatureSettings.IsRequired`, `AccessControlList`, `SemanticAliases`, `Description`, `UserDescription`
- **Counting ACL entries:** `$acl.CustomComponent.AccessControlEntries.Count`. `@($acl).Count` is always 1 and means nothing.

### 2.4 Reflection check against the interop
The interop is at `C:\Program Files\M-Files\26.10.16562.7\Bin\anycpu\Interop.MFilesApi.dll`. Loading it reads type information only and creates no COM object.
```powershell
$asm = [Reflection.Assembly]::LoadFrom('C:\Program Files\M-Files\26.10.16562.7\Bin\anycpu\Interop.MFilesApi.dll')
function AllNames($t) { @($t.GetMembers() | ForEach-Object Name) + @($t.GetInterfaces() | ForEach-Object { $_.GetMembers() | ForEach-Object Name }) }
function PropType($t, $p) { foreach ($x in @($t) + @($t.GetInterfaces())) { $pp = $x.GetProperty($p); if ($pp) { return $pp.PropertyType } } }
$ops = PropType $asm.GetType('MFilesAPI.IVault') 'ClassOperations'    # resolves VaultClassOperations
(AllNames $ops) -contains 'AddObjectClassAdmin'
[bool]$asm.GetType('MFilesAPI.StateConditionsClass')                  # a COM class you can New-Object
```
- **Resolve operation interfaces through `IVault`'s property types,** not by guessing names: `IClassOperations` doesn't exist, while `VaultClassOperations` does.
- **Include inherited members.** Methods are inherited, so `GetMethods()` on the interface alone shows none. Use `GetInterfaces()` as above.
- **Not yet resolved:** `IObjTypeAdmin` (R6).

---

## 3. Reusable scripts

### 3.1 Readback of one workflow (read-only)
This is the pattern used for workflows 110, 111 and 112. It prints each state, and each transition with mode, criteria count, and the condition's property, type and value. It finishes with the layout positions mapped back to state names.
```powershell
$wf = $v.WorkflowOperations.GetWorkflowAdmin(<id>)
$n=@{}; foreach($s in $wf.States){ $n[$s.ID]=$s.Name }
foreach($t in $wf.StateTransitions){
  $cc = if($t.TriggerCriteria){ $t.TriggerCriteria.Count } else { 0 }; $cd=''
  if($cc){ $c=$t.TriggerCriteria.Item(1); $cd="pd=$($c.Expression.DataPropertyValuePropertyDef) type=$($c.ConditionType) val=$($c.TypedValue.DisplayValue)" }
  "{0} -> {1} | '{2}' | mode={3} | conds={4} {5}" -f $n[$t.FromState],$n[$t.ToState],$t.Name,$t.TriggerMode,$cc,$cd }
foreach($e in ($wf.LayoutData | ConvertFrom-Json).stateLayout){ "$($v.ValueListItemOperations.GetValueListItemByGUID(8,$e.GUID).Name) ($($e.x), $($e.y))" }
```

### 3.2 Workflow fingerprint (before and after any write)
Run it identically before and after; a difference means something changed.
```powershell
$sha = [Security.Cryptography.SHA256]::Create()
foreach ($id in 101..112) {
  try { $wf = $v.WorkflowOperations.GetWorkflowAdmin($id) } catch { "$id`tabsent"; continue }
  $parts = @()
  foreach ($s in $wf.States) { $parts += "S|$($s.ID)|$($s.Name)|$([int]$s.StateFlag)" }
  foreach ($t in $wf.StateTransitions) { $parts += "T|$($t.ID)|$($t.FromState)|$($t.ToState)|$($t.Name)|$([int]$t.TriggerMode)" }
  $parts += "L|$([string]$wf.LayoutData)"
  $fp = (-join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($parts -join "`n")) | ForEach-Object { $_.ToString('X2') })).Substring(0,16)
  "{0}`t{1}`tstates={2}`ttransitions={3}`tfp={4}" -f $id, $wf.Workflow.Name, $wf.States.Count, $wf.StateTransitions.Count, $fp }
```
- **Covers:** state ID, name and flag; transition ID, from, to, name and mode; and the raw `LayoutData`.
- **Doesn't cover:** actions, conditions, permissions or descriptions.
- **Comparing over time:** it includes `xposition` and `yposition`, so a canvas pan changes it (F4). Exclude them for comparisons across days.
- **Not comparable with the archive:** its fingerprints (e.g. `B10FCC5AD709CE7B`) used an unrecorded string layout. 160 likely formats were tried and none reproduced them.

### 3.3 Usage counts over a large workflow
Use plain `foreach` loops and an ordered counter. Don't pass a scriptblock into a helper (see pitfall 4.3).
```powershell
$k=[ordered]@{}; function Inc($n,$c){ if(-not $k.Contains($n)){$k[$n]=0}; if($c){$k[$n]++} }
foreach ($s in $wa.States) { Inc 'Aliases' (([string]$s.SemanticAliases.Value).Length -gt 0) }
```

### 3.4 Secret scan of a folder (counts only)
```powershell
@(Get-ChildItem <dir> -File | Select-String -Pattern 'password','passwd','pwd','api[_-]?key','secret','token','credential','bearer').Count
```
- **Report the count, never the line.** If a match must be judged, mask the value: print its length, or classify it against known benign words.
- **What the scan found:** two real test-user passwords in archive documents (O2 in PROGRESS).

---

## 4. Pitfalls hit in this project

Each of these cost at least one wrong result.

| # | Pitfall | Symptom | Fix |
|---|---|---|---|
| 4.1 | A PowerShell function named `H` | It calls `Get-History` (the built-in `h` alias): "Cannot bind parameter 'Id'" | Use descriptive names such as `Get-Fp16`. Avoid one-letter function names |
| 4.2 | `$existing[0]` on a `Where-Object` result | "Could not find member" when exactly one item matched, which hid the real duplicate-name message | Wrap in `@( ... )` (Appendix C rule 18). Fixed in `create-workflow-from-spec.ps1:119` |
| 4.3 | A counting helper `C($set, [scriptblock]$f)` using `$args` inside `Where-Object` | Silently wrong counts: transition descriptions 0 (really 20), mode-5 scripts 0 (really 5), `TriggerInDays` 1 (really 70) | Count with plain loops (section 3.3). Re-check any surprising count another way before reporting it |
| 4.4 | `@($comObject).Count` on an ACL | Always 1 | Count `.CustomComponent.AccessControlEntries` |
| 4.5 | Reading 365 days as meaningful | Looked like a "relative time" marker on 19 transitions | `TriggerInDays` is 365 on all 70 Conformity transitions; it is the stored default |
| 4.6 | Trusting `GetCustomApplications()` | Returned 1 app on Conformity, while handlers showed 8 add-in namespaces | Cross-check with `ManagementOperations.GetEventHandlers()`. Treat app IDs and versions as Unknown until Admin confirms |
| 4.7 | `Set-Location scripts` in a later call | "Cannot find path ...\scripts\scripts": the working directory carries over between calls | Use absolute paths, or check `(Get-Location)` first |
| 4.8 | A rollback example missing `-SpecPath` | "missing mandatory parameters: SpecPath"; nothing ran | Every rollback needs the original spec for the name check |
| 4.9 | Script header edits shift line numbers | ARCHITECTURE.md references (86, 107, 110, quoted ranges) went stale | After any header edit, grep the docs for `line N` references to that file |
| 4.10 | Audit `CREATE` lines read as proof | "Contract Review" assignment class logged 4 times, never created | `build-acme-solution.ps1` logs before the write. An audit line is an attempt; confirm by a live read |
| 4.11 | `find /` for a DLL | Over 5 minutes, then timed out | Search `C:\Program Files\M-Files` and `C:\Windows\assembly` directly |
| 4.12 | A COM call that throws inside a `try` around many queries | One failing call hid the rest of the section | Put each risky call in its own `try` and print "Unknown: <first line of message>" |

---

## 5. Reading the archive (ProvisioningAI)

- **Never run** `build-acme-solution.ps1`, `test-acme-solution.ps1`, or `push-to-vault.ps1` (F33).
  - In `build-acme-solution.ps1`, only the user and group creates sit under `if ($Apply)`. Line 136 stops a dry run only if fewer than 5 Acme groups exist; on `test` they exist, so every later write would run.
  - `Plan` (line 48) changes only the log wording.
- **Port one call, not the script.** Take the members and the lesson in the comment (e.g. condition type 2, not 14, lines 338 and 339), then reflection-check them.
- **The useful read code** is in `VaultHandle.cs` and `pull-from-vault.ps1` (PRD Appendix B).
- **VaultDNA** (`CONFORMITY_DNA_REPULL_2026-09-25.md`) is a good cross-check of live counts, and attributes each state to an add-in.
- **`addons.json`** describes **Conformity_CP1**, not 3.05. Check `vaultName` before using any archive export.
- **Archive dates and vaults:** "Conformity v3.0" in `discovering.md` is GUID `{465FACF7-...}`, which is not on this server.

---

## 6. Reporting

- **Use the PRD Appendix D template** with PASS, FAIL, REFUSED or NOT RUN, and evidence (exit code, ID, file:line).
- **Say what the evidence shows, not what is likely.** "Unknown" with a reason beats a guess.
- **Correct earlier mistakes openly.** Examples from this project: line 170 versus 119; the README having no rollback example at all; the counting-helper results.
- **When an instruction conflicts with the PRD order, report it.** Don't silently follow either one (e.g. PROGRESS X3).

---

## 7. Knowledge gaps (to learn next)

| Gap | Where it is answered |
|---|---|
| What drives the 19 criteria-less mode-4 transitions on Conformity | Step 1.4 |
| How state icons are stored, and whether Admin shows them | Step 1.5, R8 |
| Whether ACL entries on Conformity are real restrictions or defaults | Step 1.2, R3 |
| A read route for add-in and card configuration (VAF `VaultConfigurationDomainOperations`, NVS rights) | Step 9.2, F51, F52 |
| Whether `UpdateObjectClassAdmin` drops property-list changes on 26.10 | Step 2.9, R5 |
| `IObjType.RealObjectType` and `.AccessControlList` by reflection | Step 2.3, R6 |
| Which Claude client can run the local MCP server for the demo | Q9 |
