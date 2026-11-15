# Phases checklist

Progress tracker only. The PRD (`docs/PRD.md`, section 11) defines each step. Harry marks a step done after reading its report. Do not tick a box yourself.

Legend: [ ] not started, [~] in progress, [x] done and accepted.

## Phase 0: Clear the ground
- [ ] 0.1 Read-only check of `test` for leftovers from past dry runs
- [ ] 0.2 Harry decides about any leftovers
- [ ] 0.3 Harry rotates the two archived test-user passwords
- [ ] 0.4 PRD saved as `docs/PRD.md`; `docs/PROGRESS.md` created
- [ ] 0.5 Folders `schema/`, `blueprints/`, `scripts/lib/`, `local/`; `local/` in `.gitignore`
- [ ] 0.6 Harry decides on the first commit

## Phase 1: Export and blueprint
- [ ] 1.1 `bridge-export.ps1` (read-only)
- [ ] 1.2 Export CONFORMITY_3.05 to `blueprints/conformity-3.05/`
- [ ] 1.3 Cross-check counts (Appendix A, VaultDNA); explain differences
- [ ] 1.4 How the 19 automatic transitions with no criteria are driven
- [ ] 1.5 How a state icon is stored
- [ ] 1.6 Schema `blueprint-1.0.schema.json` and `docs/BLUEPRINT.md`
- [ ] 1.7 `bridge-preflight.ps1` against `testVault`
- [ ] 1.8 Coverage table
- [ ] 1.9 `bridge-compare.ps1`
- [ ] 1.10 `bridge-trace.ps1`

## Phase 2: Logic layers
- [ ] 2.1 Split into plan, apply, rollback, describe
- [ ] 2.2 Aliases and evaluation order
- [ ] 2.3 Value lists and property definitions
- [ ] 2.4 Preconditions and postconditions
- [ ] 2.5 Set-properties actions
- [ ] 2.6 Automatic transitions with no criteria
- [ ] 2.7 Script-gated transitions
- [ ] 2.8 Remaining state fields
- [ ] 2.9 Object types, classes, class-to-workflow link (existing class/object-type script reviewed here)
- [ ] 2.10 Permissions and named ACLs
- [ ] 2.11 State icons
- [ ] 2.12 Refuse unsupported; describe matches what was built

## Phase D: Paste-to-canvas demonstration (starts after 2.1 to 2.3)
- [ ] D.1 Minimal MCP server (describe, plan, apply, rollback)
- [ ] D.2 Master Prompt first version
- [ ] D.3 Basic layout rule (FR-25)
- [ ] D.4 Demo requirement (Acme as PRD, plus one basic AP workflow)
- [ ] D.5 Rehearse three times, timed
- [ ] D.6 Record a fallback

## Phase 3: Rebuild Conformity on `testVault`
- [ ] 3.1 to 3.8 (preflight, plan, apply, export, compare, eyeball, functional check, rollback)

## Phase 4: Several workflows (Approbation)
- [ ] 4.1 to 4.7 (export, shared items, extend, rebuild, parameters, prove, replicate Acme on clean vault)

## Phase 5: Design by prompt, expanded
- [ ] 5.1 to 5.5

## Phase 6: Troubleshoot and streamline
- [ ] 6.1 to 6.8

## Phase 7: Presentation
- [ ] 7.1 to 7.3

## Phase 8: Interfaces
- [ ] 8.1 to 8.6

## Phase 9: Metadata card and add-ins
Part A (read, early)
- [ ] 9.1 Harry supplies Advanced-tab JSON samples
- [ ] 9.2 Read-route probe (VAF route, Named Value Storage, login rights)
- [ ] 9.4 Add-in profiles
- [ ] 9.5 Export extended to cards and add-in configuration
- [ ] 9.6 Card and add-in checks
- [ ] 9.10 Compare two captured vaults
- [ ] 9.11 Trace extended to cards and add-ins

Part B (write, last)
- [ ] 9.3 Drill-down choice dictionary (`schema/choices/`)
- [ ] 9.7 Write side on `testVault` (FR-40, FR-41)
- [ ] 9.8 Change tests on a restored copy
- [ ] 9.9 Master prompt card and add-in rules

## Environment (office computer)
- [ ] M-Files 26.10 and COM API registered
- [ ] CONFORMITY_3.05 backup restored; add-ins installed; SQL database reachable
- [ ] New `testVault` vault created; GUID recorded in `docs/PROGRESS.md` (Harry decides)
- [ ] Separate empty demo vault (Q8, Q12)
- [ ] `test-connection.ps1` passes
