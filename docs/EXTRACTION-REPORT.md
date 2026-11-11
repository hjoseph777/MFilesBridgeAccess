# Extraction report: M-Files workflow bridge into MFilesBridgeAccess

- **Date:** 2026-11-10
- **Source:** `C:\Users\Owner\Xerox\ProvisioningAI` (HEAD `57f9aad` plus its uncommitted working tree)
- **Target:** `C:\Users\Owner\Xerox\MFilesBridgeAccess`, a sibling folder (the parent was confirmed as `C:\Users\Owner\Xerox`)
- **Vault access:** one dry-run attempt against `test`, which stopped at spec validation before connecting, and one invalid-spec run that also stopped before connecting. **No connection was made, and no `-Apply` or rollback was run.**

## 1. Summary

**Confirmed:**
- `MFilesBridgeAccess` holds byte-identical copies of the 4 scripts, the hook and `uix/workflow-canvas/` (15 files), plus an empty `rollback/`, `docs/ARCHITECTURE.md` and `README.md`. No path or logic change was needed.
- All 4 `.ps1` files are ASCII and parse with 0 errors under 5.1 and 7, and `check-ascii.ps1` prints `OK` / exits 0 under both.
- Git is initialized, `core.hooksPath=.githooks` is set locally, the hook prints `OK` from the new root, and nothing is committed.
- `ProvisioningAI` is unchanged.

**Contradicted:** the sample-spec dry run does **not** print a connection line or a plan. Validation runs before connecting, so the script exits 1 with `Invalid spec` immediately.

**Finding (pre-existing, not fixed):** a spec with no `name` fails through StrictMode, not through the validator's `missing workflow name` message.

## 2. Dependency inventory

Line numbers are from the copied files, which are identical to the source.

| Script | Line | Reference | Kind | In copy list? |
|---|---|---|---|---|
| create-workflow-from-spec.ps1 | 46 | `. "$PSScriptRoot\_mfiles-common.ps1"` | dot-source (runtime) | yes |
| create-workflow-from-spec.ps1 | 103, 105 | `$SpecPath` (Test-Path, Get-Content) | read (runtime, caller-supplied) | yes (`uix/workflow-canvas/`) |
| create-workflow-from-spec.ps1 | 180-182 | `Join-Path $PSScriptRoot "..\rollback\<ts>_create-workflow"`, New-Item, Copy-Item spec.json | write, `-Apply` only | yes (`rollback/`) |
| create-workflow-from-spec.ps1 | 185, 286 | `audit.json`, `layout-readback.json` in that audit folder | write, `-Apply` only | yes |
| create-workflow-from-spec.ps1 | 111, 189-256 | `MFilesAPI.*` COM objects | runtime, installed system-wide | n/a (external) |
| create-workflow-from-spec.ps1 | 6, 12 | `uix/workflow-canvas` README, `..\uix\workflow-canvas\sample-workflow.json` | comment / usage example | yes |
| create-workflow-from-spec.ps1 | 9, 29, 32, 104, 121 | `CLAUDE.md`, `MfilesProperties.md`, `push-to-vault.ps1`, `discovering.md` | **comment only** | no: kept verbatim on Harry's choice |
| _mfiles-common.ps1 | 21 | `. "$PSScriptRoot\_mfiles-common.ps1"` | comment (usage example) | yes |
| _mfiles-common.ps1 | 22 | `skills.md` | **comment only** | no: kept verbatim |
| check-ascii.ps1 | 16-23 | `Join-Path $PSScriptRoot '..'` (repo root), recursive `*.ps1` scan | read (runtime) | yes (the root is the new folder) |
| test-connection.ps1 | 12 | `. "$PSScriptRoot\_mfiles-common.ps1"` | dot-source (runtime) | yes |
| test-connection.ps1 | 14 | `MFilesAPI.MFilesServerApplication` | runtime COM | n/a (external) |
| .githooks/pre-commit | 6-7 | `git rev-parse --show-toplevel`, `$repo_root/scripts/check-ascii.ps1` via `powershell.exe` | runtime | yes |
| uix/workflow-canvas/* | - | no reference outside its own folder (searched for `../`, `..\`, `scripts/`, absolute paths) | - | self-contained |

**Confirmed:** Step 1.3 stopped and was reported. The comment-only references are the only paths outside the copy list, and Harry chose to copy them verbatim. ARCHITECTURE.md section 3 notes where those files live.

## 3. Tree

Excluding `.git`:

```
.githooks/
  pre-commit
README.md
docs/
  ARCHITECTURE.md
  EXTRACTION-REPORT.md
rollback/
  .gitkeep
scripts/
  _mfiles-common.ps1
  check-ascii.ps1
  create-workflow-from-spec.ps1
  test-connection.ps1
uix/
  workflow-canvas/
    README.md
    appdef.xml
    canvas.css
    canvas.html
    canvas.js
    main.js
    sample-workflow.js
    sample-workflow.json
    specs/
      PROMPT_TEMPLATE.md
      acme-nda.json
      acme-service-agreement.json
      acme.json
      claude-demo-2-contract-revisions.json
      claude-demo-3-contract-routing.json
      claude-demo-contract-review.json
```

`EXTRACTION-REPORT.md` is this file, written after the tree was printed.

**Confirmed:** `cmp` (scripts, hook) and recursive `diff` (uix) show every copied file byte-identical to its source.

## 4. Path changes

**None.**

| Check | Result | Label |
|---|---|---|
| `Join-Path $PSScriptRoot '..\rollback'` from the new `scripts\` | `C:\Users\Owner\Xerox\MFilesBridgeAccess\rollback` | Confirmed |
| `check-ascii.ps1` root (`$PSScriptRoot\..`) | `C:\Users\Owner\Xerox\MFilesBridgeAccess` | Confirmed |
| `. "$PSScriptRoot\_mfiles-common.ps1"` | file exists next to both scripts; line unchanged | Confirmed |
| `.githooks/pre-commit` from the new root | `OK`, exit 0 | Confirmed |
| `sample-workflow.json` | unedited (byte-identical) | Confirmed |

## 5. Exit codes

**Confirmed:** the copy is identical to the source.
- `exit 0` is on lines 139 and 150 (the rollback dry runs), 142 and 153 (the rollback applies), 176 (the plan dry run) and 296 (the successful create).
- `exit 1` is in the outer `catch`, on line 306.
- Line 98's `return` is inside the `Test-Spec` function.
- No exit code was added or changed.

## 6. Documentation sources

Everything quoted in `docs/ARCHITECTURE.md` is verbatim. Paths are relative to `ProvisioningAI` unless marked otherwise.

| ARCHITECTURE.md section | Source | Lines |
|---|---|---|
| 1. Plan/apply | `CLAUDE.md` section 4.5 | 902-904, 909 (906 and 910-913 noted as out of scope, not quoted) |
| 1. Dry-run-first | `MfilesProperties.md` Decision 8 | 419-428 |
| 2. LayoutData | `discovering.md` section 9.1 | 551-584 |
| 2. LayoutData | `discovering.md` section 9.4 | 621-640 |
| 2. LayoutData | `discovering.md` section 11.2 | 852-862 |
| 2. Observed since (not quoted) | `rollback/bridge-test-2026-11-10_083603/layout-check-report.md`, `layout-recheck-report.md` | summary only |
| 3. Known limits | `scripts/create-workflow-from-spec.ps1` (both copies) | 27-32, and 19-21 |
| 4. Known issue | `uix/workflow-canvas/sample-workflow.json`; script lines 86, 107, 110 | - |
| 5. Encoding | `MFilesBridgeAccess/scripts/check-ascii.ps1` | 6-7 |
| 5. Encoding | `docs/encoding-check-report.md` | 11, 442 |

**Confirmed:** every cited line range was re-read from the source after writing. Three numbers in the first draft were off by one (27-32, 19-21 and 110) and were corrected before this report.

## 7. Verification results

### 6.1 ASCII check

| Host | Output | Exit | Label |
|---|---|---|---|
| powershell.exe 5.1.26100.6584 | `OK` | 0 | Confirmed |
| pwsh 7.5.0 | `OK` | 0 | Confirmed |

### 6.2 Parse check

`Parser::ParseFile`, parse-only, on all 4 `.ps1` files in the new folder.

| File | 5.1 errors | 7 errors | Label |
|---|---|---|---|
| scripts/_mfiles-common.ps1 | 0 | 0 | Confirmed |
| scripts/check-ascii.ps1 | 0 | 0 | Confirmed |
| scripts/create-workflow-from-spec.ps1 | 0 | 0 | Confirmed |
| scripts/test-connection.ps1 | 0 | 0 | Confirmed |

### 6.3 Dry run of the sample spec

pwsh 7.5.0, cwd `C:\Users\Owner\Xerox\MFilesBridgeAccess`. The command was typed with straight quotes:

```
.\scripts\create-workflow-from-spec.ps1 -SpecPath 'uix\workflow-canvas\sample-workflow.json' -VaultGuid '{A81EA5C5-46E7-43B7-825C-89C658900A74}'
```

Exact output:

```
[ERROR] Invalid spec: automatic transition received->vendor-check has no condition; automatic transition vendor-check->review has no condition; automatic transition vendor-check->vendor-fix has no condition; automatic transition approved->erp has no condition
LASTEXITCODE=1
```

| Expected (prompt) | Actual | Label |
|---|---|---|
| connection line | **absent**: validation (line 107) runs before the connection (line 110) | **Contradicted** |
| the plan | **absent**, for the same reason | **Contradicted** |
| validation failure for the 4 conditionless automatic transitions | present, all 4 named | Confirmed |
| exit code 1 | 1 | Confirmed |

The vault was **not** contacted on this run.

### 6.4 Invalid spec (missing workflow name)

The spec file is outside both repos: `C:\Users\Owner\AppData\Local\Temp\claude\c--Users-Owner-Xerox-ProvisioningAI\b1b2ee27-c47b-49ed-8170-23ee39bcd8bc\scratchpad\invalid-spec-no-name.json`

```
{"states":[{"id":"a","name":"A","x":100,"y":100},{"id":"b","name":"B","x":300,"y":100}],"transitions":[{"from":"a","to":"b","name":"Go","description":"Manual: test."}]}
```

Exact output:

```
[ERROR] The property 'name' cannot be found on this object. Verify that the property exists.
LASTEXITCODE=1
```

| Expected | Actual | Label |
|---|---|---|
| error before any connection | yes: no `Connecting` line | Confirmed |
| exit code 1 | 1 | Confirmed |
| the validator's own message (`missing workflow name`) | **not shown.** Line 69 reads `$spec.name` directly under `Set-StrictMode -Version Latest` (line 44), which throws before the check can report. Elsewhere the script uses the `Opt` helper (line 50 comment) for this reason. | **Contradicted** (message only; it still fails safely) |

This is a pre-existing behaviour of the source script, and it was not fixed (no logic changes in this task).

### 6.5 Tree

See section 3.

### Step 7: Git

```
Initialized empty Git repository in C:/Users/Owner/Xerox/MFilesBridgeAccess/.git/
core.hooksPath=.githooks (scope: file:.git/config)
--- hook run from new root:
OK
hook exit=0
--- git status:
On branch main

No commits yet

Untracked files:
  (use "git add <file>..." to include in what will be committed)
	.githooks/
	README.md
	docs/
	rollback/
	scripts/
	uix/

nothing added to commit but untracked files present (use "git add" to track)
```

**Confirmed:** no `git add`, no commit. `core.hooksPath` is set only in this repo's `.git/config`; `ProvisioningAI`'s is still unset.

## 8. Old copies

**Confirmed:** `ProvisioningAI` was not changed.
- HEAD is `57f9aad127d75e822e650ce817cec4882368e185` before and after.
- `git status --porcelain` was saved before Step 1 and again at the end, and the two are identical (55 lines).
- The 5 source files are still byte-identical to their copies here.

Its `git status --short` for the relevant paths, after this task. These entries come from the earlier encoding work, not from this extraction:

```
 M scripts/_mfiles-common.ps1
 M scripts/list-vaults.ps1
 M scripts/pull-from-vault.ps1
 M scripts/push-to-vault.ps1
 M scripts/test-connection.ps1
 M scripts/verify-vault.ps1
?? .githooks/
?? docs/
?? scripts/build-acme-solution.ps1
?? scripts/check-ascii.ps1
?? scripts/create-workflow-from-spec.ps1
?? scripts/test-acme-solution.ps1
?? uix/
```

## 9. Not verified

- **A successful dry run (connection line plus plan) from the new location.** The only spec run was the sample, which stops at validation. A valid spec from `uix/workflow-canvas/specs/` was not run, because the prompt named the sample.
- **`-Apply` and both rollback modes from the new location.** Not run, by design. The `..\rollback\` resolution is confirmed by path computation only.
- **`scripts/test-connection.ps1` actually connecting.** It was copied and parses cleanly, but was not executed.
- **The pre-commit hook on a real `git commit`.** It was run directly only; nothing was committed.
- **Whether the `uix/workflow-canvas` UIX app works when installed from this folder.** It was copied byte for byte and not loaded in M-Files.

## 10. Questions for Harry

1. Should I run a dry run from the new folder with a **valid** spec, for example `uix\workflow-canvas\specs\claude-demo-contract-review.json` against `test`? That would show the connection line and plan from the new location.
2. Should the sample spec be fixed (give the 4 automatic transitions conditions, or make them manual)? That is a separate change.
3. Should the StrictMode bug at line 69 (`$spec.name` read directly) be fixed in both copies, so a missing name gives `missing workflow name`? It is a one-line logic change, so it is a separate task.
4. `MfilesProperties.md` Decision 8 (quoted in ARCHITECTURE.md) says "Target vault: Conformity only", but this bridge has only been run against `test`. Should the bridge's rules record `test` as the permitted target, or keep the quote as the only rule?
5. When the new copy is accepted, should the old copies in `ProvisioningAI` be removed (a separate step, per your instructions)?
