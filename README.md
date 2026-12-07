# AVAIN

**AVAIN** — Know your cryptography. Prepare for what's next.

**Pronunciation:** Ah-vine  
**Meaning:** Finnish for "key"  
**Tagline:** Know your cryptography. Prepare for what's next.

---

## A. Project overview

AVAIN is an experimental application-layer registry that helps users and smart contracts **declare** their cryptographic capabilities, **discover** compatibility, and **coordinate** cryptographic migration through programmable policy evaluation powered by TapeOut on X Layer Mainnet.

It is not a wallet, not a signature-verification system, and not a replacement for X Layer consensus or externally owned accounts. AVAIN tracks what accounts and contracts *claim* to support, validates those claims against programmable policies, and coordinates migration — but the underlying keys and cryptographic material remain under user control.

**Designed for:** developers building on X Layer who need to discover cryptographic scheme compatibility, coordinate migrations between schemes, and enforce policy-driven transitions on chain.

---

## B. Problem statement

Blockchain accounts and smart contracts currently lack a standardized way to declare and discover supported cryptographic schemes. This creates several interlocking challenges:

- **Fragmented visibility:** No on-chain registry makes it easy to discover which cryptographic schemes an account or contract declares support for.
- **Compatibility uncertainty:** Determining whether an account and a contract have compatible declared capabilities requires ad-hoc, application-specific logic.
- **Migration coordination:** Transitions between cryptographic schemes require coordinated on-chain state changes that are currently isolated and opaque.
- **Policy enforcement:** Migration decisions lack a consistent, programmable framework; policy is scattered or absent.

These problems are especially acute for applications that must support multiple cryptographic standards, rotate key versions, or verify that a migrating account maintains adequate capability coverage.

---

## C. Our solution

AVAIN addresses these challenges through an **on-chain registry** and **migration coordination system** consisting of five deployed smart contracts and a TapeOut-based policy circuit.

### Main features

| Feature | Description |
|---|---|
| **Cryptographic scheme registry** | SchemeRegistry maintains the canonical catalogue of supported schemes with strength levels 1–100. |
| **Account capability declarations** | CapabilityRegistry stores declared capabilities for externally owned accounts. |
| **Smart contract capability declarations** | CapabilityRegistry also stores declared capabilities for contract addresses. |
| **Account-to-contract compatibility checks** | CompatibilityLib evaluates whether an account's declared capabilities intersect with a contract's requirements. |
| **TapeOut-based migration policy evaluation** | Migration policy is evaluated through a 10-gate NAND circuit deployed via TapeOutPolicyGate. |
| **Migration request, execution and cancellation** | MigrationManager coordinates the full lifecycle: request → policy evaluation → execution → key version bump. |
| **Key version tracking** | Each successful migration increments the key version, stored on chain. |
| **On-chain activity history** | ActivityLog records relevant migration and registration events as a 256-entry ring buffer. |

---

## D. Ideation and design rationale

The central idea is that **cryptographic capability information should be discoverable** and **migration decisions should be coordinated through transparent, programmable rules** rather than fragmented declarations and isolated application logic.

An on-chain registry combined with TapeOut-based policy evaluation is useful because:

- **Discoverability:** Any party can query the registry to see which schemes an account or contract supports.
- **Programmable policy:** Migration decisions are enforced by on-chain bytecode (the TapeOut circuit), not by off-chain assumptions.
- **Separation of concerns:** Registration is a declaration; policy evaluation is a separate on-chain step. The UI keeps these two concepts distinct.
- **TapeOut integration:** The 10-gate NAND circuit is the authoritative policy evaluator. Its result determines whether a migration proceeds — not application logic.

**Why separate declaration from evaluation?** A declaration (registering a scheme) does not prove that the account implements it, uses it securely, or controls the key. AVAIN verifies the *policy decision* on chain and keeps the distinction clear in the UI.

Two facts shaped the design:

1. **TapeOut is not deployed on X Layer testnet (1952).** `eth_getCode` at the factory returns `0x` there and bytecode on mainnet (196). AVAIN targets mainnet and proves correctness on an Anvil fork of mainnet instead of pretending a testnet integration exists.
2. **Every existing X Layer processor is fully minted** (`minted == supplyCap`), so AVAIN creates its own TapeOut processor to obtain the NAND transistors its policy circuit burns.

Both are documented with reproducible `cast` commands in [BUILD_PLAN.md](./BUILD_PLAN.md).

---

## E. How AVAIN works

The application flow follows a strict eight-step lifecycle:

1. **Cryptographic schemes are registered** in SchemeRegistry. Each scheme receives a strength level 1–100.
2. **Accounts and smart contracts declare** their supported schemes through CapabilityRegistry. The declaration is a claim — it does not independently prove implementation or control.
3. **AVAIN checks declared compatibility** between an account and a contract using CompatibilityLib. This evaluates whether the intersection of declared capabilities is non-empty.
4. **When migration is requested**, MigrationManager performs structural validation and defers to policy evaluation.
5. **The policy evaluation is enforced** through TapeOutPolicyGate and the deployed TapeOut processor/circuit. The circuit evaluates a 10-gate NAND function with 6 inputs and 1 output.
6. **A permitted request** can proceed through the migration lifecycle: it is stored as `Pending` until execution.
7. **At execution**, the migration policy is evaluated **again** before the migration is applied and the key version is updated. This double-evaluation (request + execution) is a safety feature — a successful request does not automatically execute.
8. **ActivityLog** records the on-chain event for audit and history.

> **Critical:** Migration requests and migration execution are **separate stages**. A successful request does not automatically execute a migration. The policy is re-evaluated at execution time, and only if the result is allow does the migration proceed.

---

## F. TapeOut integration

This section is especially important for hackathon judges.

AVAIN uses TapeOut for **programmable migration-policy evaluation**. The integration is concrete, not decorative:

- **The deployed TapeOut processor** (`0x982da42EE08E34986f75340815e596B0Eb8277E8` on Mainnet) hosts the NAND-transistor circuit.
- **The TapeOutPolicyGate** (`0x8D8084251199C4f58450FB031C8f43f6f309c71a`) is the only caller authorized to invoke the policy circuit during migration. It pins the circuit's keccak256 digest in its constructor — deployment reverts if the on-chain circuit bytes differ.
- **Policy evaluation flow:** When MigrationManager requests a migration, TapeOutPolicyGate forwards the six policy bits to the TapeOut processor. The circuit evaluates the 10-gate NAND function and returns an allow/deny result. This result is stored as `Pending`. At execution time, the policy is evaluated **again**. Only if both evaluations return allow does the migration proceed.
- **The circuit's result influences whether a migration is permitted.** The six policy bits are: `toRegistered ∧ permitted ∧ fromRegistered ∧ stateValid ∧ (¬isDowngrade ∨ downgradeAllowed)`. If any bit fails, the migration is stored as `Denied` and cannot execute.
- **Local test double:** The project also includes a local NAND processor (`tools/policy-circuit.mjs`) that simulates the circuit offline. It is used for self-verification and fork rehearsal, not for on-chain policy decisions.

> **Do not describe TapeOut as a decorative integration.** The circuit is the authoritative on-chain policy evaluator. Its result is binding.

> **Do not claim that TapeOut verifies cryptographic signatures.** It evaluates a logical combination of registry-derived facts. The circuit does not — and cannot — independently verify signatures or cryptographic implementation.

---

## G. Smart contract architecture

The five deployed contracts and their responsibilities:

| Contract | Responsibility |
|---|---|
| **SchemeRegistry** | Maintains the canonical cryptographic scheme catalogue. |
| **CapabilityRegistry** | Stores declared cryptographic capabilities for accounts and contracts. |
| **MigrationManager** | Coordinates migration requests, execution, cancellation and policy enforcement. |
| **TapeoutPolicyGate** | Connects migration policy evaluation to the TapeOut processor and circuit. |
| **ActivityLog** | Records and exposes relevant on-chain activity as a 256-entry ring buffer. |

### Supporting libraries/modules

| Module | Description |
|---|---|
| **CompatibilityLib** | Evaluates whether an account's declared capabilities intersect with a contract's requirements. |
| **PolicySpec** | The 70-byte netlist, shape and digest that defines the circuit's logical function. |

All contracts are built with **Solidity ^0.8.24** and depend on **OpenZeppelinContracts ^5.1.0** for standard primitives.

The contracts were **deployed to X Layer Mainnet (chain ID 196)** and verified with 42 post-deployment checks passed, 0 failed.

---

## H. Mainnet deployment

The project has been successfully deployed and verified on **X Layer Mainnet**.

### Network details

| Property | Value |
|---|---|
| **Network** | X Layer Mainnet |
| **Chain ID** | `196` |
| **Native currency** | OKB |
| **Explorer** | <https://www.okx.com/web3/explorer/xlayer> |

### Confirmed deployment addresses

| Deployed component | Mainnet address |
|---|---|
| **ActivityLog** | `0x3281Eb210b6cF2c35DdC8D785813012f1B51aF42` |
| **SchemeRegistry** | `0xe36BB058a7C0b6bdEFB92545A3eE2b137411dA0f` |
| **CapabilityRegistry** | `0x2EA9d158b7A602912f1aeC0703D38FeAdc1b3522` |
| **TapeOut Processor** | `0x982da42EE08E34986f75340815e596B0Eb8277E8` |
| **Transistors** | `0x1ac992794a963D8c6f5E5c17381862FEb3406cb5` |
| **TapeoutPolicyGate** | `0x8D8084251199C4f58450FB031C8f43f6f309c71a` |
| **MigrationManager** | `0x2a60d15fD3B064215e090128d8fb4b994C1f9866` |

**TapeOut Circuit ID:** `1`

All addresses are ready for copy-and-paste. Where practical, they link to their X Layer Explorer pages. The deployment and wiring verification completed successfully, with **42 verification checks passed and 0 failed**.

> **Important:** The contracts have **not been independently audited**. They are production-deployed but experimental.

---

## I. Technology stack

Inspect the repository; the following technologies are actually used:

| Technology | Purpose |
|---|---|
| **Solidity** | Smart contract language |
| **Foundry** | Contract build, test, and deployment framework |
| **OpenZeppelin** | Contract security libraries (^5.1.0) |
| **TapeOut** | Programmable policy circuit |
| **X Layer** | Layer-2 network (chain ID 196) |
| **Next.js 14.2** | Frontend framework with App Router |
| **JavaScript** | Client and server logic |
| **Tailwind CSS 3** | Styling |
| **shadcn/ui** | UI components |
| **wagmi 2** | Wallet and contract interaction |
| **viem 2** | TypeScript Ethereum library |
| **GitHub** | Version control |
| **Vercel** | Frontend hosting (if deployed) |

---

## J. Application pages

The frontend routes and their purpose:

| Route | Purpose |
|---|---|
| **`/`** | Landing page — project overview and entry point |
| **`/overview`** | Registry overview and activity summary |
| **`/accounts`** | Account capability discovery — list accounts and their declared schemes |
| **`/accounts/[address]`** | Account details — shows declared capabilities for a specific address |
| **`/contracts`** | Smart contract capability discovery — list contracts and their declared schemes |
| **`/compatibility`** | Account-to-contract compatibility checks — evaluate compatibility between a selected account and contract |
| **`/migration`** | Migration workflow — initiate and track migration requests |
| **`/activity`** | On-chain activity history — view recorded events from ActivityLog |

Each route is built with Next.js 14 App Router and consumes contract data via wagmi/viem.

---

## K. Local setup and reproduction

### Prerequisites

- [Node.js](https://nodejs.org/) 18+ (recommended: Node 20)
- [Foundry](https://getfoundry.sh/) 1.4+ (Foundry 1.4.1 referenced in project)
- Git

### Clone and install

```bash
git clone https://github.com/JemimahEkong/AVAIN.git
cd AVAIN
npm install
```

### Environment configuration

Copy the mainnet example and fill in the required values:

```bash
cp frontend/.env.mainnet.example frontend/.env
```

Edit `frontend/.env` with the following variables (all 7 Mainnet addresses for chain 196 are pre-configured; set `NEXT_PUBLIC_CHAIN_ID=196`):

```
NEXT_PUBLIC_CHAIN_ID=196
NEXT_PUBLIC_MAINNET_RPC=https://rpc.xlayer.tech
# Addresses for chain 196 are already set in .env
NEXT_PUBLIC_WALLETCONNECT_PROJECT_ID=your-walletconnect-project-id
```

> **Never commit `frontend/.env` with real values.** It is gitignored. Only `.env.mainnet.example` with empty placeholders is committed.

### Run the frontend locally

```bash
npm run dev
```

The development server runs at `http://localhost:3005` (ports 3000–3004 are typically occupied in this environment).

### Build for production

```bash
npm run build
```

Compilation passes with lint and type checking. Warnings about `@metamask/sdk encoding` and `pino-pretty` are pre-existing and harmless.

### Run Foundry tests

```bash
cd contracts
foundryup
forge install OpenZeppelin/openzeppelin-contracts@v5.1.0
forge test
```

**Results:** 120 passed, 0 failed, 2 skipped (fork tests requiring real funds).

### Inspect or interact with deployed contracts

Use Foundry or your preferred tool with the Mainnet addresses above. Example:

```bash
cast rpc https://rpc.xlayer.tech --to=0xe36BB058a7C0b6bdEFB92545A3eE2b137411dA0f --method eth_getBalance
```

Configure `X_LAYER_RPC` and contract addresses in your tooling as needed.

### X Layer Mainnet configuration

- Set `NEXT_PUBLIC_CHAIN_ID=196` in `frontend/.env`
- Set `NEXT_PUBLIC_MAINNET_RPC=https://rpc.xlayer.tech`
- All 7 contract addresses are pre-configured for chain 196 in `frontend/.env`

---

## L. Testing and verification

Confirmed project results:

| Test category | Result |
|---|---|
| **Foundry test suite** | 120 passed, 0 failed, 2 skipped (fork tests require real funds) |
| **64 policy input combinations** | Evaluated against the local NAND VM, TapeOutPolicyGate and processor |
| **Allowing policy combinations** | 3 of 64 return an allow result |
| **Mainnet deployment verification** | 42 checks passed, 0 failed |
| **Allowed migration paths** | Tested end-to-end (key version 1 → 2) |
| **Denied migration paths** | Tested; downgrade rejections cannot change registry state |
| **Stale-state rejection** | Tested; requests with expired stateValid bit are refused by the circuit |
| **TapeOut processor and circuit** | Deployed and verified on X Layer Mainnet |

The test suite establishes the following:

- The 10-gate NAND circuit's logical function is correct (64/64 input combinations match the reference predicate, 3 allow).
- Allowed and denied migration paths behave as expected.
- Policy evaluation is enforced at both request and execution stages.
- The on-chain TapeOutPolicyGate correctly forwards to the TapeOut processor.

> **Do not exaggerate:** The tests validate the on-chain policy logic and migration flow. They do not independently verify cryptographic signature correctness or quantum safety.

---

## M. Important limitations and security considerations

AVAIN is an **experimental application-layer registry and migration coordination prototype**. Key limitations:

- **Capability declarations are claims.** They represent what accounts or contracts *say* they support; they do not independently prove cryptographic implementation, security, or key control.
- **Compatibility is based on declared capabilities.** The system evaluates intersection of claims, not actual cryptographic fitness.
- **AVAIN does not replace X Layer consensus or native EOA functionality.** It is an auxiliary registry.
- **The project has not been independently audited.** Use at your own risk.
- **Policy evaluation is bounded.** The circuit evaluates a fixed 10-gate NAND function; it does not perform general verification.
- **Migration requests ≠ execution.** A successful request does not guarantee execution; the policy is re-evaluated at execution time.

> **Do not claim** AVAIN is quantum-safe, a quantum-resistant wallet, or a system that independently verifies cryptographic signatures.

---

## N. Demo and links

| Link | Description |
|---|---|
| **GitHub repository** | <https://github.com/JemimahEkong/AVAIN> |
| **Live application** | TODO: Add public URL if available |
| **Demo video** | TODO: Add YouTube URL if available |
| **X Layer Explorer** | <https://www.okx.com/web3/explorer/xlayer> |
| **Deployed contract references** | See Mainnet addresses in section H |

If a public URL or demo video is not yet available, use the placeholder `TODO: Add ...` rather than fabricating one.

---

## Table of contents

| Section | |
|---|---|
| A | Project overview |
| B | Problem statement |
| C | Our solution |
| D | Ideation and design rationale |
| E | How AVAIN works |
| F | TapeOut integration |
| G | Smart contract architecture |
| H | Mainnet deployment |
| I | Technology stack |
| J | Application pages |
| K | Local setup and reproduction |
| L | Testing and verification |
| M | Important limitations and security considerations |
| N | Demo and links |

---

### AVAIN — Know your cryptography. Prepare for what's next.