# Encoding check: M-Files PowerShell scripts made ASCII-only

- **Date:** 2026-11-10
- **Branch:** `main`. All changes are left uncommitted.
- **Vault:** not touched. No script was executed. Every check below is parse-only (`Parser::ParseFile`) or byte-level.

## 1. Summary

**Confirmed:**
- All 9 `.ps1` files under `scripts/` are now pure ASCII with no BOM. Non-ASCII characters were replaced only in comments and strings, and the line endings are unchanged.
- Before this change, 3 of them failed to parse under Windows PowerShell 5.1: `create-workflow-from-spec.ps1` (17 errors), `test-acme-solution.ps1` (11) and `build-acme-solution.ps1` (1). Now all 10 files, including the new checker, parse with 0 errors under both 5.1.26100 and 7.5.0.
- The AST node-type sequence is identical before and after for every file. The only non-comment tokens that changed are 8 expandable strings, where an em dash became `-`.
- `scripts/check-ascii.ps1` prints `OK` / exits 0 on the repo under both hosts, and flags a planted em dash (exit 1) under both hosts.
- `.githooks/pre-commit` was created and run directly (OK). It is **not installed**.

## 2. Inventory (before)

**Scope.** In scope: every `.ps1` under `scripts/`. One other set of `.ps1` files exists in the repo: 4 files under `backups/beta_II_complete/scripts/`. All 4 are already ASCII, so they were **not changed**, and `check-ascii.ps1` does not scan them, per the prompt's scope.

**BOM and encoding.** All files had **no BOM** and were valid UTF-8 before the change.

**Mapping.** Characters with no mapping in the prompt were replaced as Harry chose (via AskUserQuestion):
- `section sign` became `section `
- accented letters were stripped
- the emoji line was described in words

| File | Lines with bytes > 0x7F (line: character) | Characters | Line endings |
|---|---|---|---|
| `scripts/_mfiles-common.ps1` | 11: o-circumflex, e-acute x2 ("Controle"/"Credit"/"Decoupe" with accents) | U+00F4, U+00E9 | LF |
| `scripts/build-acme-solution.ps1` | 7, 51, 57, 191, 276, 277, 282, 350, 357: em dash; 8: section sign | U+2014 x9, U+00A7 x1 | LF |
| `scripts/create-workflow-from-spec.ps1` | 2, 25, 57, 59, 134, 143, 145, 171, 194: em dash; 6, 176: section sign; 29, 118: both | U+2014 x11, U+00A7 x4 | LF |
| `scripts/list-vaults.ps1` | none | none | LF |
| `scripts/pull-from-vault.ps1` | 247: section sign | U+00A7 | CRLF |
| `scripts/push-to-vault.ps1` | 34: inbox-tray emoji U+1F4E5 plus its mojibake (U+00F0 U+0178 U+201C U+00A5); 35: o-circumflex, e-acute | 7 chars | LF |
| `scripts/test-acme-solution.ps1` | 20, 110, 243: em dash; 45: section sign | U+2014 x3, U+00A7 x1 | LF |
| `scripts/test-connection.ps1` | none | none | CRLF |
| `scripts/verify-vault.ps1` | none | none | CRLF |
| `backups/beta_II_complete/scripts/*.ps1` (4 files) | none | none | CRLF |

(The inventory names characters in words, because this report is kept ASCII too, apart from the verbatim diff in section 3.)

## 3. Changes

**Confirmed** for every file:
- **BOM after:** none.
- **Bytes > 0x7F after:** 0.
- **Line endings:** unchanged. LF files stayed LF, and the CRLF files (pull-from-vault, test-connection, verify-vault) stayed CRLF. Final newline unchanged.

Headers were placed as follows:
- inside the existing `<# ... #>` block, for build-acme, create-workflow and test-acme
- on the line after the `param(...)` block, for list-vaults, pull, push, test-connection and verify
- at the top of the file, for `_mfiles-common.ps1`, which has neither

No file has a `#requires` line.

| File | Character replacements | Header added | Lines changed |
|---|---|---|---|
| `_mfiles-common.ps1` | 1 line | top of file (3 lines) | +3, ~1 |
| `build-acme-solution.ps1` | 10 lines | inside `<# #>` (3 lines) | +3, ~10 |
| `create-workflow-from-spec.ps1` | 13 lines | inside `<# #>` (3 lines) | +3, ~13 |
| `list-vaults.ps1` | none | after `param` (2 lines) | +2 |
| `pull-from-vault.ps1` | 1 line | after `param` (2 lines) | +2, ~1 |
| `push-to-vault.ps1` | 2 lines (now 3) | after `param` (2 lines) | +3, ~2 |
| `test-acme-solution.ps1` | 4 lines | inside `<# #>` (3 lines) | +3, ~4 |
| `test-connection.ps1` | none | after `param` (2 lines) | +2 |
| `verify-vault.ps1` | none | after `param` (2 lines) | +2 |

`pull-from-vault.ps1` already had uncommitted changes from earlier work (per the session-start git status), and `git diff` on it shows those too. Three files (build-acme, create-workflow, test-acme) are untracked. So the diff below is against byte-exact copies taken **immediately before** this task.

Full diff, before and after (verbatim; the `-` lines show the original non-ASCII characters):

```diff
--- before/_mfiles-common.ps1
+++ after/_mfiles-common.ps1
@@ -1,3 +1,6 @@
+# encoding: ASCII only (no BOM). Keep this file ASCII so it parses under
+# Windows PowerShell 5.1 and PowerShell 7+.
+#
 # Required first line for every PowerShell script that talks to M-Files COM and
 # writes text back via Write-Output/stdout (workflow/state/property/user names,
 # vault names, VBScript action text, etc. can all be real, non-ASCII vendor
@@ -8,7 +11,7 @@
 # Writing an unmappable character through it does not error -- it silently
 # substitutes a WRONG byte. Confirmed live, twice: a real vendor "->" (U+2192) in
 # a VBScript comment became an invalid raw 0x1A control byte (which downstream
-# JSON.parse correctly rejected); "Contrôle"/"Crédit"/"Découpe" in real Conformity
+# JSON.parse correctly rejected); "Controle"/"Credit"/"Decoupe" in real Conformity
 # state/transition names became "Contr?le"/"Cr?dit" (mojibake, silently wrong,
 # no error at all). The underlying M-Files data was never corrupt in either case
 # -- this is purely a console output-encoding bug, and it reproduces on ANY
--- before/build-acme-solution.ps1
+++ after/build-acme-solution.ps1
@@ -1,11 +1,14 @@
 <#
+encoding: ASCII only (no BOM). Keep this file ASCII so it parses under
+Windows PowerShell 5.1 and PowerShell 7+.
+
 Builds the Acme contract-management solution (requirements: uix/workflow-canvas/specs/acme-*.json
 and the spec the operator supplied) into a vault, on top of the two workflows that
 create-workflow-from-spec.ps1 already created ("Acme - Service Agreement", "Acme - NDA").
 
 Idempotent: everything is looked up by name first and only created when missing, so a re-run
-after a failure picks up where it stopped. DRY-RUN BY DEFAULT — without -Apply it only reports
-what exists and what would be created. Every write goes into an audit file (CLAUDE.md §4.5).
+after a failure picks up where it stopped. DRY-RUN BY DEFAULT - without -Apply it only reports
+what exists and what would be created. Every write goes into an audit file (CLAUDE.md section 4.5).
 
 Server login accounts are NOT created or changed: the eight Acme logins already exist on the
 server and are only mapped into the vault.
@@ -48,13 +51,13 @@
     $srvApp = New-Object -ComObject MFilesAPI.MFilesServerApplication
     $srvApp.Connect(1, $null, $null, $null, 'ncacn_ip_tcp', $ServerAddress, $Port, '', $true) | Out-Null
     $vault = $srvApp.LogInAsUserToVault($VaultGuid, $null, 1, $null, $null, $null)
-    Say "Vault $VaultGuid — $(if ($Apply) {'APPLY'} else {'DRY RUN'})"
+    Say "Vault $VaultGuid - $(if ($Apply) {'APPLY'} else {'DRY RUN'})"
 
     # ---- helpers ---------------------------------------------------------------------------
     function New-UserOrGroupEx { param([int]$id, [bool]$group)
         $u = New-Object -ComObject MFilesAPI.UserOrUserGroupIDEx
         if ($group) { $u.SetUserGroup($id) } else { $u.SetUserAccount($id) }; $u }
-    # "The user(s) in property X" — or, with two IDs, "the user in property Y of the object in property X".
+    # "The user(s) in property X" - or, with two IDs, "the user in property Y of the object in property X".
     function New-PropertyPath { param([int[]]$propertyIds)
         $ip = New-Object -ComObject MFilesAPI.IndirectPropertyID
         foreach ($propId in $propertyIds) { $l = New-Object -ComObject MFilesAPI.IndirectPropertyIDLevel; $l.LevelType = 0; $l.ID = $propId; $null = $ip.Add(-1, $l) }
@@ -188,7 +191,7 @@
             # Placeholder formulas go in CVSExpression; ANVCode is the automatic-numbering script slot.
             if ($autoType -eq 1) { $pda.AutomaticValue.CVSExpression = $autoCode }
         }
-        # ResetLastUsedValue must be null — an empty TypedValue is rejected.
+        # ResetLastUsedValue must be null - an empty TypedValue is rejected.
         $id = $vault.PropertyDefOperations.AddPropertyDefAdmin($pda, $null).PropertyDef.ID
         $pdId[$name] = $id; $id }
     $T = @{ Text=1; Integer=2; Float=3; Date=5; Lookup=9; MultiLookup=10; MultiText=13 }
@@ -273,13 +276,13 @@
     # Review tasks must be approval-type assignments: spec 1.3.5 lets any reviewer REJECT, and only
     # approval assignments can be rejected (built-in "Assignment" -100 is a plain task). All
     # reviewers must approve before the agreement moves on, so AnyAssigneeApproves is off.
-    # The API can't create assignment classes on 26.10 (every variant — fresh, cloned from the
-    # built-in "Assignment", task or approval type — fails in the server's property-definition
+    # The API can't create assignment classes on 26.10 (every variant - fresh, cloned from the
+    # built-in "Assignment", task or approval type - fails in the server's property-definition
     # layer with "parameter is incorrect"). So: create an approval class named "Contract Review"
     # once in M-Files Admin, and this build wires it in on the next run; until then reviews use
     # the built-in task class, which can be completed but not rejected.
     $clsReview = if ($classId.ContainsKey('10|Contract Review')) { $classId['10|Contract Review'] } else {
-        Say "NOTE: no 'Contract Review' approval class yet — reviews use the built-in task class (no reject). Create it in M-Files Admin and re-run."
+        Say "NOTE: no 'Contract Review' approval class yet - reviews use the built-in task class (no reject). Create it in M-Files Admin and re-run."
         -100 }
     # ---- 6. Named ACL for contracts (spec 1.3.3) -------------------------------------------
     $aclNames = @{}; foreach ($a in $vault.NamedACLOperations.GetNamedACLs()) { $aclNames[$a.Name] = $a.ID }
@@ -347,14 +350,14 @@
     if ($wf.Description -ne $marker) {
         Plan "Service Agreement workflow behaviour (assignments, notifications, PDF, permissions)"
         $s = Set-StateBehaviour $wf
-        # In Review: one separate review task per Reviewer — what the two automatic exits wait on.
+        # In Review: one separate review task per Reviewer - what the two automatic exits wait on.
         $r = $s['In Review']
         $r.ActionCreateSeparateAssignment = $true
         $r.ActionCreateSeparateAssignmentDefinition = New-Assignment 'Review Service Agreement' 'Review the Service Agreement. Approve, or reject to send it back to Draft.' @($pReviewers)
         $r.ActionCreateSeparateAssignmentDefinition.Class = $clsReview
         & $notify $s['Awaiting Executive Signature'] 'Service Agreement to sign' 'A Service Agreement over 50,000 EUR is waiting for your internal signature.' @($pSigner)
         & $notify $s['Awaiting Manager Signature'] 'Service Agreement to sign' 'A Service Agreement is waiting for your internal signature.' @($pSigner)
-        # Default contract permissions and required fields (spec 1.3.3, Table 2) — see Ensure-Class for why
+        # Default contract permissions and required fields (spec 1.3.3, Table 2) - see Ensure-Class for why
         # these live in the workflow rather than on the class.
         Set-Permissions $s['Draft'] (& $contractAcl)
         Set-Required $s['In Review'] @(@($pCustomer,$T.Lookup), @($pSubject,$T.Text), @($pOwner,$T.Lookup), @($pReviewers,$T.MultiLookup),
--- before/create-workflow-from-spec.ps1
+++ after/create-workflow-from-spec.ps1
@@ -1,9 +1,12 @@
 <#
-Creates an M-Files workflow (states, transitions, diagram positions) from a canvas spec —
+encoding: ASCII only (no BOM). Keep this file ASCII so it parses under
+Windows PowerShell 5.1 and PowerShell 7+.
+
+Creates an M-Files workflow (states, transitions, diagram positions) from a canvas spec -
 the same JSON contract uix/workflow-canvas draws (see its README).
 
 DRY-RUN BY DEFAULT. Without -Apply it connects, checks the target, prints the plan, and
-writes nothing (CLAUDE.md §4.5 plan/apply, MfilesProperties.md Decision 8 dry-run-first).
+writes nothing (CLAUDE.md section 4.5 plan/apply, MfilesProperties.md Decision 8 dry-run-first).
 
   # 1. Review the plan
   .\create-workflow-from-spec.ps1 -SpecPath ..\uix\workflow-canvas\sample-workflow.json -VaultGuid '{...}'
@@ -22,11 +25,11 @@
   on -Apply (dry-run reports them). -RollbackPropertyId removes one again (name must match).
 
 Known limits, deliberately not papered over:
-- No initial state is flagged. MFStateFlags has only None/TechnicalState — setting 1 (as
+- No initial state is flagged. MFStateFlags has only None/TechnicalState - setting 1 (as
   push-to-vault.ps1 does) marks a technical state, not an initial one.
 - Diagram positions go into IWorkflowAdmin.LayoutData (stateLayout only; transition paths
   are left for M-Files Admin to route). The format is reverse-engineered from real vaults
-  (discovering.md §9), never written before this script — -SkipLayout leaves it out.
+  (discovering.md section 9), never written before this script - -SkipLayout leaves it out.
 #>
 param(
     [Parameter(Mandatory=$true)] [string]$SpecPath,
@@ -54,9 +57,9 @@
 $ConditionTypes = @{ '=' = 1; '!=' = 2; '>' = 3; '<' = 4; '>=' = 5; '<=' = 6 }   # MFConditionType
 $DataTypes = @{ 'floating' = 3; 'integer' = 2; 'text' = 1; 'date' = 5 }            # MFDataType
 # Non-criteria automatic triggers (MFAutoStateTransitionMode). These only fire once the
-# state's own assignment action exists — the script records that in the state description.
+# state's own assignment action exists - the script records that in the state description.
 # The older per-count modes (2 "one", 3 "all") are rejected on 26.10 with "Invalid advise flags";
-# mode 6 is the current "assignment completed" trigger — the assignment action itself decides
+# mode 6 is the current "assignment completed" trigger - the assignment action itself decides
 # whether all assignees or any one of them must complete.
 $Triggers = @{ 'allAssignmentsCompleted' = 6; 'assignmentRejected' = 7 }
 
@@ -115,7 +118,7 @@
 
     $existing = @($vault.WorkflowOperations.GetWorkflowsAdmin()) | Where-Object { $_.Workflow.Name -ieq $spec.name }
 
-    # Resolve condition properties by name (never by hard-coded ID — CLAUDE.md §4.1).
+    # Resolve condition properties by name (never by hard-coded ID - CLAUDE.md section 4.1).
     $propIdByName = @{}
     foreach ($pd in $vault.PropertyDefOperations.GetPropertyDefs()) { $propIdByName[$pd.Name] = $pd.ID }
     $specProps = @(Opt $spec 'properties') | Where-Object { $_ }
@@ -131,7 +134,7 @@
     if ($RollbackPropertyId -gt 0) {
         $pdName = $vault.PropertyDefOperations.GetPropertyDef($RollbackPropertyId).Name
         if (-not ($specProps | Where-Object { $_.name -ceq $pdName })) {
-            throw "Property $RollbackPropertyId is '$pdName', not one this spec declares — refusing to delete"
+            throw "Property $RollbackPropertyId is '$pdName', not one this spec declares - refusing to delete"
         }
         if (-not $Apply) { Say "DRY RUN: would delete property $RollbackPropertyId '$pdName'. Re-run with -Apply."; return }
         $vault.PropertyDefOperations.RemovePropertyDefAdmin($RollbackPropertyId, $false, 0, $false, $true)
@@ -140,9 +143,9 @@
     }
     if ($RollbackWorkflowId -gt 0) {
         $victim = $vault.WorkflowOperations.GetWorkflowAdmin($RollbackWorkflowId)
-        # Only ever delete the workflow this spec created — a mistyped ID must not take out a real one.
+        # Only ever delete the workflow this spec created - a mistyped ID must not take out a real one.
         if ($victim.Workflow.Name -cne $spec.name) {
-            throw "Workflow $RollbackWorkflowId is '$($victim.Workflow.Name)', not '$($spec.name)' — refusing to delete"
+            throw "Workflow $RollbackWorkflowId is '$($victim.Workflow.Name)', not '$($spec.name)' - refusing to delete"
         }
         if (-not $Apply) { Say "DRY RUN: would delete workflow $RollbackWorkflowId '$($spec.name)'. Re-run with -Apply."; return }
         $vault.WorkflowOperations.RemoveWorkflowAdmin($RollbackWorkflowId)
@@ -168,12 +171,12 @@
         if (Opt $t 'description') { Say "               $($t.description)" }
     }
     Say ("  layout     " + $(if ($SkipLayout) { 'skipped (-SkipLayout)' } else { 'write state positions to LayoutData' }))
-    if ($existing) { throw "A workflow named '$($spec.name)' already exists (ID $($existing[0].Workflow.ID)) — nothing written" }
+    if ($existing) { throw "A workflow named '$($spec.name)' already exists (ID $($existing[0].Workflow.ID)) - nothing written" }
 
     if (-not $Apply) { Say 'DRY RUN: nothing was written. Re-run with -Apply to create it.'; return }
 
     # ---- Apply ---------------------------------------------------------------------------
-    # The vault keeps no event-log trail of admin writes, so this run's record lives here (§4.5).
+    # The vault keeps no event-log trail of admin writes, so this run's record lives here (section 4.5).
     $auditDir = Join-Path $PSScriptRoot "..\rollback\$(Get-Date -Format 'yyyy-MM-dd_HHmmss')_create-workflow"
     New-Item -ItemType Directory -Force $auditDir | Out-Null
     Copy-Item $SpecPath (Join-Path $auditDir 'spec.json')
@@ -191,7 +194,7 @@
             $newId = $vault.PropertyDefOperations.AddPropertyDefAdmin($pda, $null).PropertyDef.ID
             $propIdByName[$p.name] = $newId
             $audit.steps += "created property $newId '$($p.name)'"; & $saveAudit
-            Say "Created property '$($p.name)' (ID $newId) — rollback: -RollbackPropertyId $newId -Apply"
+            Say "Created property '$($p.name)' (ID $newId) - rollback: -RollbackPropertyId $newId -Apply"
         }
 
         # Shell first, then states, then transitions: transitions need the state IDs the vault
--- before/list-vaults.ps1
+++ after/list-vaults.ps1
@@ -2,6 +2,8 @@
     [string]$ServerAddress = 'localhost',
     [int]   $Port          = 2266
 )
+# encoding: ASCII only (no BOM). Keep this file ASCII so it parses under
+# Windows PowerShell 5.1 and PowerShell 7+.
 $ErrorActionPreference = 'Stop'
 . "$PSScriptRoot\_mfiles-common.ps1"
 $srvApp = $null
--- before/pull-from-vault.ps1
+++ after/pull-from-vault.ps1
@@ -8,6 +8,8 @@
     [switch]$ListOnly,
     [string]$WorkflowIds   = ''
 )
+# encoding: ASCII only (no BOM). Keep this file ASCII so it parses under
+# Windows PowerShell 5.1 and PowerShell 7+.
 Set-StrictMode -Version Latest
 $ErrorActionPreference = 'Stop'
 . "$PSScriptRoot\_mfiles-common.ps1"
@@ -244,7 +246,7 @@
                 # after(Nd)/script(Name) where the real data is unambiguous,
                 # else auto(4)/auto(5) -- the grammar's own already-decided
                 # "confirmed automatic, specific criteria not decoded"
-                # fallback (mirrors EdgeResolver.cs's §3.5 Decision 6) for a
+                # fallback (mirrors EdgeResolver.cs's section 3.5 Decision 6) for a
                 # real property-criteria guard, whose actual condition text
                 # is an opaque M-Files search-condition export, not
                 # something this script fabricates a Property=Value out of.
--- before/push-to-vault.ps1
+++ after/push-to-vault.ps1
@@ -8,6 +8,8 @@
     [string]$Password      = '',
     [int]   $LicenseType   = 0
 )
+# encoding: ASCII only (no BOM). Keep this file ASCII so it parses under
+# Windows PowerShell 5.1 and PowerShell 7+.
 Set-StrictMode -Version Latest
 $ErrorActionPreference = 'Stop'
 . "$PSScriptRoot\_mfiles-common.ps1"
@@ -31,8 +33,9 @@
     # which misreads a UTF-8-without-BOM file (exactly what Node's
     # fs.writeFile(..., 'utf8') produces) as if each byte were a separate
     # single-byte character. Confirmed root cause of two real symptoms: a real
-    # "📥" (imported-workflow icon) name corrupting to "ðŸ“¥ ..." on write,
-    # and real French state names ("Contrôle", "Crédit") corrupting the same way.
+    # inbox-tray emoji (U+1F4E5, imported-workflow icon) name corrupting to mojibake
+    # (its UTF-8 bytes read as Windows-1252) on write,
+    # and real French state names ("Controle", "Credit") corrupting the same way.
     # This is a read-side bug distinct from the OutputEncoding (write-side) fix
     # already in _mfiles-common.ps1 -- fixing one does not fix the other.
     $json = Get-Content $JsonPath -Raw -Encoding UTF8 | ConvertFrom-Json
--- before/test-acme-solution.ps1
+++ after/test-acme-solution.ps1
@@ -1,4 +1,7 @@
 <#
+encoding: ASCII only (no BOM). Keep this file ASCII so it parses under
+Windows PowerShell 5.1 and PowerShell 7+.
+
 End-to-end test of the Acme contract-management solution built by build-acme-solution.ps1.
 Logs in as the spec's users (password = [REDACTED] spec 1.2) and checks each rule from the
 requirements with a PASS/FAIL line. Creates real test contracts in the vault; they are kept
@@ -17,7 +20,7 @@
 $results = [System.Collections.Generic.List[object]]::new()
 function Check { param([string]$name, [bool]$ok, [string]$detail = '')
     $results.Add([pscustomobject]@{ Result = $(if ($ok) {'PASS'} else {'FAIL'}); Check = $name; Detail = $detail })
-    Write-Host ("[{0}] {1}{2}" -f $(if ($ok) {'PASS'} else {'FAIL'}), $name, $(if ($detail) {" — $detail"} else {''})) }
+    Write-Host ("[{0}] {1}{2}" -f $(if ($ok) {'PASS'} else {'FAIL'}), $name, $(if ($detail) {" - $detail"} else {''})) }
 function FirstLine { param($err) ($err.Exception.Message -split "`n")[0] }
 
 $sessions = @{}
@@ -42,7 +45,7 @@
     $admin.Connect(1, $null, $null, $null, 'ncacn_ip_tcp', $ServerAddress, $Port, '', $true) | Out-Null
     $av = $admin.LogInAsUserToVault($VaultGuid, $null, 1, $null, $null, $null)
 
-    # ---- Resolve everything by name (never hard-coded IDs, CLAUDE.md §4.1) ----------------
+    # ---- Resolve everything by name (never hard-coded IDs, CLAUDE.md section 4.1) ----------------
     $pd = @{}; foreach ($p in $av.PropertyDefOperations.GetPropertyDefs()) { $pd[$p.Name] = $p.ID }
     $cls = @{}; foreach ($c in $av.ClassOperations.GetAllObjectClasses()) { $cls[$c.Name] = $c }
     $ot = @{}; foreach ($o in $av.ObjectTypeOperations.GetObjectTypes()) { $ot[$o.NameSingular] = $o.ID }
@@ -107,7 +110,7 @@
         $p = $ov.Properties.IndexOf(79); if ($p -lt 1) { return @() }
         @($ov.Properties.Item($p).TypedValue.GetValueAsLookups() | ForEach-Object { $_.Item }) }
     # The M-Files API's own assignment calls (what the UI's "Mark complete" / "Mark Approved/Rejected"
-    # do) — usable by an assignee without edit rights. Approval classes approve/reject; task classes complete.
+    # do) - usable by an assignee without edit rights. Approval classes approve/reject; task classes complete.
     function Resolve-Assignment { param($v, [int]$assignmentId, [bool]$approve)
         $oid = New-Object -ComObject MFilesAPI.ObjID; $oid.SetIDs(10, $assignmentId)
         $ver = $v.ObjectOperations.GetLatestObjVer($oid, $false, $true)
@@ -240,5 +243,5 @@
     foreach ($s in $sessions.Values) { try { $s.Vault.LogOutSilent(); $s.Server.Disconnect() } catch {} }
     $pass = @($results | Where-Object Result -eq 'PASS').Count
     Write-Host "`n==== $pass / $($results.Count) checks passed ===="
-    $results | Where-Object Result -eq 'FAIL' | ForEach-Object { Write-Host "  FAIL: $($_.Check) — $($_.Detail)" }
+    $results | Where-Object Result -eq 'FAIL' | ForEach-Object { Write-Host "  FAIL: $($_.Check) - $($_.Detail)" }
 }
--- before/test-connection.ps1
+++ after/test-connection.ps1
@@ -6,6 +6,8 @@
     [string]$Username      = '',
     [string]$Password      = ''
 )
+# encoding: ASCII only (no BOM). Keep this file ASCII so it parses under
+# Windows PowerShell 5.1 and PowerShell 7+.
 $ErrorActionPreference = 'Stop'
 . "$PSScriptRoot\_mfiles-common.ps1"
 try {
--- before/verify-vault.ps1
+++ after/verify-vault.ps1
@@ -3,6 +3,8 @@
     [string]$ServerAddress = 'localhost',
     [int]   $Port          = 2266
 )
+# encoding: ASCII only (no BOM). Keep this file ASCII so it parses under
+# Windows PowerShell 5.1 and PowerShell 7+.
 $ErrorActionPreference = 'Stop'
 . "$PSScriptRoot\_mfiles-common.ps1"
 try {
```

## 4. Check script

**Path:** `scripts/check-ascii.ps1`. It is pure ASCII (0 bytes > 0x7F), has no BOM, and has 0 parse errors under both hosts.

**What it does:**
- It reads raw bytes, so its result doesn't depend on the host's encoding.
- It scans `scripts/**/*.ps1` and skips any path containing a `rollback/` folder.
- For each byte above 0x7F it prints `path:line: byte 0xNN`, then exits 1. Otherwise it prints `OK` and exits 0.

| Run | 5.1 (5.1.26100.6584) | 7 (7.5.0) | Label |
|---|---|---|---|
| Repo `scripts/` | `OK`, exit 0 | `OK`, exit 0 | Confirmed |
| Failure test: scratchpad copy containing `bad.ps1` (em dash on line 2) and `rollback/skipped.ps1` (em dash) | 3 lines, `bad.ps1:2: byte 0xE2` / `0x80` / `0x94`, exit 1; `skipped.ps1` not reported | identical output, exit 1 | Confirmed |

The failure test ran entirely in the session scratchpad. No repo file was given a non-ASCII byte.

## 5. Pre-commit hook

**Path:** `.githooks/pre-commit` (ASCII, POSIX `sh`). It runs:

```
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$repo_root/scripts/check-ascii.ps1"
```

It passes the check's exit code through, so a non-ASCII byte blocks the commit.

**Status:**
- **Confirmed:** not installed. `core.hooksPath` is unset, and `.git/hooks` holds only the sample hooks.
- **Confirmed:** running the file directly (`sh .githooks/pre-commit`) printed `OK` and exited 0.
- The file is not committed.

**Activation command for Harry** (one line, run once per clone):

```
git config core.hooksPath .githooks
```

## 6. Parse results

These used `[System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$errors)`, which is parse-only and executes nothing.

| File | 5.1 errors before | 5.1 errors after | 7 errors after | Label |
|---|---|---|---|---|
| `_mfiles-common.ps1` | 0 | 0 | 0 | Confirmed |
| `build-acme-solution.ps1` | **1** ("Missing argument in parameter list.") | 0 | 0 | Confirmed |
| `check-ascii.ps1` (new) | n/a | 0 | 0 | Confirmed |
| `create-workflow-from-spec.ps1` | **17** ("Unexpected token 'refusing'...") | 0 | 0 | Confirmed |
| `list-vaults.ps1` | 0 | 0 | 0 | Confirmed |
| `pull-from-vault.ps1` | 0 | 0 | 0 | Confirmed |
| `push-to-vault.ps1` | 0 | 0 | 0 | Confirmed |
| `test-acme-solution.ps1` | **11** ("Variable reference is not valid...") | 0 | 0 | Confirmed |
| `test-connection.ps1` | 0 | 0 | 0 | Confirmed |
| `verify-vault.ps1` | 0 | 0 | 0 | Confirmed |

Under 7, every original also parsed with 0 errors. `_mfiles-common.ps1` and `push-to-vault.ps1` parsed under 5.1 even before the change, because their non-ASCII bytes sat only in comments, where Windows-1252 misreading produces wrong text but no syntax error.

## 7. AST comparison

**Method:** both versions were parsed under PowerShell 7, since all the originals parse there. Two checks were made:
- **(a)** The sequence of AST node type names (`Ast.FindAll`) must be identical. Comments are not AST nodes.
- **(b)** Every non-comment, non-newline token, by kind and text, is compared one by one.

| File | (a) AST node types | (b) Non-comment tokens | Total tokens | Comment tokens | Label |
|---|---|---|---|---|---|
| `_mfiles-common.ps1` | identical | identical | 51 -> 57 | 19 -> 22 (+3 header) | Confirmed |
| `build-acme-solution.ps1` | identical | 2 string tokens differ (below) | 5191 -> 5191 | 76 -> 76 | Confirmed |
| `create-workflow-from-spec.ps1` | identical | 4 string tokens differ (below) | 2453 -> 2453 | 26 -> 26 | Confirmed |
| `list-vaults.ps1` | identical | identical | 245 -> 249 | 12 -> 14 (+2 header) | Confirmed |
| `pull-from-vault.ps1` | identical | identical | 1583 -> 1587 | 103 -> 105 (+2 header) | Confirmed |
| `push-to-vault.ps1` | identical | identical | 1182 -> 1188 | 13 -> 16 (+2 header, +1 from rewrapping the emoji comment) | Confirmed |
| `test-acme-solution.ps1` | identical | 2 string tokens differ (below) | 3519 -> 3519 | 22 -> 22 | Confirmed |
| `test-connection.ps1` | identical | identical | 173 -> 177 | 0 -> 2 (+2 header) | Confirmed |
| `verify-vault.ps1` | identical | identical | 181 -> 185 | 1 -> 3 (+2 header) | Confirmed |

For the three files with a `<# #>` header, the token count is unchanged because the header went inside an existing block comment token.

**Every differing non-comment token.** All are `StringExpandable`, and each was checked programmatically: `original.Replace(em dash, '-') == new` is True for all 8, and no token kind changed.

| File | Line (after) | New text |
|---|---|---|
| build-acme-solution.ps1 | 54 | `"Vault $VaultGuid - $(if ($Apply) {'APPLY'} else {'DRY RUN'})"` |
| build-acme-solution.ps1 | 285 | `"NOTE: no 'Contract Review' approval class yet - reviews use the built-in task class (no reject). ..."` |
| create-workflow-from-spec.ps1 | 137 | `"Property $RollbackPropertyId is '$pdName', not one this spec declares - refusing to delete"` |
| create-workflow-from-spec.ps1 | 148 | `"Workflow $RollbackWorkflowId is '...', not '...' - refusing to delete"` |
| create-workflow-from-spec.ps1 | 174 | `"A workflow named '...' already exists (ID ...) - nothing written"` |
| create-workflow-from-spec.ps1 | 197 | `"Created property '...' (ID $newId) - rollback: -RollbackPropertyId $newId -Apply"` |
| test-acme-solution.ps1 | 23 | `" - $detail"` |
| test-acme-solution.ps1 | 246 | `"  FAIL: $($_.Check) - $($_.Detail)"` |

These 8 strings are output or error text only. Nothing compares against them, so the visible change is that messages print `-` where they printed an em dash. **Confirmed** from the token check: this is the only behaviour difference.

## 8. Not verified

- **Runtime behaviour.** No script was executed, against M-Files or otherwise. The vault was not touched. Equivalence rests on the parse and token comparison in section 7, not on a run.
- **Whether anything downstream (logs, the UI, tests) matched the em dash in those 8 output strings.** No repo search was made for consumers of that exact text.
- **The hook firing on a real `git commit`.** It is not installed. It was run directly only.
- **The `backups/` scripts.** They are already ASCII, unchanged, and not covered by the checker.
- **The paused property-first rollback test.** It remains stopped (see `rollback/bridge-test-2026-11-10_083603/property-first-test-report.md`). This task did not resume it.

## 9. Questions for Harry

1. Should `check-ascii.ps1` also cover `backups/**/*.ps1`? It doesn't today, matching the prompt's scope.
2. Do you want the hook activated (`git config core.hooksPath .githooks`)? It is not installed.
3. With `create-workflow-from-spec.ps1` now parsing under 5.1, should the paused property-first rollback test be resumed? Its step 2 dry run would be re-run first.
