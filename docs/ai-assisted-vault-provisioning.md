# Phase II: AI-Assisted Vault Provisioning

**Owner:** Harry Joseph
**Status:** Goal and gap analysis. Not a PRD. No design decision is recorded here yet.
**Basis:** Project notes (2026-11-11 to 2026-11-21) and public M-Files developer documentation for the gRPC API version 26.11, checked 2026-11-21. Repo sections updated 2026-11-21 16:15 with the results of 2026-11-19 to 2026-11-21.

---

## 1. Goal

Reuse a similar, proven M-Files vault and customize it for a new customer, with AI support. The AI reads the full context of the source vault. It proposes a set of changes. A person approves the changes. The bridge applies them, verifies the result, and can roll them back.

The long-term goal is that every major part of a vault is visible to the AI through the bridge. That includes workflows, metadata structure, metadata cards, add-ins, security, views, scripts and vault applications.

---

## 2. Definition of done (testable)

Phase II is complete when all of the following are true on a test vault:

1. **Export:** A full vault DNA export reads a source vault.
2. **Round trip:** The DNA imports into an empty vault. A diff between the source and the new vault shows no differences.
3. **Plan:** A customer requirement and the source DNA produce a change plan. The plan writes nothing.
4. **Approve:** Each plan item is allowed or declined by a person.
5. **Execute and verify:** Allowed items are applied. A readback confirms each item.
6. **Rollback:** The run can be reverted to the snapshot taken before the change.
7. **Customization:** One clone-and-customize cycle on a Conformity-based vault completes with no manual Admin work after approval.

Time saved is a hypothesis to measure. Earlier project notes estimate 3 to 4 weeks saved per customer deployment. Measure this on the first real cycle before using it in a business case.

---

## 3. Required loop

Read → Reason → Plan → Approve → Write → Verify → Record → (Rollback if needed)

Phase II needs both directions. Read supplies the context. Write applies the approved change. The current bridge covers mainly the write side.

---

## 4. Current position, by layer

Evidence labels: **Documented** (in official M-Files documentation), **Unofficial** (community client, not supported), **Notes** (project notes only), **Unknown** (not verified).

| Layer | Current position | Evidence | Gap for Phase II |
|---|---|---|---|
| Structure read (object types, classes, property definitions, workflows) | Available in scripts (Level 4) | Repo: discovery slice 1, live on `testVault` (tracker line 966). Documented: gRPC guide "Read the vault structure"; COM classes VaultObjectTypeOperations and VaultClassOperations | Expose through the MCP server. Confirm full DNA at larger vault scale. |
| Structure write (object types, classes, property definitions) | Partly available | Unofficial: Python client calls AddPropertyDef, AddObjectClass, AddObjectType. Notes: the demo uses COM. | Official 26.11 write methods must be confirmed. |
| Whole-structure get and set | Listed, not verified | Documented as a service name: IRPCDeclarativeMetadataStructure | **Key candidate** for diff and clone. Read its schema before design. |
| Workflows (states, transitions) | Available through COM (Level 4 for shells, states, manual transitions, aliases on workflows and states, and one send-notification state action) | Repo: steps 15a3 and 2026-11-21 alias cycle (plan 1338e2fc). Documented: COM StateAdmin and WorkflowAdmin; gRPC concepts and the "change the workflow state" guide only | Triggers, assignments, state conditions, transition permissions: not built (Step 17a reflection only). Notification delivery not tested. Confirm admin write of workflows in gRPC. |
| Workflow logic (VBScript, triggered actions, SQL calls) | Captured in DNA | Notes: the Conformity DNA mapping captures them. Documented: VBScript runs as server-side script on transitions. | Confirm the export format is complete. |
| Metadata card configuration (sections, layout) | Read and write proven live with rollback (spike scripts; Harry sets the level) | Repo: W2, W3, W4 and the D63 card group (2026-11-19 to 2026-11-21): apply, readback, rollback, before-image byte-equal; desktop card check passed. Read and save go through the Admin domain (`MetadataCard`, `GetConfiguration`, `SaveConfiguration`). The unofficial gRPC client does not cover it. | Not an MCP tool yet. The server logs no event for these writes, so the journal is the only audit record. The card shows a group header only when the group has a `Title`. Acme sections are not built. |
| Add-ins and vault applications | Read and write proven for one add-in (SQL Query Vault Application, spike script, 2026-11-21). Not for any other | Repo: PRD D64. `GetDomain` lists `GetConfiguration` and `SaveConfiguration`. Plan, Apply, Readback, Rollback and delayed Readback passed, including an entry bound to a workflow and state by alias. Property Calculator v2 read only: `GetConfiguration` returns `{}`. Unofficial client does not cover add-ins. | The add-in reports status `Error` while an entry exists; cause not verified. Where the add-in stores its settings is not found (type 8 namespace stayed empty). Other add-ins need their own scope. Not an MCP tool. |
| Permissions and ACLs | Concept only | Documented: permissions are a gRPC concept. Notes: named ACLs deferred. | Phase II scope decision. |
| Users, login accounts, groups | Available through COM (Level 4 for login, vault user, groups, memberships and deletion of accounts the bridge created, PRD D62) | Repo: steps 8b to 16b, live on `testVault`. Documented: Administration API covers user management. | Confirm admin write at 26.11. Seat release and vault-user ID reuse after delete are Not verified. Not an AI tool. |
| Views | Notes only | Notes: views are in the Acme demo. | Confirm read and write path. |
| ERP connections (Vision, Acomba, Maestro, Avantage) | Outside M-Files | Notes: ERP is the boundary. Connection details live in add-in and SQL configuration. | Define the boundary and credential rules. Do not reverse-engineer the ERP. |
| OCR setup (CP1 Fusion, IDP) | Outside M-Files | Notes: OCR is a boundary service. | Define configuration to capture, if any. |
| AI context loading | Not built | Notes: no bridge discovery tools before the demo freeze. | Context strategy for large DNA files (chunking by class or workflow). |
| Approval gate | Proven for bridge plans (console approval) | Repo: `bridge-approve.ps1`, typed `testVault`, single use, 15 minutes, bound to the plan. Replay refused (`E_NOT_APPROVED`); stale plan refused (`E_PLAN_STALE`). Spike scripts use a typed `testVault` and Harry's per-run approval. | Persistent approval record with an approver role. The AI never approves. |
| Snapshot and rollback | Proven for bridge plans and for configuration spike scripts | Repo: rollback from the journal (`local\applied\`); configuration rollback writes the before-image. Delayed readback after rollback passed. | No whole-vault DNA snapshot. Class rollback does not check for objects in the class (known gap). |
| Audit record | Journals exist | Repo: plan, approval, journal, evidence files and PROGRESS.md reports for every cycle | Store plan, approval, execution and readback as one record for each run. |

### 4.1 Bidirectional status (direct answer)

The bridge is **partly** bidirectional. It is not yet bidirectional for the AI in chat. Checked on 2026-11-21 by reading `docs/stepsTodemo.md`, `docs/PROGRESS.md` and `mcp/server.py` in the repo. The repo was read through the device connection. No vault call was made.

- **Read path (script level, Level 4):** Discovery slice 1 reads value lists, object types, property definitions, classes, workflows, states, transitions, group counts, named ACL names and owner relations, live on `testVault` (tracker, 2026-11-18). Impact analysis is Level 3.
- **Read and write path for metadata card (spike scripts; Harry sets the level):** Metadata card configuration was read live through the Admin domain on `testVault` (2026-11-19). Saves were applied and rolled back with readback in W2, W3 (property placement), W4 (group Title) and the D63 card group. The same domain route works for the SQL Query Vault Application add-in (D64, 2026-11-21).
- **Write path (Level 4):** Apply, readback and rollback are proven for structure, properties on an implicit class, workflows, workflow and state aliases, one send-notification state action, login creation, vault users, memberships and deletion of accounts the bridge created, all through scripts on `testVault`.
- **Chat access:** The MCP server (`mcp/server.py`) exposes 7 tools: `bridge_status`, `vault_status`, `bridge_check`, `bridge_plan`, `bridge_apply`, `bridge_readback` and `bridge_rollback`. None of them returns the discovery output, the metadata card configuration or the add-in configuration to the AI. The tools were last changed on 2026-11-15 (`mcp/server.py`). So the AI cannot yet read the vault it is changing, and every configuration read and write runs as a human-run spike script.
- **Reuse:** There is no clone, diff or DNA-to-plan engine yet. Impact analysis is the nearest step.

**Correction to the earlier version of this section:** I previously wrote that the bridge had no context read. That was wrong for structure and metadata card configuration. The gap is that these reads are not exposed through the MCP server.

---

## 5. What gRPC 26.11 changes

- The official developer portal recommends gRPC for new development. It states the gRPC API is the complete interface to the M-Files server. It also states that the COM API and the Web Service expose much, but not all, of that functionality.
- Version 26.11 has 78 services and 712 methods. Administration covers 28 services and 264 methods. The documentation says admin covers server and vault administration, metadata structure and user management.
- Code that runs inside M-Files (VAF applications and VBScript handlers) still uses the COM API.
- The official admin pages have no admin guides. The official write guides cover creating a document, updating properties and changing workflow state.
- The unofficial Python client is marked "not a supported public API". It can change with any server update. Its status table does not mention workflows, permissions, login accounts, add-ins, metadata cards, views or scripts.
- On-premises servers use port 7766 by default. Cloud uses port 443. On-premises customers must enable gRPC themselves.

**Conclusion:** gRPC opens the structure path that Phase II needs. The most useful item for diff and clone is the declarative whole-structure service. Its schema and behaviour must be read before design. Admin write coverage for workflows, metadata cards, add-ins and permissions is not confirmed.

---

## 6. Path to Phase II (gated)

| Gate | Work | Exit test |
|---|---|---|
| G0 | Finish the Acme demo. Keep COM for the demo. | Demo items in `maturity-label-demo.md` reach Level 4 with a passed rehearsal. Rehearsal log is still blank. |
| G1 | Read model. Export full vault DNA through gRPC and COM. | Round-trip diff is empty on `testVault`. |
| G2 | Discovery on gRPC 26.11. Read the declarative structure schema. Confirm workflow admin, users and permissions writes. | Each row in section 4 has a label of Documented or Verified. |
| G3 | Diff and plan. Compare a source vault with a requirement. No writes. | Plan matches a hand-made reference change list. |
| G4 | Governed write. Approval, execute, readback, rollback. | Rehearsal runs 1 to 3 pass for a test change set. |
| G5 | Metadata card and add-in read, then write. Read is first. | Read matches the Admin view. Write passes G4. Progress 2026-11-21: read and write cycles passed on `testVault` by spike scripts (D63, D64). They are not yet in the governed path (plan, approval, MCP). |
| G6 | One clone-and-customize cycle on a Conformity-based vault. | Customer test vault is ready with no manual Admin work after approval. |
| G7 | ERP, SQL and OCR as boundary configuration. | Boundary spec signed off. |
| G8 | All facets: security, views, scripts, vault applications. | Each facet has a read and write label. |

Phase II does not start a write feature before its read feature passes its round-trip test.

---

## 7. Decisions needed

1. **Primary API:** gRPC for new work, COM for code inside M-Files, or a hybrid. The notes already favour a hybrid after the demo.
2. **Client library:** Use the official API only, or accept the unofficial Python client with a pinned version (26.11.0).
3. **Declarative structure service:** Confirm its schema before choosing diff and clone design.
4. **Approver model:** Who approves, and where. Chat, console or both.
5. **Audit store:** Where plan, approval and readback records are kept.
6. **AI platform:** The model that reasons over the DNA. M-Files now offers its own agents (Custom Agents, beta, June 2026). Decide whether to build on that, or keep the bridge independent.
7. **Scope of the first clone cycle:** Which Conformity-based vault is the reference.

---

## 8. Risks

- **Unofficial client:** It can break with a server update. Pin the version and test each update.
- **Credentials:** Login creation and password handling need a production design. The demo convention is not production architecture.
- **Customer networks:** Client servers sit inside customer networks. Access is by RDP. Plan for this in deployment.
- **Context size:** Full DNA of a large vault may not fit in one prompt. Test the retrieval strategy early.
- **Wrong changes:** An AI plan can be wrong. The approval gate and readback are the controls. Do not remove them to save time.
- **Licensing and seats:** Governed by the administrator, not by the bridge.
- **Configuration writes without an event log:** The server records no event for Metadata Card saves. Keep the journal and the before-image under `local\`.
- **Add-in status after a save:** The SQL add-in showed `Error` while an entry was incomplete or unbound. Capture the Admin error text before any wider add-in write.
- **Hand-built PowerShell traps:** An absent optional field counted as one item (`@($null)`), and an empty COM collection became `$null`. Three of four live failures on 2026-11-19 had these causes. Scan new code for them before a live run (`docs/skills.md` section 15).

---

## 9. Sources

- M-Files Developer Portal, gRPC API overview (developer.m-files.com), accessed 2026-11-21.
- M-Files gRPC API reference, version 26.11 (developer.m-files.com/APIs/gRPC-API/), accessed 2026-11-21.
- M-Files COM/.NET API reference (developer.m-files.com/APIs/COM-API/), accessed 2026-11-21.
- Unofficial Python client for the gRPC API (github.com/M-Files/mfiles-grpc-python), accessed 2026-11-21.
- M-Files product updates, January and February 2026 (community.m-files.com), on gRPC transition for on-premises customers.
- M-Files Custom Agents announcement, June 2026 (m-files.com press release).
- Project notes, 2026-11-11 to 2026-11-21.
- Repo: `docs/PRD.md` (D62, D63, D64), `docs/stepsTodemo.md`, `docs/PROGRESS.md` reports to 2026-11-21 14:25, `docs/skills.md` sections 14 and 15.
