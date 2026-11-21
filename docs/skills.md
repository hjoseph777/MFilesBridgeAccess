# Skills and learnings: M-Files Workflow Bridge

| | |
|---|---|
| Project | M-Files Workflow Bridge (`MFilesBridgeAccess`) |
| Started | 2026-11-10 (extracted from ProvisioningAI) |
| Last updated | 2026-11-21 |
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

### 2.5 Structure layer calls (proven on `testVault`, 2026-11-12)
All on `testVault` (name `testVault`, case-sensitive, then GUID check). Throwaway items were prefixed `ZZ_SPIKE_` and removed by recorded ID; counts returned to the start values every time.

| Need | Call or member |
|---|---|
| Create a value list | `AddValueListAdmin` with an `ObjTypeAdmin` where `RealObjectType = false`; items with `AddValueListItem(listId, item, true)` |
| Create an object type | `AddObjectTypeAdmin` with `RealObjectType = true`, `CanHaveFiles = false`, `External = false` |
| Create a property definition | `AddPropertyDefAdmin(admin, $null)`. Data types: Text 1, Integer 2, Floating 3, Date 5, Timestamp 7, Boolean 8, Lookup 9, MultiSelectLookup 10, MultiLineText 13 |
| Lookup to a value list or an object type | `DataType` 9 or 10, `BasedOnValueList = true`, `ValueList` = the target ID. The same form works for both targets |
| Aliases | `PropertyDefAdmin.SemanticAliases.Value`; value lists use `ObjTypeAdmin.SemanticAliases.Value`. Read back exactly as set for properties and value lists. Not yet tested for object types and classes |
| Create a class with its properties | `AddObjectClassAdmin` with `AssociatedPropertyDefs.Add(-1, assoc)`, `assoc.Required` settable. Works on Document (type 0) and on custom object types |
| Class-to-workflow link | `Workflow` (ID) and `ForceWorkflow` (bool) set on the class in the same create call. The workflow must exist first |
| Read a class back | `GetObjectClass` (effective associations). Do NOT use `GetObjectClassAdmin` for associations (pitfall 4.15) |
| Remove, in this order | classes, property definitions, object types, value list items, value lists. `RemoveObjectClassAdmin`, `RemovePropertyDefAdmin(id,$false,0,$false,$false)`, `RemoveObjectTypeAdmin`, `RemoveValueListItem(listId,id)`, `RemoveValueListAdmin` |
| Built-in value lists | 11 system lists (Class, Class group, Version label, Traditional folder, External source, User, Workflow, State, User group, State transition, Source), some flagged external. Never read their items, never reuse them |
| Counts on a default vault | 18 value-list entries = 7 real object types + 11 built-in lists |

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
| 4.13 | Comparing `DataType` with `ToString()` | A lookup filter returned zero rows: the COM value is an `Int32`, not an enum name | Compare integers (9 and 10 for lookups) |
| 4.14 | Value-list and object-type collections overlap | "Expected one object type named Document; found 2" | De-duplicate by ID before matching by name |
| 4.15 | `GetObjectClassAdmin` for a class's properties | Returns property 0 only, even for classes created with associations; looked like "associations not saved" | Read with `GetObjectClass` (effective associations; asterisk in the spike output means required) |
| 4.16 | Effective class associations include system properties | False "extra property" conflicts | Ignore the explicit list: 0, 20 to 25, 30 to 32, 89, 101. A boundary such as "ID below 1000" does not work (25 predefined properties sit at 1001 to 1025; Keywords, ID 26, is not predefined) |
| 4.17 | A new object type | M-Files adds a class and a MultiSelectLookup property with the same name as the type. The class cannot be deleted alone ("Deleting a built-in class is not allowed", 0x8004004E); both go away with the object type | Treat them as implicit. Never declare a property or class with the object type's name. Rollback removes the object type only |
| 4.18 | M-Files accepts duplicate names | A second property with the same name is created silently | Look up name and alias (case-insensitive, trimmed) before every create; a name differing only in case is a conflict |
| 4.19 | Metadata version | Rises with every change, including deletes, and is never restored (60 to 78 to 108) | Prove "back to clean" with counts and content, not the version |
| 4.20 | Vault name | `GetVaultByName('testvault')` returned "Not found" | The name is `testVault`, case-sensitive; check the GUID after the name |
| 4.21 | Windows PowerShell 5.1 | "Script execution is disabled" (IT policy) before any code ran, so a script's own pwsh fallback never starts | Run scripts with `pwsh -NoProfile -File`. Do not bypass the policy |
| 4.22 | A safety helper defined only in a pasted wrapper | `Test-SpikeVault` was missing in the session; its checks were skipped, silently | Put guards inside each command (`scripts/lib/bridge-guard.ps1`), never in a wrapper |
| 4.23 | A function that returns an empty result | PowerShell unrolls it to `AutomationNull`, bound as `$null`; a later `$_.name.Trim()` threw "null-valued expression" | Return `@()` explicitly, drop null records before filtering |
| 4.24 | Naming a variable `$matches` | Collides with the automatic variable of `-match` | Use a descriptive name |
| 4.25 | JSON Schema `additionalProperties: false` inside a shared base used with `allOf` | Every item with its own fields fails validation | Set it on each concrete definition and repeat shared fields |
| 4.26 | `Test-Json` and `format: date` | An invalid date such as "not-a-date" passed | Use a `pattern`. Note a pattern checks the shape, not calendar validity |
| 4.27 | Spike readback written by a different method than the proven one | Two spike runs stopped on a false mismatch | When a result contradicts an earlier proof, print both readbacks before concluding |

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
| Modifying an existing class (needed to add properties to an automatic class): read the effective list, add, write back; updating replaces the whole list | D54 spike, if the demo needs it |
| Renaming or retyping the automatic property of an object type (it is MultiSelectLookup) | D54 spike, if needed |
| An object entering a workflow (AT-2.7); automatic transitions, criteria and other triggers at the office | Step 2.6, 2.7 |
| Rollback with objects present | Step 6 and 9 |
| Alias readback on object types and classes; whether a duplicate alias is refused | Step 2.2 |
| Time, Integer64, FILETIME and ACL data types | Step 2.3 |

---

## 8. Working with the AI team (process lessons, 2026-11-12)

- **Copilot builds and runs, Claude reviews, Harry decides and runs anything that writes.** Copilot is company-provided; Claude is a personal account, so keep Claude's share to review and prompts.
- **Copilot stops on a PRD order conflict.** It refused the same step three times until the PRD held an explicit decision (D50 to D53). Fix: Harry gives an explicit instruction block for a single PRD row; nothing else in the PRD changes.
- **Reports live in `docs/PROGRESS.md`**, under "### Report: <step>, <date and time>", with every table. Reviewers read the file, not a paste. Paste only Harry-run output, and only the relevant lines.
- **Check what a paste is before analysing it.** Old reports were pasted three times in one day; the step name and the file time give it away.
- **A second opinion is not a source.** Sana's two schema drafts gave good ideas and one real validation defect. Adopt ideas, check every field against what a vault proved, and keep one schema.
- **Say what is proven.** Name the machine, the vault and the date. "Proven at the API level" is not "built into the bridge".
- **Typed confirmation caught a typo.** The first D53 run stopped at the prompt and wrote nothing (metadata version unchanged).
- **Decide small things in the same round trip.** Open decisions stall the pipeline; each prompt should list the decisions it needs.

---

## 9. Session lessons (2026-11-13)

**Vault and bridge**
- **Scope decision A (Harry, 2026-11-13):** the bridge stays `testVault` only. The name is in the guard (`scripts/lib/bridge-guard.ps1`) and in 10 scripts. Reference vaults such as CONFORMITY_3.05 stay read-only. Read-only on other vaults (option C) or a write allowlist pinned by name and GUID needs a PRD decision first; revisit after the demo, when a re-used vault must be provisioned.
- **Rule 13 (`CLAUDE.md`):** before any command or MCP tool that connects to a vault, including read-only status, plan and readback, ask Harry to confirm the M-Files Admin tools are online and wait. A separate start of `testVault` is not required. Applies to every AI, not only the VS Code one.
- **A status call can succeed when Admin looked offline.** The cause of the earlier failure is not proven. No `bridge-*.ps1` script checks that the vault is reachable; a script-level check (plain error with a one-line hint) is proposed, not built.
- **Baseline check:** `vault_status` or `bridge-apply.ps1 -Status -Json` must show 18 / 7 / 95 / 7 / 0 and metadata version 212 before any live cycle.

**Running things**
- **Scripts:** run from the repo root with `pwsh -NoProfile -File .\<script>`. The office policy blocks running a `.ps1` directly. Do not bypass it.
- **`cycle6.ps1`:** use Copilot's fixed version. Run `-DryRunOnly` first, then the full cycle, per cycle (8bH, 8c, 8d). The person types `testVault` at the apply and rollback prompts. Output is in `local\cycle-logs\`.
- **Server logs:** `%LOCALAPPDATA%\MFilesBridge\logs\server.log` and `fault.log` (server 0.3.0). A "run loop ended" line means the host closed the pipe; a fault entry means a native crash.

**Connection failures**
- **The linked-computer relay can fail on its own.** A 502 / `CLIENT_HTTP_NOT_IMPLEMENTED` on every connector at once comes from the relay used by cloud chats, not from the bridge server (Copilot confirmed the server answers initialize and lists 7 tools). Fix: open the chat in the desktop app on the office computer and send a message. Idle disconnects are normal.
- **MCP tools from a chat:** run `bridge_status` first. If the tools are missing, start a new chat. Nothing is lost, because plans and journals are on disk.

**Safety**
- **The approval file has no secret.** Any process running as Harry with write access to `local\approvals` could forge one. Do not give other AI tools (Claude Code, others) write access to `local\`, and they must never run `bridge-approve.ps1`, `-Apply` or `-Rollback`.

**Who keeps which file**
- Copilot logs reports in `docs/PROGRESS.md`. Claude keeps `docs/stepsTodemo.md`. This file is shared; add a lesson only when it was observed.

**Report review notes (2026-11-13)**
- **Check the report is in `docs/PROGRESS.md` before reviewing.** A report that exists only in chat or in Copilot's memory is not saved. The encoding audit and 8e prep had no entry at 10:40; ask the VS Code AI to write it to the file.
- **MCP connection diagnosis (Copilot):** the 502 / `CLIENT_HTTP_NOT_IMPLEMENTED` error comes from the linked-computer relay, not from `mfiles-bridge`. The server answers initialize and lists 7 tools on every start, and `fault.log` was empty. Start time is about 1.1 s from the OneDrive path and 1.05 s from a local copy, so OneDrive is not the cause of slow starts. Not verified: why initialize took 2.4 to 8.7 s in the desktop log (a delay, not a fault).
- **`.mcp.json` for Claude Code:** acceptable. `env` is empty, so `BRIDGE_WRITES_ENABLED` stays off, and apply or rollback also need the approval file. Caution: a Claude Code session runs as Harry and has file tools, so keep it away from `local\approvals`. Approve the project server in VS Code only when it will be used, and never use it for anything that writes to a vault.
- **Rule 13 history:** the first wording called a successful status call "unexpected". Copilot withdrew that after Harry clarified that a separate start of `testVault` is not required. The accepted rule is "M-Files Admin tools online". Whether Admin was online at the 15:21Z call is not verified.

**Reading the Claude desktop host log (2026-11-13)**
- **Where:** `C:\Users\50594893\AppData\Local\Claude\logs\mcp-server-mfiles-bridge.log`. It holds the host's view (start, initialize, tools/list, close). From server 0.3.0 it also holds the server's own lines (`INFO pid=... tool <name> start/done ok=... in <s>`); the server also writes `%LOCALAPPDATA%\MFilesBridge\logs\server.log`.
- **Host closes are normal.** "renderer released port" or "intentional shutdown" is the host recycling the connection (seen 2026-11-12 21:50Z, 22:47Z, 2026-11-13 12:22Z, 14:19Z). A new server starts within seconds and answers initialize and tools/list. Not a bridge fault.
- **Only one abnormal line:** 2026-11-13 14:21:41Z "Server transport closed unexpectedly ... process exiting early", about 2 min after a handshake and with no tool call. It happened before server logging existed, so the cause is unknown. Suggestive, not proven: a second launch started 17 s earlier (14:19:26Z) while the first instance was still running.
- **Two instances can run.** At 09:46 local, pids 1892 and 24588 both logged "starting" 4 s apart; the tool calls went to 24588. A process killed by the host cannot write an exit line, so a pid with a start line and no end line points to the host ending it, not a crash. Writes are off, so two instances are harmless, but check `python.exe` under `...\MFilesBridge\venv` in Task Manager if duplicates persist.
- **Tool timings (2026-11-13):** `bridge_status` 1.2 s, `vault_status` 2.0 s. Initialize varies from about 1.4 s to 8.7 s; the delay is the host launching the server, not a tool.
- **PATH:** the host PATH holds `C:\Windows\System32\OpenSSH\` with a trailing newline. Cosmetic; clean it when convenient.
- **A call from another client** (for example a desktop chat or Claude Code) also appears in `server.log`; the pid tells the instances apart.

## 10. OneDrive and approval files (2026-11-15)
- The repo is inside OneDrive. A normal file there can carry the `ReparsePoint` attribute with no link type (Files On-Demand). The old check refused any `ReparsePoint` file, so a valid approval was refused with `E_NOT_APPROVED` "must not be a link". Nothing was written.
- Diagnose with `Get-Item -LiteralPath <file> -Force | Select-Object Attributes, LinkType, LinkTarget`: `ReparsePoint` with empty `LinkType` and `LinkTarget` is the OneDrive marking, not a link.
- Fix: `Test-ApprovalFileLink` in `bridge-apply.ps1` (shared by apply and rollback) and `_is_approval_file_link` in `mcp/server.py` refuse only symlinks and junctions. Safety checks must say what they block, not a proxy for it.
- A code change in `server.py` needs a full quit of Claude desktop and a Task Manager check, or the old server keeps running with the old code and the old setting.
- Blueprint names must be unique within a kind across the whole blueprint, not per workflow.
- Value lists in the vault counts include object-type backing lists (1 list plus 3 object types is +4).

## 11. Bridge expansion principles (2026-11-15)
- **Line style.** Solid lines are manual transitions and dashed lines are automatic ones (PRD F5: observed in Admin, confirmed by Harry; also in the Master Prompt and DEMO-PROMPTS). The style follows the transition's trigger mode; the bridge does not set it. Every transition the bridge creates today is manual, so all draw solid. Dashed lines need automatic transitions (expiry, criteria), which are on the A11 "requires scoping" list.
- **Automatic triggers are not an authorization control.** M-Files documents that automatic transitions run on the server and ignore user permissions. The EUR 50,000 rule cannot be a dashed transition. It needs manual transitions with a group permission each. Whether a manual transition can carry both a numeric condition and a group permission is unverified (spike pending).
- **End-state.** Approval-driven administration: the bridge performs the changes after an explicit human approval, and no M-Files Admin configuration should be needed afterwards. This applies only to a capability at level 4 and only for the tested M-Files version. Do not state it as current.
- **Maturity levels.** 0 discovered only; 1 blueprint expresses it and bridge_check validates; 2 bridge_plan validates and reports it; 3 applied once in a disposable testVault spike; 4 readback and rollback proven. Record the tested version at level 3 and above. A feature that fails closed sits at level 2 with status "not enforced". Spoken labels for the same levels: discovered, blueprintable, plannable, applied once, readback and rollback proven. The current level of each capability is kept in one place only, the coverage tracker in `docs/stepsTodemo.md`; do not copy levels into other files (the list that stood here went stale within a day).
- **Wording.** Use "not verified" or "not supported by the current bridge" until proven. "Not technically possible" is only for a documented, verified platform limit.
- **Groups with members.** Members are resolved by name at plan time. If any name is missing or ambiguous the whole plan fails and lists the names; nothing is skipped or partly applied. Creating users and login accounts is a separate security track with its own approval wording. The bridge cannot create the directory or Windows account behind a login.
- **Approval stays in the console.** `bridge-approve.ps1` with the typed vault name. A "yes" in chat is never an approval.
- **A dry run proves the plan, not the API.** Whether an entry-transition marker, an icon write or a group membership call works shows only at the apply spike on ZZ_ names. Run the existing Acme blueprint as a regression dry run after every bridge change.
- **Stale record.** The 12:23 rollback refusal in PROGRESS.md is the first attempt (approval expired). The rollback then completed after re-approval; counts returned to 18/7/95/7/0.
- **Demo purpose (PRD D56, 2026-11-16).** Scenario and objective are two things. The Acme requirements are the business scenario; the demo objective is breadth of bridge coverage across the M-Files platform through one approval-controlled interface. Do not narrow the demo to what the requirements text names. The statement lives in D56 and the domain map in `docs/VISION-FULL-COVERAGE.md`; point to them, do not restate them.
- **Wide scope, exact labels.** Scope is set by the demo objective, not by the requirements text; honesty is carried by the maturity label on each capability, not by cutting scope. Two different claims: "the requirements name it" (add-ins, vault applications, event handlers and property calculators are not named in `docs/ACME-REQUIREMENTS.md`) and "the demo may show it" (yes, where available, with its level).
- **Check demo data against the requirements.** A drafted security scenario used invoice (AP) groups and people who are not in Table 1. Acme is contracts: eight people, with Contract Managers and Executive Management as the derived groups.
- **A member is looked up in the vault's user list, not the server's logins.** A login that exists on the server but is not a user of `testVault` counts as missing (`E_MEMBER_NOT_FOUND`, whole plan fails; read in `bridge-plan.ps1`, not run live).
- **The "no state" value is not in the DLL.** Reflection (2026-11-16 06:57) found no entry-source constant; `IStateTransition.FromState` is a plain integer and `0` is a value the repo defines, unproven. It can be learned only from a live transition, and the baseline vault has no workflows.
- **Demo is not the production platform (PRD D59, 2026-11-16).** Two questions, two projects: the demo asks "can the bridge do it?"; a future provisioning platform asks how it is secured, governed and operated at scale. Judge a demo design on capability shown, safety of the demo environment, approval, verification and ease of demonstration. Put production-hardening concerns in the "Future provisioning-platform considerations" table in `docs/ACME-FEATURES-DESIGN.md`; raise one as a blocker only when it affects the safety of the demo environment or breaks a rule in force.
- **Do not turn an implementation guess into a constraint.** "The login apply probably has to run in the console" was a guess about mechanism, not a requirement. State the requirement (the administrator supplies the password during approved execution), list candidate mechanisms, and call something a limitation only after it is verified.
- **A stated risk, then the owner's decision.** State a demo risk once, clearly. When Harry decides, record the decision and build it; do not raise the same objection again. The demo password convention took five rounds on 2026-11-16 that one round should have settled (PRD D60).

## 12. Writing style: ASD-STE100 principles (Harry, 2026-11-16)

Harry asked for the ASD-STE100 style "when possible", to make the docs more accurate. We use the principles. We do not claim compliance with the specification: no approved-word-list check has run (not verified).

Where it applies: new and changed text in step reports, prompts, runbooks, the tracker and the demo script. Procedures and warnings come first. Do not rewrite older text only for style. Do not change quoted code, error codes or PRD decision text (the PRD changes only when Harry asks).

Rules we follow:
- One instruction in each sentence. Maximum 20 words for an instruction, 25 for a description.
- Use the active voice and the present tense. Start an instruction with a verb: "Run the gate." Not: "The gate should be run."
- Use the same word for the same thing every time. One term for each object: "vault user", "login account", "plan", "journal". Do not use synonyms to vary the text.
- Use the exact name. Write the file name, command, or error code. Do not write "it", "this" or "the above" when the noun is not in the same sentence.
- Write "must" for a requirement. Write "can" for a permission. Write "do not" for a ban. Do not write "should", "might" or "probably" in a rule. If a fact is not proven, write "Not verified".
- Put a warning before the step it protects. Say what to do, then why.
- Use a list for steps and a table for values. Do not put two actions in one table cell.
- Use short, common words. Write "use", not "utilize"; "start", not "initiate".
- Do not use idioms or jokes.

## 13. Lessons from the D58 provisioning build (2026-11-16 and 2026-11-17)

- **M-Files users: disable by default. Delete only an account the bridge created and validated (PRD D62, 2026-11-19).** The 2026-11-17 rule "never delete" (D61) is superseded. Delete the vault user first, then the login. Never delete an operator account. Live proof: step 16b, M-Files 26.10. Disable still preserves user IDs and the audit trail for any account the bridge did not create.
- **Do not trust a detached user's display name.** M-Files can retain the old login identifier there. Print a generic label and numeric user ID. Apply the same rule to evidence and group-member labels.
- **Keep failed membership intent distinct from creation ownership.** A verified absent membership can use `alreadyAbsent`. An existing membership without proven creation ownership must remain unchanged.
- **Check a record rule against rule 6 before you write it.** D60 uses the same formula for the login identifier and the temporary password. A rule "record the login identifier in PROGRESS.md" would have recorded the password. Record the vault user name, the login Full name and the plan ID. The identifier appears only in the plan output in the conversation.
- **Read the clock for every report time.** Do not estimate it. Two report headings carried an estimated time and conflicted with Copilot's headings. Use `date`.
- **Compare the gate folder yourself.** For each step, run `diff -rq` of `canonical/` and `plan-canonical/` against `wp0-run-2`. Raw files carry run timestamps and are not compared.
- **A mock proves consistency. A live pass proves reality.** Offline tests (8a) show that the bridge agrees with itself. Only the live pass (8b) shows COM behaviour, the account name rule, readback and rollback. Keep the two steps separate.
- **Keep environment governance out of the bridge.** Password policy, license type, server sharing and seat capacity belong to the administrator. The bridge submits the planned values, captures the API error text, redacts the password, and reports it. Harry decided this on 2026-11-17 (D55(g) amended).
- **Turn an unknown into a named discovery item.** "Account Name" is a spike-discovery item: the first live run captures what M-Files does. "Default language" is a stated non-goal: the bridge sets no language.
- **Do not state an unverified limit as a fact.** "A No license account cannot log in" was stated as impossible. It is Not verified. Label it.
- **A login is server-wide. A vault user is in one vault and refers to a login.** Create the login first, then create the vault user and set its `LoginName`. "Select the login" in the dialog is one property in the API, not a second call.
- **Existing logins use FirstnameLastInitial.** The D60 initials do not match them. Before a login Create, look up by identifier and by full name. A name conflict stops the plan (`E_LOGIN_NAME_CONFLICT`).

## 14. Cleanup of test classes and Metadata Card changes (2026-11-21)

Proven on `testVault`, M-Files 26.10, 2026-11-21. Use this order for any test class that has objects and a Metadata Card rule.

### 14.1 Run order

Remove owned content before owned structure. Confirm Admin online before each vault-bound command.

1. Roll back the Metadata Card change first. The rule refers to the class alias.
   `pwsh -NoProfile -File .\scripts\spikes\spike-config-mdcard-save.ps1 -Mode Rollback -JournalDir .\local\config-journal\mdcard-<timestamp>`
   Then run `-Mode Readback`. The bytes must equal `before.json`.
2. List the objects in the test classes (read-only).
   `pwsh -NoProfile -File .\scripts\spikes\spike-objects-search-destroy.ps1 -Mode Search -InteropDll .\IngestionPropertiesMfiles\Interop.MFilesAPI.dll`
3. Get Harry's approval for the object IDs. Destroy is permanent.
4. Destroy the objects. Harry types `testVault` at the prompt.
   `pwsh -NoProfile -File .\scripts\spikes\spike-objects-search-destroy.ps1 -Mode Destroy -ObjectIds 1,2,3 -InteropDll .\IngestionPropertiesMfiles\Interop.MFilesAPI.dll`
5. Run Search again. Each class must show 0 objects.
6. Approve and run the bridge rollback of each plan, in reverse creation order.
   `pwsh -NoProfile -File .\scripts\bridge-approve.ps1 -PlanId '<PLAN-ID>' -Rollback`
   `pwsh -NoProfile -File .\scripts\bridge-apply.ps1 -Rollback '<PLAN-ID>' -Apply -ApprovalFile '.\local\approvals\<PLAN-ID>.rollback.json' -Json`
7. Check deleted objects too (read-only).
   `pwsh -NoProfile -File .\scripts\spikes\probe-deleted-class-objects-readonly.ps1 -InteropDll .\IngestionPropertiesMfiles\Interop.MFilesAPI.dll`
8. Read back the class and property IDs. Each must be "not found".
9. Clear the Desktop client cache. Log out of `testVault`, clear its local cache, log in.

### 14.2 Metadata Card group header

- The group header shows on the card only when the group has a `Title` (Admin: Behavior > Groups > Title).
- Set `Title` in the change file. W4 proved this. Without `Title` the group exists but has no header.
- The Metadata Card rollback restores the full before-image. It removes the group, the rule and the header in one save.

### 14.3 Pitfalls

| # | Pitfall | Symptom | Fix |
|---|---|---|---|
| 14.3.1 | `SearchForObjectsByCondition` with a `SearchConditions` collection | "Cannot convert the True value of type bool to type bool" | That method takes one `SearchCondition`. Use `SearchForObjectsByConditions(conds, flags, sort)` |
| 14.3.2 | Condition type 3 for "equal" | Wrong search results | `MFConditionTypeEqual` is 1. Check every enum by reflection |
| 14.3.3 | `ObjIDs.Add(0, id)` | Wrong type | `Add` takes an `ObjID`. Build it with `ObjID.SetIDs(type, id)` from the search result |
| 14.3.4 | `[int[]]` parameter with `pwsh -File -ObjectIds 1,2,3` | The IDs arrive as one number, 123 | Take `[string[]]`, split on commas, parse each ID |
| 14.3.5 | Assigning parsed integers back to a typed `[string[]]` parameter | The values become strings again; hashtable lookups by integer fail | Put parsed values in a new variable |
| 14.3.6 | Bridge class rollback with objects still in the class | The server deletes the class. The objects stay, with a class ID that no longer exists | Destroy the objects before the class rollback (step 4 before step 6). A guard in the bridge is proposed, not built |
| 14.3.7 | Empty "Virtual Folder" with the class name under `By Class` | The folder stays after the class is gone | Server returns 0 folders. It is client cache. Clear the local cache; do not change the view |
| 14.3.8 | A search with no Deleted condition | Deleted objects are not returned | Add `DataStatusValueType = 5` (Deleted), Boolean 8, value true |

### 14.4 Add-in configuration (Other Applications), proven 2026-11-21

- Add-ins under Other Applications use the same route as the Metadata Card: a Domains entry (NVS type 3, `M-Files.Configuration.Domains`), then `GetDomain`, `GetConfiguration` and `SaveConfiguration` through the add-in's own extension method. Params: `["AdminConfigurationRequest", <domain id>, <operation>, <text>]`.
- `GetDomain` declares the write in `configuration.source.write`. Do not filter the declared operations on `Get*` only; that hid the write once.
- Option values are strings (`"1"`, `"2"`). Check the type, not only the value: PowerShell treats the number 2 as equal to the string "2".
- `Enabled` defaults to True in the SQL add-in. Set `"2"` (False) explicitly in a test entry.
- Workflow and state references are aliases (`WF.<Name>`, `WFS.<Workflow>.<State>`).
- The SQL add-in configuration holds `Login` and `Password` for SQL Server authentication. Use Integrated Security (`"1"`) and stop the run if a before-image holds a credential (rule 6).
- `GetStatus` shows `Error` when an entry is incomplete. It gives no reason; read the error in the Admin editor.

## 15. Lessons from 2026-11-19 to 2026-11-21 (notification action, deletion, aliases, add-in configuration)

### 15.1 Pitfalls

| # | Pitfall | Symptom | Fix |
|---|---|---|---|
| 15.1.1 | `@($null)` | Its count is 1, not 0. An absent optional field (state `actions`) looked like one item | Drop null elements, then count. Test the absent, null and empty cases |
| 15.1.2 | A COM collection returned from a function | An empty collection becomes `$null` at the call site. The apply failed with "null-valued expression" | Return it with a unary comma: `return ,$collection`. `Write-Output -NoEnumerate` is not enough in PowerShell 7 (it wraps the result in a list) |
| 15.1.3 | Reflection of a derived COM interface | `StateConditions.PropertyConditionsDefinition` looked absent. It is declared on the base interface `IStateConditions` | Reflect the base interfaces too before you write "absent" |
| 15.1.4 | Placing the notification on the wrong object | A state send-notification action lives on the state (State properties > Actions), not on a transition | Use the legacy `IStateAdmin.ActionSendNotification` members and read back from the state |
| 15.1.5 | A dry run used to prove delivery | A dry run writes nothing. M-Files sends a message only after a real object enters the state | Prove configuration by readback. Prove delivery with a real test object and a mailbox (Step 15b, not run) |
| 15.1.6 | Shell variable `$PlanId` from another window | The command stopped: PlanId was missing | Use the literal plan ID in each command |
| 15.1.7 | A typed confirmation with a typo (`yestVault`) | The command refused and wrote nothing | Correct and run again. This is the guard working |
| 15.1.8 | `git commit` from the Claude workspace on a mounted folder | No git identity, slow commands, leftover `index.lock` | Harry commits in his own repo. Move a stale lock to a new name under `.git`, never delete |
| 15.1.9 | Metadata version | The number rose by 1 to 3 with no journal (Admin actions, card saves) | Compare counts and content. Do not use the version as a signal |

### 15.2 Rules that held

- **Fix the cause once.** Three of four live failures on 2026-11-19 had one cause (15.1.1 and 15.1.2). After the second, scan the code for the pattern before the next live run.
- **One approval, one use.** A replayed approval gives `E_NOT_APPROVED`. A stale plan gives `E_PLAN_STALE`. Plan again.
- **Roll back every failed or test plan** before the next run. Check the counts against the start state, not against the metadata version.
- **Aliases.** A workflow alias is `WF.<Workflow>`. A state alias is `WFS.<Workflow>.<State>`. Add-ins bind by alias (section 14.4). Transitions have no alias.
- **Pasted comments from other AI tools are suggestions.** Harry decides levels and scope. Check each claim against the repo before you act.
- **Read the clock.** Use `date` for report times. The host clock is UTC; Harry's time is UTC-05:00.
