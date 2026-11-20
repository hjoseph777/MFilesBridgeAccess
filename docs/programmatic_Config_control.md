# Programmatic_Config_Control.md

# Programmatic Configuration Control
## MCP Bridge Metadata Card Configuration Administration

Version: 1.0
Status: Discovery / Technical Validation Initiative
Owner: Harry Joseph

---

# Executive Summary

This initiative investigates whether the MCP Bridge can programmatically administer M-Files Metadata Card Configuration (MDCC), specifically Property Groups and Rules, through the same underlying configuration layer used by M-Files Admin.

The goal is not to assume writability or non-writability.

The goal is to prove or disprove programmatic control using the same evidence-based methodology already used for security administration, workflow administration, validation, rollback, and delete-first rollback.

Success would establish the bridge's ability to administer not only:

- Security
- Metadata Structure
- Workflows

but also:

- Configuration Layer Administration

which represents a significant step toward AI-assisted vault provisioning.

---

# Problem Statement

The ACME certification requirements (Section 1.4.2 Organizing Information) require logical sections on metadata cards:

- General Information
- Responsible Persons
- Contract Life Cycle

Current understanding:

- Metadata Card Configuration stores Property Groups and Rules.
- M-Files Admin exposes an Advanced tab showing JSON.
- Property Groups are represented as JSON-backed configuration.
- The supported programmatic read/write path is not yet proven.

Example observed JSON:

```json
[
  "Account Payable"
]
```

This strongly suggests configuration is data-driven and may be accessible through a configuration storage mechanism.

---

# Strategic Importance

Metadata Card Configuration sits under:

Configurations
 -> Metadata Card
    -> Configuration
       -> Property Groups
       -> Rules

This location is significant because the Configurations hierarchy functions as the control center of the vault.

Other areas include:

- Advanced Vault Settings
- Custom Vault Data
- Federated Authentication
- Intelligence Services
- External Repositories
- Property Calculator v2
- SQL Query Vault Application

If the bridge can safely read, interpret, validate, modify, and roll back Metadata Card Configuration, then the same architectural pattern may later be applied to other JSON-backed configuration domains.

---

# Current Evidence

## Confirmed

- Metadata Card Configuration exists.
- Property Groups exist.
- Rules exist.
- Advanced JSON view exists.
- Administrators can manually save configuration.
- Configuration is JSON-backed.

## Not Yet Confirmed

- Storage location.
- Configuration namespace.
- Read API.
- Write API.
- Rollback mechanism.
- Metadata structure version impact.
- COM access method.
- gRPC access method.
- Named Value Storage access method.

## Sana Learning Confirmation

Sana training content confirms:

- Metadata Card Configuration is JSON-based.
- Metadata Card Configuration can be edited through the Advanced tab.

Sana does NOT confirm:

- COM write access.
- REST write access.
- Named Value Storage write access.
- gRPC write access.

Therefore writability remains an active investigation item.

---

# ACME Mapping

## Service Agreement

### General Information

- Contract Name
- Contract Number
- Customer
- Region
- Subject
- Contract Value
- Description

### Responsible Persons

- Contract Owner
- Reviewer(s)
- Signer
- External Signer

### Contract Life Cycle

- Document Date
- Effective Date
- Expiration Date

## NDA

### General Information

- Contract Name
- Contract Number
- Customer
- Description

### Responsible Persons

- Employee
- Reviewer(s)

### Contract Life Cycle

- Document Date
- Effective Date

---

# Validation Philosophy

D56 principles apply.

The bridge claims only capabilities that are proven.

Possible outcomes:

## Outcome A

Programmatic read and write are proven.

Result:

- Level 4 achievable.
- Fully automated configuration administration.

## Outcome B

Read-only access proven.

Result:

- Discovery supported.
- Configuration authored manually.
- Limitation documented.

## Outcome C

Configuration inaccessible.

Result:

- Manual administrator step required.
- Boundary documented.

All outcomes are acceptable if supported by evidence.

---

# Safe Architecture

The bridge must NEVER edit configuration JSON directly without protection.

## Required Safety Controls

### 1. Snapshot

Capture complete configuration before modification.

Example:

```text
metadata-card.before.json
```

### 2. Parse Validation

Verify:

- Valid JSON
- Expected schema
- Required nodes exist

### 3. Mutation Validation

Apply modifications in memory only.

Validate again.

### 4. Commit

Write configuration.

### 5. Immediate Readback

Retrieve configuration again.

Compare expected vs actual.

### 6. Rollback Readiness

Preserve original snapshot.

### 7. Rollback Command

Restore original payload.

### 8. Rollback Verification

Read configuration again.

Verify exact restoration.

---

# Proposed Level Framework

## Level 0

Unknown.

## Level 1

Configuration location identified.

## Level 2

Read access proven.

## Level 3

Round-trip proven.

Read
-> Save unchanged
-> Readback

## Level 4

Modification proven.

Read
-> Modify
-> Save
-> Readback
-> Rollback
-> Readback

---

# Recommended Discovery Sequence

## Probe A

Identify configuration storage.

Candidates:

- COM
- Named Value Storage
- Admin Configuration APIs
- gRPC Configuration APIs

## Probe B

Retrieve raw Property Group JSON.

## Probe C

Compare retrieved JSON against Admin UI Advanced tab.

## Probe D

Perform no-op save.

## Probe E

Create test property group.

Example:

```text
ZZ_SPIKE_GROUP
```

## Probe F

Validate visibility.

Open M-Files Client.

Confirm group appears.

## Probe G

Rollback.

Remove test group.

Confirm restoration.

---

# Failover Strategy

Because configuration JSON is sensitive, every write operation must be journaled.

Required artifacts:

- Before snapshot
- After snapshot
- Diff report
- Validation report
- Rollback package

Bridge must refuse modification when:

- JSON cannot be parsed.
- Schema cannot be validated.
- Readback does not match expectation.
- Rollback snapshot is unavailable.

Automatic rollback should be available whenever post-write verification fails.

---

# Success Criteria

Success is achieved when the bridge can:

1. Locate Metadata Card configuration.
2. Read configuration.
3. Parse configuration.
4. Explain configuration.
5. Modify Property Groups.
6. Save configuration.
7. Read back configuration.
8. Verify client visibility.
9. Roll back configuration.
10. Verify restoration.

This establishes Metadata Card Configuration Administration as a first-class MCP Bridge capability and provides the foundation for future administration of additional JSON-backed M-Files configuration applications.
