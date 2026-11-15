# Local MCP server (mfiles-bridge)

Start the server over stdio:

```powershell
& "C:\Users\50594893\AppData\Local\MFilesBridge\venv\Scripts\python.exe" "C:\Users\50594893\OneDrive - Xerox\Documents\Xerox\MFilesBridgeAccess\mcp\server.py"
```

Add this entry under `mcpServers` in the Claude desktop configuration. Leave
`BRIDGE_WRITES_ENABLED` out (writes off) unless an approved write is planned:

```json
{
  "mfiles-bridge": {
    "command": "C:\\Users\\50594893\\AppData\\Local\\MFilesBridge\\venv\\Scripts\\python.exe",
    "args": [
      "C:\\Users\\50594893\\OneDrive - Xerox\\Documents\\Xerox\\MFilesBridgeAccess\\mcp\\server.py"
    ],
    "env": {}
  }
}
```

To allow approved writes, set `"env": { "BRIDGE_WRITES_ENABLED": "1" }` and restart Claude desktop.

## Tools

| Tool | Input | Effect |
|---|---|---|
| `bridge_status` | none | Local environment and `writesEnabled`; no vault access |
| `vault_status` | none | Read-only counts of testVault (`bridge-apply.ps1 -Status`) |
| `bridge_check` | `blueprint_path` (under `blueprints\` or `local\`) | Offline check |
| `bridge_plan` | `blueprint_path` | Read-only plan: planId, summary, fingerprint, planPath, items (capped at 200) |
| `bridge_apply` | `plan_id`, optional `approval_file` | Dry run without approval; write with an approval file and `BRIDGE_WRITES_ENABLED=1` |
| `bridge_readback` | `plan_id` | Read-only readback of a journal |
| `bridge_rollback` | `plan_id`, optional `approval_file` | Dry run without approval; removal with an approval file and `BRIDGE_WRITES_ENABLED=1` |

## Approval

The tools never create an approval. A person must run, in an interactive pwsh 7 console:

```powershell
pwsh -NoProfile -File .\scripts\bridge-approve.ps1 -PlanId <planId>             # apply
pwsh -NoProfile -File .\scripts\bridge-approve.ps1 -PlanId <planId> -Rollback   # rollback
```

It shows the plan (or journal) and the vault counts, asks for `testVault` typed
exactly, and writes `local\approvals\<planId>.<apply|rollback>.json`, valid 15
minutes and usable once. Pass that path as `approval_file`.

## Tests

```powershell
& "C:\Users\50594893\AppData\Local\MFilesBridge\venv\Scripts\python.exe" -I .\mcp\test_server.py
```
