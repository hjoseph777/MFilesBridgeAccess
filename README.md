# MFilesBridgeAccess

A standalone copy of the M-Files workflow bridge. It validates a workflow JSON spec, prints a dry-run plan, and on `-Apply` creates the workflow over COM.

Read **[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)** before running anything. It covers the plan/apply rules, the LayoutData format, known limits, and the encoding rule.

```powershell
# From this folder. Dry run (the default; writes nothing):
.\scripts\create-workflow-from-spec.ps1 -SpecPath 'uix\workflow-canvas\specs\<spec>.json' -VaultGuid '{...}'
# Create it, only after reviewing the plan:
.\scripts\create-workflow-from-spec.ps1 -SpecPath '...' -VaultGuid '{...}' -Apply
# Roll back: workflow first, then any property the spec created. Use the same spec;
# the target's name must match it. Dry run without -Apply.
.\scripts\create-workflow-from-spec.ps1 -SpecPath '...' -VaultGuid '{...}' -RollbackWorkflowId <id> -Apply
.\scripts\create-workflow-from-spec.ps1 -SpecPath '...' -VaultGuid '{...}' -RollbackPropertyId <id> -Apply
# Encoding check (also the pre-commit hook):
pwsh -NoProfile -File scripts/check-ascii.ps1
```

Exit codes: `0` on success, including every dry run; `1` on any failure, including an invalid spec.

Every `-Apply` run writes an audit folder under `rollback/`: `<timestamp>_create-workflow/`, `<timestamp>_rollback-workflow/` or `<timestamp>_rollback-property/`. After a create, the script prints the exact rollback command with full paths, so it works from any folder.

**Known issue:** `uix/workflow-canvas/sample-workflow.json` fails validation. Four of its transitions are `"automatic": true` with no `"condition"`, so the script stops with `Invalid spec` (exit 1) before connecting. The file is intentionally left unedited (see ARCHITECTURE.md section 4).

# mcpServers CONFIGURATION

"mcpServers": {
  "mfiles-bridge": {
    "command": "C:\\Users\\50594893\\AppData\\Local\\MFilesBridge\\venv\\Scripts\\python.exe",
    "args": [
      "C:\\Users\\50594893\\OneDrive - Xerox\\Documents\\Xerox\\MFilesBridgeAccess\\mcp\\server.py"
    ]
  }
}
