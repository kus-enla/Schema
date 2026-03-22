# Schema — Business Model IP Protection

Schema is a Stacks smart contract that provides immutable, on-chain timestamping and registry management for innovative business frameworks, operational models, and process patents. By recording a cryptographic hash of a business schema to the blockchain before market entry, founders and organizations establish verifiable prior art and proof of creation without disclosing the full contents of their intellectual property.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Contract Architecture](#contract-architecture)
  - [Constants](#constants)
  - [Data Variables](#data-variables)
  - [Data Maps](#data-maps)
- [Public Functions](#public-functions)
- [Read-Only Functions](#read-only-functions)
- [Error Reference](#error-reference)
- [Installation](#installation)
- [Testing](#testing)
- [Deployment](#deployment)
- [Usage Examples](#usage-examples)
- [Security Considerations](#security-considerations)
- [License](#license)

---

## Overview

Traditional IP protection for business models and operational frameworks is slow, expensive, and geographically limited. Schema solves this by providing a permissionless, censorship-resistant registry on the Stacks blockchain. A SHA-256 hash of the framework document is anchored to a specific block height, creating an authoritative timestamp that predates any future competing claims.

The contract manages the full lifecycle of a business schema registration:

- Initial registration with fee payment and hash-based uniqueness enforcement
- Mutable metadata updates while the content hash remains immutable
- Ownership transfers with a recorded history
- Licensing with configurable royalty rates, exclusivity, and expiry
- Dispute filing and resolution by a neutral contract administrator

---

## Features

**Immutable Timestamping**
Each schema is anchored to the Stacks block height at the moment of registration. Block height serves as a trustless, tamper-proof timestamp that can be correlated to wall-clock time via Stacks block data.

**Content-Hash Uniqueness**
A SHA-256 digest of the full framework document is stored and indexed. The contract rejects any registration attempt that presents a hash already present in the registry, preventing duplicate claims.

**Ownership Transfers**
Schema ownership can be transferred to any other principal. The contract keeps a rolling history of the last five transfers per schema, including the sender, recipient, and block height of each transfer.

**Flexible Licensing**
Schema owners can issue licenses to other principals. Each license record includes a royalty rate in basis points, an optional expiry block, an exclusivity flag, and an active/inactive status. License validity can be checked on-chain at any time.

**Dispute Resolution**
Any principal (other than the current schema owner) can file a dispute against a schema by submitting an evidence hash and description. The contract owner acts as an arbitrator and can uphold or reject disputes. An upheld dispute automatically revokes the schema.

**Registry Statistics**
Global counters track total registered schemas, total licenses issued, and the current nonce values for all entity types.

---

## Contract Architecture

### Constants

| Constant | Value | Description |
|---|---|---|
| `CONTRACT-OWNER` | `tx-sender` at deploy time | Address that receives registration fees and arbitrates disputes |
| `REGISTRATION-FEE` | `u500000` (0.5 STX) | Fee in micro-STX required to register a schema |
| `STATUS-ACTIVE` | `u1` | Schema is live and usable |
| `STATUS-PENDING` | `u2` | Reserved status code |
| `STATUS-REVOKED` | `u3` | Schema has been revoked and cannot be reactivated |
| `DISPUTE-OPEN` | `u1` | Dispute has been filed and awaits resolution |
| `DISPUTE-RESOLVED` | `u2` | Dispute was upheld by the contract owner |
| `DISPUTE-REJECTED` | `u3` | Dispute was rejected by the contract owner |

### Data Variables

| Variable | Type | Description |
|---|---|---|
| `schema-nonce` | `uint` | Monotonically increasing counter used to generate schema IDs |
| `license-nonce` | `uint` | Monotonically increasing counter used to generate license IDs |
| `dispute-nonce` | `uint` | Monotonically increasing counter used to generate dispute IDs |
| `total-registered` | `uint` | Cumulative count of all registered schemas |
| `total-licensed` | `uint` | Cumulative count of all licenses ever issued |

### Data Maps

**`schemas`**
The primary registry. Keyed by `schema-id`. Stores the owner principal, title, category, content hash, description, status, registration block height, last-updated block height, license count, and transfer count.

**`owner-schemas`**
An index keyed by principal that returns a list of up to 50 schema IDs owned by that address. Updated on registration and on each ownership transfer.

**`hash-index`**
A uniqueness index keyed by `content-hash` that maps to the associated `schema-id`. Used to reject duplicate registrations and support lookup by hash.

**`licenses`**
Keyed by `license-id`. Stores the associated schema ID, licensee, grantor, expiry block height (0 for perpetual), issuance block height, royalty in basis points, exclusivity flag, and active flag.

**`schema-licenses`**
An index keyed by `schema-id` that returns a list of up to 20 license IDs associated with that schema.

**`disputes`**
Keyed by `dispute-id`. Stores the schema ID, claimant, respondent, evidence hash, description, status, filing block height, resolution block height, and resolution note.

**`schema-disputes`**
An index keyed by `schema-id` that returns a list of up to 10 dispute IDs associated with that schema.

**`transfer-history`**
Keyed by `schema-id`. Stores a rolling list of up to 5 transfer records, each containing the previous owner, new owner, and block height of the transfer.

---

## Public Functions

### `register-schema`

```
(register-schema
  (title        (string-ascii 100))
  (category     (string-ascii 50))
  (content-hash (string-ascii 64))
  (description  (string-ascii 256))
)
```

Registers a new business schema on-chain. The caller must transfer `REGISTRATION-FEE` (0.5 STX) to the contract owner as part of this call. The `content-hash` must be the SHA-256 hex digest of the full framework document and must not already exist in the registry. All string parameters must be non-empty. The current block height is recorded as the authoritative timestamp.

Returns `(ok schema-id)` on success.

---

### `update-schema`

```
(update-schema
  (schema-id   uint)
  (category    (string-ascii 50))
  (description (string-ascii 256))
)
```

Allows the schema owner to update the `category` and `description` fields of an active schema. The `content-hash` is permanently immutable after registration and cannot be changed through any function. Only the current owner of the schema may call this function.

Returns `(ok true)` on success.

---

### `transfer-schema`

```
(transfer-schema (schema-id uint) (new-owner principal))
```

Transfers ownership of a schema from the caller to `new-owner`. The schema must be active. The new owner cannot be the same as the current owner. A transfer record is appended to the schema's transfer history (up to 5 entries are retained). The new owner's `owner-schemas` index is updated automatically.

Returns `(ok true)` on success.

---

### `revoke-schema`

```
(revoke-schema (schema-id uint))
```

Permanently sets the schema status to `STATUS-REVOKED`. A revoked schema cannot be reactivated. This function may be called by either the current schema owner or the contract owner (administrator). Revocation also occurs automatically when a dispute is upheld via `resolve-dispute`.

Returns `(ok true)` on success.

---

### `issue-license`

```
(issue-license
  (schema-id    uint)
  (licensee     principal)
  (expires-in   uint)
  (royalty-bps  uint)
  (is-exclusive bool)
)
```

Issues a license for the specified schema to `licensee`. Only the current schema owner may issue licenses. The schema must be active.

- `expires-in`: Number of blocks from the current block height until the license expires. Pass `u0` for a perpetual license.
- `royalty-bps`: Royalty rate expressed in basis points (0–10000, where 10000 equals 100%). This is recorded for reference; royalty payment mechanics are handled off-chain or by a separate contract.
- `is-exclusive`: Boolean flag indicating whether the license is exclusive.

The licensee cannot be the same principal as the grantor. Returns `(ok license-id)` on success.

---

### `revoke-license`

```
(revoke-license (license-id uint))
```

Deactivates an existing license. Only the original grantor of the license may revoke it. The license must currently be active. Once revoked, `is-license-valid` will return `false` for that license ID.

Returns `(ok true)` on success.

---

### `file-dispute`

```
(file-dispute
  (schema-id     uint)
  (evidence-hash (string-ascii 64))
  (description   (string-ascii 256))
)
```

Files a dispute against a registered schema. Any principal other than the current schema owner may submit a dispute. The `evidence-hash` should be the SHA-256 hex digest of a supporting evidence document stored off-chain. The schema must not already be revoked. Disputes against the same schema can be filed by multiple claimants; each is assigned its own dispute ID.

Returns `(ok dispute-id)` on success.

---

### `resolve-dispute`

```
(resolve-dispute
  (dispute-id      uint)
  (accept          bool)
  (resolution-note (string-ascii 256))
)
```

Resolves an open dispute. This function is restricted to the contract owner. 

- If `accept` is `true`, the dispute status is set to `DISPUTE-RESOLVED` and the associated schema is automatically revoked.
- If `accept` is `false`, the dispute status is set to `DISPUTE-REJECTED` and the schema remains unaffected.

A `resolution-note` is stored on-chain alongside the resolution block height.

Returns `(ok true)` on success.

---

### `verify-hash`

```
(verify-hash (content-hash (string-ascii 64)))
```

Checks whether a given content hash has been registered. If found, returns `(ok schema-id)`. If not found, returns `ERR-SCHEMA-NOT-FOUND`. This is the primary function for third parties to verify prior registration of a business framework without needing a schema ID.

---

## Read-Only Functions

### `get-schema`

```
(get-schema (schema-id uint))
```

Returns the full schema record for the given ID as an optional tuple, or `none` if not found.

---

### `get-schema-by-hash`

```
(get-schema-by-hash (content-hash (string-ascii 64)))
```

Looks up a schema directly by its content hash. Returns the full schema record as an optional tuple, or `none` if the hash has not been registered.

---

### `get-owner-schemas`

```
(get-owner-schemas (owner principal))
```

Returns the list of schema IDs (up to 50) registered to or transferred to the given principal. Returns an empty list if the principal has no schemas.

---

### `get-license`

```
(get-license (license-id uint))
```

Returns the full license record for the given license ID as an optional tuple, or `none` if not found.

---

### `get-schema-licenses`

```
(get-schema-licenses (schema-id uint))
```

Returns the list of license IDs (up to 20) associated with the given schema. Returns an empty list if no licenses have been issued.

---

### `get-dispute`

```
(get-dispute (dispute-id uint))
```

Returns the full dispute record for the given dispute ID as an optional tuple, or `none` if not found.

---

### `get-schema-disputes`

```
(get-schema-disputes (schema-id uint))
```

Returns the list of dispute IDs (up to 10) associated with the given schema. Returns an empty list if no disputes have been filed.

---

### `get-transfer-history`

```
(get-transfer-history (schema-id uint))
```

Returns up to the last 5 ownership transfer records for the given schema. Each record contains the previous owner, new owner, and the block height at which the transfer occurred.

---

### `is-license-valid`

```
(is-license-valid (license-id uint))
```

Returns `true` if the license exists, is active (`is-active` is `true`), and has not expired (either perpetual with `expires-at` of `u0`, or the current block height is less than `expires-at`). Returns `false` otherwise.

---

### `is-schema-active`

```
(is-schema-active (schema-id uint))
```

Returns `true` if the schema exists and its status is `STATUS-ACTIVE`. Returns `false` if the schema does not exist or has been revoked.

---

### `get-registry-stats`

```
(get-registry-stats)
```

Returns a tuple containing registry-wide statistics:

| Field | Description |
|---|---|
| `total-registered` | Total number of schemas ever registered |
| `total-licensed` | Total number of licenses ever issued |
| `schema-nonce` | Current schema ID counter (equals total schemas created) |
| `license-nonce` | Current license ID counter |
| `dispute-nonce` | Current dispute ID counter |

---

### `get-current-height`

```
(get-current-height)
```

Returns the current Stacks block height. Useful for off-chain tooling that needs to convert block heights to approximate wall-clock timestamps.

---

### `get-registration-fee`

```
(get-registration-fee)
```

Returns the current registration fee constant in micro-STX. Callers should query this before calling `register-schema` to ensure they are sending the correct fee amount.

---

## Error Reference

| Error Constant | Code | Trigger Condition |
|---|---|---|
| `ERR-NOT-OWNER` | `u100` | Caller is not the schema owner (legacy alias) |
| `ERR-NOT-AUTHORIZED` | `u101` | Caller is not authorized to perform the action |
| `ERR-SCHEMA-NOT-FOUND` | `u102` | No schema exists for the given ID or hash |
| `ERR-SCHEMA-ALREADY-EXISTS` | `u103` | The provided content hash is already registered |
| `ERR-INVALID-STATUS` | `u104` | The schema or license is not in a state that allows the operation |
| `ERR-INVALID-INPUT` | `u105` | A required string parameter is empty, a value is out of range, or the recipient is the same as the sender |
| `ERR-LICENSE-NOT-FOUND` | `u106` | No license exists for the given ID |
| `ERR-LICENSE-EXPIRED` | `u107` | The license has passed its expiry block |
| `ERR-DISPUTE-NOT-FOUND` | `u108` | No dispute exists for the given ID |
| `ERR-ALREADY-DISPUTED` | `u109` | Reserved for future duplicate-dispute prevention logic |
| `ERR-NOT-CONTRACT-OWNER` | `u110` | The function is restricted to the contract owner |
| `ERR-SCHEMA-REVOKED` | `u111` | The schema has already been revoked |
| `ERR-FEE-TRANSFER-FAILED` | `u112` | The STX transfer for the registration fee failed |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org/) v18 or later (optional, for off-chain tooling)
- [Stacks CLI](https://github.com/hirosystems/stacks.js) (optional, for manual deployments)

### Clone the Repository

```bash
git clone https://github.com/your-org/schema-contract.git
cd schema-contract
```

### Initialize with Clarinet

If starting from scratch, initialize a Clarinet project and add the contract:

```bash
clarinet new schema-contract
cd schema-contract
```

Place the contract source file at `contracts/schema.clar`.

Register the contract in `Clarinet.toml`:

```toml
[contracts.schema]
path = "contracts/schema.clar"
clarity_version = 2
epoch = "2.5"
```

### Verify the Setup

```bash
clarinet check
```

A successful check with no errors confirms the contract is syntactically valid and all referenced types resolve correctly.

---

## Testing

Clarinet provides an integrated test runner using Vitest and the `@hirosystems/clarinet-sdk` package.

### Install Test Dependencies

```bash
npm install
```

### Run Tests

```bash
clarinet test
```

### Run Tests with Coverage

```bash
clarinet test --coverage
```

### Example Test Structure

Place test files under the `tests/` directory. A minimal test for schema registration might look like:

```typescript
import { describe, it, expect } from "vitest";
import { Cl } from "@stacks/transactions";
import { initSimnet } from "@hirosystems/clarinet-sdk";

const simnet = await initSimnet();
const accounts = simnet.getAccounts();
const deployer = accounts.get("deployer")!;
const wallet1 = accounts.get("wallet_1")!;

describe("register-schema", () => {
  it("registers a new schema and returns the schema ID", () => {
    const result = simnet.callPublicFn(
      "schema",
      "register-schema",
      [
        Cl.stringAscii("Subscription Revenue Framework v1"),
        Cl.stringAscii("SaaS"),
        Cl.stringAscii("a".repeat(64)),
        Cl.stringAscii("Innovative tiered subscription model"),
      ],
      wallet1
    );
    expect(result.result).toBeOk(Cl.uint(1));
  });

  it("rejects duplicate content hashes", () => {
    const hash = "b".repeat(64);
    simnet.callPublicFn(
      "schema",
      "register-schema",
      [
        Cl.stringAscii("Framework One"),
        Cl.stringAscii("Ops"),
        Cl.stringAscii(hash),
        Cl.stringAscii("First registration"),
      ],
      wallet1
    );
    const duplicate = simnet.callPublicFn(
      "schema",
      "register-schema",
      [
        Cl.stringAscii("Framework Two"),
        Cl.stringAscii("Ops"),
        Cl.stringAscii(hash),
        Cl.stringAscii("Duplicate attempt"),
      ],
      wallet1
    );
    expect(duplicate.result).toBeErr(Cl.uint(103));
  });
});
```

---

## Deployment

### Testnet Deployment

1. Configure your testnet account in `settings/Testnet.toml` with a funded address. You can obtain testnet STX from the [Stacks Faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

2. Deploy using the Clarinet CLI:

```bash
clarinet deployments apply --testnet
```

3. Alternatively, use the Stacks CLI directly:

```bash
stx deploy_contract schema.clar schema --testnet \
  --privateKey YOUR_PRIVATE_KEY \
  --nodeUrl https://stacks-node-api.testnet.stacks.co
```

4. After deployment, note the contract address and name (e.g., `ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM.schema`) for use in client integrations.

### Mainnet Deployment

1. Ensure your deployment wallet holds sufficient STX to cover both the transaction fee and the contract deployment cost. Large contracts may require a higher fee estimate.

2. Review all constants, particularly `CONTRACT-OWNER` and `REGISTRATION-FEE`, before deploying. These values are set at deploy time and cannot be changed without redeploying the contract.

3. Generate a deployment plan:

```bash
clarinet deployments generate --mainnet
```

4. Review the generated plan file under `deployments/` and apply it:

```bash
clarinet deployments apply --mainnet
```

5. Verify the deployment on the [Stacks Explorer](https://explorer.hiro.so).

### Post-Deployment Verification

After deploying to any network, verify the contract is functioning correctly by calling a read-only function:

```bash
stx call_read_only_contract_func \
  CONTRACT_ADDRESS schema get-registry-stats \
  --nodeUrl https://stacks-node-api.mainnet.stacks.co
```

The response should return zeroed statistics for a freshly deployed contract.

---

## Usage Examples

### Register a Business Schema

Before calling `register-schema`, generate a SHA-256 hash of your framework document:

```bash
shasum -a 256 my-business-framework.pdf
# a3f1c2d4e5b6a7f8...  (64-character hex string)
```

Then call the contract:

```typescript
const result = await makeContractCall({
  contractAddress: "SP...",
  contractName: "schema",
  functionName: "register-schema",
  functionArgs: [
    stringAsciiCV("Platform Marketplace Flywheel Model"),
    stringAsciiCV("Marketplace"),
    stringAsciiCV("a3f1c2d4e5b6a7f8..."),
    stringAsciiCV("A two-sided marketplace model leveraging network effects"),
  ],
  senderKey: privateKey,
  network: new StacksMainnet(),
  postConditions: [
    makeStandardSTXPostCondition(senderAddress, FungibleConditionCode.Equal, 500000n),
  ],
});
```

### Verify a Hash

```typescript
const result = await callReadOnlyFunction({
  contractAddress: "SP...",
  contractName: "schema",
  functionName: "verify-hash",
  functionArgs: [stringAsciiCV("a3f1c2d4e5b6a7f8...")],
  network: new StacksMainnet(),
  senderAddress: callerAddress,
});
```

### Issue a License

```typescript
const result = await makeContractCall({
  contractAddress: "SP...",
  contractName: "schema",
  functionName: "issue-license",
  functionArgs: [
    uintCV(1),                   // schema-id
    principalCV("SP_LICENSEE"),  // licensee
    uintCV(52560),               // expires-in: ~1 year in blocks
    uintCV(500),                 // royalty-bps: 5%
    falseCV(),                   // is-exclusive: false
  ],
  senderKey: privateKey,
  network: new StacksMainnet(),
});
```

---

## Security Considerations

**Contract Owner Privileges**
The `CONTRACT-OWNER` is set to the deployer's address at deployment time and is immutable. This address can revoke any schema and is the sole arbitrator for disputes. Deployers should secure the corresponding private key with the same rigor applied to multisig or administrative keys.

**Registration Fee**
The 0.5 STX registration fee is transferred directly to `CONTRACT-OWNER` during the `register-schema` call. If the STX transfer fails, the entire transaction reverts and no schema is written.

**Content Hash Responsibility**
The contract stores and indexes a SHA-256 hash but does not validate that the hash is correctly computed or that the underlying document exists. Registrants are responsible for producing an accurate hash and preserving the original document off-chain.

**Owner-Schema Index Capacity**
The `owner-schemas` index stores a maximum of 50 schema IDs per principal. Principals who need to manage more than 50 schemas must use separate addresses. Similarly, per-schema license lists are capped at 20 and per-schema dispute lists at 10.

**Transfer History Rollover**
The transfer history retains only the last 5 transfers per schema. Historical transfers beyond this limit are not recoverable from on-chain state. Off-chain indexers should track `transfer-schema` transactions independently if a complete audit trail is required.

**No Royalty Enforcement**
The `royalty-bps` field in a license record is informational only. The contract does not enforce royalty payments. Parties relying on royalty terms must implement payment enforcement at the application layer or through a separate escrow contract.

**Dispute Centralization**
The dispute resolution mechanism is centralized around a single `CONTRACT-OWNER` address. This is a deliberate design choice for simplicity but introduces a trust assumption. Parties should evaluate whether this trust model is acceptable for their use case before relying on the dispute system for enforcement.

---

## License

This project is released under the MIT License. See `LICENSE` for the full text.