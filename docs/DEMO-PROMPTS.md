# Demo step prompts: Acme certification solution (SKELETON)

Status: skeleton. The Acme requirements are saved in `docs/ACME-REQUIREMENTS.md` (test-user password rule removed) and are pasted at step 1; these prompts are then tuned to them. Analysis: `docs/ACME-REQUIREMENTS-MAP.md`.
Mode: Master Prompt v3.4, Mode 2: Demo build. Profile: PRD decision D29 (fixed).
Rule: one step at a time. The AI stops at the end of each step and waits for "continue".

## Step 0: Setup (once, before the demo)
Paste Master Prompt v3.4 Part A. Fill Part B from the bridge: B1 `bridge_status` and `vault_status`, B2 schema, B3 target vault (`testVault`, permitted), B5 left empty until step 1, B7 language.

## Step 1: Read the requirements
```
Mode 2: Demo build. Here is the requirements document:
[PASTE THE CONTENT OF docs/ACME-REQUIREMENTS.md]
Do not design yet. Give me:
1. The requirements in 10 lines or fewer, in your own words.
2. What the demo profile can build.
3. What you will leave out, by name, and why.
4. Questions that would change the design. Ask them in one batch.
Then stop.
```
Harry checks: the left-out list is honest; questions are few.

## Step 2: Design tables
```
Continue. Give me, for the workflows within the profile:
- States (name, alias, short purpose)
- Transitions (name, from, to, manual or automatic, criteria)
- Properties and value lists needed
- How an object enters the workflow (class link: bridge or by hand)
Label each item Confirmed, Assumption, or Recommendation. Then stop.
```
Harry checks: every state has an alias; automatic transitions have criteria.

## Step 3: Diagram
```
Continue. Draw the workflow as a diagram. Main path left to right, evenly spaced.
Approval and exception states on their own row. Solid lines manual, dashed automatic.
Add a short legend. Then stop.
```
Harry checks: it reads clearly to Michel at a glance.

## Step 4: Blueprint and check
```
Continue. Produce the blueprint, valid against the schema. Run `bridge_check`.
Report errors and design choices to confirm. Then stop.
```

## Step 5: Plan (approval gate)
```
Continue. Run `bridge_plan`. Show what is reused, created, changed, or refused.
Do not apply. Wait for my approval.
```
Harry checks: nothing refused that he expected built; the plan names `testVault`.

## Step 6: Apply and read back
Harry runs `pwsh -NoProfile -File .\scripts\bridge-approve.ps1 -PlanId <planId>` in an interactive pwsh 7 console, types `testVault`, then supplies the printed approval-file path within 15 minutes.
```
Call `bridge_apply` with exactly that plan ID and the person-provided approval file. Then call `bridge_readback`.
Report every item as match or mismatch and include before/after counts. Offer rollback. Then stop.
```

## Step 7: Show it
Harry opens the Admin canvas and the client. The AI reads out what Michel should see.

## Step 8: Roll back
Harry runs `pwsh -NoProfile -File .\scripts\bridge-approve.ps1 -PlanId <planId> -Rollback` in an interactive pwsh 7 console, types `testVault`, then supplies the printed rollback approval-file path.
```
Call `bridge_rollback` with that plan ID and rollback approval file. Confirm the vault matches its state before step 6.
```

## Rehearsal log (PRD step D.5)
| Run | Time | Problems |
|---|---|---|
| 1 | | |
| 2 | | |
| 3 | | |
