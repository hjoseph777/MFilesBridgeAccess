# Workflow Canvas (UIX v2 scaffold)

A display-only M-Files UI extension for the **new M-Files Desktop** and M-Files Web (V5 `appdef` schema). It adds a **Workflow Canvas** command to the top-pane menu. The command opens a popup dashboard that draws a workflow onto one HTML `<canvas>`.

It reads nothing from the vault and writes nothing to it. Background and the feasibility review are in `canvas_draw_m_files.md` at the repo root.

## Files

| File | Role |
|---|---|
| `appdef.xml` | Manifest (V5 schema): the shellui module and the `WorkflowCanvas` dashboard |
| `main.js` | `OnNewShellUI`: creates the command and opens the popup with `ShowPopupDashboard` |
| `canvas.html` / `canvas.css` | Dashboard page. `mfiles.extensibility.protocol.js` is served by the M-Files Server, so it is not in this folder. |
| `canvas.js` | `OnNewDashboard`, plus `renderWorkflow(spec)`: validates the spec, lays it out and draws it |
| `sample-workflow.js` | `SAMPLE_WORKFLOW`: 7 states with explicit x/y and 7 transitions (an illustrative invoice approval, not a real vault workflow). Drawn whenever no real spec is passed in. |

## Input contract (provisional)

```json
{
  "name": "Invoice approval",
  "states": [
    { "id": "draft", "name": "Draft", "initial": true },
    { "id": "review", "name": "Manager Review", "x": 300, "y": 120 }
  ],
  "transitions": [
    { "from": "draft", "to": "review", "name": "Submit", "automatic": false }
  ]
}
```

- `x`/`y` are optional. States without them get a left-to-right layered layout, starting from the initial state.
- `automatic: true` draws a dashed line.
- Bad input is rejected with a visible message, never half-drawn. Bad input includes a transition to an undeclared state, a duplicate id, or missing states.
- Today the spec arrives through `CustomData.workflow`, which `main.js` passes as `null`, so the canvas falls back to `SAMPLE_WORKFLOW`. `window.renderWorkflow(spec)` is the hook for the future LLM step.

## Install (test vault only)

1. Zip the **contents** of this folder so `appdef.xml` sits at the zip root: `Compress-Archive -Path uix\workflow-canvas\* -DestinationPath workflow-canvas.zip`
2. In M-Files Admin, right-click a **test** vault, choose **Applications**, then **Install**, and select the zip.
3. Log out and back in to the vault in the **new** M-Files Desktop. Classic Desktop will not load a V5 app.
4. To update, raise `<version>` in `appdef.xml` before reinstalling.

## Verification status

- Checked: JS syntax, manifest XML parse, and a headless Edge render using a **stubbed** `MFiles` object (correct layout, dashed automatic edge, error path shown).
- **Not yet checked:** loading inside a real M-Files client. The `main.js` command and popup calls follow the published v2 docs but have never run against a live client.
