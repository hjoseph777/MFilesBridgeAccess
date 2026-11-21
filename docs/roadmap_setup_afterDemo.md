# Roadmap: setup after the demo

Status: draft by Claude, 2026-11-19. Not part of the PRD. No PRD change is made by this file.
Owner of decisions: Harry. The VS Code AI builds. Claude scopes, verifies and keeps the tracker.
Style: short sentences, one action per step. Labels: **Confirmed** (checked), **Documented** (M-Files source, not tested), **Not verified**.

## 0. Rule for this roadmap

The Acme demo comes first. Nothing here starts before the demo is done. The demo runs on the proven COM pipeline, in the classic M-Files Desktop client, against `testVault` (M-Files 26.10, on-premises, assumed).

## 1. Order at a glance

| Stage | Title | Why this order |
|---|---|---|
| 1 | Close the demo and record open items | Clean base before new work |
| 2 | gRPC catalog and read-only spike | Cheap. Answers what COM cannot do |
| 3 | Decisions and PRD changes | The spike result decides them |
| 4 | Hybrid model design (COM plus gRPC) | Needs stage 2 and 3 |
| 5 | Add-in and VAF inventory | Needs a PRD change and stage 3 |
| 6 | Conformity vault read-only scan | Needs stage 5 and the discovery guard change |
| 7 | Trigger pattern catalog | Built from the real vaults in stage 6 |
| 8 | Replicator, Approbation, Acomba, ERP vaults | Same method as stage 6 |
| 9 | AI-assisted vault reuse | Needs 6 to 8 |
| 10 | M-Files server upgrade to 26.11 | A separate project. Needs a full retest |
| 11 | Structure export and import evaluation | Optional. Reduces by-hand work |
| 12 | Production hardening | Recorded separately. Not demo work |

## 2. Stage 1: close the demo and record open items

Entry: the demo is done.

Steps:
1. Run and record the 13b3 live rollback, if it is still open. Counts return to the baseline.
2. Decide what to do with the `ZZ_SPIKE_` test objects (disabled users and logins, one group). Clean them, or write a new baseline.
3. Switch bridge writes off (`BRIDGE_WRITES_ENABLED`). Check it.
4. Harry commits the work. Decide on the evidence files, the gate baselines and `blueprints/acme-demo-1.0.json`.
5. Record the open items below in `docs/PROGRESS.md`.

Open items (all Not verified unless stated):
- The plan fingerprint covers inventory and membership. It does not cover the enabled state of an account.
- The workflow child guard compares child IDs without the workflow ID. Low priority.
- Class removal gives `W_OBJECTS_NOT_CHECKED`. No API member reports the objects of a class.
- The owner path of an owned object type is untested. No object type in `testVault` has one.
- The entry transition is level 2. The "no state" value is unproven.
- `test-apply.ps1` fails 15 cases with `E_API` on a clean copy. Cause unknown.
- Symlink behavior of the output-folder guard is untested. Junctions are tested.

Exit: clean baseline, writes off, work committed, open items recorded.

## 3. Stage 2: gRPC catalog and read-only spike

Goal: learn what the gRPC API can do that COM cannot. No writes.

Facts:
- **Documented:** the M-Files developer portal recommends the gRPC API for new development, especially with AI coding agents.
- **Documented:** COM and the Web Service are layers on top of the same server interface. They expose much, but not all, of it.
- **Documented:** the reference is API 26.11 with 78 services and 712 methods.
- **Documented:** the AI files are `llms.txt`, `methods.txt`, `methods.jsonl` and full-text files. Any page is available as Markdown.
- **Documented:** default port 7766 on-premises, 443 with TLS on Cloud.
- **Documented:** the Admin reference lists `IRPCWorkflowsAdmin` (5 methods), `IRPCViewsAdmin` (1 method, read), `IRPCNamedACLsAdmin` (5), `IRPCLoginsAdmin` (19), `IRPCVaultLoginsAdmin` (17). It names no state actions or triggers.
- **Documented:** the declarative metadata structure services are a preview and are off by default.
- **Not verified:** the 26.11 package against the 26.10 server. The way to enable the endpoint. The authentication type.
- **Confirmed:** Claude could not download the catalog from its own sandbox (proxy refusal). Harry downloads it.

Steps:
1. Harry downloads `mfiles-grpc-api-proto.zip`, `methods.jsonl` and `llms.txt` from the portal. Put them in `docs\reference\grpc\`.
2. Claude scopes the Acme items and the later items against the catalog. Result: a table (item, service, method, write or read, state).
3. Harry installs the Python client in a virtual environment under `local\` (git-ignored). Package: `mfiles-grpc`. Version: try 26.11.0. Record the version and SHA256 in `docs\PROGRESS.md`. Do not commit the package.
4. Use a dedicated M-Files test account. Never store its password in a file, a prompt or a report.
5. Run Step 14b: a read-only script. Connect to `testVault` only. Call read methods only. Print workflow, state and transition names, and the fields for state actions and triggers (names and types).
6. Harry sets one state action (a notification and a separate assignment) by hand on one `ZZ_SPIKE_` workflow state, or picks a read-only reference workflow that already has them.
7. Also find how the API lists installed add-ins and VAF applications (input to stage 5).
8. Answer the five questions:
   - Does the workflow definition message carry state actions and transition triggers?
   - Can a workflow be written, read back and removed?
   - Does the views service write, or only read?
   - What does the declarative metadata structure cover, and is it on?
   - What authentication, version and licence does this machine need?

Language: gRPC is the API. The client package is a thin wrapper, one package per language. All wrappers call the same server methods. **Documented:** C# (`MFiles.Grpc` on NuGet), Python (`mfiles-grpc` on PyPI) and Go (`mfiles-grpc-go`) exist, each generated from the same protos, with the same API version (26.11). Use Python only for the spike. It matches the MCP server. Python can also make write calls, so a later gRPC writer does not need C#. Choose the writer language in stage 4: Python (same as the MCP server) or C# (same as the COM Interop and .NET tools). Two languages double the approvals and the version records.

Exit: the five questions are answered with evidence. The item table exists.

## 4. Stage 3: decisions and PRD changes

Rule: no PRD edit without Harry's word. These are recommendations.

Decisions for Harry:
1. **One writer or two.** Recommendation: COM stays the proven writer. gRPC is added only where COM cannot reach. Reason: a second writer needs its own journal, readback and rollback proof.
2. **Login and vault user on repeat runs.**
   - Option A: rollback disables user and login. The next apply enables both. Needs an "enable" plan action, a fingerprint that covers account state, and a change to CLAUDE.md rule 7 and PRD D55 and D61.
   - Option B: also delete and re-create the login. Needs a reflection check of the delete call and the attach order first.
   - Not verified: how M-Files reattaches an existing vault user to a re-created login.
3. **Named ACL scope.** Default: only the 50,000 EUR "who may sign" rule is in scope. The wider ACL work follows.
4. **Client choice for the future.** The demo uses the classic Desktop. M-Files calls the new Desktop its primary focus. The new Desktop needs the gRPC protocol on self-hosted servers.

PRD changes to propose (in this order):
1. A narrow D52 extension for the read-only gRPC spike.
2. D55 and D61 amendment, after decision 2. Done 2026-11-19: D62 replaces D61 (delete-first with disable fallback; no re-enable). Implemented offline in step 16a. The live spike (step 16b) passed on 2026-11-19: Harry confirmed Level 4 for deletion of accounts the bridge created.
3. A new step for the hybrid model, after decision 1.
4. A new slice for the add-in and VAF inventory (stage 5).

## 5. Stage 4: hybrid model design

Goal: COM and gRPC work together under one approval and rollback model.

Design rules (proposal):
1. One journal format and one approval flow for both APIs.
2. A routing table per item: COM first. gRPC only where COM has no member.
3. Each gRPC write item needs the same proof as a COM item: plan, approve, apply, readback, rollback, readback. Maturity level 4 is the target.
4. Pin the client package version. Record the hash.
5. Keep reads and writes apart. The first gRPC items are reads.
6. A failed gRPC call stops the run. It does not fall back to a second API without Harry.

Candidate first writes through gRPC (only if the catalog shows them): workflow state actions, state triggers, views, named ACLs.

Risk: the server applies the same rules to both APIs. A call that the server rejects over COM is probably rejected over gRPC. The gRPC gain is coverage and the AI-readable catalog, not wire speed. Our COM calls are not text parsing.

## 6. Stage 5: add-in and VAF inventory

Needs a PRD change (stage 3). Rule 7 blocks add-in changes before Phase 9 part B. The inventory is read-only.

Facts:
- The metadata card is a built-in M-Files feature. It is not an add-in.
- **Documented:** VAF attributes include `StateAction` and event handlers. Recurring tasks need a scheduled job and a completed handler.
- **Documented:** in a shared M-Files Cloud environment, only custom code that M-Files has validated can be installed.

Language note (Harry, 2026-11-19): VAF applications and add-ins are .NET code, written in C#. If we ever write one, it is C#. This is separate from the bridge. The bridge and the MCP server stay in Python (and PowerShell for the proven COM scripts). **Documented:** code that runs inside M-Files, such as VAF applications, uses the COM API that M-Files provides to it. It does not use the gRPC client package.

Three levels of understanding (Harry's question, 2026-11-19). No level needs C# to read.

| Level | What we learn | Source |
|---|---|---|
| 1. List | Which add-ins and VAF apps exist, and their configuration | The server and Admin configuration. The API route is Not verified. |
| 2. Attachment points | Where each one acts: workflow state, event handler, class | Workflow state actions, event handler lists, metadata card configuration |
| 3. Behavior | What the code does | The source code. Only for code we own (for example MailGateway), read-only. |

Level 2 clues:
- **Documented (community answer):** when a VAF app with a `StateAction` is installed, M-Files adds a script to the state's Actions tab (Run script). The state shows that a VAF app acts there.
- **Documented:** the structure export contains event handlers and metadata card configurations as they are. Aliases or GUIDs link a card section to a class or property. Whether the export is readable as plain text is Not verified.
- The metadata card is built-in configuration, not an add-in.

Plan: aim at levels 1 and 2 first. Add level 3 only for our own apps, with source. For customer vaults, levels 1 and 2 are enough.

Steps:
1. Define what the inventory lists: installed add-ins, VAF applications, scripts and event handlers, and what each attaches to.
2. List only. Do not copy code into reports or blueprints (rules 6 and 12).
3. Add the result to the discovery output (`local\discovery\`). Claude reads it. The VS Code AI does not.
4. Open question for the 14a reflection and the gRPC catalog: how do the COM API and the gRPC API list installed add-ins and VAF applications? Both reports must answer it.

## 7. Stage 6: Conformity vault read-only scan

Goal: a real vault shows the real triggers, scripts and add-ins.

Rules:
- Rule 12: no customer blueprint, name or rule in the repo.
- Rule 1: reference vaults are read-only.
- Output stays in `local\` (git-ignored).
- Extract abstract patterns only.

Steps:
1. Check that the discovery script accepts a vault other than `testVault`. It may need a narrow PRD extension. Not verified.
2. Read a sample of the vaultDNA output. Its format is unknown to Claude.
3. Run a read-only discovery on a Conformity copy.
4. Claude reads the output. Write the patterns (not the names) in a catalog.
5. Update the item sizes in this roadmap.

## 8. Stage 7: trigger pattern catalog

Every time-based trigger answers four questions:

| Question | Examples |
|---|---|
| What starts the clock? | A date property. The time the object entered a state. |
| What condition fires? | N days after. N days before. A property value. |
| What happens? | A state change. A notification. An assignment. |
| Who is told? | A named group. The owner. A person in a property. |

Rules:
- The blueprint carries a typed pattern. It does not carry free text.
- The bridge does not read meaning. A trigger outside the catalog is refused and marked "configured by hand".
- **Documented:** an automatic transition can use a date property with a day offset in its trigger. M-Files evaluates the trigger every 60 minutes and every time the object changes. Editing the date fires the check at once.
- Demo trick for later demos: set the date property 31 days back.
- Not verified: whether the API exposes the time condition.

## 9. Stage 8: other vaults

Order (Harry): Replicator, then Approbation (vision), Acomba (Tergos) and the ERP vaults.
Same method as stage 6. One vault at a time. Update the catalog after each.
Acomba feeds invoices to a third party through an API call. Treat it as a special case.

## 10. Stage 9: AI-assisted vault reuse

Goal: Claude proposes a blueprint from a real vault's patterns. A person approves. The bridge applies.
Needs stages 6 to 8. The AI writes the blueprint. The deterministic scripts check, plan, apply, read back and roll back. A person approves.

### M-Files Design Pattern Knowledge Library

Store reusable, abstract M-Files design patterns here. Record the problem, alternatives, trade-offs and recommendation. Do not include customer names, blueprints or customer-specific rules.

#### Pattern: Same-Type Lookup Relationships

**Problem**

M-Files does not naturally support metadata synchronization or property following between objects of the same object type, such as a Document-to-Document relationship. This statement and the alternatives below are recorded from the request and are not independently verified here.

### Discovered Alternatives

#### Option 1 - Client Registry Override

**Registry**

```text
HKEY_LOCAL_MACHINE\SOFTWARE\Motive\M-Files\<version>\Client\Common\<vault name>\MetadataSync\FollowObjectTypeLocalLookups = 1
```

**Purpose**

Allows the Classic Desktop Client to follow lookup values to objects of the same object type.

**Advantages**

- Fast deployment.
- No vault redesign.

**Limitations**

- Client-side dependency.
- Must exist on every workstation.
- Adds operational overhead.
- Less suitable for standardized Xerox-style deployments.
- Not the preferred long-term architecture.

**Reference (supplied, not independently checked):** [M-Files Office Add-In - Lookup values from another document](https://empower.m-files.com/article/M-Files-Office-Add-In-Lookup-values-from-another-document)

#### Option 2 - Metadata Duplication Pattern

Store the needed metadata directly on the current object.

**Example**

```text
Document
  Vendor
  Cost Center
  Project
```

**Advantages**

- Simple.
- No client configuration.

**Limitations**

- Duplicate metadata.
- Synchronization challenges.
- Weaker governance.

Use this only when the metadata truly belongs to the current object.

#### Option 3 - Dedicated Object Pattern (Preferred)

Create a dedicated object type instead of relying on Document-to-Document relationships.

**Examples**

```text
Document -> Project
Document -> Vendor
Document -> Invoice Header
```

**Advantages**

- Clean relational model.
- Consistent with standard M-Files modeling practices.
- Discovery-friendly.
- Supports impact analysis.
- Easier for AI-assisted reuse reasoning.

**Disadvantage**

- Requires more initial design effort.

**Recommendation:** Prefer this architecture whenever possible.

### Future AI-Assisted Reuse Usage

The planned AI-Assisted Vault Reuse engine should capture these patterns as reusable architecture knowledge. Future AI reasoning should answer:

- How was this problem solved in previous vaults?
- What alternatives were used?
- What are the trade-offs?
- Should this pattern be reused in the new deployment?

This knowledge belongs in the **Pattern Library**, not in **Discovery**, **Impact Analysis** or **Provisioning**. It describes implementation architecture, not vault structure.

**Status:** Future VaultDNA / AI-Assisted Reuse Knowledge  
**Priority:** Medium  
**Dependency:** None

## 11. Stage 10: M-Files server upgrade to 26.11

A separate project. Do not do it before or during the demo.

Why:
- **Documented:** the COM API needs the same API version on the client as on the server.
- Every level 4 result was proven on 26.10.

Steps:
1. Install the new Interop DLL that matches the server. Do it in a test environment first.
2. Rerun the full test chain: offline gates, then a live cycle for each proven item.
3. Read back every proven item again. Update the maturity levels.
4. Decide the client: classic Desktop or new Desktop.
5. Check that the new client needs gRPC on the server, and that it is on.

## 12. Stage 11: structure export and import

Idea: prepare the by-hand items once in a reference vault (views, metadata card sections, tool tips). Export a structure package. Import it into `testVault` for each rehearsal.

Facts:
- **Documented:** the Admin export has a Structure tab. It exports event handlers and metadata card configurations as they are. Use aliases or GUIDs, because metadata element IDs can differ between vaults.
- **Documented:** an import creates a report of all changes to the target structure.
- **Documented:** an import can mark values as deleted in the target vault.

Cautions:
- An import has no bridge approval, journal or rollback.
- It could remove items the bridge created.
- Not verified: whether the API can run an import. It is documented as an Admin action.

Steps: check for API members (reflection). Test in `testVault` only. Harry reviews the import report before accepting.

## 13. Stage 12: production hardening

Recorded separately. Not demo work. Examples: plan fingerprint review, workflow child-ID guard, upgrade behavior across versions, real-person user names (excluded by the D52 extensions today), object data and documents (the bridge handles structure, not content).

## 14. Pending answers from Harry

1. The four answers for the 30-day expiry case: the date property, the target state, the recipients, the action.
2. Option A or B for login and vault user reuse.
3. Whether named ACLs beyond the 50,000 EUR rule are in scope.
4. The date of the demo to Michel.
5. Package only, or also the server, when "update M-Files" was said. Default: package only. See stage 10.

## 15. Sources

M-Files Developer Portal: the APIs overview, the gRPC API, the COM/.NET API, the Vault Application Framework and the Administration reference. M-Files user guide and support articles: workflow state actions, state transition triggers, Convert to PDF, export and import of structure. M-Files Community product updates (2026). The NuGet page for `MFiles.Grpc`.
