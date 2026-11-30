# Design review: hand-over steps 1 to 5

Date: 2026-11-30. Scope: design only. No vault call. No build. No PRD edit. No commit.
Source: docs/HANDOVER-NEXT-CHAT.md section 5; docs/ACME-REQUIREMENTS.md; blueprints/spikes/views.json; scripts/bridge-apply.ps1 (views, lines 679 to 840).
Rule applied: each step maps the ACME lines it touches, names every deviation, and stops for Harry's decision before any D52 text is approved.

Reflection status: Not verified. This machine runs Linux; PowerShell is not installed. A string scan of IngestionPropertiesMfiles/Interop.MFilesAPI.dll found the names GetViews, GetView, SearchCondition, ObjectClass and ObjectClassAdmin. That scan shows the names exist. It does not show member signatures. The full reflection command is in section 7 and must be run on the office console.

---

## Step 1: class condition in views

ACME lines: 1.3.10 (three views for Service Agreements).

Current state: The view code (bridge-apply.ps1, Step 17k) builds state conditions only, on the built-in State property, and one grouping level. The spike views have no class condition. Without one, a Service Agreement view would also list NDAs once they exist in the same workflow.

Proposal:
- Add one condition kind, class. It holds one class, found by alias, with operator "=".
- The spike uses one ZZ_SPIKE_ class created in the same plan, on Document, with its workflow link. That keeps the spike self-contained, as in Step 13b.
- Built-in property for class: the Class property ID is not confirmed. Reflection (section 7) must confirm it before any build.
- Condition logic: class AND state, both must match. Confirm with Harry (decision 1.1).

Deviations: none for this step. "My Service Agreements" stays a deviation (creator condition, already recorded).

Acceptance (when built):
- Plan: view items show the class condition and the state conditions.
- Readback: class condition found exactly once per view; state conditions unchanged.
- Rollback: views removed by name and GUID; counts return to baseline.
- Behaviour on objects: not tested. Show as configuration only.

Decisions for Harry:
- 1.1 Confirm AND logic (class AND state) for the two views.
- 1.2 Confirm the spike creates its own ZZ_SPIKE_ class in the same plan (recommended) rather than reusing an existing class.
- 1.3 Approve the D52 text after reflection confirms the Class property and condition members.

---

## Step 2: Document Date default (current date)

ACME lines: 1.3.4 Table 2, Document Date. "Current date proposed as default value." Also 1.4.2 (layout only).

Options:
- A. Automatic value expression on the property, the mechanism proven in Step 17l (expression stored as a property placeholder). Works only if a current-date expression exists for a Date property. Not verified.
- B. Metadata card default rule. Card write is proven (D63), but a default rule is not built or tested. Not verified.
- C. VBScript on object creation. Outside the proven pattern. VBScript is rarely used in this project. Not recommended.
- D. Manual default set by Harry in Admin. Fallback only.

Recommendation: A first, if reflection confirms a current-date expression. Otherwise B. Keep D as fallback. Do not use C.

"Proposed" means the default can be changed by the user. The option must not force the value. Check the expression is a default, not a fixed value (UpdateType meaning is not verified; see Step 17l report).

Deviations: none, if option A or B is used.

Acceptance (when built): plan shows the expression; readback matches the stored expression on the spike property; behaviour on a real object is not tested and stays labelled.

Decisions for Harry:
- 2.1 Approve the order A, then B, then D.
- 2.2 Confirm that a default which the user can change is required (ACME says "proposed").

---

## Step 3: Employee data model

ACME lines: 1.2 (Table 1: 8 users, Role, Contract Manager yes or no); 1.3.3 (only Contract Managers can be the Contract Owner, and only they can set another employee as Contract Manager); 1.3.4 (pre-defined Role list; Contract Owner field).

Proposed structure (structure only, the part the bridge writes):
- Value list Role, 8 values from the ACME list (CEO, CFO, Sales Director, Engineering Manager, Key Account Manager, Sales Engineer, Solution Architect, Service Manager). Source to confirm against ACME-REQUIREMENTS.md.
- Property Role on Employee: lookup to the Role list.
- Property Contract Manager on Employee: Boolean (yes or no).
- Contract Owner: lookup on Service Agreement, filtered to Employees with Contract Manager = yes. The filter method (IPropertyDef.StaticFilter, from the hand-over) is not verified.

Not in the bridge: the 8 Employee records (Table 1 people). The bridge writes structure only (decision recorded 2026-11-12). Creating objects is content, not structure. This needs a decision: manual entry by Harry, or a new capability (out of current scope).

Open decision carried from 2026-11-12: which 8 of the 10 sample server logins are the Acme users. Table 1 names are in ACME-REQUIREMENTS.md. The mapping is still not recorded.

Deviations: none for structure. The Contract Owner filter, if it cannot be built, becomes a labelled deviation (any employee) and is raised with Harry.

Acceptance (when built): readback of the Role list values; the Role and Contract Manager properties on Employee; the Contract Owner filter, if the member is confirmed.

Decisions for Harry:
- 3.1 Confirm the Role list values against ACME-REQUIREMENTS.md.
- 3.2 Employee records: manual entry, or a new content capability (outside the bridge today).
- 3.3 Map the 8 Table 1 people to the sample logins.
- 3.4 If the Contract Owner filter is not available, accept the labelled deviation or defer.

---

## Step 4: named ACLs (1.3.3)

ACME lines: 1.3.3 (five access rules).
1. All Acme users can view all Service Agreements and NDAs.
2. Only Contract Managers create and edit contracts, and move them between phases.
3. Only a Contract Manager can be the Contract Owner.
4. Any Acme employee can be a Reviewer.
5. Only Contract Managers can set another employee as Contract Manager.

What is proven:
- Group-based permissions on a transition (Step 17e) and on a state through the "Set permissions" action (Step 17f). Both are Level 4, configuration only.
- Group create and membership (Level 4).
- Discovery reads 4 named ACLs that already exist in the vault. Whether the bridge can create a named ACL is not verified.

What is not proven:
- Creating or editing a named ACL object.
- Object-level enforcement of any rule above. Behaviour on real objects is untested.
- Rule 1 (view for all users) needs a vault or view permission that is not designed yet.

Proposed approach for the demo (deviation, to be decided):
- Use the proven group model: a fixed Contract Managers group, referenced by the transition and state permissions for rules 2 and 5.
- Rule 1 and rule 4 are not built. Label them as design only.
- Named ACL objects stay Level 0 and are not shown as working.

Deviations: named ACLs replaced by fixed groups (labelled). This is the approach PRD D52 already allowed for transition permissions. Confirm it applies.

Acceptance (when built): the group-based items only. Readback of each permission. Object-level tests are not in this step.

Decisions for Harry:
- 4.1 Accept fixed Contract Managers group in place of named ACLs for the demo (labelled deviation).
- 4.2 Rule 1 (view for all users): accept design-only for the demo, or ask for a new spike.
- 4.3 Confirm rule 3 (Contract Owner is a Contract Manager) depends on Step 3 filter.

---

## Step 5: combined Acme build

ACME lines: all of 1.2, 1.3.1 to 1.3.10, and the 1.4 items that touch configuration.

This step does not build anything yet. It defines what the combined blueprint must contain. It is blocked by the decisions in steps 1 to 4.

Scope of the combined blueprint:
- Object types, value lists, properties, classes and workflows: proven pieces, already in the Acme blueprint (plan 9578a9da) and the spikes.
- Add: class condition on views (step 1), Document Date default (step 2), Role list and Contract Manager properties (step 3), fixed groups for permissions (step 4).
- Keep the ACME labels for each state and transition.

Not in the blueprint:
- Word template (manual), PDF conversion (manual).
- Metadata card layout (another agent).
- Named ACL objects (Level 0).
- Routing, enforcement and triggers on real objects (configuration only, labelled).

Deviations: collect every labelled deviation from steps 1 to 4 and list it in the blueprint notes.

Acceptance (when built): the line map has no unmapped ACME line. Every deviation has a reason. A dry run passes. The live run follows the approval and rehearsal rules (runs 1 to 3).

Decisions for Harry:
- 5.1 Approve the scope in this section after decisions 1 to 4 are taken.
- 5.2 Confirm the rehearsal plan (run 1 check, rollback, run 2 repeat, run 3 demo) still applies.

---

## 6. Decision list (summary)

| # | Decision | Step |
|---|---|---|
| 1.1 | AND logic for class and state conditions | 1 |
| 1.2 | Spike creates its own ZZ_SPIKE_ class | 1 |
| 1.3 | Approve D52 text after reflection | 1 |
| 2.1 | Order of default options A, B, D | 2 |
| 2.2 | Default must be changeable by the user | 2 |
| 3.1 | Role list values | 3 |
| 3.2 | Employee records: manual or new capability | 3 |
| 3.3 | Map 8 Table 1 people to sample logins | 3 |
| 3.4 | Contract Owner filter: deviation or defer | 3 |
| 4.1 | Fixed Contract Managers group in place of named ACLs | 4 |
| 4.2 | Rule 1 (view for all): design only or new spike | 4 |
| 5.1 | Approve combined scope after 1 to 4 | 5 |
| 5.2 | Rehearsal plan unchanged | 5 |

Nothing in this review is built. Each build needs Harry's decision on the matching item and approval of the D52 text.

---

## 7. Reflection command for Harry (office console, no vault connection)

Run in the repo folder in PowerShell 7:

```
Add-Type -Path '.\IngestionPropertiesMfiles\Interop.MFilesAPI.dll'
foreach ($n in 'MFilesAPI.View','MFilesAPI.SearchCondition','MFilesAPI.SearchConditions','MFilesAPI.PropertyDef','MFilesAPI.ObjectClass') {
  "== $n"
  $t = $n -as [type]
  if ($t) { $t.GetProperties() | ForEach-Object { '  ' + $_.Name + ' : ' + $_.PropertyType.Name } } else { '  not found' }
}
```

Paste the output back. I will check: the Class property and its ID, the condition types, and whether a current-date expression is in the Date property options. If the command fails, paste the one-line error only.

## 8. Not verified (summary)

- Class condition member names and the built-in Class property ID.
- Current-date default expression for a Date property (step 2).
- Contract Owner filter member (step 3).
- Any named ACL create method (step 4).
- Behaviour of every item on real objects.
