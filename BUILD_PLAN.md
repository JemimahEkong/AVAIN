# AVAIN — BUILD PLAN

Cryptographic Capability and Migration Registry on X Layer, with migration policy evaluated by a real [TapeOut](https://tapeout.net) circuit.

**Status:** Stage 1 (research/architecture), Stage 2 (TapeOut fork rehearsal) and Stage 3 (production contracts + tests) complete. Contracts are **not deployed** and the frontend is **not started** — see §9 and §15.
**Last verified against chain:** 2026-12-05, X Layer mainnet block ~77,709,257.
**Owner:** lead full-stack blockchain engineer (AVAIN).

---

## 1. What this document is

This is the output of assignment 1: inspect the environment, research the real TapeOut protocol and its X Layer deployment, design the contract architecture, define the frontend, and surface the blockers *before* building.

Everything marked **VERIFIED** below was read from X Layer mainnet or from the protocol's own specifications during this session; the exact calls are in §14 so anyone can repeat them. Everything marked **PLANNED** is design, not yet built or deployed. Nothing here is a mock, and nothing claims a deployment that does not exist.

Three findings changed the plan materially:

| # | Finding | Effect |
|---|---|---|
| 1 | **TapeOut is not deployed on X Layer testnet (1952).** `eth_getCode` at the factory returns `0x`. | AVAIN's TapeOut-dependent features cannot be genuinely demonstrated on testnet. Primary chain becomes **X Layer mainnet (196)**; correctness is proven by an **anvil fork of mainnet**, not by testnet. |
| 2 | **Every existing X Layer processor is fully minted** (cpu0 and cpu1: `minted == supplyCap == 100000`). Transistors cannot be bought or minted from them. | AVAIN must **create its own TapeOut processor** (`createCPU`) to obtain NAND transistors, then tape out its policy circuit. Cheap (~0.002 OKB + gas) but it is 3 real mainnet transactions. |
| 3 | **`eth_getLogs` is capped at a 100-block range** on the public X Layer RPC (`"block range greater than 100 max"`). | The Activity page cannot be a log scanner. History is stored on chain in a bounded ring buffer; events remain for real indexers. |

---

## 2. Environment audit

| Tool | State | Notes |
|---|---|---|
| Node.js | **v22.18.0** ✅ | |
| npm / pnpm / yarn / bun | 10.9.3 / 12.6.0 / 4.9.2 / 1.2.22 ✅ | Use **npm** (matches Vercel defaults, fewest moving parts) |
| Foundry | **forge 1.4.1** ✅ at `~/.foundry/bin` | Installed Oct 2025; **not on PATH** — every command needs `export PATH="$PATH:$HOME/.foundry/bin"` or a one-time PATH entry |
| forge-std | **v1.17.0** ✅ cloned to `contracts/lib/forge-std` | Vendored (its `.git` removed) so the repo builds without submodule steps |
| Git | 2.50.1 ✅ | Repo initialised at `AVAIN/` |
| Next.js / wagmi / viem / Tailwind / shadcn | ❌ not installed | Stage 5 |
| OpenZeppelin contracts | ❌ not installed | Stage 3 (`forge install`) |
| X Layer RPC | ✅ reachable | `rpc.xlayer.tech` (196), `testrpc.xlayer.tech/terigon` (1952) |

Directory as it stands:

```
AVAIN/
├── BUILD_PLAN.md          # this file
├── .gitignore
├── contracts/             # Foundry package (src/ test/ script/ lib/)
│   ├── foundry.toml
│   └── lib/forge-std/
└── tools/
    └── policy-circuit.mjs # policy netlist encoder + simulator + exhaustive self-check
```

Closed in Stage 3: **OpenZeppelin 5.1.0** (`contracts/lib/openzeppelin-contracts`, `remappings.txt`).
Still open: a funded deployer key with **0.1 BEM + 0.01 BEM + 0.0013 OKB + gas**, and a local `.env` (never committed).

```
contracts/src/
├── ActivityLog.sol            # 256-entry ring buffer + writer allow-list
├── CapabilityRegistry.sol     # declared capabilities, active scheme, key version
├── MigrationManager.sol       # request / execute / cancel, pair policy, tapeout gate
├── PolicySpec.sol             # the 70-byte netlist, shape, digest
├── SchemeRegistry.sol         # scheme catalogue + strength levels
├── TapeoutPolicyGate.sol      # the only TapeOut caller; pins the digest
├── libraries/CompatibilityLib.sol
└── tapeout/ITapeout.sol       # verified minimal interfaces
contracts/test/                # 8 suites, 123 tests (+ helpers/LocalNandProcessor)
```

---

## 3. TapeOut: what it actually is

**VERIFIED.** TapeOut is an on-chain circuit protocol, not a semiconductor service and not a policy engine. A *processor* is an ERC-721 contract; under it, *circuits* are netlists of NAND / LATCH / REF records stored as bytes on chain and evaluated by the processor contract's own evaluator. "Tape out" means: submit a netlist with the exact fee, burn one transistor token per gate, receive a circuit NFT.

Consequences that shape AVAIN:

- TapeOut does **not** know what a "scheme", a "migration" or a "downgrade" is. It evaluates a boolean netlist. AVAIN defines the semantics of the input bits; the circuit enforces the logical structure. Saying "TapeOut evaluated the policy" is accurate **only** with that framing, and the UI must state it.
- The evaluator is a **view** function (`eval`), so it can be called from inside AVAIN's own transaction and the result used as a hard precondition. This is the genuine integration point.

### 3.1 Deployed addresses — X Layer mainnet (196)

| Contract | Address | How it was verified |
|---|---|---|
| Processor factory (UUPS proxy) | `0x1f09DAeFA827f02CBb40967cc91b259763760761` | `eth_getCode` returns the 130-byte ERC-1967 proxy |
| Factory implementation | `0x336e9F0F4c3fEe7C8c803377e4DEA00293f4ae2a` | read from the ERC-1967 slot on 2026-12-05. The documented `0x74956236…` has been **replaced** — the factory is upgradeable and was upgraded (see §7.7). |
| Circuit beacon | `0xf70d1ed4f62CF3780157B0b421b7E2F45bD0991C` | `circuitBeacon()` |
| Circuit implementation | `0x977f217887E085D298Cb3819cDAD5A0ee35F29B2` | beacon `implementation()` |
| Transistor beacon | `0x1059Ad62cAbB6a6925bb65aA617300556c60A51B` | per X Layer integration record |
| ERC-6551 registry | `0x000000006551c19487814612e58FE06813775758` | TAP-10 |
| Multicall3 | `0xcA11bde05977b3631167028862bE2a173976CA11` | present on X Layer |

Factory state read live: `cpuCount()` = **487**, `isSealed()` = **false**, `owner()` = `0xB3D85b42A045c1A88D800CAD0F55d2566a4D3138`.

**This matters:** an unsealed, upgradeable factory means the processor implementation — and therefore the meaning of our circuit — can change. §7.5 defines the fail-closed posture this forces.

### 3.2 The interface AVAIN uses

```solidity
// processor (circuits) contract
function eval(uint256 id, bytes calldata inputs) external view returns (bytes memory);
function step(uint256 id, bytes calldata state, bytes calldata inputs)
    external view returns (bytes memory newState, bytes memory outputs);
function circuitInfo(uint256 id) external view returns (uint32 nIn, uint32 nOut, uint32 nState, uint32 gateCount);
function netlist(uint256 id) external view returns (bytes memory);
function nextId() external view returns (uint256);          // returns the LAST id, not the next
function transistors() external view returns (address);
function TAPEOUT_FEE() external view returns (uint256);
function tapeout(bytes calldata netlist, uint32 nIn, uint32 nOut) external payable returns (uint256 id);

// factory
function createCPU(string name, string symbol, string story, uint256 transistorSupply, uint256 mintPrice)
    external payable returns (address transistors, address circuits);
function cpuCount() external view returns (uint256);
function cpuAt(uint256 i) external view returns (address);   // == cpus(i); returns the CIRCUITS address
function isCPU(address) external view returns (bool);        // keyed by circuits address, not transistors
function deployFee() external view returns (uint256);
function protocolFee() external view returns (uint256);

// transistors (ERC-1155 per processor; id 0 = NAND, id 1 = LATCH)
function mint(uint256 id, uint256 amount) external payable;
function mintPrice() external view returns (uint256);
function supplyCap() external view returns (uint256);
function minted() external view returns (uint256);
```

### 3.3 Encoding (TAP-20 §2, §5)

```
NAND  = 0x00 | a:u24 | b:u24                        7 bytes, produces 1 signal
LATCH = 0x01 | d:u24                                4 bytes, produces 1 signal
REF   = 0x02 | cpu:20B | id:u64 | nIn:u8 | nOut:u8 | ins:u24*nIn
```
Signals: `0` = constant 0, `1` = constant 1, inputs at `2 … 2+nIn-1`, then one signal per element in record order. **Outputs are the last `nOut` signals produced by elements** — never inputs or constants. Bit packing is LSB-first: bit `i` is bit `i mod 8` of byte `i / 8`.

### 3.4 Costs — read live, never hard-coded

| Item | Live value (2026-12-05) | Paid in |
|---|---|---|
| `TAPEOUT_FEE()` | **0.0013 OKB** (`1.3e15` wei), exactly | OKB |
| Factory `deployFee()` | **1e7 BEM units** = 0.1 BEM | **BEM** (ERC-20, 8 decimals) |
| Factory `protocolFee()` | 1e6 (copied into each new processor) | — |
| Transistor `protocolFee()` | **1e6 BEM units** = 0.01 BEM, flat per `mint` call | **BEM** |
| Transistor `mintPrice()` | set per processor (AVAIN's own: 0) | **BEM** |
| Container open (`opener.FEE`) | 0.08 OKB | not used by AVAIN |

**The payment model changed after the October documentation.** Those docs describe `deployFee` as 0.0066 OKB of native value and `mint` as `value = amount*mintPrice + protocolFee`. On chain today, `createCPU` and `mint` charge **BEM** via `transferFrom` and reject native value (`mint` reverts if `msg.value != 0`). Rehearsed and confirmed in §7.7. This is why no fee or payment shape is hard-coded anywhere in AVAIN.

A third-party write-up from October quoted a `deployFee` of 0.0066 OKB; the chain now says `1e7` wei. Both cannot be true — which is exactly why every fee in AVAIN is read at runtime and shown before signing. **Do not hard-code any fee.**

### 3.5 Known protocol behaviour that shaped the design

- **`nextId()` is misnamed**: it returns the last assigned id (= circuit count). Verified: on cpu1 (`nextId` = 100), `circuitInfo(100)` returns data and `circuitInfo(101)` reverts `no circuit`.
- **`eval` rejects sequential circuits**: cpu1 circuit #1 reverts `has latch: use step`. AVAIN's policy circuit is therefore **combinational** (`nState = 0`).
- **`REF` is free**: referencing an existing circuit burns no transistors but still counts in `gateCount`.
- **`isCPU` is keyed by the circuits address**; passing the transistors address returns false.
- **`tapeout` requires `msg.value == TAPEOUT_FEE` exactly** — overpayment reverts.
- **X Layer gas is ~0.02 gwei**, so gas is noise; protocol fees dominate.

---

## 4. The blocker: no TapeOut on testnet

**VERIFIED.** `eth_getCode(0x1f09DAeFA827f02CBb40967cc91b259763760761)` returns `0x` on `testrpc.xlayer.tech/terigon` (chain 1952), and the same call returns the proxy bytecode on `rpc.xlayer.tech` (chain 196). TapeOut has never announced a testnet deployment; its own spec lists only BNB Smart Chain (56), Base (8453) and X Layer (196).

So the instruction "begin on testnet, mainnet after testing" cannot be followed for the TapeOut half of AVAIN. The options were:

| Option | Verdict |
|---|---|
| A. Build on 1952, stub the circuit | **Rejected.** §5 of the brief forbids a mock presented as integration, and a registry whose policy engine is fake is not the product. |
| B. Build on 1952, no policy engine at all | Rejected. Migration enforcement is a core feature (§2.6). |
| C. **Build on 196, prove correctness on an anvil fork of 196** | **Chosen.** The fork is a byte-for-byte copy of the real TapeOut contracts; every tapeout/eval path is exercised there with impersonated, unfunded addresses before a single wei is spent. |
| D. Deploy on a different chain that has testnet TapeOut | Rejected — the brief fixes X Layer. |

**Decision:** primary deployment target is **X Layer mainnet (196)**. Testnet (1952) stays configured in the app for the registry-only pages, and the UI labels TapeOut-dependent features unavailable there rather than faking them. The honest one-line story for judges: *"TapeOut has no testnet, so we forked mainnet to test and deployed to mainnet."*

---

## 5. Architecture

```
┌──────────────────────────────────────────────────────────────────────┐
│ Next.js (App Router, JavaScript) + Tailwind + shadcn/ui              │
│ wagmi + viem  ── reads via multicall, writes only through user wallet│
└───────────────┬──────────────────────────────────────────────────────┘
                │ read / simulate / send (no backend, no server keys)
┌───────────────▼──────────────────────────────────────────────────────┐
│ AVAIN contracts (X Layer 196)                                        │
│                                                                      │
│  SchemeRegistry ── scheme catalog + security levels                  │
│  CapabilityRegistry ── declared capabilities (accounts / contracts)  │
│  MigrationManager ── requests, status, policy enforcement            │
│  TapeoutPolicyGate ── encodes inputs, calls TapeOut eval, fails closed│
│  ActivityLog ── bounded on-chain history (RPC cannot scan logs)      │
└───────────────┬──────────────────────────────────────────────────────┘
                │ STATICCALL eval(circuitId, 1 byte)
┌───────────────▼──────────────────────────────────────────────────────┐
│ TapeOut (X Layer 196)                                                │
│  AVAIN processor (created via factory) ── AVAIN transistors (ERC-1155)│
│  circuit: AVAIN migration policy, 10 NAND, 6 in / 1 out, combinational│
└──────────────────────────────────────────────────────────────────────┘
```

No backend. No private key ever leaves a wallet: the frontend only *simulates* and *sends* user-signed transactions; deploy scripts read a key from `.env` locally and are never part of the deployed app. That satisfies "keep private keys out of the backend" by having no backend at all.

---

## 6. Smart contract structure

`contracts/src/` — five focused contracts, no inheritance pyramid, OpenZeppelin 5.x (`Ownable2Step`, `ReentrancyGuard`).

> **§6.1–§6.7 are the pre-build sketch.** Six decisions changed once the code met the requirements (live scheme levels, a sharper `stateValid` bit, recorded refusals, upgrade-only rotation, set-once manager wiring, attestor-scoped verification). **§6.8 is authoritative** and lists every divergence with its reason.

### 6.1 `SchemeRegistry.sol`

Canonical scheme catalogue. Without it, "ECDSA" and "ecdsa " would be different schemes and compatibility would be meaningless.

```solidity
struct Scheme { string name; uint8 level; bool active; }   // level: higher = stronger
mapping(bytes32 => Scheme) private _schemes;
bytes32[] private _ids;
function registerScheme(bytes32 id, string name, uint8 level) external onlyOwner;
function setSchemeActive(bytes32 id, bool active) external onlyOwner;
function getScheme(bytes32 id) external view returns (Scheme memory);
function isRegistered(bytes32 id) external view returns (bool);
function schemeCount() external view returns (uint256);
function listSchemes(uint256 offset, uint256 limit) external view returns (bytes32[] memory);
event SchemeRegistered(bytes32 indexed id, string name, uint8 level);
event SchemeStatusChanged(bytes32 indexed id, bool active);
```
`id` is a caller-supplied `bytes32` (e.g. `keccak256("ML-DSA-65")`) so it is stable and readable; the string name is metadata only. Seeded with: `ECDSA_SECP256K1` (level 20), `ED25519` (30), `RSA_2048` (25), `ML_DSA_65` (80), `SLH_DSA_SHA2_128S` (90), `ML_KEM_768` (70).

### 6.2 `CapabilityRegistry.sol`

Where accounts and contracts publish what they support. Every record here is **declared**, never verified — the contract name, the events and the UI copy all say so.

```solidity
enum SubjectKind { Account, Contract }
struct Declaration { uint8 level; uint64 declaredAt; bool active; }   // level snapshotted from SchemeRegistry

mapping(address => mapping(bytes32 => Declaration)) private _decl;
mapping(address => bytes32[]) private _subjectSchemes;
mapping(address => SubjectKind) private _kind;

function declare(bytes32 schemeId) external;                  // registered + active scheme required
function revoke(bytes32 schemeId) external;
function capabilitiesOf(address subject) external view returns (bytes32[] memory, uint8[] memory);
function countSubjects() external view returns (uint256);
function listSubjects(uint256 offset, uint256 limit) external view returns (address[] memory);
event CapabilityDeclared(address indexed subject, bytes32 indexed schemeId, SubjectKind kind, uint8 level);
event CapabilityRevoked(address indexed subject, bytes32 indexed schemeId);
```
`SubjectKind` is decided once, at first declaration, from `msg.sender.code.length`; it is stored, not recomputed, so a contract that later delegates cannot flip category. Max 16 declared schemes per subject (bounded arrays, no unbounded loops in a write path).

### 6.3 `CompatibilityLib.sol` (library)

```solidity
function intersect(bytes32[] a, levelsA, bytes32[] b, levelsB) internal pure returns (bytes32[] memory shared);
function isCompatible(...) internal pure returns (bool);      // shared.length > 0
function meetsStrength(...) internal pure returns (bool);     // account level >= contract requirement
```
Pure, no storage, exhaustively fuzz-testable. "Compatible" = *at least one scheme both sides declare*. It does **not** mean either side implements it correctly.

### 6.4 `TapeoutPolicyGate.sol`

The only contract that touches TapeOut. Deliberately tiny and immutable.

```solidity
constructor(address processor, uint256 circuitId) {
    (uint32 nIn, uint32 nOut, uint32 nState,) = ICircuits(processor).circuitInfo(circuitId); // reverts if absent
    require(nIn == 6 && nOut == 1 && nState == 0, "gate: wrong circuit shape");
    PROCESSOR = processor; CIRCUIT_ID = circuitId;
    NETLIST_DIGEST = keccak256(ICircuits(processor).netlist(circuitId));
}

function evaluate(bytes1 packedInputs) external view returns (bool allow);   // reverts propagate → deny
function evaluateVerbose(bytes1 packedInputs) external view returns (bool allow, bytes memory raw);
```
`evaluate` calls `ICircuits(PROCESSOR).eval(CIRCUIT_ID, abi.encodePacked(packedInputs))` and requires byte 0 bit 0 to be 1. **Any revert from TapeOut bubbles up and aborts the transaction** — there is no catch, no default-allow path. A missing/incorrect output byte is also a revert, not a `false` (silence must never read as consent).

### 6.5 `MigrationManager.sol`

```solidity
enum Status { None, Approved, Denied, Executed, Cancelled }
struct Request { address account; bytes32 from; bytes32 to; Status status; uint64 requestedAt; uint64 expiresAt; }
struct PairPolicy { bool permitted; bool downgradeAllowed; }

mapping(bytes32 => mapping(bytes32 => PairPolicy)) private _pairPolicy;   // owner-managed
Request[] private _requests;                                             // id = index + 1

function setPairPolicy(bytes32 from, bytes32 to, bool permitted, bool downgradeAllowed) external onlyOwner;
function requestMigration(bytes32 toScheme) external returns (uint256 requestId);
function executeMigration(uint256 requestId) external nonReentrant;
function cancelMigration(uint256 requestId) external;
function previewMigration(address account, bytes32 toScheme)
    external view returns (bool allow, bytes1 inputs, string[6] memory reasons);
```

Policy inputs, computed on chain at request **and** at execution:

| bit | input | computed from |
|---|---|---|
| 0 | `toRegistered` | `SchemeRegistry.isRegistered(to) && active` |
| 1 | `permitted` | `_pairPolicy[from][to].permitted` |
| 2 | `isDowngrade` | `level(to) < level(from)` |
| 3 | `downgradeAllowed` | `_pairPolicy[from][to].downgradeAllowed` |
| 4 | `fromRegistered` | `CapabilityRegistry` has an active declaration of `from` for this account |
| 5 | `stateValid` | no other request from this account is `Approved`/`Executed`-pending and not expired |

`requestMigration` stores the request with status `Approved` or `Denied` and emits `MigrationEvaluated(account, from, to, allowed, inputs, requestId)`. It **does not revert on denial**, so refusals are visible in history — but a denied request can never execute. `executeMigration` **re-evaluates** the policy (state can change between request and execution) and reverts `PolicyDenied` if the answer is no; only then does it swap the declaration. Enforcement therefore sits at the state-changing call, which is where it matters.

### 6.6 `ActivityLog.sol`

```solidity
enum Kind { SchemeRegistered, CapabilityDeclared, CapabilityRevoked, MigrationRequested, MigrationExecuted, MigrationCancelled }
struct Entry { Kind kind; uint64 timestamp; address subject; bytes32 a; bytes32 b; uint256 ref; }
function record(Kind kind, address subject, bytes32 a, bytes32 b, uint256 ref) external onlyWriter; // 256-entry ring
function recent(uint256 count) external view returns (Entry[] memory);  // newest first
```
Justified by the 100-block `eth_getLogs` cap. Writers are the three AVAIN contracts, registered once by the owner. 256 entries is enough for a demo and bounded in gas.

### 6.7 Wiring and trust boundaries

- `TapeoutPolicyGate` is deployed **after** the circuit exists (constructor reads `circuitInfo`), then handed to `MigrationManager` — no admin setter, no upgrade path.
- `SchemeRegistry` and `CapabilityRegistry` are owned by the deployer (2-step); nobody else can write to the scheme catalogue.
- Every state-changing path that matters is `nonReentrant` where it calls out (only `executeMigration` calls out, via the gate → TapeOut).
- No contract holds user funds; none is payable.

---

### 6.8 Implemented contracts (authoritative — Stage 3)

| File | Runtime size | Deployed | Role |
|---|---|---|---|
| `src/SchemeRegistry.sol` | 4,725 B | yes | scheme catalogue: id → name, level 1–100, active flag |
| `src/CapabilityRegistry.sol` | 9,155 B | yes | declared capabilities, subject kind, active scheme, key version, compatibility view |
| `src/MigrationManager.sol` | 9,091 B | yes | request / execute / cancel, pair policy, TapeOut enforcement |
| `src/TapeoutPolicyGate.sol` | 1,496 B | yes | the only TapeOut caller; pins netlist digest and circuit shape |
| `src/ActivityLog.sol` | 2,541 B | yes | 256-entry ring buffer + writer allow-list |
| `src/libraries/CompatibilityLib.sol` | 57 B | no (inlined) | pure intersection / strength helpers |
| `src/PolicySpec.sol` | 0 (constants) | no | the 70-byte netlist, shape, digest |

All well under the 24 KB limit; the five deployed contracts together are ~27 KB of runtime code.

**The six policy bits** (the circuit is unchanged; the definitions are now precise):

| bit | name | computed from | can change between request and execute? |
|---|---|---|---|
| 0 | `toRegistered` | target scheme registered **and active** | yes (operator deactivation) |
| 1 | `permitted` | `_pairPolicy[from][to].permitted` | yes (owner) |
| 2 | `isDowngrade` | `level(to) < level(from)`, read live | yes (operator re-ranking) |
| 3 | `downgradeAllowed` | `_pairPolicy[from][to].downgradeAllowed` | yes (owner) |
| 4 | `fromRegistered` | account still declares the source scheme | in principle; the active scheme cannot be revoked |
| 5 | `stateValid` | key version **and** active scheme still match the request, and the request has not expired | **yes — the main reason for re-evaluation** |

**Request lifecycle.** `requestMigration` → structural checks (registered account, source ≠ target, target in catalogue, bounded declaration set, no other *valid* pending request) → six bits → circuit → stored as `Pending` or `Denied`. `executeMigration` re-derives the bits, asks the circuit again, and reverts `PolicyDenied(requestId, inputs)` unless it still allows; only then does it bump the key version through the registry. `cancelMigration` abandons a pending request. An expired request is superseded by the next one, so a forgotten request can never wedge an account.

**Divergences from the sketch, and why:**

1. **Scheme levels are read live, not snapshotted per declaration.** A re-ranking must apply to existing declarations, or a subject could be trapped by a level change; it also keeps compatibility answers consistent with the catalogue.
2. **Bit 5 is request freshness, not "no other pending request".** A second valid request is rejected structurally with `RequestAlreadyPending`, so that condition can never reach the circuit. Freshness (key version + source + expiry) is the fact that genuinely changes between request and execution, so it is the one the circuit should decide — and it is what makes the re-evaluation meaningful.
3. **Refusals are recorded, not reverted.** A denied request is stored with status `Denied`, logged as `MigrationDenied`, and can never execute. Malformed requests (unknown scheme, same scheme, unregistered account) revert instead, because they are caller errors rather than policy outcomes.
4. **`CapabilityRegistry.setActiveScheme` only allows an upgrade** (level ≥ current) and bumps the key version. Without that rule, a subject could bypass the migration policy by simply switching back to a weaker scheme.
5. **`setMigrationManager` is set-once.** A settable manager would let the owner move anyone's active scheme without the gate — a privileged bypass the brief forbids.
6. **Verification status is attestor-scoped.** `VerificationStatus.Attested` records that a designated attestor made a claim on chain; `attestedBy` names it. It is never described as proving cryptographic security, and it has no effect on migration decisions.

**Wiring order** (no admin setters on the trust-critical edges):

```
ActivityLog(owner)
  → SchemeRegistry(owner, log)
  → CapabilityRegistry(schemes, log, owner)
  → TapeoutPolicyGate(processor, circuitId, expectedDigest)   # immutable, no admin
  → MigrationManager(gate, schemes, capabilities, log, owner) # immutable deps
  → capabilities.setMigrationManager(manager)                 # once
  → log.setWriter(schemes | capabilities | manager, true)
```

Only `SchemeRegistry`, `CapabilityRegistry` and `MigrationManager` have an owner, and none of them can execute a migration, rotate a key for someone else, or write a capability for someone else. `TapeoutPolicyGate` has no owner at all.

---

## 7. TapeOut integration approach

### 7.1 Step 0 — AVAIN gets its own processor

Because all 487 existing processors are fully minted, AVAIN creates its own:

```solidity
factory.createCPU("AVAIN Policy", "AVPOL", "<story>", 100_000, 0)
    value: factory.deployFee()
```
`mintPrice = 0` so transistors are free to mint; supply 100,000 is far more than the single policy circuit needs. Returns `(transistors, circuits)`.

Then mint **32 NAND** (no LATCH): `transistors.mint(0, 32)` with `value = 0*0 + protocolFee()` = 0.00066 OKB.

### 7.2 The policy circuit

```
allow = toRegistered ∧ permitted ∧ fromRegistered ∧ stateValid ∧ (¬isDowngrade ∨ downgradeAllowed)
```

Compiled by hand to 10 NAND gates (NAND is TapeOut's only combinational primitive):

| # | gate | signal | meaning |
|---|---|---|---|
| 1 | `NAND(2,3)` | s8 | ¬(toRegistered ∧ permitted) |
| 2 | `NAND(8,8)` | s9 | toRegistered ∧ permitted |
| 3 | `NAND(6,7)` | s10 | ¬(fromRegistered ∧ stateValid) |
| 4 | `NAND(10,10)` | s11 | fromRegistered ∧ stateValid |
| 5 | `NAND(9,11)` | s12 | ¬(s9 ∧ s11) |
| 6 | `NAND(12,12)` | s13 | t_base = s9 ∧ s11 |
| 7 | `NAND(5,5)` | s14 | ¬downgradeAllowed |
| 8 | `NAND(4,14)` | s15 | ¬isDowngrade ∨ downgradeAllowed |
| 9 | `NAND(13,15)` | s16 | ¬(t_base ∧ s15) |
| 10 | `NAND(16,16)` | s17 | **allow** (output) |

- `nIn = 6`, `nOut = 1`, `nState = 0` (combinational, so `eval` is legal).
- Netlist: **70 bytes**,
  `0x0000000200000300000008000008000000060000070000000a00000a0000000900000b0000000c00000c000000050000050000000400000e0000000d00000f00000010000010`
- **VERIFIED offline:** `tools/policy-circuit.mjs` decodes and simulates it and checks **64/64 input combinations** against the reference predicate. 3 of 64 rows allow (the four required bits set, with either no downgrade or an authorised one).
- The self-check already earned its keep: the first draft used `NAND(¬isDown, ¬downAllowed)`, which computes `isDown ∨ downAllowed`; the exhaustive test caught it before any money was spent. A Solidity test will re-check the same bytes on chain.

### 7.3 Tape out, then bind

```solidity
circuits.tapeout(NETLIST, 6, 1) value: circuits.TAPEOUT_FEE()   // exactly 0.0013 OKB
```
Then deploy `TapeoutPolicyGate(circuits, circuitId)`; the constructor re-reads `circuitInfo` (must be `6/1/0`) and stores `keccak256(netlist)` so the frontend can display a digest anyone can re-derive.

### 7.4 Call path inside a user transaction

```
user → MigrationManager.executeMigration(id)
        ├─ computes 6 input bits from SchemeRegistry + CapabilityRegistry + request state
        ├─ TapeoutPolicyGate.evaluate(0bxxxxxx__)
        │     └─ STATICCALL processor.eval(circuitId, 1 byte) → 1 byte
        ├─ bit 0 == 1 ? continue : revert PolicyDenied(...)
        └─ writes capability + status Executed, records ActivityLog
```
Everything happens in the same transaction; there is no oracle, keeper or relayer. Gas is ~50k (eval is 10 gates — negligible, versus ~2.3k gas per gate on larger circuits).

### 7.5 Fail-closed posture (important, and stated in the UI)

- If `eval` reverts for any reason (circuit removed, processor upgraded, bad input), the migration aborts. No `try/catch` fallback.
- If the processor's implementation or the factory owner changes the circuit's meaning, `NETLIST_DIGEST` still proves *which* netlist we bound to; the gate can only be replaced by redeploying and re-owning `MigrationManager` (owner action, visible on chain).
- The circuit is combinational by design. "Migration state is valid" is computed by Solidity and fed in as bit 5, because `eval` refuses circuits with LATCH state and `step` would require carrying state through a transaction without any on-chain guarantee that it is the right state. This is a real limitation, not a simplification to hide: **the circuit enforces the logical combination of six facts; Solidity is responsible for those six facts being true.**

### 7.6 What is *not* proven yet

- The circuit exists on a **fork**, not on mainnet. A mainnet tapeout is stage M5, signed by the user's own key.
- The circuit enforces the six bits it is given. Whether those bits are true is Solidity's job (§7.5), not the circuit's.

### 7.7 Stage 2 rehearsal — result (done, 2026-12-05)

Environment: `anvil --fork-url https://rpc.xlayer.tech --chain-id 196 --auto-impersonate`.
Chain-side steps are **real transactions against the fork** (`contracts/script/rehearse-fork.sh`); the Solidity side is `contracts/test/ForkRehearsal.t.sol`. No mainnet transaction was broadcast and no real funds were used.

| Step | Result | Gas | Cost |
|---|---|---|---|
| `createCPU("AVAIN Policy","AVPOL",…)` | processor `0x2e69c64F7F19293F407798ceE34D4C47964A5722`, transistors `0x012307b4a7476aD3E685877EcaF4A759565FE91d` | **732,268** | 0.1 BEM |
| approve BEM → factory / transistors | ok | 46,741 each | — |
| `mint(0, 32)` | 32 NAND minted | **172,962** | 0.01 BEM |
| `tapeout(netlist, 6, 1)` | circuit **#1**, 10 gates burned (32 → 22) | **269,299** | 0.0013 OKB |
| deploy `TapeoutPolicyGate` | bound to circuit #1, digest pinned | 303,674 | gas only |
| `eval(circuitId, inputs)` | 10-gate decision | **35,362** | free (view) |

Verification that passed:

- `circuitInfo(1)` = **(nIn 6, nOut 1, nState 0, gateCount 10)**; `netlist(1)` is byte-identical to the 70-byte constant.
- **64/64** input combinations: the local NAND VM, `TapeoutPolicyGate.evaluate`, and `processor.eval` all agree with the reference predicate; exactly **3** rows allow.
- A guarded migration applies on allow, and **every** denial (unregistered target, unauthorised downgrade, busy state) leaves storage untouched.
- Failure modes rejected: unknown circuit id, processor with no code, missing input byte, empty input, extra bytes (ignored by TapeOut, documented), processor code removed mid-flight (fail-closed), same-scheme request, request with no declared source.

Where the deployed protocol disagrees with its own documentation (all found by the chain, not assumed):

1. **Factory implementation upgraded** from the documented `0x74956236…` to `0x336e9F0F…` (ERC-1967 slot).
2. **Transistor beacon/implementation changed**: `0x41Cb2bfd…` / `0x44ebf334…`, not the documented `0x1059Ad62…` / `0x265bf10f…`.
3. **`createCPU` and `mint` are BEM-denominated**, not native: `createCPU` pulls `deployFee` (0.1 BEM) via `transferFrom` to the protocol wallet, and `mint` pulls `protocolFee` in BEM while **rejecting any native value** (`msg.value != 0` reverts). Approvals must target both the factory and the transistors contract.
4. **`nextId()` is the last assigned id**, not the next one (already noted in §3.5).
5. **Test-harness note:** `createCPU` must be executed as a real transaction against the fork. Under `vm.prank` with an unbounded gas stipend the factory's deployment path misbehaves (`CreateCollision`, then gas exhaustion); through the node it succeeds and returns deterministic addresses. The rehearsal therefore splits chain setup (script) from verification (test).

What this does **not** prove: that AVAIN can tape out on mainnet today without acquiring 0.1 BEM, and that the factory will keep this behaviour (it is unsealed).

---

## 8. Frontend

Next.js **14.2** (App Router) + **JavaScript** + React 18, Tailwind 3, shadcn/ui, wagmi 2, viem 2. Pinned to this combination because wagmi 2 + React 18 is the battle-tested pair; Next 15/React 19 buys nothing here and risks the weekend.

### 8.1 Pages

| Route | Purpose | Key data |
|---|---|---|
| `/` | Landing: problem, solution, how the circuit enforces migration, CTA → `/overview` | live counts, live fee, circuit digest |
| `/overview` | Registry dashboard: scheme count, subjects, declared capabilities, migrations by status, recent activity | multicall |
| `/accounts` | Accounts (EOAs) + declared capabilities; per-account detail with migration history | `listSubjects`, `capabilitiesOf` |
| `/contracts` | Contracts (addresses with code) + supported schemes | same registry, filtered by `SubjectKind.Contract` |
| `/migration` | Request a migration; live policy preview showing **all six input bits and the circuit's answer**; execute/cancel; status table | `previewMigration`, then write |
| `/compatibility` | Pick an account and a contract → shared schemes, strength check, verdict | `CompatibilityLib` via view |
| `/activity` | On-chain history from `ActivityLog` (newest 256) with kind filters | `recent(n)` |

### 8.2 Components

`SiteNav`, `WalletButton` (connect / wrong-network / switch-to-X-Layer), `StatCard`, `SchemeBadge` (name + level + declared marker), `CapabilityTable`, `DeclareSchemeDialog`, `MigrationForm`, `PolicyTrace` (the six bits → gate result, the demo centrepiece), `CompatibilityPanel`, `ActivityFeed`, `TxButton` (idle → simulating → signing → pending → confirmed/failed), `EmptyState`, `ErrorNote`.

### 8.3 Behaviour requirements

- **Every write is simulated first** (`simulateContract`) and the decoded error is shown in plain language (`"tapeout fee"`, `PolicyDenied`, `AlreadyDeclared`, …).
- Loading, empty, error and success states on every data view. Reads via multicall, refetched after a confirmed tx.
- Wrong network → one-click switch to 196 (and 1952 where available). Chain 1952 shows a banner: *"TapeOut is not deployed on X Layer testnet; migration policy checks are unavailable here."*
- **Declared vs verified** is permanent UI copy: a capability is "Declared by the account"; the only "Verified" badge is on the policy decision, which is "Verified on chain by TapeOut circuit #N".
- No address, fee or circuit id hard-coded in a component — all from `lib/config.js` + on-chain reads.

### 8.4 Design system

Black `#000000`, white `#FFFFFF`, charcoal surfaces `#0B0B0C`/`#121214`, borders `#1F1F22`, single accent mint `#98FFE0`. No other hue anywhere, including error states (errors use mint-free red-free treatment: white text + mint underline + icon). Type: Inter (UI) + JetBrains Mono (addresses, hashes, netlist). Landing hero heading uses a mint gradient sweep on selected words; background has 2–3 slow-drifting radial mint glows at ≤8% opacity plus a fine grid. All motion is CSS-only (no canvas, no particle library), disabled under `prefers-reduced-motion`. Target: no layout shift, no scroll jank, Lighthouse performance ≥ 90.

---

## 9. Milestones

Each stage ends with the report the brief asks for: **completed / works / failed / remains**.

| # | Stage | Deliverables | Exit criteria |
|---|---|---|---|
| **M0** | Environment | git repo, Foundry, forge-std, `.gitignore`, this plan, netlist tool | `forge --version` works from a clean shell; `node tools/policy-circuit.mjs` prints 64/64 | ✅ done |
| **M1** | Research & risk | this document | three blockers identified with on-chain evidence | ✅ done |
| **M2** | Fork rehearsal | `contracts/script/rehearse-fork.sh` + `test/ForkRehearsal.t.sol`; createCPU → mint → tapeout → eval 64/64 | createCPU, mint, tapeout and eval all pass on two independent forks; gas and BEM/OKB costs measured | ✅ done (§7.7) |
| **M3** | Contracts | 5 contracts + OZ, `forge build` clean | compiles, no warnings that matter, sizes under 24 KB | ✅ done (§6.8) |
| **M4** | Contract tests | unit + fuzz + fork tests | all pass; policy bytes re-verified in Solidity; `eval` on the real circuit matches for 64/64 | ✅ done (§15) |
| **M5** | Mainnet deploy | processor, transistors, circuit, 5 contracts, verification, `deployments/196.json` | addresses live and read back by script; `eval` on mainnet returns the expected table | |
| **M6** | Frontend | 7 routes, shadcn/ui, wagmi, all states | `npm run build` clean; every page reads live mainnet data; no mock arrays | |
| **M7** | E2E + docs | demo flow: declare → request → denied → allowed → execute → activity; README + limitations | one full user journey on mainnet; docs state exactly what TapeOut proves | |

Ordering follows the brief: environment → integration validation → contracts → tests → frontend → wallet → E2E → deploy/docs. Note the deliberate inversion: contracts are tested **against the fork before** the frontend exists, so the UI never gets built on an unproven integration.

---

## 10. Testing strategy

**Solidity (Foundry)** — 123 tests, 8 suites; 120 run offline, 3 are fork-gated.

| Suite | Tests | Covers |
|---|---|---|
| `PolicyCircuit.t.sol` | 6 | the 70 bytes: shape, all-NAND, signal indices in range, digest stability, 64/64 vs the prose predicate, the three allowing rows, and equality with the local processor |
| `SchemeRegistry.t.sol` | 21 | registration, duplicate, zero id, empty/oversized name, level bounds, owner-only paths, update, activate/deactivate, paging, log entry, fuzz |
| `CapabilityRegistry.t.sol` | 30 | account and contract registration (kind from `code.length`, stored not recomputed), duplicate, inactive/unknown scheme, revoke rules, upgrade-only rotation, 16-scheme bound, registrar, attestor, compatibility view, set-once manager, fuzz |
| `Compatibility.t.sol` | 13 | intersection order, disjoint/empty sets, de-duplication, strength ordering, `meetsStrength`, fuzz that every shared id is on both sides |
| `MigrationManager.t.sol` | 46 | happy path, all six bits, every denial, downgrade blocked/allowed, replay, cancel, supersede, TTL, re-evaluation at execute, expiry, TapeOut failure, digest pinning, reentrancy, preview, gas |
| `ActivityLog.t.sol` | 11 | writer allow-list, entry fields, newest-first reads, 256-slot wrap, overwritten entries reject, O(1) write cost, fuzz |
| `ForkRehearsal.t.sol` | 1 | Stage 2, unchanged: circuit shape, netlist bytes, 64/64 across three implementations |
| `ForkMigration.t.sol` | 2 | **production stack on the real circuit**: 64/64 processor table, allowed migration end to end, refused downgrade, activity ring, real-circuit gas |

Fork suites skip automatically when `X_LAYER_RPC` is unset, so `forge test` stays offline by default.

**Integration**
- `script/rehearse-fork.sh` on `anvil --fork-url https://rpc.xlayer.tech --chain-id 196 --auto-impersonate`: fund from BEM slot 5 → `createCPU` → `mint(0,32)` → `tapeout` → print the addresses. Prints the exact BEM/OKB cost. Runs before any mainnet write.

**Frontend**
- `npm run build` + `npm run lint` as the gate; manual pass over the 7 routes with a connected wallet. No component test suite — out of scope for the deadline, and the value is in the on-chain behaviour.

**What "tested" will never mean here:** no test will claim a capability is cryptographically verified. Tests prove the registry logic and that the TapeOut circuit computes the intended predicate.

---

## 11. Deployment plan

1. **Fork rehearsal** (M2), then record the exact fee quote.
2. **Fund** a deployer address with a small amount of OKB on 196 (need ≈ 0.005–0.01 OKB; the light is cheap but fees are mutable — check live).
3. **TapeOut**: `createCPU` → `mint(0, 32)` → `tapeout(netlist, 6, 1)`; record `circuits`, `transistors`, `circuitId`.
4. **AVAIN contracts**: `ActivityLog` → `SchemeRegistry` → `CapabilityRegistry` → `TapeoutPolicyGate(circuits, circuitId)` → `MigrationManager(gate, schemes, capabilities, activity)`; then `setWriter` for each on the activity log and `setPairPolicy` for the seeded pairs.
5. **Seed**: 6 schemes, 3 demo accounts (declared capabilities), 3 demo contracts, 2 pair policies (one deliberately blocking a downgrade so the demo shows a *denial*).
6. **Record** everything in `deployments/196.json` (addresses, tx hashes, block numbers, netlist digest, fees paid). No secrets in it.
7. **Verify** source on OKX Explorer where supported; otherwise ship `deployments/196.json` + the exact `forge verify-contract` commands in the README.
8. **Frontend**: `NEXT_PUBLIC_CHAIN_ID=196`, `NEXT_PUBLIC_*` addresses from step 6, `npm run build`, deploy to Vercel. Env vars contain **no** private key — only public addresses.
9. **Post-deploy smoke**: read every contract from a fresh browser session; run one real migration end to end; confirm the activity feed shows it.

Mainnet comes first only because TapeOut forces it (§4). If a testnet TapeOut is announced mid-build, the same scripts run against 1952 by changing one constant.

---

## 12. Known risks and blockers

| # | Risk | Severity | Status / mitigation |
|---|---|---|---|
| 1 | TapeOut absent on X Layer testnet | **High** | Resolved by decision: mainnet + fork testing. Stated publicly in the app and README. |
| 2 | All 487 existing processors fully minted | **High** | Resolved by design: AVAIN creates its own processor (0.0066-ish OKB + gas). Costs 3 real transactions. |
| 3 | No OKB **and no BEM** in a deployer wallet | **High (external)** | Blocks M5 and the mainnet tapeout. Costs: 0.1 BEM (createCPU) + 0.01 BEM (mint) + 0.0013 OKB (tapeout) + gas. The fork rehearsal needs neither. |
| 3b | Protocol payments moved from OKB to **BEM** after the published docs | Medium | Verified in §7.7. All fees are read at runtime; the UI must quote both tokens and check BEM allowance before writing. |
| 4 | TapeOut factory is **unsealed**; implementation and fees can change | **High** | Fail-closed gate, `NETLIST_DIGEST` pinned, all fees read at runtime, no hard-coded addresses in components. No way to make a mutable dependency immutable — disclosed, not hidden. |
| 4b | The gate binds one processor + circuit, immutably | Medium | Replacing it means redeploying the gate **and** re-owning `MigrationManager` — a visible owner action, never a silent swap. `netlistIntact()` lets the UI show drift. |
| 4c | Contracts are tested but **not audited** | **High (external)** | 123 tests and the fork run are evidence, not an audit. Treat as a prototype until independently reviewed. No contract is payable and none holds user funds. |
| 5 | `eth_getLogs` limited to 100 blocks | Medium | On-chain 256-entry `ActivityLog`; events still emitted for indexers. |
| 6 | `eval` unusable for sequential circuits | Medium | Policy circuit is combinational; state validity is an input bit. Documented limitation (§7.5). |
| 7 | `nextId()` is last-id, not next-id | Low | Never used to derive the circuit id; we parse `TapedOut` from the receipt. |
| 8 | A circuit's meaning depends on the processor implementation | Medium | Digest stored; UI links to the processor; gate replaceable only by owner action. |
| 9 | Explorer verification friction (OKLink) | Low | Ship addresses + reproducible deploy script; verification is best-effort. |
| 10 | Weekend deadline vs. 7 routes | Medium | M2/M3/M4 are on the critical path; if time runs short, `/contracts` and `/accounts` share one component and `/activity` reads a single view. Landing + migration + compatibility are the demo. |
| 11 | X Layer wallet UX (adding the network) | Low | `WalletButton` prompts `wallet_addEthereumChain` with 196. |

---

## 13. What AVAIN will not claim

Permanent, in code comments, UI copy and the README:

1. Registering a scheme is a **declaration**. It does not prove implementation, correct use, key custody or security. The UI says "Declared" and never "Verified" for capabilities.
2. The TapeOut circuit proves that **a specific 10-gate boolean function** returned 1 for **six bits supplied by AVAIN's Solidity**. It does not prove the bits are true; Solidity does that. The circuit is an on-chain, publicly auditable **enforcement** of the combination rule — not an oracle.
3. "Compatible" means both sides declare a common scheme with sufficient strength. It is not a security audit.
4. Testnet is not used for TapeOut because TapeOut has no testnet deployment. Nothing is mocked and presented as integration.

---

## 14. Appendix — reproduce the findings

```bash
export PATH="$PATH:$HOME/.foundry/bin"
R=https://rpc.xlayer.tech
F=0x1f09DAeFA827f02CBb40967cc91b259763760761

# TapeOut exists on mainnet...
cast code $F --rpc-url $R | head -c 20
# ...but not on testnet
cast code $F --rpc-url https://testrpc.xlayer.tech/terigon        # → 0x

# factory state
cast call $F "cpuCount()(uint256)"      --rpc-url $R              # 487
cast call $F "isSealed()(bool)"         --rpc-url $R              # false
cast call $F "deployFee()(uint256)"     --rpc-url $R              # 1e7 wei
cast call $F "protocolFee()(uint256)"   --rpc-url $R              # 1e6 wei
cast call $F "cpuAt(uint256)(address)" 0 --rpc-url $R             # 0x839b…574e (OnlyTestXLayer)

# processors 0 and 1 are fully minted
cast call 0x839bDD6fA7A66416A609A735E11De5411b98574e "TAPEOUT_FEE()(uint256)" --rpc-url $R   # 1.3e15
cast call 0xbe0eeE424C49d44592e4D498740F5B031Ef8e26D "supplyCap()(uint256)"  --rpc-url $R   # 100000
cast call 0xbe0eeE424C49d44592e4D498740F5B031Ef8e26D "minted()(uint256)"     --rpc-url $R   # 100000

# nextId() is the last id, not the next one
cast call 0x0565eA48ca41ae559D8d491dbb0a9eC945dB551b "nextId()(uint256)" --rpc-url $R                      # 100
cast call 0x0565eA48ca41ae559D8d491dbb0a9eC945dB551b "circuitInfo(uint256)(uint32,uint32,uint32,uint32)" 100 --rpc-url $R
cast call 0x0565eA48ca41ae559D8d491dbb0a9eC945dB551b "circuitInfo(uint256)(uint32,uint32,uint32,uint32)" 101 --rpc-url $R  # reverts "no circuit"

# eval refuses sequential circuits
cast call 0x0565eA48ca41ae559D8d491dbb0a9eC945dB551b "eval(uint256,bytes)(bytes)" 1 0x00 --rpc-url $R      # "has latch: use step"

# log range cap
# eth_getLogs over 5000 blocks → {"error":{"message":"block range greater than 100 max"}}

# policy circuit self-check
node tools/policy-circuit.mjs
```

**Primary sources:** TAP-20 (netlist format & evaluation), TAP-10 (Deployments), TapeKit `kernel/src/config.js`, X Layer docs (chain ids 196/1952, RPCs), and live `cast` reads above.

---

## 15. Stage 3 results — production contracts (2026-12-05)

**Built:** `SchemeRegistry`, `CapabilityRegistry`, `MigrationManager`, `TapeoutPolicyGate` (hardened), `ActivityLog`, plus `CompatibilityLib` and `PolicySpec`. OpenZeppelin 5.1.0, Solidity 0.8.24, `via_ir`, optimizer 200. Architecture and the divergences from the earlier sketch are in **§6.8**.

### 15.1 Test results

```
forge test                          → 120 passed, 0 failed, 3 skipped (123 total)
  PolicyCircuit       6     SchemeRegistry      21
  CapabilityRegistry  30    Compatibility       13
  MigrationManager    46    ActivityLog         11
  ForkRehearsal       1*    ForkMigration       2*
  * skipped offline unless X_LAYER_RPC is set
```

Fork run against a **freshly re-created real processor and circuit** (Anvil fork of X Layer mainnet, `script/rehearse-fork.sh`):

```
X_LAYER_RPC=http://127.0.0.1:8547 AVAIN_CIRCUITS=0x2e69…5722 AVAIN_CIRCUIT_ID=1 \
  forge test --match-contract "ForkMigration|ForkRehearsal"
→ 3 passed, 0 failed
```

What that run proves: the deployed `TapeoutPolicyGate` pins the netlist digest, the real `processor.eval` returns the intended decision for **64/64** inputs, an ECDSA→ML-DSA migration is requested and executed through `MigrationManager` (key version 1 → 2), an unauthorised ML-DSA→ECDSA downgrade is **denied by the circuit** and leaves state untouched, and the activity ring records the whole sequence.

Two test-only facts, stated so nobody mistakes them for the integration:

- `test/helpers/LocalNandProcessor.sol` is a **test double for the processor contract**, not for the decision: it executes the same 70 netlist bytes with a TAP-20 NAND evaluator so the offline suite works without a network. Production never touches it; the gate’s processor address is immutable and real.
- Fuzz runs are 256 per property by default (`profile.ci` uses 1024). This is not a formal verification campaign.

### 15.2 Gas (measured, not estimated)

| Operation | Offline (local EVM) | Real circuit (fork) |
|---|---|---|
| first `declare` (registers subject, writes log) | 257,728 | 257,728 |
| subsequent `declare` | 136,862 | — |
| `requestMigration` (6 bits + circuit + log) | 295,051 | 313,210 |
| `executeMigration` (re-eval + registry write + log) | 145,024 | 202,373 |
| `processor.eval` (10 gates, STATICCALL) | — | 35,362 |
| `ActivityLog.record` (4 cold slots, constant) | ~89,000 | — |

Deployment:

| Contract | Gas | Runtime |
|---|---|---|
| ActivityLog | 632,016 | 2,541 B |
| SchemeRegistry | 1,104,117 | 4,725 B |
| CapabilityRegistry | 2,062,001 | 9,155 B |
| TapeoutPolicyGate | 340,325 (fork, real processor) | 1,496 B |
| MigrationManager | 2,068,571 | 9,091 B |
| **total** | **≈ 6.21 M** | ≈ 27 KB |

At X Layer’s ~0.02 gwei, the whole registry deployment costs roughly **0.00013 OKB**. Protocol fees (§3.4) dominate, not gas.

### 15.3 Security considerations actually enforced

| Requirement | How, and how it is tested |
|---|---|
| No privileged EOA bypass for migration authorisation | `executeMigration` requires `msg.sender == request.account` and has no owner path; `CapabilityRegistry.applyMigration` is manager-only and the manager link is set once. `test_executeMigration_ownerCannotExecuteForUser`, `test_applyMigration_onlyManager`, `test_setMigrationManager_setOnce`. |
| Caller permissions validated | owner-only scheme/pair admin, registrar-only `declareFor`, attestor-only `setVerification`, writer-only log — each with a negative test. |
| Replay and stale requests | monotonic ids, status must be `Pending`, single-use, TTL (default 3 d, max 30 d), key version pinned and re-checked, `stateValid` bit cleared when the request expires or the account rotates. `test_executeMigration_cannotReplay`, `..._expiredRequestIsDenied`, `..._rechecksPolicy`. |
| Checks-effects-interactions | `executeMigration` writes `Executed` **before** the registry call; `nonReentrant`; the gate call is a STATICCALL because `eval` is `view`. `test_reentrancy_blocked` uses a processor that calls back into the manager. |
| Scheme identifiers and key versions validated | registered+active scheme required to declare or target; key versions are `uint32` and monotonically bumped; stale writes rejected in the registry. |
| No partial state on failure | every denial reverts before any write, or is recorded as `Denied` with no registry effect; asserted after each denial. |
| Fail closed on TapeOut problems | processor must have code; circuit shape must be 6/1/0; digest must match; any `eval` revert aborts the transaction; no `try/catch`, no default-allow. `test_tapeoutFailure_*`. |
| Declarations never claim security | `VerificationStatus.Attested` records *who* attested, not *what* is true; `CompatibilityLib` and all NatSpec say “declared”; no function verifies cryptography. |

### 15.4 What Stage 3 does not prove

- **Nothing is deployed.** No mainnet transaction exists; the circuit still lives only on a fork.
- **No audit.** 120 tests are evidence of behaviour, not of correctness against an adversary.
- The owner **can change policy outcomes** (pair permissions, scheme levels, deactivating a scheme). That is governance of the rule, not a bypass of the rule — but it is real power and should move to a multisig before any production use.
- `ActivityLog` keeps the newest 256 entries; older history is overwritten by design (the gap is signalled by `windowStart`/`has`, not hidden).
- The six bits are computed by Solidity. The circuit enforces their logical combination — it does not prove they are true.

### 15.5 Remaining blockers for M5 (mainnet)

1. **Funds:** 0.1 BEM (`createCPU`) + 0.01 BEM (`mint`) + 0.0013 OKB (`tapeout`) + ~0.0002 OKB gas. No BEM and no OKB are available, so no mainnet write can be attempted.
2. **Unsealed, upgradeable factory** (§3.1): the implementation address is read before every broadcast (`Preflight.s.sol` checks the ERC-1967 slot) and should be recorded in `deployments/196.json` right after the run.
3. ~~No deploy script yet~~ — **done.** `contracts/script/deploy-mainnet.sh` quotes fees at runtime, checks BEM allowance, requires a keystore account, verifies the RPC chain id, and refuses to continue if `netlistIntact()` fails (step 7 runs `VerifyCircuit` before the gate exists). Rehearsed end to end on an isolated chain-196 fork.
4. **A funded deployer and a keystore account** — see `README.md`, "What still blocks the real deployment".
