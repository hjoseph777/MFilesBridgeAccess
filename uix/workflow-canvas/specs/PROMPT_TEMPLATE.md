# Prompt template — "draw this workflow in M-Files"

Give Claude (in VS Code) the block below. Replace the **Business rules** section with your own process. Worked example: `claude-demo-3-contract-routing.json` (`test` vault workflow 104).

---

Create an M-Files workflow spec and apply it to the `test` vault.

**Business rules (plain language):**

- Start at: Contract Request.
- If Contract Amount is under $3,000 → Initial Review (automatic).
- If Contract Amount is $3,000 or more → Executive Review (automatic).
- Either review can approve, reject, or send it back for changes (manual decisions).
- "Revision Needed" sends the contract back to Contract Request, where it is routed again by amount.
- Approved contracts are signed (manual).

**Visual and behaviour standards (locked):**

| Transition kind | When to use | Line | Spec fields | In M-Files |
|---|---|---|---|---|
| **Automatic** | The system decides from data (an amount, a date, a flag) | **Dashed** | `"automatic": true` plus a `condition` | "Criteria fulfilled" trigger: moves by itself when the condition holds |
| **Manual** | A person decides (approve, reject, request changes) | **Solid** | no `automatic`, no `condition` | A person chooses it; the `description` says who decides and on what basis |

- The **label** (`name`) of an automatic transition shows its condition, e.g. `Amount < $3,000`.
- Every transition has a **`description`** starting with `Automatic:` or `Manual:`, followed by the exact rule. For manual ones, name the role and what they confirm (e.g. "Manual: the executive confirms the terms and the amount are acceptable").
- Automatic branches leaving the same state must not overlap (`<` and `>=`, never `<` and `<=`).

**Output rules:**

1. Use a unique workflow name that doesn't already exist in the vault.
2. List the states step by step, then the transitions step by step (from → to, label, automatic/manual, rule).
3. Write the result as **valid JSON only**, matching the schema below, and save it in `uix/workflow-canvas/specs/`.
4. Give every state an `x`/`y` position. Lay it out left to right, with loops and rejections below the main path. Leave about 240 px between columns and 120 px or more between rows, and avoid lines crossing boxes.
5. Dry-run `scripts/create-workflow-from-spec.ps1` and show me the plan, then apply it with `-Apply`.

**Schema** (what the script and the canvas both read):

```json
{
  "name": "Unique workflow name",
  "properties": [
    { "name": "Contract Amount", "dataType": "floating" }
  ],
  "states": [
    { "id": "short-id", "name": "State Name", "initial": true, "x": 40, "y": 220 }
  ],
  "transitions": [
    {
      "from": "short-id", "to": "other-id", "name": "Amount < $3,000",
      "automatic": true,
      "condition": { "property": "Contract Amount", "operator": "<", "value": 3000 },
      "description": "Automatic: moves as soon as Contract Amount is less than 3,000."
    },
    {
      "from": "other-id", "to": "short-id", "name": "Approve",
      "description": "Manual: the reviewer confirms the terms and the amount are acceptable."
    }
  ]
}
```

- `properties` (optional): any property a condition uses. The script reuses an existing one with that name, or creates it on `-Apply`. `dataType` is `floating`, `integer` or `text`.
- `operator`: one of `<` `<=` `>` `>=` `=` `!=`.
- Other automatic conditions: `{ "trigger": "allAssignmentsCompleted" }` or `{ "trigger": "assignmentRejected" }` for review tasks; `{ "property": "Expiration Date", "function": "daysTo", "operator": "<=", "value": 30 }` for "N days before a date" (the property's `dataType` is `date`).
- States can have a `description`, which the script writes into M-Files. Use it for what the state must enforce (required fields, PDF conversion, notifications), so nothing from the requirements is lost. Worked example from a real requirements document: `acme-service-agreement.json` / `acme-nda.json`.
- `id`s and state `name`s must be unique, and every `from`/`to` must be a declared `id`. The script refuses an automatic transition with no condition, because it would move every document immediately.
