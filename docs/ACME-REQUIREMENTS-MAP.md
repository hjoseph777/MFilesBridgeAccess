# Acme requirements map

Source: "Certification Test - Part II", the Solution Engineer requirements document pasted by Harry on 2026-11-12.
Status: working analysis, not a PRD change.
Labels: **Doc** = stated in the document (section given). **Derived** = my reading, to confirm. **Design** = a choice the document leaves open.
The document's test-user password rule is not copied here.

## 1. Structure the solution needs

| Item | Detail | Label | PRD step |
|---|---|---|---|
| Object types (custom) | Customer, Employee, Contact Person; each holds name, region, phone number | Doc 1.3.1 | 2.9 |
| Classes (Document) | Service Agreement, Non-Disclosure Agreement | Doc 1.1, 1.3.4 | 2.9 |
| Value list Region | APAC, EMEA, AMER | Doc 1.3.4 | 2.3 |
| Value list Role | CEO, CFO, Sales Director, Engineering Manager, Key Account Manager, Sales Engineer, Solution Architect, Service Manager | Doc 1.3.4 note, Table 1 | 2.3 |
| Service Agreement properties (14) | Contract Title, Contract Number, Customer, Region, Subject, Contract Owner, Reviewer(s), Signer, External Signer, Contract Value (EUR), Description, Document Date, Effective Date, Expiration Date | Doc Table 2 | 2.3, 2.9 |
| NDA properties (8) | Contract Title, Contract Number, Customer, Employee, Reviewer(s), Description, Document Date, Effective Date | Doc Table 3 | 2.3, 2.9 |
| Shared | Contract Number may be common to both classes | Doc 1.3.4 | 2.9 |
| Lookups | Customer, Owner, Reviewer(s), Signer, Employee point to Employee or Customer; External Signer to Contact Person; Region and Role to value lists | Derived | 2.3 |
| Employee flag | Contract Manager yes or no | Doc Table 1 | 2.3 |
| Users | 8 (Table 1); 5 are Contract Managers | Doc 1.2 | 2.10 (existing logins only) |
| Groups | Contract Managers (5), Executive Management (CEO, CFO) | Derived from 1.3.3, 1.3.6 | 2.10 |
| Named ACLs | Predefined lists where users are easily added or removed | Doc 1.3.3 | 2.10 |

## 2. Build order (Derived)

```
value lists -> object types -> property definitions (lookups need their targets)
  -> classes + associations -> workflow -> class-to-workflow link -> permissions
```
Conflict with the PRD: step 2.3 (lookups) comes before step 2.9 (object types), but a lookup to Customer, Employee or Contact Person needs those object types first.

## 3. Workflow behaviour the document states

| Requirement | Doc | Fits the bridge plan? |
|---|---|---|
| Service Agreement path: draft, review, sign internally, sign by customer, expire | 1.3.2 | States and manual transitions: yes. The document names no states. |
| NDA path: draft, review, sign, no expiry | 1.3.2 | Same |
| Review tasks sent to reviewers in parallel; all done = next state; any reject = back to Draft | 1.3.5 | **No.** Needs assignment actions and trigger modes 6 and 7. Not in steps 2.1 to 2.12. |
| Over 50,000 EUR: only CEO or CFO may set "signed internally"; 50,000 or less: any Contract Manager | 1.3.6 | Value split as criteria: yes. "Who may" is a permission: step 2.10. |
| Notify internal signer(s) | 1.3.6 | **No** (notification actions) |
| NDA signed: Effective Date required, convert to PDF, lock editing | 1.3.6 | Required field: step 2.4. PDF conversion: required, manual by Harry, excluded from automation (2026-11-19). Edit lock: state permission, built by the bridge (Harry, 2026-11-21); not built. |
| Signed by customer: Effective and Expiration Date required, PDF, lock | 1.3.7 | Same split. PDF conversion manual (2026-11-19). |
| 30 days before expiry: mark about to expire, assign task to owner, add edit rights | 1.3.8 | **No.** Relative-time trigger (mode 1), assignment, and permissions at state are not planned. |
| After expiry: mark expired, notify owner, add edit rights | 1.3.8 | **No** |
| Discard before signing; discarded can return to draft | 1.3.9 | Yes (manual transitions) |
| Three Service Agreement views | 1.3.10 | **No** |
| Word template; only CEO or CFO edit it; notify Contract Managers on update; insert Customer, Subject, Contract Number | 1.4.1 | **No** |
| Metadata card sections and tool tips | 1.4.2, 1.4.3 | Phase 9 part B (last) |
| Title in fixed format; Contract Number unique from 1; defaults (current user, today); Contract Owner limited to Contract Managers | 1.3.4 | **No** (automatic values, defaults, lookup filters) |

## 4. Gaps in the document

- It names no workflow states. The ten Service Agreement states and the NDA states come from our earlier build, so they are Design.
- It gives no trigger for transitions other than review completion and the 30-day rule.
- The Contract Number mechanism and the title-format mechanism are not specified.
- "Unless otherwise stated" in 1.3.3 is never resolved.

## 5. Scope decision for Harry

Everything marked **No** above is outside steps 2.1 to 2.12. Decision D26 says the project is not a success until Acme is replicated from a blueprint. Define "replicated" as one of:

| Tier | Contents | Needs |
|---|---|---|
| A | Structure (section 1) and workflow states, transitions, criteria | Steps 2.1 to 2.4, 2.9, 2.10 |
| B | Tier A plus state actions: assignments, notifications, PDF, permissions at state, time trigger | New steps, not in the PRD |
| C | Tier B plus views, template, card sections, tool tips, automatic values | Phase 9 part B and new steps |
